#!/usr/bin/env zsh

emulate -LR zsh
set -euo pipefail

repo_root=${0:A:h:h:h}
root=$(mktemp -d "${TMPDIR:-/tmp}/shell-startup.XXXXXX")
root=${root:A}
trap 'rm -rf "$root"' EXIT
mkdir -p "$root"/{bin,node_modules/.bin,.cache}
ln -s "$repo_root" "$root/dotfiles"
for file in profile zprofile zshrc; do
  contents=$(<"$repo_root/home/$file")
  print -r -- "${contents//\/opt\/homebrew\/bin\/brew/$root/bin/brew}" > "$root/.$file"
done

cat > "$root/bin/security" <<'EOF'
#!/bin/sh
for name; do :; done
echo "$name" >> "$HOME/reads"
case "$name" in ELIZA_CLIENT_*) exit 44 ;; esac
echo "stored-$name"
EOF
cat > "$root/bin/git" <<'EOF'
#!/bin/sh
echo "$*" >> "$HOME/status"
[ -n "$FAKE_STATUS" ] || exit 1
printf '%s\n' "$FAKE_STATUS"
EOF
print -rl -- '#!/bin/sh' 'echo "$2" >> "$HOME/sets"' > "$root/bin/launchctl"
print -rl -- '#!/bin/sh' 'echo "export HOMEBREW_PREFIX=$HOME/mock"' > "$root/bin/brew"
print -rl -- '#!/bin/sh' 'echo 1 >> "$HOME/themes"' 'echo Dark' > "$root/bin/defaults"
print -rl -- '#!/bin/sh' 'echo "$HOME/integration"' > "$root/bin/code"
print -rl -- '#!/bin/sh' 'echo "export ACTIVE=yes"' > "$root/bin/fzf"
print -rl -- '#!/bin/sh' 'echo "export PARTIAL=yes"' 'exit 42' > "$root/bin/broken"
print -rl -- '#!/bin/sh' 'echo "export PARTIAL=yes"' 'echo "if"' > "$root/bin/invalid"
print -rl -- '#!/bin/sh' 'echo "n$HOME/test dir/nvim.42"' 'echo "n$HOME/test dir/other"' > "$root/bin/lsof"
print -rl -- '#!/bin/sh' 'printf "%s\n" "$@" >> "$HOME/nvim.args"' > "$root/bin/nvim"
print -rl -- '#!/bin/sh' 'exit 1' > "$root/bin/arc"
print -r -- 'export INTEGRATION=yes' > "$root/integration"
print -r -- "$root/old" > "$root/.cache/vscode-shell-integration-path"
for cmd in git launchctl security fzf; do
  print -rl -- '#!/bin/sh' 'echo 1 >> "$HOME/unsafe"' 'exit 99' > "$root/node_modules/.bin/$cmd"
done
chmod +x "$root/bin/"* "$root/node_modules/.bin/"*

shell=${commands[zsh]}
cd "$root"
run_shell() {
  env -i HOME="$root" USER=tester TERM_PROGRAM=vscode LANG=en_US.UTF-8 \
    PERSONAL_BACKEND=security GIT_NAME=stale DARK_OR_LIGHT_MODE=dark \
    ZSH_EVAL='export UNSAFE=yes' PATH="./node_modules/.bin:$root/node_modules/.bin:$root/node_modules/.bin/:$root/node_modules//.bin/.::.:$root/bin:/bin:/usr/bin" \
    "$shell" -fc "$1"
}
run_shell 'source ~/.zprofile; [[ $(whence -p security) == "$HOME/bin/security" ]]'
for prefix in '' 'source ~/.profile'; do
  : > reads
  : > sets
  : > status
  : > themes
  run_shell "$prefix"'
    source ~/.zshrc
    [[ $GIT_NAME == stored-GIT_NAME && $ACTIVE == yes && $INTEGRATION == yes && ! -v UNSAFE ]] || exit 1
    [[ $(whence -p git) == "$HOME/bin/git" && ! -f $HOME/unsafe ]] || exit 2
    _cached_eval broken broken && exit 3
    [[ ! -v PARTIAL && ! -e $HOME/.cache/shell-eval/broken ]] || exit 4
    _cached_eval invalid invalid 2>/dev/null && exit 9
    [[ ! -v PARTIAL && ! -e $HOME/.cache/shell-eval/invalid ]] || exit 10
    set-dark-or-light-mode
    set-dark-or-light-mode
    export FAKE_STATUS=$(printf "## main...origin/main [ahead 2]\n T file")
    set-vcs
    [[ $CURRENT_VCS_BRANCH == "%F{red}main%f" ]] || exit 5
    FAKE_STATUS="## No commits yet on new"
    set-vcs
    [[ $CURRENT_VCS_BRANCH == "%F{green}new%f" ]] || exit 6
    FAKE_STATUS="## HEAD (no branch)"
    set-vcs
    [[ $CURRENT_VCS_BRANCH == "%F{green}HEAD%f" ]] || exit 7
    unset FAKE_STATUS
    set-vcs
    [[ -z $CURRENT_VCS && ${aliases[st]} == print* ]] || exit 8
  '
  typeset -a expected
  expected=(${(f)"$(<"$repo_root/personal.required")"} ${(f)"$(<"$repo_root/personal.required.yandex-tokens")"})
  expected=(${expected:#YANDEX_TOKENS_*_CLIENT_SECRET})
  [[ $(<reads) == $(print -rl -- "$expected[@]") ]]
  (( $(wc -l < sets) == 3 && $(wc -l < themes) == 1 && $(wc -l < status) == 4 ))
done

run_shell '
  source ~/.zshrc
  zmodload zsh/net/socket || exit 11
  mkdir "test dir"
  zsocket -l "test dir/nvim.42" || exit 12
  zsocket -l "test dir/other" || exit 13
  _sync_nvim_background light
'
[[ $(<nvim.args) == $(print -rl -- --server "$root/test dir/nvim.42" --remote-expr "execute('set background=light')") ]]

print "test-shell-startup: ok"
