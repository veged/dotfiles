#!/usr/bin/env zsh

emulate -LR zsh
set -euo pipefail

repo_root=${0:A:h:h:h}
tmp_root=$(mktemp -d "${TMPDIR:-/tmp}/personal.XXXXXX")
trap 'rm -rf "$tmp_root"' EXIT

script_path="$repo_root/scripts/personal"
required_path="$tmp_root/personal.required"
store_dir="$tmp_root/store"

fail() {
  print -u2 -- "$1"
  exit 1
}

assert_eq() {
  local expected=$1
  local actual=$2
  local label=$3

  [[ "$actual" == "$expected" ]] || fail "$label: expected '$expected', got '$actual'"
}

cat > "$required_path" <<'EOF'
GIT_NAME
GIT_EMAIL
AWS_PROFILE
SOURCECRAFT_PAT
EOF

unset GIT_NAME GIT_EMAIL AWS_PROFILE SOURCECRAFT_PAT
unset GIT_AUTHOR_NAME GIT_AUTHOR_EMAIL GIT_COMMITTER_NAME GIT_COMMITTER_EMAIL

personal_env=(
  PERSONAL_BACKEND=file
  PERSONAL_PUBLISH_LAUNCHCTL=0
  PERSONAL_REQUIRED_PATH="$required_path"
  PERSONAL_STORE_DIR="$store_dir"
)

env $personal_env "$script_path" check >/dev/null 2>&1 && fail "check unexpectedly passed with missing values"

env $personal_env "$script_path" set GIT_NAME "Test User"
env $personal_env "$script_path" set GIT_EMAIL "test@example.com"
env $personal_env "$script_path" set AWS_PROFILE "test-profile"
env $personal_env "$script_path" set SOURCECRAFT_PAT "pat secret"

assert_eq "Test User" "$(env $personal_env "$script_path" get GIT_NAME)" "get GIT_NAME"
assert_eq "pat secret" "$(env $personal_env "$script_path" get SOURCECRAFT_PAT)" "get SOURCECRAFT_PAT"

env $personal_env "$script_path" check >/dev/null

exports="$(env $personal_env "$script_path" export)"
[[ "$exports" == *"export GIT_NAME="* ]] || fail "export output misses GIT_NAME"
[[ "$exports" == *"export SOURCECRAFT_PAT="* ]] || fail "export output misses SOURCECRAFT_PAT"

(
  export PERSONAL_BACKEND=file
  export PERSONAL_PUBLISH_LAUNCHCTL=0
  export PERSONAL_REQUIRED_PATH="$required_path"
  export PERSONAL_STORE_DIR="$store_dir"
  export AWS_PROFILE="env-profile"
  export SOURCECRAFT_PAT="stale pat"
  source "$script_path"
  personal_load_env

  assert_eq "Test User" "$GIT_NAME" "personal_load_env GIT_NAME"
  assert_eq "test-profile" "$AWS_PROFILE" "personal_load_env refreshes AWS_PROFILE"
  assert_eq "pat secret" "$SOURCECRAFT_PAT" "personal_load_env refreshes SOURCECRAFT_PAT"
  assert_eq "Test User" "$GIT_AUTHOR_NAME" "personal_load_env GIT_AUTHOR_NAME"
  assert_eq "test@example.com" "$GIT_COMMITTER_EMAIL" "personal_load_env GIT_COMMITTER_EMAIL"
)

env $personal_env "$script_path" unset SOURCECRAFT_PAT
env $personal_env "$script_path" check >/dev/null 2>&1 && fail "check unexpectedly passed after unset"

SOURCECRAFT_PAT="env pat" env $personal_env "$script_path" setup >/dev/null
unset SOURCECRAFT_PAT
assert_eq "env pat" "$(env $personal_env "$script_path" get SOURCECRAFT_PAT)" "setup stores env value"

for manifest in absent empty bad; do
  case "$manifest" in
    empty) print -r -- '# только комментарий' > "$tmp_root/empty" ;;
    bad) print -rl -- GIT_NAME 'BAD NAME' > "$tmp_root/bad" ;;
  esac
  for action in check setup export; do
    env $personal_env PERSONAL_REQUIRED_PATH="$tmp_root/$manifest" "$script_path" "$action" \
      >"$tmp_root/out" 2>"$tmp_root/err" </dev/null && fail "$action принял перечень $manifest"
    [[ ! -s "$tmp_root/out" ]] || fail "$action: частичный вывод"
  done
done
print -rl -- GIT_NAME MISSING_VALUE > "$tmp_root/incomplete"
env $personal_env PERSONAL_REQUIRED_PATH="$tmp_root/incomplete" "$script_path" export >"$tmp_root/out" && fail "Неполный экспорт"
[[ ! -s "$tmp_root/out" ]] || fail "Часть экспорта выведена до ошибки"

mkdir "$tmp_root/bin"
cat > "$tmp_root/bin/security" <<'EOF'
#!/bin/sh
exit "$FAILURE"
EOF
cat > "$tmp_root/bin/ya" <<'EOF'
#!/bin/sh
case "$REPLY_KIND" in
  error) printf partial; exit 34 ;;
  empty) exit 0 ;;
  multiline) printf 'first\nsecond\n' ;;
  ok) printf 'synthetic-token\n' ;;
esac
EOF
chmod +x "$tmp_root/bin/"*
(
  export PATH="$tmp_root/bin:$PATH" HOME="$tmp_root" USER=tester
  [[ $(whence -p security) == "$tmp_root/bin/security" && $(whence -p ya) == "$tmp_root/bin/ya" ]] || fail "Не подключены имитации команд"
  export XDG_CACHE_HOME="$tmp_root/cache" PERSONAL_BACKEND=security
  export ELIZA_CLIENT_ID=mock ELIZA_CLIENT_SECRET=mock
  unset ELIZA_TOKEN
  source "$script_path"
  FAILURE=13 personal_unset GIT_NAME && fail "Не замечен отказ удаления"
  FAILURE=44 personal_unset GIT_NAME || fail "Повторное удаление должно быть безопасным"
  umask 022
  token="$XDG_CACHE_HOME/tokens/ELIZA_TOKEN"
  REPLY_KIND=ok personal_refresh_eliza_token
  assert_eq synthetic-token "$ELIZA_TOKEN" "Первый вход"
  zmodload zsh/stat
  zstat -H meta -- "$token"
  (( (meta[mode] & 8#777) == 8#600 )) || fail "Незащищённый файл токена"
  zstat -H meta -- "${token:h}"
  (( (meta[mode] & 8#777) == 8#700 )) || fail "Незащищённый каталог токена"
  for kind in error empty multiline; do
    REPLY_KIND=$kind personal_update_eliza_cache "$token" && fail "Непригодный ответ $kind"
    assert_eq synthetic-token "$(<"$token")" "Сохранён старый токен"
  done
  zsystem flock -t 0 -f held "$token.lock"
  ( REPLY_KIND=ok personal_update_eliza_cache "$token" ) && fail "Параллельное обновление"
  zsystem flock -u "$held"
  mv "$token" "$token.original"
  ln -s "$token.original" "$token"
  unset ELIZA_TOKEN
  personal_refresh_eliza_token && fail "Чтение через симлинк"
  (( ! ${+ELIZA_TOKEN} )) || fail "Секрет прочитан через симлинк"
)

print "test-personal: ok"
