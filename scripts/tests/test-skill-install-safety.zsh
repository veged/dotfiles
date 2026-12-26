#!/usr/bin/env zsh
emulate -LR zsh
set -euo pipefail

repo=${0:A:h:h:h}
test_root=$(mktemp -d "${TMPDIR:-/tmp}/skill-install-safety.XXXXXX")
trap 'rm -rf "$test_root"' EXIT
export HOME="$test_root/home" TMPDIR="$test_root/tmp" PATH="$test_root/bin:$PATH"
fixture="$test_root/repo"
registry="$fixture/ai/skills/skills.json"
canonical="$HOME/.agents/skills"
mkdir -p "$fixture/ai/skills/local" "$fixture/scripts/lib" "$TMPDIR" "$test_root/bin" \
  "$canonical/personal" "$HOME/other"
cp "$repo/scripts/"{install-skills,sync-skill-discovery} "$fixture/scripts/"
cp "$repo/scripts/lib/"{agent-skills-layer,install-common,skill-acquisition}.zsh "$fixture/scripts/lib/"
print '{}' > "$fixture/ai/skills/discovery.json"
print 'Локальная версия' > "$fixture/ai/skills/local/SKILL.md"
print 'Мои заметки' > "$canonical/personal/notes"
ln -s "$HOME/other" "$canonical/override"
ln -s "$HOME/missing" "$canonical/dangling"
cat > "$test_root/bin/git" <<'GIT'
#!/usr/bin/env zsh
set -eu
if [[ "$1" == init ]]; then mkdir -p "$3/.git"; exit; fi
[[ "$1" == -C ]] || exit 91
root=$2
case "$3" in
  remote) ;;
  fetch)
    [[ "$GIT_TERMINAL_PROMPT" == 0 ]] || exit 90
    print -r -- "${argv[-1]}" >> "$HOME/fetches"
    print -r -- "${argv[-1]}" > "$root/.git/sha"
    ;;
  -c)
    for i in {1..4}; do
      mkdir -p "$root/src/$i/skill-$i"
      print -r -- "$(cat "$root/.git/sha")" > "$root/src/$i/skill-$i/SKILL.md"
    done
    ;;
  rev-parse) if [[ -n ${BAD_SHA:-} ]]; then print bad; else cat "$root/.git/sha"; fi;;
  *) exit 92;;
esac
GIT
cat > "$test_root/bin/npx" <<'NPX'
#!/usr/bin/env zsh
sleep 10
exit 93
NPX
print -rl -- '#!/usr/bin/env zsh' 'exit 0' > "$test_root/bin/rex"
chmod +x "$test_root/bin/"*

install_fixture() {
  zsh "$fixture/scripts/install-skills" "$@"
}
must_fail() {
  if install_fixture "$@" > "$test_root/failure" 2>&1; then
    print -u2 "Установка неожиданно завершилась успешно"
    exit 1
  fi
  tail -n 1 "$test_root/failure"
}
write_sources() {
  jq -n --arg key "example/shared#${1}:src" \
    '{($key+"/1"): "*", ($key+"/2"): "skill-2", ($key+"/3"): ["!unused"], ($key+"/4"): ["skill-4"]}' > "$registry"
}
check_fetches() {
  local count
  count=$(wc -l < "$HOME/fetches")
  print "Получений Git накопительно: $(( count ))"
  (( count == $1 ))
}

must_fail
for invalid in '{' '[]' '{"org/x":"../other"}' '{"org/x":"a\nb"}' '{"org/x":["!.."]}'; do
  print -r -- "$invalid" > "$registry"
  must_fail
  [[ ! -e "$canonical/local" && ! -e "$HOME/fetches" ]]
done

first=1111111111111111111111111111111111111111
second=2222222222222222222222222222222222222222
write_sources "$first"
install_fixture
check_fetches 1
zmodload -F zsh/stat b:zstat
records=("$canonical/.dotfiles-installed.json" "$canonical/.dotfiles-sources")
inodes=$(zstat +inode "${records[@]}")
install_fixture
check_fetches 1
[[ "$(zstat +inode "${records[@]}")" == "$inodes" ]] || {
  print -u2 'повторная установка перезаписала неизменённые реестры'
  exit 1
}
write_sources "$second"
install_fixture
check_fetches 2
[[ "$(<"$canonical/skill-2/SKILL.md")" == "$second" ]]
mv "$canonical/skill-2/SKILL.md" "$HOME/previous"
install_fixture
check_fetches 3
[[ "$(<"$canonical/skill-2/SKILL.md")" == "$second" ]]
install_fixture --update
check_fetches 4

# После снятия локального навыка возвращаем исходную закреплённую версию.
mkdir "$fixture/ai/skills/skill-2"
print 'Локальная подмена' > "$fixture/ai/skills/skill-2/SKILL.md"
install_fixture --local-only
[[ "$(<"$canonical/skill-2/SKILL.md")" == 'Локальная подмена' ]]
[[ $(wc -l < "$canonical/.dotfiles-sources") -eq 3 ]]
mv "$fixture/ai/skills/skill-2" "$HOME/temporary-local"
install_fixture
check_fetches 5
[[ "$(<"$canonical/skill-2/SKILL.md")" == "$second" ]]

