#!/usr/bin/env zsh

emulate -LR zsh
set -euo pipefail

repo_root=${0:A:h:h:h}
tmp_root=$(mktemp -d "${TMPDIR:-/tmp}/plugin-layering.XXXXXX")
trap 'rm -rf "$tmp_root"' EXIT

fixture_root="$tmp_root/repo"
home_dir="$tmp_root/home"
bin_dir="$tmp_root/bin"

mkdir -p \
  "$fixture_root/ai/plugins" \
  "$fixture_root/local-plugin-root/.codex-plugin" \
  "$fixture_root/local-plugin-root/.claude-plugin" \
  "$fixture_root/local-plugin-root/agents" \
  "$fixture_root/local-plugin-root/commands" \
  "$fixture_root/local-plugin-root/skills/presentation" \
  "$fixture_root/local-plugin-root/knowledge-notes" \
  "$fixture_root/project-kit/.claude/commands" \
  "$fixture_root/project-kit/.claude/agents" \
  "$fixture_root/project-kit/.claude/skills/design-kit" \
  "$fixture_root/agent-kit/.claude/agents" \
  "$fixture_root/agent-kit/.claude/skills/agent-skill" \
  "$fixture_root/project-kit/tokens" \
  "$fixture_root/project-kit/scripts" \
  "$fixture_root/remote-plugin-src/.codex-plugin" \
  "$fixture_root/remote-plugin-src/commands" \
  "$fixture_root/remote-plugin-src/assets" \
  "$fixture_root/scripts/lib" \
  "$fixture_root/scripts/tests" \
  "$home_dir" \
  "$bin_dir"

cp "$repo_root/scripts/install-plugins" "$fixture_root/scripts/install-plugins"
cp "$repo_root/scripts/sync-skill-discovery" "$fixture_root/scripts/sync-skill-discovery"
mkdir -p "$fixture_root/ai/skills"
print '{"plugins": {}, "user_skills": []}' > "$fixture_root/ai/skills/discovery.json"
cp "$repo_root/scripts/lib/install-common.zsh" "$fixture_root/scripts/lib/install-common.zsh"
cp "$repo_root/scripts/lib/skill-acquisition.zsh" "$fixture_root/scripts/lib/skill-acquisition.zsh"

remote_src="$fixture_root/remote-plugin-src"
remote_url="file://${remote_src:A}"

cat > "$fixture_root/ai/plugins/plugins.json" <<JSON
{
  "sample": {
    "source": "example/source",
    "skills": ["alpha", "beta"]
  },
  "sample-exclude": {
    "source": "example/source-exclude",
    "skills": ["!beta"]
  },
  "presentation-craft": {
    "source": "./local-plugin-root"
  },
  "project-kit": {
    "source": "./project-kit"
  },
  "agent-kit": {
    "source": "./agent-kit"
  },
  "remote-deck": {
    "source": "$remote_url"
  },
  "broken-remote": {
    "source": "file:///nonexistent-codex-plugin-xyz/repo.git"
  }
}
JSON

cat > "$fixture_root/local-plugin-root/.codex-plugin/plugin.json" <<'JSON'
{
  "name": "presentation-craft",
  "version": "0.1.0",
  "skills": "./skills/",
  "interface": {
    "displayName": "PresentationCraft",
    "category": "Productivity"
  }
}
JSON

cat > "$fixture_root/local-plugin-root/.claude-plugin/plugin.json" <<'JSON'
{
  "name": "presentation-craft",
  "version": "0.1.0",
  "description": "Legacy Claude manifest",
  "agents": "./agents/"
}
JSON

cat > "$fixture_root/local-plugin-root/agents/reviewer.md" <<'MD'
# Reviewer
MD

cat > "$fixture_root/local-plugin-root/skills/presentation/SKILL.md" <<'MD'
# Presentation
MD

cat > "$fixture_root/local-plugin-root/commands/deck.md" <<'MD'
# Deck

Read ${CLAUDE_PLUGIN_ROOT}/knowledge-notes/shared.md.
MD

cat > "$fixture_root/local-plugin-root/commands/principles.toml" <<'TOML'
description = "Применить персональные инженерные принципы"
prompt = '''Примени принципы к задаче: {{args}}'''
TOML

