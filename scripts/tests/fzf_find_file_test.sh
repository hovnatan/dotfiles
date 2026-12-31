#!/usr/bin/env bash
#
# fzf_find_file_test.sh -- fish's ctrl-o (home/.config/fish/functions/
# fzf_find_file.fish) in a fish pane on a tmux server of its own, fzf in its
# tmux floating pane. A stub fd prints three files and a folder and then keeps
# running, as a walk of a large tree does; like fd, it ends the folder with a
# slash:
#
#   "ls it\'s/al", ctrl-o, Enter -> 'ls "it's/alpha.txt"' on the line within
#                                   3 s, the stub fd killed; fd was given
#                                   the directory it's, quote and all
#   empty line, ctrl-o, Enter    -> fd given ".", the first file picked
#   "cd proj", ctrl-o, Enter     -> "cd ./proj/": the folder ranks above
#                                   ./proj/.logs/run/proj_uv.lock.box,
#                                   listed before it
#
# Needs tmux 3.7+ (older ones get a modal popup, not a pane), fish and fzf.
set -u

# shellcheck source=scripts/tests/lib.sh
. "$(dirname "$0")/lib.sh"
. "$REPO/scripts/lib/event_log.sh"
event_log_start fzf_find_file_test

WORK=$(mktemp -d)
SOCK="fzf_find_file_test_$$"
tm() { tmux -L "$SOCK" "$@"; }
trap 'tm kill-server 2>/dev/null; drop_work' EXIT
H="$WORK/home"
TREE="$WORK/tree"
mkdir -p "$H" "$WORK/bin" "$TREE/it's"

cat >"$WORK/bin/fd" <<STUB
#!/bin/sh
for arg; do dir=\$arg; done
printf '%s\n' "\$dir" >"$WORK/fd_dir"
printf '%s/alpha.txt\n%s/beta.txt\n' "\$dir" "\$dir"
printf '%s/proj/.logs/run/proj_uv.lock.box\n%s/proj/\n' "\$dir" "\$dir"
echo \$\$ >"$WORK/fd_pid"
exec sleep 60
STUB
chmod +x "$WORK/bin/fd"

init="function fish_prompt; echo -n 'ready> '; end
source $REPO/home/.config/fish/functions/fzf_find_file.fish
bind ctrl-o fzf_find_file
cd '$TREE'"
HOME="$H" PATH="$WORK/bin:$PATH" tm -f /dev/null new-session -d -s t -x 120 -y 40 \
  fish --no-config -C "$init"

shell_pane=$(tm display-message -p -t t '#{pane_id}')
screen() { tm capture-pane -p -t "$shell_pane"; }
# Not 0/4, which shows until the filter has run: Enter then picks nothing.
fzf_loaded() { [ "$(tm list-panes -t t | wc -l)" -eq 2 ] && tm capture-pane -p -t t | grep -qE '[1-9][0-9]*/4( |$)'; }
shell_shows() { [[ "$(screen | grep -v '^$' | tail -1)" == *"$1" ]]; }
fd_gone() { ! kill -0 "$(cat "$WORK/fd_pid")" 2>/dev/null; }

pick() {
  local what=$1 typed=$2 want_line=$3 want_dir=$4
  rm -f "$WORK/fd_pid" "$WORK/fd_dir"
  tm send-keys -t "$shell_pane" C-u
  [ -n "$typed" ] && tm send-keys -t "$shell_pane" -l "$typed"
  tm send-keys -t "$shell_pane" C-o
  if ! until_ok 10 fzf_loaded; then
    fail "$what: fzf never loaded the stub's 4 lines; shell pane: $(screen)"
    return
  fi
  local start=$EPOCHREALTIME
  tm send-keys -t t Enter
  if until_ok 3 shell_shows "$want_line"; then
    pass "$what: '$want_line' on the line $(awk "BEGIN { printf \"%.1f\", $EPOCHREALTIME - $start }") s after Enter"
  else
    fail "$what: '$want_line' not on the line within 3 s of Enter; pane: $(screen)"
  fi
  until_ok 3 fd_gone && pass "$what: fd killed when fzf exited" || fail "$what: fd still running"
  [ "$(cat "$WORK/fd_dir")" = "$want_dir" ] && pass "$what: fd looked in '$want_dir'" \
    || fail "$what: fd looked in '$(cat "$WORK/fd_dir")', not '$want_dir'"
}

until_ok 5 shell_shows "ready>" || {
  fail "fish prompt not seen within 5 s; pane: $(screen)"
  finish
}
pick "a quoted directory and a query" "ls it\\'s/al" "ls \"it's/alpha.txt\"" "it's"
pick "an empty line" "" "./alpha.txt" "."
pick "a folder named like files under it" "cd proj" "cd ./proj/" "."

finish
