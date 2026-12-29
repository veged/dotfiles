"""Чтение и публикация ходов. Запускается в папке обсуждения."""
import argparse
from contextlib import contextmanager, ExitStack
from datetime import datetime
import hashlib
import json
import os
from pathlib import Path
import re
import select
import stat
import sys
import tempfile

REPLY = re.compile(r"[0-9]{8}-[0-9]{6}-([\w.-]+)\.reply\.md")
MATERIALS = ("prompt.md", "material.md")


def publish(path, data):
    """Атомарная публикация без замены чужого файла."""
    with tempfile.NamedTemporaryFile(dir=path.parent) as tmp:
        tmp.write(data)
        tmp.flush()
        os.link(tmp.name, path)


def key(data):
    return hashlib.sha256(data).hexdigest()[:24]


def state_dir(folder, author):
    return folder.parent / ".deliberation-state" / folder.name / author


def acknowledge(state, batch):
    if not re.fullmatch("[a-f0-9]{24}", batch):
        raise ValueError("Неверный номер выдачи")
    receipt = state / (batch + ".json")
    if not receipt.is_file() or key(receipt.read_bytes()) != batch:
        raise ValueError("Неизвестная или повреждённая выдача")
    try:
        os.link(receipt, state / (batch + ".done"))
    except FileExistsError:
        pass


def read_batch(folder, author, limit=3):
    state = state_dir(folder, author)
    seen = set()
    for path in state.glob("*.done"):
        data = path.read_bytes()
        if path.stem != key(data):
            raise ValueError(f"Испорчено подтверждение {path}")
        seen.update(tuple(item) for item in json.loads(data))

    changed, replies, versions = [], [], []
    remaining = 0
    for path in sorted(folder.iterdir()):
        name = path.name
        match = REPLY.fullmatch(name)
        if name not in MATERIALS and (not match or match[1] == author):
            continue
        try:
            info = path.lstat()
            if not stat.S_ISREG(info.st_mode):
                continue
            version = (name, info.st_mtime_ns, info.st_size, info.st_ino)
            if version in seen:
                continue
            if name in MATERIALS:
                changed.append(name)
            elif len(replies) == limit:
                remaining += 1
                continue
            else:
                text = path.read_text(encoding="utf-8")
                if not text.strip():
                    raise ValueError(f"Пустой ход {name}. Проверьте завершение записи")
                replies.append(dict(name=name, text=text))
            versions.append(version)
        except FileNotFoundError:
            continue

    batch = None
    if versions:
        data = json.dumps(versions, ensure_ascii=False).encode()
        batch = key(data)
        state.mkdir(mode=0o700, parents=True, exist_ok=True)
        try:
            publish(state / (batch + ".json"), data)
        except FileExistsError:
            pass
    return dict(id=batch, changed=changed, replies=replies, remaining=remaining)


@contextmanager
def subscribe(folder):
    """Сначала подписка, затем снимок. После события заново привязываем заменённые файлы."""
    with ExitStack() as stack:
        if hasattr(select, "kqueue"):
            queue = select.kqueue()
            stack.callback(queue.close)
            flags = select.KQ_NOTE_WRITE | select.KQ_NOTE_RENAME | select.KQ_NOTE_DELETE
            changes = []
            for path in [folder, *(folder / name for name in MATERIALS)]:
                try:
                    fd = os.open(path, os.O_RDONLY | os.O_NONBLOCK | os.O_NOFOLLOW)
                except FileNotFoundError:
                    if path == folder:
                        raise
                    continue
                stack.callback(os.close, fd)
                changes.append(select.kevent(fd, filter=select.KQ_FILTER_VNODE,
                                             flags=select.KQ_EV_ADD | select.KQ_EV_CLEAR,
                                             fflags=flags))
            queue.control(changes, 0)
            yield lambda: queue.control([], 1)
        elif sys.platform == "linux":
            import ctypes
            libc = ctypes.CDLL(None, use_errno=True)
            fd = libc.inotify_init1(os.O_CLOEXEC)
            if fd < 0:
                raise OSError(os.strerror(ctypes.get_errno()))
            stack.callback(os.close, fd)
            # Закрытие после записи, перемещение, создание и удаление, в том числе самой папки.
            if libc.inotify_add_watch(fd, os.fsencode(folder), 0xFC8) < 0:
                raise OSError(os.strerror(ctypes.get_errno()))
            yield lambda: os.read(fd, 65536)
        else:
            raise ValueError("Нет поддержки событий. Используйте read перед следующим действием")


def wait_batch(folder, author, limit):
    announced = False
    while True:
        with subscribe(folder) as wait:
            batch = read_batch(folder, author, limit)
            if batch["id"]:
                return batch
            if not announced:
                print("Ожидание новых ходов", file=sys.stderr, flush=True)
                announced = True
            wait()


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("author", help="своя подпись")
    actions = parser.add_subparsers(dest="action", required=True)
    for action in ("read", "wait"):
        cmd = actions.add_parser(action)
        cmd.add_argument("--limit", type=int, default=3, help="число ходов в выдаче")
        cmd.add_argument("--json", action="store_true")
        cmd.add_argument("--ack", metavar="ID", help="подтвердить предыдущую выдачу")
    actions.add_parser("ack").add_argument("batch")
    actions.add_parser("send")
    args = parser.parse_args()
    folder = Path.cwd()
    if not re.fullmatch(r"[\w-][\w.-]*", args.author):
        parser.error("В подписи допустимы буквы, цифры, дефис, точка и подчёркивание")
    if not (folder / "prompt.md").is_file():
        parser.error("Запустите команду в папке обсуждения с prompt.md")
    if args.action == "send":
        text = sys.stdin.read()
        if not text.strip():
            parser.error("Пустой ход")
        name = datetime.now().strftime("%Y%m%d-%H%M%S-") + args.author + ".reply.md"
        publish(folder / name, text.encode())
        print(name)
        return
    state = state_dir(folder, args.author)
    if args.action == "ack":
        acknowledge(state, args.batch)
        print("Подтверждено", args.batch)
        return
    if args.limit < 1:
        parser.error("Нужен положительный предел")
    if args.ack:
        acknowledge(state, args.ack)
    read = wait_batch if args.action == "wait" else read_batch
    batch = read(folder, args.author, args.limit)
    if args.json:
        print(json.dumps(batch, ensure_ascii=False))
    elif not batch["id"]:
        print("Новых ходов и изменений нет")
    else:
        if batch["changed"]:
            print("Сверьте", ", ".join(batch["changed"]))
        for reply in batch["replies"]:
            print(f"\n## {reply['name']}\n{reply['text']}")
        print("Выдача", batch["id"], "· осталось ходов", batch["remaining"])


if __name__ == "__main__":
    try:
        main()
    except (OSError, ValueError) as error:
        sys.exit(f"Ошибка при работе с обсуждением. {error}")
