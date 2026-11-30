#!/usr/bin/env bash
#
# tmux_extrakto_test.sh -- end-to-end check of prefix Tab, extrakto
# (home/.config/tmux/extrakto/): its lines of home/.config/tmux/tmux.conf in
# a throwaway tmux server and HOME, pressed by a client in a pty as a
# terminal sends the keys, with extrakto's fzf running in the popup. Needs
# tmux, fzf and python3; ~10 s.
#
#   session a, window 0   pane %0: prints "alpha reconcile_ledger.py beta"
#                         pane %1: a `cat`, so what lands in it shows on
#                                  its cursor line; the key is pressed here
#              window 1   pane %2: prints "window_two_marker.py"
#   session b             pane %3: prints "session_two_marker.py"
#
# The picker opens on the current window's panes (@extrakto_grab_area).
#
#   C-a Tab, "reconc", Enter -> %1 reads "reconcile_ledger.py": a word from
#                               the other pane, inserted at the cursor
#   C-a Tab, "alpha", Tab    -> tmux's buffer holds "alpha" (the copy, by
#                               tmux_osc52), %1 untouched
#
# Ctrl-g widens the area taken from the window's panes to the session's, then
# the server's, and back (@extrakto_grab_area_order).
#
#   C-a Tab, C-g, "window_two", Enter      -> session recent: a word of %2,
#                                             another window's
#   C-a Tab, C-g C-g, "session_two", Enter -> server recent: a word of %3
#   C-a Tab, C-g C-g C-g, "alpha", Enter   -> the window again: a word of %0
#                                             (not "beta": words under 5
#                                             characters are not offered)
#
# Exit 0 = all passed; on failure the work dir is kept and printed.

set -uo pipefail

for cmd in tmux fzf python3; do
  command -v "$cmd" >/dev/null || {
    echo "tmux_extrakto_test.sh: $cmd not on PATH" >&2
    exit 1
  }
done

# shellcheck source=scripts/tests/lib.sh
. "$(dirname "$0")/lib.sh"
WORK=$(mktemp -d)
H="$WORK/home"
# Unix socket paths are capped near 104 bytes, so not under $WORK.
SOCKDIR=$(mktemp -d /tmp/extraktotest.XXXXXX)
SOCK="$SOCKDIR/default"
TMUX_BIN=$(command -v tmux)
# extrakto runs from the server's PATH: this tmux (a distro one found first
# cannot talk to this server, see tmux_hooks_test.sh), fzf and python3.
SERVER_PATH="$(dirname "$TMUX_BIN"):$(dirname "$(command -v fzf)"):$(dirname "$(command -v python3)"):/usr/bin:/bin"

cleanup() {
  [ -n "${client:-}" ] && kill "$client" 2>/dev/null
  t kill-server 2>/dev/null
  rm -rf "$SOCKDIR"
  drop_work
}
trap cleanup EXIT

# The throwaway HOME holds the repo at ~/.dotfiles, where the bind-key line
# expects extrakto.
mkdir -p "$H/.dotfiles"
ln -s "$REPO/home" "$H/.dotfiles/home"
t() { env -i HOME="$H" PATH="$SERVER_PATH" TERM=xterm-256color "$TMUX_BIN" -S "$SOCK" "$@"; }
# cursor_line: pane %1's line under its cursor, trailing blanks cut
cursor_line() {
  local y
  y=$(t display-message -p -t %1 '#{cursor_y}')
  t capture-pane -p -t %1 -S "$y" -E "$y" | sed 's/ *$//'
}
line_is() { [ "$(cursor_line)" = "$1" ]; }
# The test's picker runs fzf by this path, to tell it from a picker open in
# a live session: beside one, every pick here waited for that one to close.
FZF="$WORK/fzf"
ln -s "$(command -v fzf)" "$FZF"
fzf_gone() { ! pgrep -f "$FZF --multi --print-query" >/dev/null; }
# area_up <area>: extrakto's fzf runs in the popup, with that grab area in
# its header; a beat more for it to read keys
area_up() { pgrep -f "$FZF --multi --print-query.*1m$1" >/dev/null && sleep 0.3; }
# press <keys>: what the terminal sends, in Python escapes (pty_client.py)
press() { printf '%s\n' "$1" >"$WORK/keys"; }
# pick <query> <key> [area...]: prefix Tab once no popup is up, Ctrl-g for
# each area named, which the picker is then to show, the query typed into
# extrakto's fzf, then the key
pick() {
  local query=$1 key=$2 area
  shift 2
  until_ok 5 fzf_gone || return 1
  press '\001\t'
  until_ok 5 area_up 'window recent' || return 1
  for area in "$@"; do
    press '\007'
    until_ok 5 area_up "$area" || return 1
  done
  press "$query"
  sleep 0.3
  press "$key"
}

