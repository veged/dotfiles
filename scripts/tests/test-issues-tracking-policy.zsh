#!/usr/bin/env zsh

emulate -LR zsh
set -euo pipefail

repo_root=${0:A:h:h:h}
instructions="$repo_root/ai/instructions/issues-tracking.md"
projection="$repo_root/codex/AGENTS.md"
reference="$repo_root/ai/instructions/reference/sourcecraft-links.md"

fail() {
  print -u2 -- "$1"
  exit 1
}

assert_contains() {
  local file=$1
  local phrase=$2
  local scenario=$3

  ugrep -Fq -- "$phrase" "$file" \
    || fail "не описан сценарий «$scenario»: $phrase ($file)"
}

assert_contains "$reference" '/pr/<номер>' 'формат ссылки на PR'
assert_contains "$reference" 'attach_artifact' 'исключение для вложения'
for file in "$instructions" "$projection"; do
  [[ -f "$file" ]] || fail "нет долговечного источника или проекции: $file"

  assert_contains "$file" 'Выбирай систему по явному URL или названию продукта' \
    'приоритет явной системы'
  assert_contains "$file" '«задача», «тикет», `issue`, «эпик», «трекер»' \
    'приоритет явной системы над общими словами'
  assert_contains "$file" '`sourcecraft.dev`' \
    'маршрутизация SourceCraft'
  assert_contains "$file" 'SourceCraft — только `mcp__sourcecraft__*`' \
    'нативные инструменты SourceCraft'
  assert_contains "$file" '`mcp__sourcecraft__*`' \
    'нативные инструменты SourceCraft'
  assert_contains "$file" 'комментариев, меток и связей' \
    'сущности SourceCraft'
  assert_contains "$file" '~/.agents/instructions/reference/sourcecraft-links.md' \
    'справка о ссылках SourceCraft'
  assert_contains "$file" '`st.yandex-team.ru`' \
    'маршрутизация Yandex Tracker'
  assert_contains "$file" 'Yandex Tracker или TQL' \
    'маршрутизация TQL'
  assert_contains "$file" 'навык `tracker` и его `scripts/tracker-cli.sh`' \
    'нативные инструменты Yandex Tracker'
  assert_contains "$file" '`wiki.yandex-team.ru` или Yandex Wiki — навык `wiki`' \
    'маршрутизация Yandex Wiki'
  assert_contains "$file" '`gh` или GitHub MCP' \
    'маршрутизация GitHub'
  assert_contains "$file" 'Не обходи ограничение через другой трекер, веб-интерфейс или CLI' \
    'запрет межсистемной подмены'
done

print 'test-issues-tracking-policy: ok'