# Сбой после публикации нового слоя, но до сохранения сведений об источнике.
# Возврат прежней спецификации должен заново получить её версию.
write_sources "$first"
cat > "$test_root/bin/mv" <<'MV'
#!/usr/bin/env zsh
if [[ "${argv[-1]}" == "$HOME/.agents/skills/.dotfiles-sources" && -s "${argv[-2]}" ]]; then
  touch "$HOME/failure-injected"
  exit 94
fi
exec /bin/mv "$@"
MV
chmod +x "$test_root/bin/mv"
must_fail
[[ -f "$HOME/failure-injected" && "$(<"$canonical/skill-2/SKILL.md")" == "$first" ]]
/bin/mv "$test_root/bin/mv" "$test_root/mv-mock"
write_sources "$second"
install_fixture
check_fetches 7
[[ "$(<"$canonical/skill-2/SKILL.md")" == "$second" ]]

print "Изменение локальной версии" > "$fixture/ai/skills/local/SKILL.md"
BAD_SHA=1 must_fail --update
print '{"example/shared#1111111111111111111111111111111111111111:src/1":"*", "example/bad":"local"}' > "$registry"
# Явный конфликт проверяем с доступным источником до публикации локальных изменений.
mkdir -p "$fixture/ai/skills/skill-1"
print 'Конфликт' > "$fixture/ai/skills/skill-1/SKILL.md"
must_fail
ugrep -q 'конфликт имени' "$test_root/failure"
mv "$fixture/ai/skills/skill-1" "$HOME/conflict"
print '{"example/slow":"slow"}' > "$registry"
DOTFILES_FETCH_TIMEOUT=1 must_fail
ugrep -q 'превышено время ожидания' "$test_root/failure"

print '{}' > "$registry"
mkdir -p "$fixture/ai/skills/personal"
print 'Другой пакет' > "$fixture/ai/skills/personal/SKILL.md"
must_fail
[[ -f "$canonical/personal/notes" && ! -f "$canonical/personal/SKILL.md" ]]
mv "$fixture/ai/skills/personal" "$HOME/untracked"
print -rl -- '#!/usr/bin/env zsh' 'exit 94' > "$test_root/bin/cp"
chmod +x "$test_root/bin/cp"
must_fail
mv "$test_root/bin/cp" "$test_root/cp-mock"
[[ "$(<"$canonical/local/SKILL.md")" == 'Локальная версия' ]]
[[ "$(<"$canonical/skill-2/SKILL.md")" == "$second" ]]
print 'Мой файл' > "$canonical/skill-1/extra"
install_fixture
[[ -f "$canonical/skill-1/extra" && ! -e "$canonical/skill-2" ]]
[[ -L "$canonical/override" && -L "$canonical/dangling" && -f "$canonical/personal/notes" ]]
[[ ! -L "$HOME/.codex/skills/skill-2" ]]
mv "$canonical" "$HOME/copied"
ln -s "$HOME/other" "$canonical"
must_fail
[[ ! -e "$HOME/other/local" ]]
SCRIPT_NAME=test-skill-install-safety
source "$fixture/scripts/lib/install-common.zsh"
print -r -- $'---\nname: "spreadsheet"\n---\nname: example' > "$HOME/metadata"
[[ "$(skill_manifest_name "$HOME/metadata")" == spreadsheet ]]

# После сбоя посреди публикации восстанавливаются обе прежние версии.
for name in one two; do
  mkdir -p "$HOME/root/$name" "$HOME/staged/$name"
  print -r -- "прежняя версия $name" > "$HOME/root/$name/SKILL.md"
  print -r -- "новая версия $name" > "$HOME/staged/$name/SKILL.md"
done
function python3() {
  [[ "$1" == - && "$2" == "$HOME/root" && "$3" == "$HOME/staged" ]] || exit 98
  shift
  command python3 -c '
import pathlib, sys
original = pathlib.Path.rename
def inject(self, target):
    if self.name == "two" and self.parent.name.startswith(".dotfiles-new-"):
        (pathlib.Path.home() / "injected").touch()
        raise OSError("Имитируем сбой при публикации второго каталога")
    return original(self, target)
pathlib.Path.rename = inject
exec(sys.stdin.read())
' "$@"
}
if publish_packages "$HOME/root" "$HOME/staged" 0 one two 2>"$test_root/rollback.log"; then
  exit 1
fi
for name in one two; do
  [[ "$(<"$HOME/root/$name/SKILL.md")" == "прежняя версия $name" ]]
done
[[ -e "$HOME/injected" && ! -e "$HOME/root/.dotfiles-installed.json" ]]
print 'test-skill-install-safety: ok'