grep -E '^(set-option -g prefix |set-option -g(qu)? @extrakto_|bind-key Tab )' \
  "$REPO/home/.config/tmux/tmux.conf" >"$WORK/extrakto.conf"
t -f /dev/null new-session -d -s a -x 120 -y 40 "printf 'alpha reconcile_ledger.py beta\n'; sleep 300"
t set-option -g @extrakto_fzf_tool "$FZF"
# Stale option from before the defaults moved into extrakto_plugin.py; reload must clear it.
t set-option -g @extrakto_grab_area 'window full'
t split-window -t a "exec cat"
t new-window -d -t a: "printf 'window_two_marker.py\n'; sleep 300"
t new-session -d -s b "printf 'session_two_marker.py\n'; sleep 300"
# tab_bound: `list-keys -T prefix Tab` prints nothing on 3.7c, hence the grep
tab_bound() { t list-keys -T prefix | grep -qE '^bind-key +-T prefix Tab .*extrakto_plugin\.py'; }
if t source-file "$WORK/extrakto.conf" 2>"$WORK/out" && tab_bound; then
  pass "$("$TMUX_BIN" -V) loads extrakto from home/.config/tmux/tmux.conf: prefix Tab is bound"
else
  fail "extrakto not loaded: $(cat "$WORK/extrakto.conf" "$WORK/out")"
fi

# --- the client -------------------------------------------------------------------

# A 120x40 terminal on a, sent each line written to the fifo as the keys it
# spells.
mkfifo "$WORK/keys"
python3 "$PTY_CLIENT" "$TMUX_BIN" "$SOCK" "$H" a --keys "$WORK/keys" --path "$SERVER_PATH" --size 40x120 &
client=$!
attached() { [ -n "$(t list-clients -F x)" ]; }
until_ok 5 attached || fail "the client never attached"

# --- insert and copy --------------------------------------------------------------

if pick reconc '\r'; then
  until_ok 5 line_is reconcile_ledger.py \
    && pass "Enter inserts a word from the other pane at the cursor" \
    || fail "after reconc Enter, %1 reads '$(cursor_line)'"
else
  fail "no extrakto fzf after C-a Tab"
fi

buffer_is() { [ "$(t show-buffer 2>/dev/null)" = "$1" ]; }
if pick alpha '\t'; then
  until_ok 5 buffer_is alpha \
    && line_is reconcile_ledger.py \
    && pass "Tab copies the pick to tmux's buffer and leaves the pane alone" \
    || fail "after alpha Tab, buffer '$(t show-buffer 2>&1)', %1 '$(cursor_line)'"
else
  fail "no extrakto fzf for the copy"
fi

# --- the areas ----------------------------------------------------------------------

held=reconcile_ledger.py
# offered <what> <query> <word> [area...]: the word is inserted after cycling
# through the named areas with Ctrl-g
offered() {
  local what=$1 query=$2 word=$3
  shift 3
  if pick "$query" '\r' "$@"; then
    held=$held$word
    until_ok 5 line_is "$held" && pass "$what" \
      || fail "$what: %1 reads '$(cursor_line)', wanted '$held'"
  else
    fail "$what: no extrakto fzf showing ${*:-window recent}"
  fi
}

offered "Ctrl-g, session recent: a word of another window's pane" \
  window_two window_two_marker.py 'session recent'
offered "Ctrl-g twice, server recent: a word of another session's pane" \
  session_two session_two_marker.py 'session recent' 'server recent'
offered "Ctrl-g thrice, the window again: a word of another pane in this window" \
  alpha alpha 'session recent' 'server recent' 'window recent'

finish
