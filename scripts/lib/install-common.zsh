die() {
  print -ru2 -- "$1"
  exit 1
}

require_commands() {
  local cmd
  for cmd in "$@"; do
    command -v "$cmd" >/dev/null 2>&1 || die "$SCRIPT_NAME: отсутствует команда $cmd"
  done
}

make_tmpdir() {
  mktemp -d "${TMPDIR:-/tmp}/$1.XXXXXX"
}

install_node_tool() {
  local dir=$1 action=ci
  require_commands npm timeout
  [[ -f "$dir/package-lock.json" ]] || die "$SCRIPT_NAME: отсутствует package-lock.json"
  # npm ci удаляет node_modules перед установкой.
  [[ ! -L "$dir/node_modules" ]] || die "$SCRIPT_NAME: каталог node_modules занят ссылкой"
  [[ ! -e "$dir/node_modules" ]] || action=install
  timeout 300s npm "$action" --prefix "$dir" --prefer-offline
}

publish_generated_file() {
  local source=$1 target=$2 tmp
  check_install_paths "$target"
  [[ ! -e "$target" || -f "$target" ]] || die "$SCRIPT_NAME: занят путь $target"
  if [[ -f "$target" ]] && cmp -s "$source" "$target"; then
    return 0
  fi
  tmp=$(mktemp "${target:h}/.dotfiles-file.XXXXXX")
  {
    cat "$source" > "$tmp" && mv "$tmp" "$target" || die "$SCRIPT_NAME: ошибка записи $target"
  } always {
    [[ ! -e "$tmp" ]] || rm -f -- "$tmp"
  }
}

valid_package_name() {
  [[ "$1" =~ '^[A-Za-z0-9][A-Za-z0-9_.-]*$' ]]
}

require_package_name() {
  valid_package_name "$1" || die "$SCRIPT_NAME: недопустимое имя пакета или навыка: $1"
}

# Корень HOME может сам иметь системный псевдоним (/var на macOS).
# Ниже него не пишем через ссылки, включая битые.
check_install_paths() {
  local target part
  for target in "$@"; do
    [[ "$target" == "$HOME/"* ]] || die "$SCRIPT_NAME: путь вне HOME: $target"
    part=$target
    while [[ "$part" != "${HOME%/}" && "$part" != "/" ]]; do
      [[ ! -L "$part" ]] || die "$SCRIPT_NAME: запись через ссылку запрещена: $part"
      part=${part:h}
    done
  done
}

# У Python уже есть все необходимые средства и на macOS, и на Linux.
# Ограничиваем время всей группы, включая потомков Git, npx и fd.
run_bounded() {
  python3 - "$@" <<'PY'
import os
import signal
import subprocess
import sys

seconds = int(os.environ.get("DOTFILES_FETCH_TIMEOUT", "120"))
if seconds < 1:
    raise SystemExit("DOTFILES_FETCH_TIMEOUT должен быть положительным числом секунд")
process = subprocess.Popen(sys.argv[1:], stdin=subprocess.DEVNULL, start_new_session=True,
                           env={**os.environ, "GIT_TERMINAL_PROMPT": "0"})
try:
    raise SystemExit(process.wait(timeout=seconds))
except subprocess.TimeoutExpired:
    print(f"{sys.argv[1]}: превышено время ожидания ({seconds} с)", file=sys.stderr)
    try:
        os.killpg(process.pid, signal.SIGKILL)
    except ProcessLookupError:
        pass
    process.wait()
    raise SystemExit(124)
PY
}