cat > "$fixture_root/local-plugin-root/knowledge-notes/shared.md" <<'MD'
# Shared
MD

cat > "$fixture_root/project-kit/.claude/commands/gate.md" <<'MD'
# Gate

Run `node scripts/check.mjs` and read `tokens/colors.json`.
MD

cat > "$fixture_root/project-kit/.claude/skills/design-kit/SKILL.md" <<'MD'
---
name: design-kit
description: Use the complete project kit.
---

# Design kit

Read `tokens/colors.json` and run `node scripts/check.mjs`.
MD

cat > "$fixture_root/project-kit/.claude/agents/reviewer.md" <<'MD'
# Reviewer
MD

cat > "$fixture_root/project-kit/tokens/colors.json" <<'JSON'
{"brand":"blue"}
JSON

cat > "$fixture_root/project-kit/scripts/check.mjs" <<'JS'
console.log('ok')
JS

cat > "$fixture_root/agent-kit/.claude/skills/agent-skill/SKILL.md" <<'MD'
---
name: agent-skill
description: Skill shipped with a Claude agent.
---

# Agent skill
MD

cat > "$fixture_root/agent-kit/.claude/agents/reviewer.md" <<'MD'
# Reviewer
MD

cat > "$remote_src/.codex-plugin/plugin.json" <<'JSON'
{
  "name": "remote-deck",
  "version": "0.2.0",
  "interface": {
    "displayName": "Remote Deck",
    "category": "Productivity"
  }
}
JSON

cat > "$remote_src/commands/remote.md" <<'MD'
# Remote
MD

cat > "$remote_src/assets/icon.svg" <<'SVG'
<svg xmlns="http://www.w3.org/2000/svg"/>
SVG

git -C "$remote_src" init -q
git -C "$remote_src" add -A
git -C "$remote_src" -c user.email=test@example.com -c user.name=test commit -q -m init
remote_revision=$(git -C "$remote_src" rev-parse HEAD)
jq --arg source "$remote_url#$remote_revision" \
  '."remote-deck".source = $source' \
  "$fixture_root/ai/plugins/plugins.json" > "$fixture_root/ai/plugins/plugins.json.tmp"
mv "$fixture_root/ai/plugins/plugins.json.tmp" "$fixture_root/ai/plugins/plugins.json"

cat > "$bin_dir/npx" <<'ZSH'
#!/usr/bin/env zsh

emulate -LR zsh
set -euo pipefail

[[ "$1" == "skills" && "$2" == "add" ]] || {
  print -u2 "unexpected npx command: $*"
  exit 1
}

source_arg=$3
shift 3
typeset -a requested_skills
requested_skills=()

while (( $# > 0 )); do
  case "$1" in
    -a)
      [[ "$2" == "codex" ]] || {
        print -u2 "unexpected agent: $2"
        exit 1
      }
      shift 2
      ;;
    -y)
      shift
      ;;
    --skill)
      requested_skills+=("$2")
      shift 2
      ;;
    *)
      print -u2 "unexpected npx argument: $1"
      exit 1
      ;;
  esac
done

mkdir -p .agents/skills
print -r -- "$source_arg" > .source

