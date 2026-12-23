#!/usr/bin/env bash
#
# theme_test.sh -- scripts/theme.sh in a throwaway HOME, with stand-ins for what
# it talks to: uname, defaults, pgrep, pkill, tmux and rex, each a line in
# $CALLS. The machine's own theme, terminals and Rex are not touched. ~2 s.
#
#   a name       written to ~/.dotfiles/theme, and the links follow
#   no name      the file's own, also without a newline at its end
#   refused      an unknown name, an empty one, two names: file and links stay;
#                no file and no name
#   failed       a file where a link goes: the name in the file stays as well
#   Linux        tmux alone is told: each server with this repo's config, not one
#                with its own nor a socket whose server has ended
#   Mac          Ghostty gets SIGUSR2; Rex reloads its config, then the app on
#                this Mac, not the phone, applies the theme; no rex command, or
#                a refusal by Rex, fails
#
# Exit 0 = all passed; on failure the work dir is kept and printed.

set -uo pipefail

# shellcheck source=scripts/tests/lib.sh
. "$(dirname "$0")/lib.sh"
command -v jq >/dev/null || {
  echo "theme_test.sh: jq not on PATH" >&2
  exit 1
}
WORK=$(mktemp -d)
trap drop_work EXIT
H="$WORK/home"
FILE="$H/.dotfiles/theme"
CALLS="$WORK/calls"

mkdir -p "$H/.claude/themes" "$H"/.config/{zathura,ghostty,yazi} "$H/.dotfiles" "$WORK/bin" "$WORK/rex"
ln -s "$REPO/home" "$REPO/scripts" "$H/.dotfiles/"
cp "$REPO"/home/.claude/themes/{gruvbox,flexoki}-*.json "$H/.claude/themes/"
cp "$REPO"/home/.config/zathura/{gruvbox,flexoki}-* "$H/.config/zathura/"
cp "$REPO"/home/.config/ghostty/theme-* "$H/.config/ghostty/"
cp "$REPO"/home/.config/yazi/theme-* "$H/.config/yazi/"
ln -s "$(command -v jq)" "$WORK/bin/jq"

# stub <dir> <name> <body>
stub() {
  printf '#!/bin/sh\n%s\n' "$3" >"$WORK/$1/$2"
  chmod +x "$WORK/$1/$2"
}
stub bin uname 'echo "$OS"'
stub bin defaults 'echo Dark'
stub bin pgrep 'exit 0'
stub bin pkill 'echo "pkill $*" >>"$CALLS"'
SOCKETS="$WORK/tmux-$(id -u)"
stub bin tmux 'case "$3 $2" in
  "show-options "*/default | "show-options "*/work) echo "fg=red" ;;
  "show-options "*/other) ;;
  "show-options "*) echo "no server running" >&2; exit 1 ;;
  *) echo "tmux $*" >>"$CALLS" ;;
esac'
# The phone first, so taking the first app of the list would be wrong.
stub rex rex 'case "$*" in
  "client list --json") echo "{\"clients\":[{\"client_id\":\"cli\",\"principal\":{\"transport\":\"unix\"}},{\"client_id\":\"phone\",\"info\":{\"kind\":\"app\"},\"principal\":{\"transport\":\"tailscale\"}},{\"client_id\":\"mac\",\"info\":{\"kind\":\"app\"},\"principal\":{\"transport\":\"unix\"}}]}" ;;
  *) echo "rex $*" >>"$CALLS"; case $* in *apply_theme) exit "$REFUSES" ;; esac ;;
esac'

