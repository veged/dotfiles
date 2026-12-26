#!/usr/bin/env zsh

emulate -LR zsh
set -euo pipefail

repo_root=${0:A:h:h:h}
tmp_root=$(mktemp -d "${TMPDIR:-/tmp}/install-mcp.XXXXXX")
trap 'rm -rf "$tmp_root"' EXIT
export ELIZA_API_HOST="eliza.test.internal"

fixture_root="$tmp_root/repo"
home_dir="$tmp_root/home"
bad_fixture_root="$tmp_root/bad-repo"
bad_home_dir="$tmp_root/bad-home"
duplicate_marker_fixture_root="$tmp_root/duplicate-marker-repo"
duplicate_marker_home_dir="$tmp_root/duplicate-marker-home"
no_catalog_home_dir="$tmp_root/no-catalog-home"

mkdir -p \
  "$fixture_root/ai/instructions" \
  "$fixture_root/ai/plugins" \
  "$fixture_root/claude" \
  "$fixture_root/config/opencode" \
  "$fixture_root/codex" \
  "$fixture_root/scripts/lib" \
  "$fixture_root/scripts/tests" \
  "$home_dir" \
  "$bad_fixture_root/ai/instructions" \
  "$bad_fixture_root/ai/plugins" \
  "$bad_fixture_root/claude" \
  "$bad_fixture_root/config/opencode" \
  "$bad_fixture_root/codex" \
  "$bad_fixture_root/scripts/lib" \
  "$bad_fixture_root/scripts/tests" \
  "$bad_home_dir" \
  "$duplicate_marker_fixture_root/ai/instructions" \
  "$duplicate_marker_fixture_root/ai/plugins" \
  "$duplicate_marker_fixture_root/claude" \
  "$duplicate_marker_fixture_root/config/opencode" \
  "$duplicate_marker_fixture_root/codex" \
  "$duplicate_marker_fixture_root/scripts/lib" \
  "$duplicate_marker_fixture_root/scripts/tests" \
  "$duplicate_marker_home_dir"
mkdir -p "$no_catalog_home_dir"

cp "$repo_root/scripts/install-mcp" "$fixture_root/scripts/install-mcp"
cp "$repo_root/scripts/lib/mcp-config.py" "$fixture_root/scripts/lib/"
cp "$repo_root/scripts/lib/install-common.zsh" "$fixture_root/scripts/lib/install-common.zsh"
cp "$repo_root/scripts/lib/instruction-projection.zsh" "$fixture_root/scripts/lib/instruction-projection.zsh"
cp "$repo_root/ai/mcp.json" "$fixture_root/ai/mcp.json"
cp "$repo_root/ai/plugins/plugins.json" "$fixture_root/ai/plugins/plugins.json"
cp -R "$repo_root/ai/instructions/." "$fixture_root/ai/instructions/"
cp "$repo_root/claude/.settings.template.json" "$fixture_root/claude/.settings.template.json"
jq '.providers["eliza-anthropic"].settings.baseURL = "https://ELIZA_API_HOST/v1"' \
  "$repo_root/config/opencode/.opencode.template.jsonc" > "$fixture_root/config/opencode/.opencode.template.jsonc"
cp "$repo_root/codex/.config.template.toml" "$fixture_root/codex/.config.template.toml"
cp "$repo_root/scripts/install-mcp" "$bad_fixture_root/scripts/install-mcp"
cp "$repo_root/scripts/lib/mcp-config.py" "$bad_fixture_root/scripts/lib/"
cp "$repo_root/scripts/lib/install-common.zsh" "$bad_fixture_root/scripts/lib/install-common.zsh"
cp "$repo_root/scripts/lib/instruction-projection.zsh" "$bad_fixture_root/scripts/lib/instruction-projection.zsh"
cp "$repo_root/ai/mcp.json" "$bad_fixture_root/ai/mcp.json"
cp "$repo_root/ai/plugins/plugins.json" "$bad_fixture_root/ai/plugins/plugins.json"
cp -R "$repo_root/ai/instructions/." "$bad_fixture_root/ai/instructions/"
cp "$repo_root/claude/.settings.template.json" "$bad_fixture_root/claude/.settings.template.json"
cp "$repo_root/config/opencode/.opencode.template.jsonc" "$bad_fixture_root/config/opencode/.opencode.template.jsonc"
cp "$repo_root/codex/.config.template.toml" "$bad_fixture_root/codex/.config.template.toml"
cp "$repo_root/scripts/install-mcp" "$duplicate_marker_fixture_root/scripts/install-mcp"
cp "$repo_root/scripts/lib/mcp-config.py" "$duplicate_marker_fixture_root/scripts/lib/"
cp "$repo_root/scripts/lib/install-common.zsh" "$duplicate_marker_fixture_root/scripts/lib/install-common.zsh"
cp "$repo_root/scripts/lib/instruction-projection.zsh" "$duplicate_marker_fixture_root/scripts/lib/instruction-projection.zsh"
cp "$repo_root/ai/mcp.json" "$duplicate_marker_fixture_root/ai/mcp.json"
cp "$repo_root/ai/plugins/plugins.json" "$duplicate_marker_fixture_root/ai/plugins/plugins.json"
cp -R "$repo_root/ai/instructions/." "$duplicate_marker_fixture_root/ai/instructions/"
cp "$repo_root/claude/.settings.template.json" "$duplicate_marker_fixture_root/claude/.settings.template.json"
cp "$repo_root/config/opencode/.opencode.template.jsonc" "$duplicate_marker_fixture_root/config/opencode/.opencode.template.jsonc"
cp "$repo_root/codex/.config.template.toml" "$duplicate_marker_fixture_root/codex/.config.template.toml"

# Сервер с установщиком тест задаёт сам: реестр может менять или убирать такие записи независимо от теста.
# Настоящие установщики реестра тест не запускает: проверяется только подменённый установщик fixture-runtime.
fixture_runtime_server='{
  "enabled": true,
  "transport": "local",
  "command": "$HOME/.local/bin/fixture-runtime-mcp",
  "args": [],
  "install": {
    "kind": "command",
    "argv": ["/bin/sh", "-lc", "echo fixture installer placeholder >&2; exit 1"],
    "check_path": "$HOME/.local/bin/fixture-runtime-mcp"
  },
  "clients": {
    "codex": {"enabled": false},
    "claude": {"allow_tools": ["mcp__fixture-runtime__find_files", "mcp__fixture-runtime__grep", "mcp__fixture-runtime__multi_grep"]}
  }
}'