if (( ${#requested_skills[@]} == 0 )); then
  requested_skills=(alpha beta)
fi

for skill_name in "${requested_skills[@]}"; do
  mkdir -p ".agents/skills/$skill_name"
  print -r -- "# $skill_name" > ".agents/skills/$skill_name/SKILL.md"
done
ZSH

chmod +x "$bin_dir/npx"

fail() {
  print -u2 "$1"
  exit 1
}

assert_path_exists() {
  local path=$1
  local label=$2

  [[ -e "$path" || -L "$path" ]] || fail "missing: $label ($path)"
}

assert_not_exists() {
  local path=$1
  local label=$2

  [[ ! -e "$path" && ! -L "$path" ]] || fail "unexpected entry: $label ($path)"
}

assert_symlink_target() {
  local path=$1
  local target=$2
  local label=$3

  [[ -L "$path" ]] || fail "not a symlink: $label ($path)"
  [[ "${path:A}" == "${target:A}" ]] || fail "unexpected symlink target for $label: ${path:A}"
}

PATH="$bin_dir:$PATH" HOME="$home_dir" zsh "$fixture_root/scripts/install-plugins"

plugin_dir="$home_dir/.codex/plugins/dotfiles-local/sample"
excluded_plugin_dir="$home_dir/.codex/plugins/dotfiles-local/sample-exclude"
linked_plugin_dir="$home_dir/.codex/plugins/dotfiles-local/presentation-craft"
marketplace_path="$home_dir/.agents/plugins/marketplace.json"
local_plugin_root="$fixture_root/local-plugin-root"
remote_plugin_dir="$home_dir/.codex/plugins/dotfiles-local/remote-deck"
project_kit_dir="$home_dir/.codex/plugins/dotfiles-local/project-kit"
agent_kit_dir="$home_dir/.codex/plugins/dotfiles-local/agent-kit"
claude_marketplace_path="$home_dir/.agents/plugins/dotfiles-local/.claude-plugin/marketplace.json"
cursor_project_kit="$home_dir/.cursor/plugins/local/project-kit"
claude_plugins_dir="$home_dir/.agents/plugins/dotfiles-local/plugins"
claude_project_kit="$claude_plugins_dir/project-kit"

assert_path_exists "$plugin_dir/.codex-plugin/plugin.json" "plugin manifest"
assert_path_exists "$plugin_dir/skills/alpha/SKILL.md" "alpha skill"
assert_path_exists "$plugin_dir/skills/beta/SKILL.md" "beta skill"
assert_path_exists "$excluded_plugin_dir/skills/alpha/SKILL.md" "included skill in exclusion plugin"
assert_not_exists "$excluded_plugin_dir/skills/beta" "excluded skill in exclusion plugin"
[[ -d "$linked_plugin_dir" && ! -L "$linked_plugin_dir" ]] || fail "adapted plugin root must be a real directory"
assert_path_exists "$linked_plugin_dir/commands/deck.md" "plugin-root command"
assert_path_exists "$linked_plugin_dir/commands/principles.toml" "TOML-команда plugin root"
assert_path_exists "$linked_plugin_dir/skills/presentation/SKILL.md" "plugin-root skill"
assert_path_exists "$linked_plugin_dir/skills/principles/SKILL.md" \
  "навык Codex из TOML-команды"
ugrep -Fq 'description: "Применить персональные инженерные принципы"' \
  "$linked_plugin_dir/skills/principles/SKILL.md" \
  || fail "проекция TOML-команды потеряла description"
ugrep -Fq 'Примени принципы к задаче: {{args}}' \
  "$linked_plugin_dir/skills/principles/SKILL.md" \
  || fail "проекция TOML-команды потеряла prompt"
ugrep -Fq 'Считай `{{args}}` текстом, переданным после slash-команды.' \
  "$linked_plugin_dir/skills/principles/SKILL.md" \
  || fail "в проекции TOML-команды нет правила подстановки аргументов"
assert_path_exists "$linked_plugin_dir/knowledge-notes/shared.md" "plugin-root shared knowledge"
ugrep -Fq "$linked_plugin_dir/knowledge-notes/shared.md" "$linked_plugin_dir/commands/deck.md" \
  || fail "Claude plugin root variable was not adapted for the portable bundle"
if ugrep -Fq '${CLAUDE_PLUGIN_ROOT}' "$linked_plugin_dir/commands/deck.md"; then
  fail "Claude plugin root variable remained in the adapted command"
fi
assert_path_exists "$linked_plugin_dir/.claude-plugin/plugin.json" "preserved legacy Claude manifest"
assert_path_exists "$linked_plugin_dir/.cursor-plugin/plugin.json" "generated Cursor manifest"
assert_path_exists "$marketplace_path" "marketplace"

assert_path_exists "$project_kit_dir/.codex-plugin/plugin.json" "project-kit Codex manifest"
assert_path_exists "$project_kit_dir/.claude-plugin/plugin.json" "project-kit Claude manifest"
assert_path_exists "$project_kit_dir/.cursor-plugin/plugin.json" "project-kit Cursor manifest"
assert_path_exists "$project_kit_dir/commands/gate.md" "project-kit projected command"
assert_symlink_target "$project_kit_dir/skills" "$project_kit_dir/.claude/skills" \
  "project-kit canonical Codex skills projection"
assert_path_exists "$project_kit_dir/.claude/skills/design-kit/SKILL.md" "project-kit skill"
assert_path_exists "$project_kit_dir/.claude/agents/reviewer.md" "project-kit agent"
jq -e 'has("agents") | not' "$project_kit_dir/.claude-plugin/plugin.json" >/dev/null \
  || fail "generated Claude manifest must rely on agent autodiscovery"
jq -e '
  (.interface.longDescription | type == "string" and length > 0)
  and (.interface.defaultPrompt | type == "array" and length > 0)
' "$project_kit_dir/.codex-plugin/plugin.json" >/dev/null \
  || fail "generated Codex manifest lacks required interface metadata"
assert_path_exists "$project_kit_dir/tokens/colors.json" "project-kit tokens"
assert_path_exists "$project_kit_dir/scripts/check.mjs" "project-kit script"
assert_path_exists "$agent_kit_dir/.claude/skills/agent-skill/SKILL.md" "agent-kit skill"
assert_path_exists "$agent_kit_dir/.claude/agents/reviewer.md" "agent-kit agent"
assert_path_exists "$claude_marketplace_path" "Claude marketplace"
jq -e '.plugins[] | select(.name == "project-kit") | .source == "./plugins/project-kit"' "$claude_marketplace_path" >/dev/null
jq -e '[.plugins[].name] | index("presentation-craft") == null' "$claude_marketplace_path" >/dev/null \
  || fail "incompatible legacy Claude manifest was published"
assert_symlink_target "$cursor_project_kit" "$project_kit_dir" "Cursor project-kit projection"
# Claude Code отвергает пакет, чей путь ведёт за пределы каталога marketplace: проекция должна быть копией.
[[ -d "$claude_project_kit" && ! -L "$claude_project_kit" ]] \
  || fail "Claude projection must be a real directory inside the marketplace"
assert_path_exists "$claude_project_kit/tokens/colors.json" "Claude project-kit copy"

# Проекция OpenCode: навыки и команды Markdown — симлинки на копию Claude, команды TOML — обёртка над исходником.
opencode_skills_dir="$home_dir/.config/opencode/skills"
opencode_commands_dir="$home_dir/.config/opencode/commands"
assert_symlink_target "$opencode_skills_dir/presentation-craft/presentation" \
  "$claude_plugins_dir/presentation-craft/skills/presentation" "OpenCode skill projection"
assert_symlink_target "$opencode_skills_dir/project-kit/design-kit" \
  "$claude_project_kit/.claude/skills/design-kit" "OpenCode skill projection through the skills symlink"
assert_symlink_target "$opencode_commands_dir/presentation-craft/deck.md" \
  "$claude_plugins_dir/presentation-craft/commands/deck.md" "OpenCode Markdown command projection"
assert_symlink_target "$opencode_commands_dir/remote-deck/remote.md" "$claude_plugins_dir/remote-deck/commands/remote.md" \
  "OpenCode command projection of a remote plugin"
opencode_toml_wrapper="$opencode_commands_dir/presentation-craft/principles.md"
[[ -f "$opencode_toml_wrapper" && ! -L "$opencode_toml_wrapper" ]] || fail "TOML command wrapper must be a generated file"
ugrep -Fq 'description: "Применить персональные инженерные принципы"' "$opencode_toml_wrapper" \
  || fail "TOML command wrapper lost the description"
ugrep -Fq 'исполни значение `prompt` как шаблон команды' "$opencode_toml_wrapper" \
  || fail "TOML command wrapper must defer to the source prompt"
ugrep -Fq "$claude_plugins_dir/presentation-craft/commands/principles.toml" "$opencode_toml_wrapper" \
  || fail "TOML command wrapper must point at the source command"
ugrep -Fq '/presentation-craft/principles' "$opencode_toml_wrapper" \
  || fail "TOML command wrapper must name the OpenCode command"
assert_not_exists "$opencode_commands_dir/presentation-craft/principles.toml" "raw TOML is not an OpenCode command"
[[ "$(<"$opencode_skills_dir/.dotfiles-plugins")" == *$'\npresentation-craft\n'* ]] \
  || fail "OpenCode projection must record managed packages"

jq -e '.name == "sample"' "$plugin_dir/.codex-plugin/plugin.json" >/dev/null
jq -e '.repository == "https://github.com/example/source"' "$plugin_dir/.codex-plugin/plugin.json" >/dev/null
jq -e '.plugins[0].name == "sample"' "$marketplace_path" >/dev/null
jq -e '.plugins[0].source.path == "./.codex/plugins/dotfiles-local/sample"' "$marketplace_path" >/dev/null
jq -e '.plugins[] | select(.name == "presentation-craft") | .source.path == "./.codex/plugins/dotfiles-local/presentation-craft" and .category == "Productivity"' "$marketplace_path" >/dev/null

[[ -d "$remote_plugin_dir" && ! -L "$remote_plugin_dir" ]] || fail "remote plugin must be a real directory"
assert_path_exists "$remote_plugin_dir/.codex-plugin/plugin.json" "remote plugin manifest"
assert_path_exists "$remote_plugin_dir/commands/remote.md" "remote plugin command"
assert_path_exists "$remote_plugin_dir/assets/icon.svg" "remote plugin asset"
assert_path_exists "$remote_plugin_dir/.claude-plugin/plugin.json" "remote generated Claude manifest"
assert_not_exists "$remote_plugin_dir/.git" "remote plugin .git stripped"
expected_remote_version="0.2.0+source.${remote_revision[1,12]}"
for manifest_path in \
  "$remote_plugin_dir/.codex-plugin/plugin.json" \
  "$remote_plugin_dir/.claude-plugin/plugin.json" \
  "$remote_plugin_dir/.cursor-plugin/plugin.json"; do
  [[ "$(jq -r '.version' "$manifest_path")" == "$expected_remote_version" ]] \
    || fail "pinned plugin revision missing from manifest version: $manifest_path"
done
jq -e '.plugins[] | select(.name == "remote-deck") | .source.path == "./.codex/plugins/dotfiles-local/remote-deck" and .category == "Productivity"' "$marketplace_path" >/dev/null

assert_not_exists "$home_dir/.codex/plugins/dotfiles-local/broken-remote" "broken remote plugin skipped"
jq -e '[.plugins[].name] | index("broken-remote") == null' "$marketplace_path" >/dev/null

mkdir -p "$home_dir/.codex/plugins/dotfiles-local/stale"
mkdir -p \
  "$home_dir/.codex/plugins/dotfiles-local/broken-remote/.codex-plugin" \
  "$home_dir/.codex/plugins/dotfiles-local/broken-remote/.claude-plugin" \
  "$home_dir/.codex/plugins/dotfiles-local/broken-remote/.cursor-plugin"
for client in codex claude cursor; do
  cp "$remote_plugin_dir/.$client-plugin/plugin.json" \
    "$home_dir/.codex/plugins/dotfiles-local/broken-remote/.$client-plugin/plugin.json"
done
print -r -- "previous-version" > "$home_dir/.codex/plugins/dotfiles-local/broken-remote/preserved.txt"
print -r -- "previous-spec" > "$home_dir/.codex/plugins/dotfiles-local/broken-remote/.dotfiles-spec"
mkdir -p "$excluded_plugin_dir/skills/beta"
print -r -- "# stale beta" > "$excluded_plugin_dir/skills/beta/SKILL.md"
mkdir -p "$opencode_skills_dir/stale-plugin" "$opencode_skills_dir/presentation-craft/stale-skill"
mkdir -p "$opencode_skills_dir/retired"
print -r -- "мой навык" > "$opencode_skills_dir/retired/notes.md"
ln -s "$claude_plugins_dir/retired/skills/old" "$opencode_skills_dir/retired/old"
print -r -- "моя команда" > "$opencode_commands_dir/presentation-craft/local.md"
print -r -- "моя версия" > "$opencode_toml_wrapper"
print -rl -- presentation-craft stale-plugin retired > "$opencode_skills_dir/.dotfiles-plugins"
PATH="$bin_dir:$PATH" HOME="$home_dir" zsh "$fixture_root/scripts/install-plugins"
assert_path_exists "$opencode_skills_dir/retired/notes.md" "личный файл выбывшего пакета OpenCode"
assert_not_exists "$opencode_skills_dir/retired/old" "устаревшая ссылка выбывшего пакета OpenCode"
assert_path_exists "$opencode_commands_dir/presentation-craft/local.md" "личная команда OpenCode"
[[ "$(<"$opencode_toml_wrapper")" == "моя версия" ]] || fail "личная команда OpenCode затёрта обёрткой TOML"
assert_not_exists "$opencode_skills_dir/stale-plugin" "OpenCode projection of a package removed from the registry"
assert_path_exists "$opencode_skills_dir/presentation-craft/stale-skill" "личный каталог OpenCode"
assert_path_exists "$home_dir/.codex/plugins/dotfiles-local/stale" "каталог без записи об установке"
assert_not_exists "$excluded_plugin_dir/skills/beta" "stale excluded plugin skill"
assert_path_exists "$linked_plugin_dir/knowledge-notes/shared.md" "plugin-root bundle after resync"
ugrep -Fq "previous-version" "$home_dir/.codex/plugins/dotfiles-local/broken-remote/preserved.txt" \
  || fail "previous plugin version was overwritten after a source failure"
[[ "$(<"$home_dir/.codex/plugins/dotfiles-local/broken-remote/.dotfiles-spec")" == "previous-spec" ]] \
  || fail "failed update was recorded as the installed plugin spec"
assert_not_exists "$home_dir/.codex/plugins/dotfiles-local/broken-remote/assets" \
  "stale source reused after a source failure"

# A manual symlink at the remote plugin dir is a dev override and must survive re-install.
override_target="$fixture_root/remote-override"
mkdir -p "$override_target/.codex-plugin"
cp "$remote_src/.codex-plugin/plugin.json" "$override_target/.codex-plugin/plugin.json"
rm -rf "$remote_plugin_dir"
ln -s "$override_target" "$remote_plugin_dir"
# Проекция Claude обновляется при каждом запуске и не тянет служебные каталоги рабочей копии.
mkdir -p "$override_target/.git"
print -r -- stale > "$claude_project_kit/tokens/colors.json"
touch "$claude_project_kit/stale-file"
PATH="$bin_dir:$PATH" HOME="$home_dir" zsh "$fixture_root/scripts/install-plugins"
assert_symlink_target "$remote_plugin_dir" "$override_target" "remote plugin dev override preserved"
diff -q "$claude_project_kit/tokens/colors.json" "$project_kit_dir/tokens/colors.json" >/dev/null \
  || fail "Claude projection was not refreshed"
assert_not_exists "$claude_project_kit/stale-file" "stale file in Claude projection"
[[ -d "$claude_plugins_dir/remote-deck" && ! -L "$claude_plugins_dir/remote-deck" ]] \
  || fail "Claude projection of a dev override must be a real directory"
assert_path_exists "$claude_plugins_dir/remote-deck/.codex-plugin/plugin.json" "Claude copy of the dev override"
assert_not_exists "$claude_plugins_dir/remote-deck/.git" "VCS directory in Claude projection"

fixture_install() {
  PATH="$bin_dir:$PATH" HOME="$home_dir" zsh "$fixture_root/scripts/install-plugins"
}
fixture_reject() {
  if fixture_install > "$tmp_root/invalid" 2>&1; then
    fail "небезопасная установка не остановлена"
  fi
  tail -n 1 "$tmp_root/invalid"
  assert_path_exists "$project_kit_dir/tokens/colors.json" "прежняя версия пакета"
  assert_path_exists "$linked_plugin_dir/commands/principles.toml" "прежняя команда"
}
registry="$fixture_root/ai/plugins/plugins.json"
mv "$registry" "$tmp_root/old-registry"
fixture_reject
for bad in '{' '{"../cache":"./project-kit"}' '{"cache":"./project-kit"}' '{"ok":{"source":"./project-kit","skills":["../other"]}}'; do
  print -r -- "$bad" > "$registry"
  fixture_reject
done

print '{"presentation-craft":"./local-plugin-root"}' > "$registry"
print 'prompt = [' > "$local_plugin_root/commands/invalid.toml"
fixture_reject
mv "$local_plugin_root/commands/invalid.toml" "$tmp_root/invalid.toml"
print 'Личные данные' > "$tmp_root/notes"
ln -s "$tmp_root/notes" "$local_plugin_root/.dotfiles-spec"
fixture_reject
[[ "$(<"$tmp_root/notes")" == 'Личные данные' ]] || fail "запись в цель ссылки"
mv "$local_plugin_root/.dotfiles-spec" "$tmp_root/link"

# Неполное переопределение не публикуется. Его ссылка и старый личный каталог остаются.
mkdir -p "$home_dir/.codex/plugins/incomplete" "$tmp_root/work"
print 'Личный файл' > "$home_dir/.codex/plugins/incomplete/notes"
ln -s "$tmp_root/work" "$home_dir/.codex/plugins/dotfiles-local/incomplete"
ln -s "$tmp_root/work" "$home_dir/.cursor/plugins/local/incomplete"
print '{"presentation-craft":"./local-plugin-root","incomplete":"./project-kit"}' > "$registry"
mv "$opencode_toml_wrapper" "$tmp_root/custom-wrapper"
for command_name in edited retired legacy; do
  cp "$local_plugin_root/commands/principles.toml" "$local_plugin_root/commands/$command_name.toml"
done
fixture_install
assert_path_exists "$opencode_toml_wrapper" "воссозданная команда"
assert_symlink_target "$home_dir/.codex/plugins/dotfiles-local/incomplete" "$tmp_root/work" "переопределение без манифеста"
assert_not_exists "$cursor_project_kit" "устаревшая ссылка Cursor"
assert_path_exists "$home_dir/.codex/plugins/incomplete/notes" "личный каталог Codex"
assert_path_exists "$remote_plugin_dir/.codex-plugin/plugin.json" "подмена выбывшего пакета"

# Заголовок остаётся на месте, но пользователь дописал текст. Даже правка
# только завершающего перевода строки отличает файл от нашей обёртки.
wrapper_dir="$opencode_commands_dir/presentation-craft"
print 'Личная правка' >> "$wrapper_dir/edited.md"
print >> "$wrapper_dir/retired.md"
cp "$wrapper_dir/"{edited,retired,legacy}.md "$tmp_root/"
mv "$opencode_commands_dir/.dotfiles-wrappers" "$tmp_root/wrappers"
ugrep -v '^presentation-craft/legacy\.md' "$tmp_root/wrappers" > "$opencode_commands_dir/.dotfiles-wrappers"
mv "$local_plugin_root/commands/retired.toml" "$tmp_root/retired.toml"
for command_name in edited principles legacy; do
  print -rl -- 'description = "Новое описание"' 'prompt = "Команда"' > "$local_plugin_root/commands/$command_name.toml"
done
fixture_install
ugrep -Fq 'Новое описание' "$opencode_toml_wrapper" || fail "неизменённая обёртка не обновилась"
for command_name in edited retired legacy; do
  cmp "$wrapper_dir/$command_name.md" "$tmp_root/$command_name.md" || fail "заменена личная или неучтённая обёртка"
done
mv "$local_plugin_root/commands" "$tmp_root/saved-commands"
mv "$local_plugin_root/skills" "$tmp_root/saved-skills"
fixture_install
assert_not_exists "$opencode_toml_wrapper" "удалена последняя команда TOML"
assert_not_exists "$opencode_commands_dir/presentation-craft/deck.md" "удалена последняя команда Markdown"
assert_not_exists "$opencode_skills_dir/presentation-craft/presentation" "удалён последний навык"
assert_path_exists "$opencode_commands_dir/presentation-craft/local.md" "личная команда после обновления"
print '{}' > "$registry"
fixture_install
assert_not_exists "$linked_plugin_dir" "снятый с публикации неизменённый пакет"
assert_symlink_target "$home_dir/.cursor/plugins/local/incomplete" "$tmp_root/work" "альтернативная ссылка Cursor"
assert_path_exists "$opencode_commands_dir/presentation-craft/local.md" "личная команда после снятия пакета"
for command_name in edited retired legacy; do
  cmp "$wrapper_dir/$command_name.md" "$tmp_root/$command_name.md" || fail "удалена личная или неучтённая обёртка"
done
jq -e '.plugins == []' "$marketplace_path" >/dev/null
print "test-plugin-layering: ok"