# The system's commands less rex: a Linux package puts it in /usr/bin, where a run
# without the stub found it and applied a theme in the Rex that was open.
mkdir "$WORK/system"
ln -sf /bin/* /usr/bin/* "$WORK/system"
rm -f "$WORK/system/rex"

# run <Darwin|Linux> [theme.sh's arguments]; WITH_REX=, REFUSES=1
run() {
  local os=$1 path="$WORK/bin:$WORK/system"
  shift
  [ -n "${WITH_REX-yes}" ] && path="$WORK/rex:$path"
  : >"$CALLS"
  env -i HOME="$H" PATH="$path" OS="$os" CALLS="$CALLS" TMUX_TMPDIR="$WORK" REFUSES="${REFUSES:-0}" \
    "$REPO/scripts/theme.sh" "$@" >"$WORK/out" 2>&1
}
theme_is() { [ "$(cat "$FILE")" = "$1" ] && [ "$(readlink "$H/.config/ghostty/theme")" = "theme-$1" ]; }
# refused <what> <text in the output>, after a run: it failed, gruvbox stays
refused() {
  if [ "$status" -ne 0 ] && grep -qF -- "$2" "$WORK/out" && theme_is gruvbox; then pass "refused: $1"; else
    fail "refused: $1: exit $status, theme '$(cat "$FILE")', $(cat "$WORK/out")"
  fi
}

for theme in flexoki gruvbox; do
  if run Linux "$theme" && theme_is "$theme"; then pass "a name: $theme"; else fail "a name: $theme: $(cat "$WORK/out")"; fi
done
printf flexoki >"$FILE"
if run Linux && theme_is flexoki; then pass "no name: the file's own"; else fail "no name: $(cat "$WORK/out")"; fi

run Linux gruvbox || fail "back to gruvbox: $(cat "$WORK/out")"
run Linux solarized
status=$?
refused "an unknown name" "no theme 'solarized'"
run Linux ""
status=$?
refused "an empty name" "no theme ''"
run Linux flexoki gruvbox
status=$?
refused "two names" "one theme at most"
mv "$FILE" "$WORK/theme"
run Linux
status=$?
mv "$WORK/theme" "$FILE"
refused "no file and no name" "cannot be read"

rm "$H/.config/ghostty/theme"
echo mine >"$H/.config/ghostty/theme"
run Linux flexoki
status=$?
if [ "$status" -ne 0 ] && grep -q 'is a file, not a link' "$WORK/out" && [ "$(cat "$FILE")" = gruvbox ] \
  && [ "$(readlink "$H/.claude/themes/current.json")" = gruvbox-dark.json ]; then
  pass "failed: a file in the way, and the theme file and the links stay"
else
  fail "failed: exit $status, theme '$(cat "$FILE")', $(cat "$WORK/out")"
fi
ln -sfn theme-gruvbox "$H/.config/ghostty/theme"

if run Linux && [ ! -s "$CALLS" ]; then pass "Linux: no tmux server, nobody told"; else
  fail "Linux, no tmux server: $(cat "$CALLS" "$WORK/out")"
fi
mkdir "$SOCKETS"
touch "$SOCKETS"/{default,ended,other,work}
for name in default work; do
  echo "tmux -S $SOCKETS/$name source-file $H/.dotfiles/home/.config/tmux/tmux.conf"
done >"$WORK/expected"
if run Linux && diff "$WORK/expected" "$CALLS" >"$WORK/diff"; then
  pass "Linux: the two tmux servers with this config load it again, and nothing else is told"
else
  fail "Linux: $(cat "$WORK/diff" "$WORK/out")"
fi
rm -r "$SOCKETS"

printf '%s\n' "pkill -USR2 -a -x ghostty" "rex config reload" "rex -C mac do apply_theme" >"$WORK/expected"
if run Darwin && diff "$WORK/expected" "$CALLS" >"$WORK/diff"; then
  pass "Mac: Ghostty and the Rex app on this Mac are told, in order"
else
  fail "Mac: $(cat "$WORK/diff" "$WORK/out")"
fi
REFUSES=1 run Darwin
status=$?
refused "by Rex, and import_theme named" "import_theme"
WITH_REX='' run Darwin
status=$?
refused "Rex open without its command on PATH" "not on PATH"

finish
