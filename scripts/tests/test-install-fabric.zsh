#!/usr/bin/env zsh

emulate -LR zsh
set -euo pipefail

root=${0:A:h:h:h}
tmp=$(mktemp -d "${TMPDIR:-/tmp}/install-fabric.XXXXXX")
trap 'rm -rf "$tmp"' EXIT
export HOME="$tmp/home & test" XDG_CONFIG_HOME="$tmp/home & test/.config"
export PATH="$tmp/bin:$PATH" CALLS="$tmp/calls"
mkdir -p "$tmp/bin" "$XDG_CONFIG_HOME/fabric/patterns"
cp "$root/fabric/codex-bridge.mjs" "$XDG_CONFIG_HOME/fabric/"
ln -s "$tmp/secret" "$XDG_CONFIG_HOME/fabric/.env"
for tool in codex fabric-ai; do
  print -r -- $'#!/bin/sh\nexit 1' > "$tmp/bin/$tool"
done
cat > "$tmp/bin/launchctl" <<'SH'
#!/bin/sh
echo "$1" >> "$CALLS"
case "$1" in
  print) test -f "$CALLS.up";;
  bootstrap) touch "$CALLS.up";;
  bootout) exit 0;;
  *) exit 2;;
esac
SH
chmod +x "$tmp/bin/"*
if zsh "$root/scripts/install-fabric" > "$tmp/unsafe.log" 2>&1 || [[ -e "$tmp/secret" ]]; then
  print -u2 'установка записала файл через битую ссылку'
  exit 1
fi
mv "$XDG_CONFIG_HOME/fabric/.env" "$tmp/old-link"
print -r -- 'LOCAL=keep' > "$XDG_CONFIG_HOME/fabric/.env"
for run in 1 2; do
  zsh "$root/scripts/install-fabric"
done
[[ "$(ugrep -c '^bootstrap$' "$CALLS")" == 1 ]] || { print -u2 'повторная установка перезапускает работающий мост'; exit 1; }
[[ "$(< "$XDG_CONFIG_HOME/fabric/.env")" == LOCAL=keep ]]
python3 -IB - "$HOME/Library/LaunchAgents/com.fabric.codex-bridge.plist" <<'PY'
import os, plistlib, sys
with open(sys.argv[1], 'rb') as f:
    config = plistlib.load(f)
assert config['EnvironmentVariables']['HOME'] == os.environ['HOME']
assert config['ProgramArguments'][1] == os.environ['XDG_CONFIG_HOME'] + '/fabric/codex-bridge.mjs'
PY
print -r -- '// update' >> "$XDG_CONFIG_HOME/fabric/codex-bridge.mjs"
zsh "$root/scripts/install-fabric"
[[ "$(ugrep -c '^bootstrap$' "$CALLS")" == 2 ]] || { print -u2 'обновление кода не перезапустило мост'; exit 1; }
print 'test-install-fabric: ok'