jq --argjson server "$fixture_runtime_server" '
  .["fixture-runtime"] = $server
  | .sourcecraft.clients.cursor.type = "sse"
  | .sourcecraft.clients.claude.allow_tools += ["mcp__fixture-runtime__grep"]
  | .btt.enabled = true
  | .tracker.enabled = true
  # Флаг в реестре меняется независимо от теста: включённые серверы закреплены здесь.
  | .tracker.clients.opencode.enabled = false
  | .["practicum-mcp"].enabled = true
  | with_entries(if .key != "fixture-runtime" and (.value.install // {} | .kind) == "command" then .value.enabled = false | del(.value.clients, .value.install) else . end)
' "$fixture_root/ai/mcp.json" > "$fixture_root/ai/mcp.json.tmp"
mv "$fixture_root/ai/mcp.json.tmp" "$fixture_root/ai/mcp.json"

jq --arg home "$home_dir" '
  .permissions.allow =
    ["mcp__sourcecraft__GetOrganization"]
    + .permissions.allow
    + [
        "mcp__fixture-runtime__grep",
        "Bash(fixture-tool run:*)",
        "Bash(for item:*)",
        ("Read(/" + $home + "/notes/**)"),
        "Read(~/shared/**)"
      ]
' "$fixture_root/claude/.settings.template.json" > "$fixture_root/claude/.settings.template.json.tmp"
mv "$fixture_root/claude/.settings.template.json.tmp" "$fixture_root/claude/.settings.template.json"

jq --argjson server "$fixture_runtime_server" '
  .["fixture-runtime"] = $server
  | .["fixture-runtime"].install.check_path = "/tmp/fixture-runtime-mcp-mismatch"
' "$bad_fixture_root/ai/mcp.json" > "$bad_fixture_root/ai/mcp.json.tmp"
mv "$bad_fixture_root/ai/mcp.json.tmp" "$bad_fixture_root/ai/mcp.json"

cat >> "$duplicate_marker_fixture_root/codex/.config.template.toml" <<'EOF'

# __MCP_SERVERS__
EOF

cursor_manifest_path="$home_dir/.cursor/mcp.json"
claude_settings_path="$home_dir/.claude/settings.json"
claude_user_path="$home_dir/.claude.json"
codex_config_path="$home_dir/.codex/config.toml"
opencode_config_path="$home_dir/.config/opencode/opencode.jsonc"
fixture_runtime_path="$home_dir/.local/bin/fixture-runtime-mcp"

mkdir -p "${fixture_runtime_path:h}"
export PATH="${fixture_runtime_path:h}:$PATH"
print -r -- '#!/bin/sh' > "${fixture_runtime_path:h}/ya"
chmod +x "${fixture_runtime_path:h}/ya"
print -r -- '#!/bin/sh' > "$fixture_runtime_path"
print -r -- 'echo fixture-runtime' >> "$fixture_runtime_path"
chmod +x "$fixture_runtime_path"

cat > "$claude_user_path" <<'EOF'
{
  "theme": "dark",
  "projects": {
    "/tmp/foo": {
      "history": ["one", "two"]
    }
  },
  "mcpServers": {
    "stale-server": {
      "type": "stdio",
      "command": "should-be-replaced",
      "args": [],
      "env": {}
    }
  }
}
EOF
chmod 0600 "$claude_user_path"

fixture_claude_marketplace_path="$home_dir/.agents/plugins/dotfiles-local/.claude-plugin/marketplace.json"
mkdir -p "${fixture_claude_marketplace_path:h}"
cat > "$fixture_claude_marketplace_path" <<'JSON'
{
  "name": "dotfiles-local",
  "plugins": [
    {"name": "design-system-ops"},
    {"name": "ux-ui-agent-skills"}
  ]
}
JSON

HOME="$home_dir" zsh "$fixture_root/scripts/install-mcp" --sync-only

fail() {
  print -u2 -- "$1"
  exit 1
}

HOME="$no_catalog_home_dir" zsh "$fixture_root/scripts/install-mcp" --sync-only
[[ "$(jq '[.enabledPlugins | keys[] | select(endswith("@dotfiles-local"))] | length' "$no_catalog_home_dir/.claude/settings.json")" == "0" ]] \
  || fail "Claude activated registry packages before a compatible marketplace existed"

install_conf_path="$repo_root/install.conf.yaml"

[[ -f "$install_conf_path" ]] || fail "missing install.conf.yaml"
grep -Fq './scripts/install-mcp' "$install_conf_path" || fail "install.conf.yaml does not invoke ./scripts/install-mcp"
grep -Fq '~/.config/opencode/:' "$install_conf_path" || fail "install.conf.yaml must link ~/.config/opencode/ explicitly"
grep -Fq 'exclude: [config/opencode]' "$install_conf_path" || fail "install.conf.yaml must exclude config/opencode from the ~/.config/ glob"
if grep -Fq '~/.codex/config.toml:' "$install_conf_path"; then
  fail "install.conf.yaml must not link ~/.codex/config.toml directly"
fi
if grep -Fq '~/.cursor/mcp.json:' "$install_conf_path"; then
  fail "install.conf.yaml must not link ~/.cursor/mcp.json directly"
fi
[[ ! -e "$repo_root/cursor/mcp.json" ]] || fail "cursor/mcp.json must not remain as a committed source file"

[[ -f "$cursor_manifest_path" ]] || fail "missing generated cursor manifest: $cursor_manifest_path"
[[ -f "$claude_settings_path" ]] || fail "missing generated claude settings: $claude_settings_path"
[[ -f "$codex_config_path" ]] || fail "missing generated codex config: $codex_config_path"
[[ -f "$opencode_config_path" ]] || fail "missing generated opencode config: $opencode_config_path"
[[ -f "$claude_user_path" ]] || fail "missing generated ~/.claude.json"
ugrep -Fxq 'model = "gpt-6.2-sol"' "$codex_config_path" || fail "fresh codex config must start from the template model"
[[ "$(stat -f '%Lp' "$claude_user_path" 2>/dev/null || stat -c '%a' "$claude_user_path")" == "600" ]] || fail "~/.claude.json must be chmod 0600"
[[ "$(jq -r '.theme' "$claude_user_path")" == "dark" ]] || fail "~/.claude.json non-mcp state (theme) lost"
[[ "$(jq -r '.projects["/tmp/foo"].history | length' "$claude_user_path")" == "2" ]] || fail "~/.claude.json projects state lost"
[[ "$(jq 'has("mcpServers") and (.mcpServers | has("stale-server"))' "$claude_user_path")" == "false" ]] || fail "~/.claude.json stale mcpServers entry not removed"
[[ "$(jq -r '.mcpServers.tracker.type' "$claude_user_path")" == "stdio" ]] || fail "~/.claude.json tracker type"
[[ "$(jq -r '.mcpServers.tracker.command' "$claude_user_path")" == "ya" ]] || fail "~/.claude.json tracker command"
[[ "$(jq -r '.mcpServers.tracker.args | length' "$claude_user_path")" == "4" ]] || fail "~/.claude.json tracker args length"
[[ "$(jq -r '.mcpServers.wiki.type' "$claude_user_path")" == "stdio" ]] || fail "~/.claude.json wiki type"
[[ "$(jq -r '.mcpServers.wiki.command' "$claude_user_path")" == "ya" ]] || fail "~/.claude.json wiki command"
[[ "$(jq -r '.mcpServers.wiki.args | length' "$claude_user_path")" == "4" ]] || fail "~/.claude.json wiki args length"
[[ "$(jq -r '.mcpServers["fixture-runtime"].type' "$claude_user_path")" == "stdio" ]] || fail "~/.claude.json fixture-runtime type"
[[ "$(jq -r '.mcpServers.btt.url' "$claude_user_path")" == "http://127.0.0.1:64832/mcp" ]] || fail "~/.claude.json btt url"
[[ "$(jq -r '.mcpServers.btt.headers.Authorization' "$claude_user_path")" == 'Bearer ${BTT_MCP_TOKEN}' ]] || fail "~/.claude.json btt auth header"
[[ "$(jq -r '.mcpServers["practicum-mcp"].url' "$claude_user_path")" == "https://practicum-student-mcp-testing.common-stands.praktikum.yandex.ru/mcp" ]] || fail "~/.claude.json practicum-mcp url"
[[ "$(jq -r '.mcpServers.sourcecraft.type' "$claude_user_path")" == "http" ]] || fail "~/.claude.json sourcecraft type"
[[ "$(jq -r '.mcpServers.sourcecraft.url' "$claude_user_path")" == "https://api.sourcecraft.tech/mcp" ]] || fail "~/.claude.json sourcecraft url"
[[ "$(jq -r '.mcpServers.sourcecraft.headers.Authorization' "$claude_user_path")" == 'Bearer ${SOURCECRAFT_PAT}' ]] || fail "~/.claude.json sourcecraft auth header"
[[ "$(jq 'has("mcpServers") and (.mcpServers | has("context7"))' "$claude_user_path")" == "false" ]] || fail "context7 must be absent from ~/.claude.json (disabled)"
[[ "$(jq 'has("mcpServers") and (.mcpServers | has("playwright"))' "$claude_user_path")" == "false" ]] || fail "playwright must be absent from ~/.claude.json (disabled)"

expected_claude_mcp_tools='["mcp__sourcecraft__GetMyProfile","mcp__sourcecraft__GetOrganization","mcp__sourcecraft__CreateRepository","mcp__fixture-runtime__grep","mcp__fixture-runtime__find_files","mcp__fixture-runtime__multi_grep"]'

actual_claude_mcp_tools="$(
  jq -c '
    [.permissions.allow[] | select(type == "string" and startswith("mcp__"))]
  ' "$claude_settings_path"
)"

jq -e . "$claude_settings_path" >/dev/null || fail "generated claude settings must be valid JSON"
jq -e . "$opencode_config_path" >/dev/null || fail "generated opencode config must be valid JSON"
[[ "$(jq -r '.enabledPlugins["superpowers@claude-plugins-official"]' "$claude_settings_path")" == "true" ]] || fail "missing preserved claude plugin"
while IFS= read -r plugin_name; do
  plugin_id="$plugin_name@dotfiles-local"
  [[ "$(ugrep -Fxc "[plugins.\"$plugin_id\"]" "$codex_config_path")" == "1" ]] \
    || fail "missing or duplicated managed Codex plugin activation: $plugin_id"
done < <(jq -r 'keys[]' "$fixture_root/ai/plugins/plugins.json")
while IFS= read -r plugin_name; do
  plugin_id="$plugin_name@dotfiles-local"
  [[ "$(jq -r --arg id "$plugin_id" '.enabledPlugins[$id]' "$claude_settings_path")" == "true" ]] \
    || fail "missing managed Claude plugin activation: $plugin_id"
done < <(jq -r '.plugins[].name' "$fixture_claude_marketplace_path")
[[ "$(jq -r '.enabledPlugins["dotfiles@dotfiles-local"] // false' "$claude_settings_path")" == "false" ]] \
  || fail "Claude activated a package without a compatible projection"
[[ "$(jq -r '.extraKnownMarketplaces["dotfiles-local"].source.source' "$claude_settings_path")" == "directory" ]] \
  || fail "missing managed Claude marketplace kind"
[[ "$(jq -r '.extraKnownMarketplaces["dotfiles-local"].source.path' "$claude_settings_path")" == "$home_dir/.agents/plugins/dotfiles-local" ]] \
  || fail "missing managed Claude marketplace path"
[[ "$(jq -r '.extraKnownMarketplaces["visual-explainer-marketplace"].source.repo' "$claude_settings_path")" == "nicobailon/visual-explainer" ]] || fail "missing preserved claude marketplace"
[[ "$(jq -r '.permissions.additionalDirectories[0]' "$claude_settings_path")" == "/private/tmp" ]] || fail "missing preserved claude additional directory"
[[ "$(jq -r '.permissions.allow[]' "$claude_settings_path" | grep -Fx 'Bash(ugrep:*)')" == 'Bash(ugrep:*)' ]] || fail "missing preserved non-MCP claude permission"
[[ "$actual_claude_mcp_tools" == "$expected_claude_mcp_tools" ]] || fail "unexpected claude MCP permission set"
[[ "$(jq -r '.mcpServers["fixture-runtime"].command' "$cursor_manifest_path")" == "$fixture_runtime_path" ]] || fail "unexpected fixture-runtime command"
[[ "$(jq -r '.mcpServers.context7.disabled' "$cursor_manifest_path")" == "true" ]] || fail "context7 must be disabled"
[[ "$(jq -r '.mcpServers.playwright.disabled' "$cursor_manifest_path")" == "true" ]] || fail "playwright must be disabled"
[[ "$(jq -r '.mcpServers.btt.url' "$cursor_manifest_path")" == "http://127.0.0.1:64832/mcp" ]] || fail "unexpected btt url"
[[ "$(jq -r '.mcpServers.btt.headers.Authorization' "$cursor_manifest_path")" == 'Bearer ${env:BTT_MCP_TOKEN}' ]] || fail "unexpected btt auth header"
[[ "$(jq -r '.mcpServers["practicum-mcp"].url' "$cursor_manifest_path")" == "https://practicum-student-mcp-testing.common-stands.praktikum.yandex.ru/mcp" ]] || fail "unexpected practicum-mcp url"
[[ "$(jq -r '.mcpServers.sourcecraft.url' "$cursor_manifest_path")" == "https://api.sourcecraft.tech/mcp" ]] || fail "unexpected sourcecraft url"
[[ "$(jq -r '.mcpServers.sourcecraft.type' "$cursor_manifest_path")" == "sse" ]] || fail "unexpected sourcecraft type"
jq -e '.mcpServers | .btt.type == "http" and .["sourcecraft-enterprise"].type == "http"' "$cursor_manifest_path" >/dev/null \
  || fail "Cursor CLI не распознаёт тип удалённого сервера"
[[ "$(jq -r '.mcpServers.sourcecraft.headers.Authorization' "$cursor_manifest_path")" == 'Bearer ${env:SOURCECRAFT_PAT}' ]] || fail "unexpected sourcecraft auth header"
grep -Fq 'personality = "pragmatic"' "$codex_config_path" || fail "missing codex personality"
if grep -Fq '[mcp_servers.fixture-runtime]' "$codex_config_path"; then
  fail "fixture-runtime should be disabled for codex"
fi
ugrep -Fq '[mcp_servers.btt]' "$codex_config_path" || fail "missing btt codex block"
ugrep -Fq 'bearer_token_env_var = "BTT_MCP_TOKEN"' "$codex_config_path" || fail "missing btt bearer token env"
ugrep -Fq '[mcp_servers.practicum-mcp]' "$codex_config_path" || fail "missing practicum-mcp codex block"
ugrep -Fq 'url = "https://practicum-student-mcp-testing.common-stands.praktikum.yandex.ru/mcp"' "$codex_config_path" || fail "missing practicum-mcp url in codex output"
grep -Fq '[mcp_servers.sourcecraft]' "$codex_config_path" || fail "missing sourcecraft codex block"
grep -Fq 'bearer_token_env_var = "SOURCECRAFT_PAT"' "$codex_config_path" || fail "missing sourcecraft bearer token env"
grep -Fq '[mcp_servers.sourcecraft.tools.GetCubeLogs]' "$codex_config_path" || fail "missing sourcecraft tool approvals"
awk '
  $0 == "[mcp_servers.sourcecraft.tools.GetCubeLogs]" { in_block = 1; next }
  /^\[/ && in_block { exit !found }
  in_block && $0 == "approval_mode = \"approve\"" { found = 1 }
  END { exit !(in_block && found) }
' "$codex_config_path" || fail "missing GetCubeLogs approval mode in codex output"
if grep -Fq '[mcp_servers.context7]' "$codex_config_path"; then
  fail "context7 must be absent from codex output"
fi
if grep -Fq '[mcp_servers.playwright]' "$codex_config_path"; then
  fail "playwright must be absent from codex output"
fi
jq -e 'has("plugin") | not' "$opencode_config_path" >/dev/null || fail "opencode template must not declare V1 plugins"
[[ "$(jq -r '.mcp.servers.btt.url' "$opencode_config_path")" == "http://127.0.0.1:64832/mcp" ]] || fail "unexpected opencode btt url"
[[ "$(jq -r '.mcp.servers.btt.oauth' "$opencode_config_path")" == "false" ]] || fail "bearer-auth opencode server must disable oauth auto-detection"
[[ "$(jq '.mcp.servers["practicum-mcp"].oauth' "$opencode_config_path")" == "null" ]] || fail "opencode server without credentials must not set oauth"
[[ "$(jq -r '.mcp.servers.tracker.disabled' "$opencode_config_path")" == "true" ]] || fail "tracker must follow clients.opencode.enabled = false in opencode output"
[[ "$(jq -r '.mcp.servers.btt.disabled' "$opencode_config_path")" == "false" ]] || fail "unexpected opencode btt disabled flag"
[[ "$(jq -r '.mcp.servers.wiki.disabled' "$opencode_config_path")" == "false" ]] || fail "opencode server without a client override must follow the registry flag"
jq -e '[.mcp.servers[] | has("enabled")] | any | not' "$opencode_config_path" >/dev/null || fail "V1 enabled flag leaked into opencode servers"
[[ "$(jq -r '.mcp.servers.btt.headers.Authorization' "$opencode_config_path")" == 'Bearer {env:BTT_MCP_TOKEN}' ]] || fail "unexpected opencode btt auth header"
[[ "$(jq -r '.mcp.servers["practicum-mcp"].url' "$opencode_config_path")" == "https://practicum-student-mcp-testing.common-stands.praktikum.yandex.ru/mcp" ]] || fail "unexpected opencode practicum-mcp url"
[[ "$(jq -r '.mcp.servers.sourcecraft.type' "$opencode_config_path")" == "remote" ]] || fail "unexpected opencode sourcecraft type"
[[ "$(jq -r '.mcp.servers.sourcecraft.url' "$opencode_config_path")" == "https://api.sourcecraft.tech/mcp" ]] || fail "unexpected opencode sourcecraft url"
[[ "$(jq -r '.mcp.servers.sourcecraft.headers.Authorization' "$opencode_config_path")" == 'Bearer {env:SOURCECRAFT_PAT}' ]] || fail "unexpected opencode sourcecraft auth header"
[[ "$(jq -c '.mcp.servers.sourcecraft.timeout' "$opencode_config_path")" == '{"catalog":60000,"execution":60000}' ]] || fail "unexpected opencode sourcecraft timeout"
initial_opencode_baseurl="$(jq -r '.providers["eliza-anthropic"].settings.baseURL' "$opencode_config_path")"
[[ "$initial_opencode_baseurl" != *"ELIZA_API_HOST"* ]] || fail "unexpected opencode eliza anthropic baseURL"
[[ "$(jq -r '.mcp.servers["fixture-runtime"].type' "$opencode_config_path")" == "local" ]] || fail "unexpected opencode fixture-runtime type"
[[ "$(jq -r '.mcp.servers["fixture-runtime"].disabled' "$opencode_config_path")" == "false" ]] || fail "unexpected opencode fixture-runtime disabled flag"
[[ "$(jq -r '.mcp.servers["fixture-runtime"].command[0]' "$opencode_config_path")" == "$fixture_runtime_path" ]] || fail "unexpected opencode fixture-runtime command"
[[ "$(jq -r '.mcp.servers["fixture-runtime"].command | length' "$opencode_config_path")" == "1" ]] || fail "unexpected opencode fixture-runtime command length"
[[ "$(jq -r '.mcp.servers.playwright.type' "$opencode_config_path")" == "local" ]] || fail "unexpected opencode playwright type"
[[ "$(jq -r '.mcp.servers.playwright.command[2]' "$opencode_config_path")" == "@playwright/mcp@0.0.79" ]] || fail "unexpected opencode playwright command"
jq -e '[.providers[] | .package] | all(startswith("aisdk:"))' "$opencode_config_path" >/dev/null || fail "opencode providers must use native V2 package references"
jq -e 'has("provider") | not' "$opencode_config_path" >/dev/null || fail "V1 provider map leaked into opencode config"
jq -e '[.providers[].models[]?] | all(has("capabilities") and (has("tool_call") | not) and (has("modalities") | not) and (has("reasoning") | not))' "$opencode_config_path" >/dev/null \
  || fail "opencode models must use native V2 capabilities"
[[ "$(jq -c '.providers["eliza-anthropic"].models["claude-opus-4-6"].capabilities' "$opencode_config_path")" == '{"tools":true,"input":["text","image","pdf"],"output":["text"]}' ]] \
  || fail "unexpected opencode model capabilities"

# Разрешения OpenCode наследуют allowlist шаблона Claude: непокрытое спрашивает, перечисленное разрешено.
[[ "$(jq -c '.permissions[0]' "$opencode_config_path")" == '{"action":"shell","resource":"*","effect":"ask"}' ]] || fail "shell must ask by default in opencode permissions"
jq -e '.permissions | map(select(.action == "shell" and .resource == "ugrep *" and .effect == "allow")) | length == 1' "$opencode_config_path" >/dev/null \
  || fail "Bash(ugrep:*) must map to an allowed shell prefix"
jq -e '.permissions | map(select(.action == "shell" and .resource == "fixture-tool run *" and .effect == "allow")) | length == 1' "$opencode_config_path" >/dev/null \
  || fail "Bash(fixture-tool run:*) must map to an allowed shell prefix"
jq -e '.permissions | map(select(.action == "external_directory" and .resource == "*" and .effect == "ask")) | length == 1' "$opencode_config_path" >/dev/null \
  || fail "external directories must ask by default in opencode permissions"
jq -e '.permissions | map(select(.action == "read" and .resource == "/private/tmp/*" and .effect == "allow")) | length == 1' "$opencode_config_path" >/dev/null \
  || fail "Read(//tmp/**) must allow the canonical /private/tmp path"
jq -e '.permissions | map(select(.action == "webfetch" and .resource == "https://docs.rs/*" and .effect == "allow")) | length == 1' "$opencode_config_path" >/dev/null \
  || fail "WebFetch(domain:docs.rs) must map to allowed webfetch URLs"
jq -e '.permissions | map(select(.action == "skill")) | length == 0' "$opencode_config_path" >/dev/null \
  || fail "Skill() rules have no opencode counterpart and must not be projected"
jq -e '.permissions | map(select(.action == "shell" and (.resource | test("^(for|do|if|while) ")))) | length == 0' "$opencode_config_path" >/dev/null \
  || fail "control-flow fragments of Claude compound commands must not become shell rules"
jq -e '.permissions | map(select(.action == "read" and .resource == "~/notes/*" and .effect == "allow")) | length == 1' "$opencode_config_path" >/dev/null \
  || fail "Read(//<home>/notes/**) must map to the ~ form"
jq -e '.permissions | map(select(.action == "external_directory" and .resource == "~/shared/*" and .effect == "allow")) | length == 1' "$opencode_config_path" >/dev/null \
  || fail "Read(~/shared/**) must map to an allowed external directory"
jq -e '.permissions | map(select(.action == "webfetch" and (.resource | startswith("https://*.")))) | length == 0' "$opencode_config_path" >/dev/null \
  || fail "subdomains are not covered by WebFetch(domain:) and must not be allowed"

if grep -Fq 'ELIZA_API_HOST' "$opencode_config_path"; then
  fail "opencode ELIZA_API_HOST placeholder leaked into generated config"
fi
if grep -Fq '__MCP_JSON__' "$opencode_config_path"; then
  fail "opencode marker leaked into generated config"
fi

if HOME="$bad_home_dir" zsh "$bad_fixture_root/scripts/install-mcp" --sync-only >/dev/null 2>&1; then
  fail "expected install-mcp to reject mismatched fixture-runtime install.check_path"
fi

if HOME="$duplicate_marker_home_dir" zsh "$duplicate_marker_fixture_root/scripts/install-mcp" --sync-only >/dev/null 2>&1; then
  fail "expected install-mcp to reject duplicate codex marker"
fi

jq '.model = "changed-model"' "$fixture_root/config/opencode/.opencode.template.jsonc" > "$fixture_root/config/opencode/.opencode.template.jsonc.tmp"
mv "$fixture_root/config/opencode/.opencode.template.jsonc.tmp" "$fixture_root/config/opencode/.opencode.template.jsonc"
expected_opencode_baseurl="$(jq -r '.providers["eliza-anthropic"].settings.baseURL' "$opencode_config_path")"
env -u ELIZA_API_HOST HOME="$home_dir" zsh "$fixture_root/scripts/install-mcp" --sync-only >/dev/null 2>&1 || fail "--sync-only must not fail when ELIZA_API_HOST is unset"
[[ "$(jq -r '.providers["eliza-anthropic"].settings.baseURL' "$opencode_config_path")" == "$expected_opencode_baseurl" ]] || fail "--sync-only must preserve resolved opencode baseURL when ELIZA_API_HOST is unset"
[[ "$(jq -r '.model' "$opencode_config_path")" == "changed-model" ]] || fail "--sync-only must still propagate non-MCP opencode template changes when ELIZA_API_HOST is unset"
env -u ELIZA_API_HOST HOME="$home_dir" zsh "$fixture_root/scripts/install-mcp" --check >/dev/null 2>&1 || fail "--check must not report drift when ELIZA_API_HOST is unset"

expected_opencode_baseurl="$initial_opencode_baseurl"

jq \
  --arg fixture_runtime_path "$fixture_runtime_path" \
  '
    .["fixture-runtime"].command = $fixture_runtime_path
    | .["fixture-runtime"].install.check_path = $fixture_runtime_path
    | .["fixture-runtime"].install.argv = [
        "/bin/sh",
        "-lc",
        "mkdir -p \"$HOME/.local/bin\" && printf \"#!/bin/sh\\necho fixture-runtime\\n\" > \"$HOME/.local/bin/fixture-runtime-mcp\" && chmod +x \"$HOME/.local/bin/fixture-runtime-mcp\""
      ]
    | .playwright.enabled = true
    | .playwright.command = "zsh"
    | .playwright.args = []
  ' "$fixture_root/ai/mcp.json" > "$fixture_root/ai/mcp.json.tmp"
mv "$fixture_root/ai/mcp.json.tmp" "$fixture_root/ai/mcp.json"

HOME="$home_dir" zsh "$fixture_root/scripts/install-mcp" --sync-only

rm -f "$fixture_runtime_path"
HOME="$home_dir" zsh "$fixture_root/scripts/install-mcp" --tools-only
[[ -x "$fixture_runtime_path" ]] || fail "fixture-runtime runtime was not installed by --tools-only"

rm -f "$fixture_runtime_path"
jq '.mcpServers["fixture-runtime"].command = "/tmp/default-mode-drift"' "$cursor_manifest_path" > "$cursor_manifest_path.tmp"
mv "$cursor_manifest_path.tmp" "$cursor_manifest_path"
HOME="$home_dir" zsh "$fixture_root/scripts/install-mcp"
[[ -x "$fixture_runtime_path" ]] || fail "fixture-runtime runtime was not installed by default mode"
[[ "$(jq -r '.mcpServers["fixture-runtime"].command' "$cursor_manifest_path")" == "$fixture_runtime_path" ]] || fail "default mode did not resync generated files"

HOME="$home_dir" zsh "$fixture_root/scripts/install-mcp" --check

# Содержимое приложения Codex: корневые ключи и таблицы вне шаблона и реестра переживают синхронизацию, устаревшие управляемые таблицы — нет.
app_root_line='service_tier = "flex"'
app_tables=$'[mcp_servers.node_repl]\ncommand = "node"\n\n[mcp_servers.node_repl.env]\nNODE_OPTIONS = "--max-old-space-size=512"\n\n[plugins."browser@openai-bundled"]\nenabled = true\n\n[projects."/tmp/app-project"]\ntrust_level = "trusted"'
stale_tables=$'[mcp_servers.context7]\ncommand = "stale"\n\n[plugins."gone@dotfiles-local"]\nenabled = true'
# Модель Codex выбирается в приложении: живое значение переживает синхронизацию и не дублируется.
sd 'model = "gpt-6.2-sol"' 'model = "gpt-app-picked"' "$codex_config_path"
{
  print -r -- "$app_root_line"
  cat "$codex_config_path"
  print
  print -r -- "$stale_tables"
  print
  print -r -- "$app_tables"
} > "$codex_config_path.tmp"
mv "$codex_config_path.tmp" "$codex_config_path"
HOME="$home_dir" zsh "$fixture_root/scripts/install-mcp" --sync-only
[[ "$(awk '/^[ \t]*\[/ { exit } /^service_tier = "flex"$/ { found = 1 } END { print found + 0 }' "$codex_config_path")" == "1" ]] \
  || fail "codex app root key must survive --sync-only in the root section"
for header in '[mcp_servers.node_repl]' '[mcp_servers.node_repl.env]' '[plugins."browser@openai-bundled"]' '[projects."/tmp/app-project"]'; do
  [[ "$(ugrep -Fxc -- "$header" "$codex_config_path")" == "1" ]] || fail "codex app table lost or duplicated by --sync-only: $header"
done
ugrep -Fxq 'NODE_OPTIONS = "--max-old-space-size=512"' "$codex_config_path" || fail "codex app table body lost by --sync-only"
ugrep -Fxq 'trust_level = "trusted"' "$codex_config_path" || fail "codex app project trust lost by --sync-only"
[[ "$(ugrep -Fxc 'model = "gpt-app-picked"' "$codex_config_path")" == "1" ]] || fail "codex model picked in the app must survive --sync-only exactly once"
if ugrep -Fq 'model = "gpt-6.2-sol"' "$codex_config_path"; then
  fail "template model default must not duplicate the app-picked model"
fi
if ugrep -Fq '[mcp_servers.context7]' "$codex_config_path"; then
  fail "stale table of a disabled registry server must be dropped by --sync-only"
fi
if ugrep -Fq '[plugins."gone@dotfiles-local"]' "$codex_config_path"; then
  fail "stale local plugin table must be dropped by --sync-only"
fi
cp "$codex_config_path" "$codex_config_path.once"
HOME="$home_dir" zsh "$fixture_root/scripts/install-mcp" --sync-only
cmp -s "$codex_config_path" "$codex_config_path.once" || fail "codex --sync-only must be idempotent with app content"
rm -f "$codex_config_path.once"
HOME="$home_dir" zsh "$fixture_root/scripts/install-mcp" --check || fail "--check must accept app content carried into codex config"
awk '
  /^\[plugins\."browser@openai-bundled"\]$/ { skip = 1; next }
  skip && /^\[/ { skip = 0 }
  skip { next }
  /^\[mcp_servers\.btt\]$/ { print "[plugins.\"browser@openai-bundled\"]"; print "enabled = true"; print "" }
  { print }
' "$codex_config_path" > "$codex_config_path.tmp"
mv "$codex_config_path.tmp" "$codex_config_path"
HOME="$home_dir" zsh "$fixture_root/scripts/install-mcp" --check || fail "--check must ignore table order rewritten by the Codex app"

jq '.mcpServers["fixture-runtime"].command = "/tmp/drifted-fixture-runtime"' "$cursor_manifest_path" > "$cursor_manifest_path.tmp"
mv "$cursor_manifest_path.tmp" "$cursor_manifest_path"

if HOME="$home_dir" zsh "$fixture_root/scripts/install-mcp" --check >/dev/null 2>&1; then
  fail "--check unexpectedly passed with drifted generated files"
fi

# Одна ошибка не скрывает остальные: --check проверяет всё и печатает итог по всем неудачам.
jq '.mcp.servers.btt.url = "http://127.0.0.1:1/mcp"' "$opencode_config_path" > "$opencode_config_path.tmp"
mv "$opencode_config_path.tmp" "$opencode_config_path"
if check_output=$(HOME="$home_dir" zsh "$fixture_root/scripts/install-mcp" --check 2>&1); then
  fail "--check unexpectedly passed with two drifted generated files"
fi
grep -Fq 'FAIL  ~/.cursor/mcp.json' <<<"$check_output" || fail "--check must report the cursor drift"
grep -Fq 'FAIL  ~/.config/opencode/opencode.jsonc' <<<"$check_output" || fail "--check must report the opencode drift alongside the cursor drift"
grep -Fq 'проверок не прошло 2 из 7' <<<"$check_output" || fail "--check must summarize all failed checks"
grep -Fq 'ok    ~/.codex/config.toml' <<<"$check_output" || fail "--check must list passed checks"

HOME="$home_dir" zsh "$fixture_root/scripts/install-mcp" --sync-only

# Дальше проверяем сохранность всех файлов, включая момент записи и права.
configs=("$cursor_manifest_path" "$claude_settings_path" "$codex_config_path" "$opencode_config_path" "$claude_user_path")
config_state() {
  python3 -IB - "${configs[@]}" <<'PY'
import hashlib, pathlib, sys
for arg in sys.argv[1:]:
    path = pathlib.Path(arg)
    info = path.lstat()
    print(info.st_ino, info.st_mtime_ns, info.st_mode, hashlib.sha256(path.read_bytes()).hexdigest())
PY
}

export TMPDIR="$tmp_root/private"
mkdir "$TMPDIR"
check_log="$tmp_root/check.log"
expect_failure() {
  local before
  before=$(config_state)
  if HOME="$home_dir" zsh "$fixture_root/scripts/install-mcp" "$1" >"$check_log" 2>&1; then
    fail "$1 принял повреждённые или устаревшие настройки"
  fi
  [[ "$(config_state)" == "$before" ]] || fail "$1 изменил настройки при ошибке"
  local -a leftovers=("$TMPDIR"/*(ND) "$home_dir"/**/.install-mcp-*(ND))
  (( ${#leftovers} == 0 )) || fail "$1 оставил временные файлы"
  if ugrep -Fq 'private-marker' "$check_log"; then
    fail "$1 раскрыл содержимое настроек"
  fi
}

# Заголовок с комментарием, разные виды переносов, неизвестные поля в
# управляемых таблицах, настройки модели и собственные записи навыков.
python3 -IB - "$codex_config_path" <<'PY'
import pathlib, sys
path = pathlib.Path(sys.argv[1])
text = path.read_text().replace('[features]', '[features] # тест\napp_option = 42')
text = text.replace('[mcp_servers.sourcecraft]', '[mcp_servers.sourcecraft]\nstartup_timeout_sec = 33')
text = text.replace('personality = "pragmatic"', 'personality = "outdated"')
text = text.replace('model_reasoning_effort = "high"', 'model_reasoning_effort = "low"')
path.write_text('''notify = [
  "trace",
  # комментарий внутри массива
  "second",
]
developer_instructions = """
alpha

[features]
omega
"""
''' + text + '''
[[skills.config]]
name = "local-example"
enabled = true

[[skills.config]]
path = "/tmp/local-skill/SKILL.md"
enabled = false
''')
PY
chmod 0600 "$codex_config_path"
cp "$codex_config_path" "$tmp_root/with-comments.toml"
HOME="$home_dir" zsh "$fixture_root/scripts/install-mcp" --sync-only
backups=("$home_dir/.codex"/config.toml.*.bak(N))
(( ${#backups} == 1 )) || fail "нет единственной копии настроек с личными комментариями"
cmp "$backups[1]" "$tmp_root/with-comments.toml" || fail "копия содержит не исходный TOML"
python3 -IB -c 'import os, stat, sys; assert stat.S_IMODE(os.stat(sys.argv[1]).st_mode) == 0o600' "$backups[1]"
python3 -IB - "$codex_config_path" "$claude_user_path" <<'PY'
import pathlib, stat, sys, tomllib
for filename in sys.argv[1:]:
    assert stat.S_IMODE(pathlib.Path(filename).stat().st_mode) == 0o600
config = tomllib.loads(pathlib.Path(sys.argv[1]).read_text())
assert config["personality"] == "pragmatic"
assert config["model"] == "gpt-app-picked" and config["model_reasoning_effort"] == "low"
assert config["notify"] == ["trace", "second"]
assert config["developer_instructions"] == "alpha\n\n[features]\nomega\n"
assert config["features"]["app_option"] == 42
assert config["mcp_servers"]["sourcecraft"]["startup_timeout_sec"] == 33
assert {"name":"local-example", "enabled":True} in config["skills"]["config"]
assert {"path":"/tmp/local-skill/SKILL.md", "enabled":False} in config["skills"]["config"]
PY
before=$(config_state)
HOME="$home_dir" zsh "$fixture_root/scripts/install-mcp" --sync-only
[[ "$(config_state)" == "$before" ]] || fail "повторная синхронизация переписала настройки"
backups=("$home_dir/.codex"/config.toml.*.bak(N))
(( ${#backups} == 1 )) || fail "повторная синхронизация оставила лишнюю копию"

# Клиент изменил один из файлов между чтением и публикацией.
python3 -IB - "$fixture_root/scripts/lib/mcp-config.py" "$tmp_root" <<'PY'
import pathlib, runpy, sys
config = runpy.run_path(sys.argv[1])
def transfer(before, after):
    return config["app_content"]({"mcp_servers": {"demo": before}}, {"demo": {}},
                                 {"mcp_servers": {"demo": after}})["mcp_servers"]["demo"]

remote = {"url": "https://old.invalid"}
new = {"url": "https://new.invalid"}
local = {"command": "tool", "args": ["old"]}
for old, target, param in [
    (remote, new, "http_headers"), (remote, new, "env_http_headers"),
    (remote, local, "http_headers"), (local, remote, "env"),
    (local, {"command": "different"}, "env_vars"),
    (local, {"command": "tool", "args": ["new"]}, "env"),
]:
    custom = {param: ["PRIVATE"] if param == "env_vars" else {"Authorization": "PRIVATE"}}
    assert transfer({**old, **custom}, old) == custom
    try:
        transfer({**old, **custom}, target)
    except config["ConfigError"] as exc:
        assert "PRIVATE" not in str(exc) and "old.invalid" not in str(exc)
    else:
        raise AssertionError(f"перенос {param} на другое подключение")
assert transfer({**remote, "startup_timeout_sec": 12}, new) == {"startup_timeout_sec": 12}
a, b = [pathlib.Path(sys.argv[2]) / key for key in ("first", "second")]
a.write_text("first")
b.write_text("second")
pending = {path: (config["version"](path), b"new") for path in (a, b)}
b.write_text("edited by client")
try:
    config["publish"](pending)
except config["ConfigError"]:
    pass
else:
    raise AssertionError("пропущено изменение настроек клиентом")
assert a.read_text() == "first" and b.read_text() == "edited by client"
assert not list(a.parent.glob(".install-mcp-*"))
PY

cp "$codex_config_path" "$tmp_root/valid.toml"
print -r -- '[features]' >> "$codex_config_path"
expect_failure --check
expect_failure --sync-only
cp "$tmp_root/valid.toml" "$codex_config_path"

# Пока один файл невозможно собрать, остальные не публикуются.
print '{"private-marker":true}' > "$cursor_manifest_path"
cp "$fixture_claude_marketplace_path" "$tmp_root/valid-market.json"
print '{"plugins":' > "$fixture_claude_marketplace_path"
expect_failure --sync-only
cp "$tmp_root/valid-market.json" "$fixture_claude_marketplace_path"
cp "$fixture_root/ai/mcp.json" "$tmp_root/valid-mcp.json"
jq '.btt.transport = "unknown"' "$tmp_root/valid-mcp.json" > "$fixture_root/ai/mcp.json"
expect_failure --sync-only
cp "$tmp_root/valid-mcp.json" "$fixture_root/ai/mcp.json"
mv "$claude_settings_path" "$tmp_root/linked.json"
ln -s "$tmp_root/linked.json" "$claude_settings_path"
expect_failure --sync-only
[[ -L "$claude_settings_path" ]] || fail "потерян симлинк настроек"
mv "$tmp_root/linked.json" "$claude_settings_path"

# Несколько ошибок вместе. Ни история Claude, ни частный параметр в журнал не попадают.
print '{"env":{"TEST":"private-marker-secret"}}' > "$claude_settings_path"
cp "$claude_user_path" "$tmp_root/valid-user.json"
for invalid in '' '{"history":["private-marker-history"]' '[]' '{} {}'; do
  print -rn -- "$invalid" > "$claude_user_path"
  expect_failure --sync-only
  expect_failure --check
  ugrep -Fq 'проверок не прошло 3 из 7' "$check_log" || fail "проверка пропустила часть ошибок"
done
jq '.history = ["private-marker-history"]' "$tmp_root/valid-user.json" > "$claude_user_path"

# Обращения к хранилищу и launchctl имитируются. Проверка не обновляет проекции.
cp "$repo_root/scripts/personal" "$fixture_root/scripts/"
print -rl ELIZA_API_HOST BTT_MCP_TOKEN SOURCECRAFT_PAT SOURCECRAFT_ENTERPRISE_PAT > "$fixture_root/personal.required"
export PERSONAL_BACKEND=security PERSONAL_PUBLISH_LAUNCHCTL=1
export PERSONAL_REQUIRED_PATH="$fixture_root/personal.required" CALLS="$tmp_root/calls"
cat >> "$fixture_root/scripts/personal" <<'SH'
security() {
  print -r -- "${argv[-1]}" >> "$CALLS"
  print eliza.test.internal
}
launchctl() {
  print launchctl >> "$CALLS"
}
SH
# personal проверяет наличие команды в PATH до вызова.
cp "${fixture_runtime_path:h}/ya" "${fixture_runtime_path:h}/launchctl"
print 'устаревшая проекция' > "$fixture_root/codex/AGENTS.md"
expect_failure --check
[[ "$(< "$CALLS")" == ELIZA_API_HOST ]] || fail "лишние обращения к хранилищу или launchctl при проверке"
[[ "$(< "$fixture_root/codex/AGENTS.md")" == "устаревшая проекция" ]] || fail "проверка обновила проекцию"
HOME="$home_dir" zsh "$fixture_root/scripts/install-mcp" --sync-only
[[ "$(ugrep -Fxc launchctl "$CALLS")" == 3 ]] || fail "неожиданный список обращений к заменителям команд $(< "$CALLS")"
HOME="$home_dir" zsh "$fixture_root/scripts/install-mcp" --check

# Только Codex требует локальную команду. Claude меняет оба общих флага.
jq '
  .sourcecraft.clients.claude.enabled = false
  | .btt.enabled = false
  | .btt.clients.claude = {enabled: true, allow_tools: ["mcp__btt__profile"]}
  | .["fixture-runtime"].enabled = false
  | .["fixture-runtime"].clients.codex.enabled = true
' "$tmp_root/valid-mcp.json" > "$fixture_root/ai/mcp.json"
HOME="$home_dir" zsh "$fixture_root/scripts/install-mcp" --sync-only
jq -e '[.permissions.allow[] | select(startswith("mcp__"))] == ["mcp__btt__profile"]' "$claude_settings_path" >/dev/null \
  || fail "права Claude расходятся с флагами клиента"
jq -e '.mcpServers | has("btt") and (has("sourcecraft") or has("fixture-runtime") | not)' "$claude_user_path" >/dev/null \
  || fail "набор серверов Claude расходится с флагами клиента"
rm -f "$fixture_runtime_path"
expect_failure --check
ugrep -Fq 'FAIL  локальные команды MCP' "$check_log" || fail "не проверена локальная команда Codex"
HOME="$home_dir" zsh "$fixture_root/scripts/install-mcp" --tools-only
[[ -x "$fixture_runtime_path" ]] || fail "не установлена локальная команда Codex"
HOME="$home_dir" zsh "$fixture_root/scripts/install-mcp" --check
rm -f "$fixture_runtime_path"

if HOME="$home_dir" zsh "$fixture_root/scripts/install-mcp" --check >/dev/null 2>&1; then
  fail "--check unexpectedly passed without fixture-runtime runtime"
fi

print "test-install-mcp: install, check, and sync ok"
