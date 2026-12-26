#!/usr/bin/env zsh

emulate -LR zsh
set -euo pipefail

root=${0:A:h:h:h}
tmp=$(mktemp -d "${TMPDIR:-/tmp}/install-entry.XXXXXX")
tmp=${tmp:A}
trap 'rm -rf -- "$tmp"' EXIT
repo="$tmp/проект с пробелами"
export PATH="$tmp/bin:$PATH" HOME="$tmp/home" CALLS="$tmp/calls"
mkdir -p "$tmp/bin" "$HOME" "$repo"/{dotbot/bin,scripts/lib,tools/{remark,openspec}}
cp "$root/install" "$root/install.conf.yaml" "$repo"
cp "$root"/scripts/install-{remark,openspec} "$repo/scripts"
cp "$root/scripts/lib/install-common.zsh" "$repo/scripts/lib"
for cmd in "$tmp/bin/git" "$tmp/bin/npm" "$repo/dotbot/bin/dotbot"; do
  cat > "$cmd" <<'SH'
#!/bin/sh
printf "%s" "${0##*/}" >> "$CALLS"
printf ' <%s>' "$@" >> "$CALLS"
printf '\n' >> "$CALLS"
SH
  chmod +x "$cmd"
done

"$repo/install" --verbose "один аргумент"
cat > "$tmp/expected" <<EOF
git <submodule> <sync> <--quiet> <--recursive> <--> <dotbot>
git <submodule> <update> <--init> <--recursive> <--> <dotbot>
dotbot <-d> <$repo> <-c> <install.conf.yaml> <-vv> <один аргумент>
EOF
diff -u "$tmp/expected" "$CALLS"
yq -e '[.[].shell[]? | .[0] | select(test("git submodule"))] | length == 0' "$repo/install.conf.yaml" >/dev/null

for name in remark openspec; do
  dir="$repo/tools/$name"
  script="$repo/scripts/install-$name"
  cp "$root/tools/$name/package-lock.json" "$dir"
  "$script"
  mkdir "$dir/node_modules"
  "$script"
  mv "$dir/node_modules" "$tmp/$name"
  ln -s "$tmp/$name" "$dir/node_modules"
  if "$script" >"$tmp/refused" 2>&1; then
    print -u2 "установка не заметила внешнюю ссылку"
    exit 1
  fi
  print -r -- "npm <ci> <--prefix> <$dir> <--prefer-offline>" >> "$tmp/expected"
  print -r -- "npm <install> <--prefix> <$dir> <--prefer-offline>" >> "$tmp/expected"
done
diff -u "$tmp/expected" "$CALLS"
print 'test-install-entrypoints: ok'