materialize_source() {
  local destination=$1 source=$2
  local uri=${source%%#*} revision="" subpath="" fragment clone_dir root actual_revision cache index=0
  if [[ "$source" == *'#'* ]]; then
    fragment=${source#*#}
    revision=${fragment%%:*}
    [[ "$revision" =~ '^[0-9a-f]{40}$' ]] || die "$SCRIPT_NAME: требуется полный SHA: $source"
    [[ "$fragment" != *:* ]] || subpath=${fragment#*:}
  fi
  mkdir -p "$destination" || return 1

  if [[ -d "$uri" ]]; then
    [[ -z "$revision" ]] || die "$SCRIPT_NAME: локальный источник не может иметь SHA: $source"
    root=$uri
  elif [[ -n "$revision" ]]; then
    # Каталог существует только в пределах одного запуска. Проверенная копия
    # доступна всем подкаталогам той же пары URL и SHA.
    cache="${ACQUISITION_CACHE_DIR:-$destination}/$revision/$index"
    while [[ -e "$cache" && ( ! -f "$cache/origin" || "$(<"$cache/origin")" != "$uri" ) ]]; do
      (( index += 1 ))
      cache="${cache:h}/$index"
    done
    if [[ -f "$cache/origin" ]]; then
      root="$cache/source"
    else
      clone_dir="$cache/source"
      git init -q "$clone_dir" || die "$SCRIPT_NAME: ошибка git init: $source"
      git -C "$clone_dir" remote add origin "$uri" || die "$SCRIPT_NAME: ошибка git remote: $source"
      run_bounded git -C "$clone_dir" fetch -q --depth 1 origin "$revision" \
        || die "$SCRIPT_NAME: ошибка git fetch: $source"
      run_bounded git -C "$clone_dir" -c advice.detachedHead=false checkout -q --detach FETCH_HEAD \
        || die "$SCRIPT_NAME: ошибка git checkout: $source"
      actual_revision=$(git -C "$clone_dir" rev-parse HEAD) || return 1
      [[ "$actual_revision" == "$revision" ]] \
        || die "$SCRIPT_NAME: получен SHA $actual_revision вместо $revision: $source"
      rm -rf "$clone_dir/.git" || return 1
      print -r -- "$uri" > "$cache/origin" || return 1
      root=$clone_dir
    fi
  else
    root="$destination/source"
    run_bounded git clone --depth 1 "$uri" "$root" >/dev/null \
      || die "$SCRIPT_NAME: ошибка git clone: $source"
    rm -rf "$root/.git" || return 1
  fi

  if [[ -n "$subpath" ]]; then
    local candidate="$root/$subpath"
    [[ -d "$candidate" && "${candidate:A}" == "${root:A}/"* ]] \
      || die "$SCRIPT_NAME: отсутствующий или внешний подкаталог источника: $source"
    root=${candidate:A}
  fi
  print -r -- "$root"
}

stage_skills() {
  local stage_dir=$1 source=$2 skill
  shift 2
  local -a command=(npx skills add "$source" -a codex -y)
  for skill in "$@"; do
    command+=(--skill "$skill")
  done
  (cd "$stage_dir" && run_bounded "${command[@]}") \
    || die "$SCRIPT_NAME: ошибка npx skills add: $source"
}

skill_manifest_name() {
  local line name=""
  {
    IFS= read -r line && [[ "${line%$'\r'}" == "---" ]] || return 1
    while IFS= read -r line; do
      line=${line%$'\r'}
      if [[ "$line" == "---" ]]; then
        [[ -n "$name" ]] || return 1
        print -r -- "$name"
        return
      fi
      if [[ "$line" =~ '^name:[[:space:]]*(.*)$' ]]; then
        name=${match[1]}
        name=${name%%[[:space:]]*}
        if [[ "$name" == \"*\" || "$name" == \'*\' ]]; then
          name=${name[2,-2]}
        fi
        valid_package_name "$name" || return 1
      fi
    done
  } < "$1"
  return 1
}

list_skill_files() {
  run_bounded fd --one-file-system -0 -HI -t f -g SKILL.md "$1" --exclude .git --exclude node_modules
}

git_find_skill_dir() {
  local root=$1 name=$2 dir root_name skill_file declared_name files
  for dir in "$root/$name" "$root/skills/$name" "$root/.claude/skills/$name"; do
    [[ -f "$dir/SKILL.md" ]] && { print -r -- "$dir"; return 0; }
  done
  if [[ -f "$root/SKILL.md" ]]; then
    root_name=$(skill_manifest_name "$root/SKILL.md" || true)
    [[ "$root_name" == "$name" ]] && { print -r -- "$root"; return 0; }
  fi
  files=$(list_skill_files "$root") || return 1
  for skill_file in ${(0)files}; do
    dir=${skill_file:h}
    [[ "${dir:t}" == "$name" ]] && { print -r -- "$dir"; return 0; }
    declared_name=$(skill_manifest_name "$skill_file" || true)
    [[ "$declared_name" == "$name" ]] && { print -r -- "$dir"; return 0; }
  done
  return 1
}

stage_skills_git() {
  local stage_dir=$1 source=$2
  shift 2
  local clone_dir dest_dir="$stage_dir/.agents/skills"
  clone_dir=$(materialize_source "$stage_dir/source-stage" "$source")
  mkdir -p "$dest_dir"

  local name skill_dir dir skill_file source_uri root_name files
  local -A seen_skill_names=()
  if (( $# )); then
    for name in "$@"; do
      require_package_name "$name"
      skill_dir=$(git_find_skill_dir "$clone_dir" "$name") \
        || die "$SCRIPT_NAME: навык '$name' не найден в $source"
      [[ "${skill_dir:A}" == "${clone_dir:A}" || "${skill_dir:A}" == "${clone_dir:A}/"* ]] \
        || die "$SCRIPT_NAME: навык за пределами источника: $name"
      [[ ! -e "$dest_dir/$name" ]] || die "$SCRIPT_NAME: повтор имени: $name"
      cp -R "${skill_dir:A}" "$dest_dir/$name"
    done
  else
    source_uri=${source%%#*}
    root_name=${${source_uri:t}%.git}
    files=$(list_skill_files "$clone_dir")
    for skill_file in ${(0)files}; do
      dir=${skill_file:h}
      if [[ "${dir:A}" == "${clone_dir:A}" ]]; then
        name=$(skill_manifest_name "$skill_file" || print -r -- "$root_name")
      else
        name=$(skill_manifest_name "$skill_file" || print -r -- "${dir:t}")
      fi
      require_package_name "$name"
      [[ -z ${seen_skill_names[$name]-} && ! -e "$dest_dir/$name" ]] \
        || die "$SCRIPT_NAME: повтор имени '$name' в источнике $source"
      seen_skill_names[$name]=1
      cp -R "$dir" "$dest_dir/$name"
    done
  fi
}

staged_skill_paths() {
  local skills_dir="$1/.agents/skills" skill_dir
  [[ "${skills_dir:A}" == "${1:A}/.agents/skills" ]] || die "$SCRIPT_NAME: внешняя ссылка в $skills_dir"
  for skill_dir in "$skills_dir"/*(N-/); do
    [[ -f "$skill_dir/SKILL.md" ]] || continue
    require_package_name "${skill_dir:t}"
    [[ ! -L "$skill_dir" && ! -L "$skill_dir/SKILL.md" ]] || die "$SCRIPT_NAME: внешняя ссылка в $skill_dir"
    print -r -- "$skill_dir"
  done
}

# Сначала собираем все замены на том же томе. Изменённые и ранее неучтённые
# версии при замене остаются за пределами каталога обнаружения. При исключении
# из реестра убираем только неизменённые установленные нами копии.
publish_packages() {
  local root=$1 staged=$2 partial=$3
  shift 3
  check_install_paths "$root/.dotfiles-installed.json" "${root:h}/.dotfiles-backups"
  python3 - "$root" "$staged" "$partial" "$@" <<'PY'
import hashlib
import json
import os
from pathlib import Path
import re
import shutil
import stat
import sys
import tempfile

root, staged = map(Path, sys.argv[1:3])
partial = sys.argv[3] == '1'
keep = set(sys.argv[4:])
state = root / '.dotfiles-installed.json'
old = json.loads(state.read_text()) if state.exists() else {}
if not isinstance(old, dict) or not all(re.fullmatch(r'[A-Za-z0-9][A-Za-z0-9_.-]*', k)
                                        and isinstance(v, str) for k, v in old.items()):
    raise SystemExit(f'Повреждён список установленных пакетов {state}')

def digest(path):
    value = hashlib.sha256()
    def visit(entry):
        info = entry.lstat()
        value.update(os.fsencode(entry.name) + b'\0' + str(info.st_mode).encode() + b'\0')
        if stat.S_ISLNK(info.st_mode):
            value.update(os.fsencode(os.readlink(entry)) + b'\0')
        elif stat.S_ISDIR(info.st_mode):
            for child in sorted(entry.iterdir()):
                visit(child)
            value.update(b'\0')
        elif stat.S_ISREG(info.st_mode):
            value.update(str(info.st_size).encode() + b'\0')
            with entry.open('rb') as stream:
                for block in iter(lambda: stream.read(1024 * 1024), b''):
                    value.update(block)
        else:
            raise ValueError(f'Специальный файл в пакете {entry}')
    visit(path)
    return value.hexdigest()

root.mkdir(parents=True, exist_ok=True)
current = dict(old)
with tempfile.TemporaryDirectory(dir=root, prefix='.dotfiles-new-') as tmp:
    prepared = Path(tmp)
    moves = []
    for source in sorted(staged.iterdir()):
        name = source.name
        target = root / name
        if name not in keep or not re.fullmatch(r'[A-Za-z0-9][A-Za-z0-9_.-]*', name):
            raise SystemExit(f'Неожиданное имя пакета {source}')
        if target.is_symlink() or (target.exists() and not target.is_dir()):
            raise SystemExit(f'Сохранён конфликтующий путь {target}')
        if target.is_dir() and name not in old and not any(
                (target / marker).is_file() for marker in ('SKILL.md', '.codex-plugin/plugin.json')):
            raise SystemExit(f'Сохранён личный каталог без признаков установки {target}')
        if source.is_symlink():
            (prepared / name).symlink_to(os.readlink(source))
            current.pop(name, None)
        else:
            shutil.move(source, prepared / name)
            current[name] = digest(prepared / name)
        before = digest(target) if target.exists() else None
        if before is not None and before == current.get(name):
            if name not in old:
                # Полностью совпадающий личный каталог нельзя автоматически
                # считать нашей установкой и потом удалять при очистке.
                current.pop(name)
            continue
        moves.append((target, prepared / name, before != old.get(name)))
    if not partial:
        for name in sorted(set(old) - keep):
            current.pop(name)
            target = root / name
            if target.is_symlink() or not target.is_dir() or digest(target) != old[name]:
                print(f'Сохранён изменённый или подменённый пакет {target}', file=sys.stderr)
            else:
                moves.append((target, None, False))
    if current != old or not state.exists():
        staged_state = prepared / state.name
        staged_state.write_text(json.dumps(current, sort_keys=True) + '\n')
        moves.append((state, staged_state, False))
    if not moves:
        sys.exit(0)

    # Копии для отката не попадают в автоматическую очистку при сбое отката.
    backups = root.parent / '.dotfiles-backups'
    backups.mkdir(mode=0o700, exist_ok=True)
    backup = Path(tempfile.mkdtemp(dir=backups, prefix=root.name + '-'))
    done = []
    retained = set()
    try:
        for target, new, preserve in moves:
            saved = None
            if target.exists():
                saved = backup / target.name
                target.rename(saved)
                if preserve:
                    retained.add(saved)
            done.append((target, new, saved))
            if new is not None:
                new.rename(target)
    except BaseException:
        print(f'Восстановление прежних версий из {backup}', file=sys.stderr)
        for target, new, saved in reversed(done):
            if new is not None and not (new.exists() or new.is_symlink()):
                target.rename(new)
            if saved is not None:
                saved.rename(target)
        raise
    for item in backup.iterdir():
        # Пока шла подготовка остальных пакетов, прежняя версия могла измениться.
        if item.is_symlink() or (item.name != state.name and item not in retained and digest(item) != old.get(item.name)):
            retained.add(item)
        if item in retained:
            print(f'Сохранена прежняя копия {item}', file=sys.stderr)
        elif item.is_dir():
            shutil.rmtree(item)
        else:
            item.unlink()
    if not retained:
        backup.rmdir()
PY
}
