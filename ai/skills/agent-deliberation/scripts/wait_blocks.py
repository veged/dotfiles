#!/usr/bin/env python3
"""Дождаться новых блоков «### » в файле переписки по событиям ФС, без опроса.

wait_blocks.py ФАЙЛ [ТИШИНА_СЕК=20] [БЫЛО_БЛОКОВ]

Завершается одной строкой, когда блоков стало больше БЫЛО_БЛОКОВ (по умолчанию —
число на момент запуска) и файл не менялся ТИШИНА_СЕК: автор успел дописать ход.
"""
# shortcut: kqueue есть только в macOS и BSD, для Linux нужен вариант на inotify
import os
import select
import sys

path = sys.argv[1]
quiet = float(sys.argv[2]) if len(sys.argv) > 2 else 20
GONE = select.KQ_NOTE_DELETE | select.KQ_NOTE_RENAME


def count():
    with open(path, encoding='utf-8') as stream:
        return sum(line.startswith('### ') for line in stream)


def watch():
    fd = os.open(path, os.O_RDONLY)
    queue = select.kqueue()
    event = select.kevent(fd, select.KQ_FILTER_VNODE, select.KQ_EV_ADD | select.KQ_EV_CLEAR,
                          select.KQ_NOTE_WRITE | select.KQ_NOTE_EXTEND | GONE)
    queue.control([event], 0)  # подписка до первого подсчёта, чтобы не пропустить запись
    return fd, queue


fd, queue = watch()
base = int(sys.argv[3]) if len(sys.argv) > 3 else count()
grown = count() > base
while True:
    events = queue.control(None, 1, quiet if grown else None)
    if not events:  # тишина после роста
        break
    if events[0].fflags & GONE:  # редактор заменил файл целиком
        os.close(fd)
        queue.close()
        fd, queue = watch()
    grown = grown or count() > base
print(f'новые блоки: {base} -> {count()}')
