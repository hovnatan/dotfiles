#!/usr/bin/env bash
#
# rex_extrakto_test.sh -- end-to-end check of Rex's extrakto: the `extrakto`
# action of home/.config/rex/init.lua, the picker it opens in a floating pane
# (home/.config/rex/extrakto_rex.py) and fzf in it, on a real Rex server with
# no app attached. Needs rex, jq, fzf and python3; ~15 s.
#
#   session a, window 1   pane A: prints "alpha reconcile_ledger.py beta"
#                         pane B: a `cat`, so what lands in it shows; the
#                                 action is run from here, zoomed
#              window 2   prints "window_two_marker.py"
#   session b             prints "session_two_marker.py"
#
# The picker opens on the words of the tab's panes. Ctrl-g goes on to the
# session's, the server's and back; Ctrl-f to all filters, lines and back.
#
# Exit 0 = all passed; on failure the work dir is kept and printed.

set -uo pipefail

# shellcheck source=scripts/tests/rex_lib.sh
. "$(dirname "$0")/rex_lib.sh"
need jq fzf python3
# Where the action looks for them. The server's PATH holds only rex, as the
# app's does.
mkdir -p "$H/.nix-profile/bin"
ln -s "$(command -v python3)" "$H/.nix-profile/bin/python3"
# fzf, which leaves the server paused for a second when $WORK/stall names its pid.
cat >"$H/.nix-profile/bin/fzf" <<EOF
#!/bin/sh
"$(command -v fzf)" "\$@"
rc=\$?
if [ -e "$WORK/stall" ]; then
  pid=\$(cat "$WORK/stall")
  kill -STOP "\$pid"
  (trap '' HUP; sleep 1; kill -CONT "\$pid") >/dev/null 2>&1 &
fi
exit \$rc
EOF
chmod +x "$H/.nix-profile/bin/fzf"

own_cleanup() { [ -z "${events:-}" ] || kill "$events" 2>/dev/null; }

# view <jq filter>: of session a's window 1
view() { rx api call -s a session.view '{}' | jq -r ".windows[0] | $1"; }
picker() { view '[.layers[].blocks[] | select(.label == "extrakto")][0].block_id // empty'; }
no_picker() { [ -z "$(picker)" ]; }
screen() { rx capture -s a -b "$1" --trim; }
# shows <text>: the picker's screen holds it; a beat more for fzf to read keys
shows() { screen "$K" 2>/dev/null | grep -qF -- "$1" && sleep 0.2; }
pane_b() { screen "$B"; }
b_is() { [ "$(pane_b)" = "$1" ]; }
# open <pane>: the action run from the pane; K is then the picker's
open() {
  until_ok 5 no_picker || return 1
  rx "do" -s a -b "$1" extrakto || return 1
  until_ok 5 picker >/dev/null && K=$(picker) && until_ok 10 shows 'grab [tab'
}
# pick <query> <key>: typed into the picker, which the key closes
pick() {
  rx send -s a -b "$K" "$1"
  until_ok 5 shows "> $1" || return 1
  rx send-key -s a -b "$K" "$2"
  until_ok 5 no_picker
}
# after <key> <text>: the key pressed, then the picker shows the text
after() { rx send-key -s a -b "$K" "$1" && until_ok 5 shows "$2"; }

serve --restore=false --config "$REPO/home/.config/rex/init.lua"
rx actions >"$WORK/actions" 2>&1
grep -q '^extrakto ' "$WORK/actions" && pass "$(rx version 2>/dev/null | head -1) loads init.lua: the action is there" \
  || fail "no extrakto action: $(rx config check 2>&1 | tail -3)"

rx new a --shell none -- sh -c 'printf "alpha reconcile_ledger.py beta\n"; exec sleep 300' >/dev/null
A=$(view '.layers[0].blocks[0].block_id')
rx split -s a -b "$A" --shell none -- cat >/dev/null
B=$(view '[.layers[].blocks[].block_id][1]')
rx window new -s a two --shell none -- sh -c 'printf "window_two_marker.py\n"; exec sleep 300' >/dev/null
rx new b --shell none -- sh -c 'printf "session_two_marker.py\n"; exec sleep 300' >/dev/null
rx zoom -s a -b "$B" --on

# --- insert, and what the picker leaves as it was ---------------------------------

if open "$B" && pick reconc enter; then
  until_ok 5 b_is reconcile_ledger.py \
    && pass "Enter pastes a word of the other pane into the pane the key was pressed in" \
    || fail "after reconc Enter, B reads '$(pane_b)'"
else
  fail "no picker from the action: $(screen "${K:-$B}" | tail -5)"
fi
[ "$(view .focused_block_id)" = "$B" ] && pass "the pane has the focus again" \
  || fail "focused: $(view .focused_block_id), not $B"
[ "$(view .zoomed_block_id)" = "$B" ] && pass "and its zoom" \
  || fail "zoomed: $(view .zoomed_block_id), not $B"

# --- copy -------------------------------------------------------------------------

env -i HOME="$H" PATH="$P" rex -S "$EP" --autostart=false events -s a --json >"$WORK/events" 2>&1 &
events=$!
copied() { jq -r 'select(.payload.event.payload.name == "clipboard_written") | .payload.event.payload.payload.text' "$WORK/events" | grep -qx "$1"; }
before=$(pane_b)
open "$B" && pick alpha tab
until_ok 5 copied alpha && pass "Tab writes the pick to the clipboard, for the app to take" \
  || fail "no clipboard_written alpha: $(tail -c 300 "$WORK/events")"
# Rex sometimes sends no clipboard_written when the program exits right after its
# copy; a server paused at that moment makes it likely.
rx server status --json | jq .pid >"$WORK/stall"
writes() { grep -c '"clipboard_written"' "$WORK/events"; }
more_than() { [ "$(writes)" -gt "$1" ]; }
lost=0
for _ in 1 2 3; do
  seen=$(writes)
  open "$B" && pick alpha tab
  until_ok 2 more_than "$seen" || lost=$((lost + 1))
done
rm "$WORK/stall"
[ "$lost" = 0 ] && pass "and does so while the server is slow to read" \
  || fail "$lost of 3 picks never reached the clipboard with the server paused"
seen=$(writes)
open "$B" && pick no_such_word tab && [ "$(writes)" = "$seen" ] \
  && pass "with nothing matching, it closes and copies nothing" \
  || fail "after Tab on no match: $(screen "$K" | tail -5)"
b_is "$before" && pass "and leaves the pane alone" || fail "B reads '$(pane_b)'"

# --- what is listed, switched in the open picker ----------------------------------

open "$B"
after ctrl+g 'grab [ses' && shows window_two_marker.py && ! shows session_two_marker.py \
  && pass "Ctrl-g: the session, with a word of its other tab" \
  || fail "after Ctrl-g: $(screen "$K")"
after ctrl+g 'grab [ser' && shows session_two_marker.py \
  && pass "Ctrl-g again: the server, with a word of another session" \
  || fail "after Ctrl-g twice: $(screen "$K")"
after ctrl+g 'grab [tab' && ! shows window_two_marker.py \
  && pass "and again: the tab alone" || fail "after Ctrl-g thrice: $(screen "$K")"
rx send -s a -b "$K" "alpha rec"
after ctrl+f 'filter [all' && after ctrl+f 'filter [line' && shows '> alpha rec' \
  && pass "Ctrl-f twice: all filters, then lines, the query kept" \
  || fail "after Ctrl-f twice: $(screen "$K")"
rx send-key -s a -b "$K" enter
until_ok 5 b_is "$before"'alpha reconcile_ledger.py beta' && pass "a whole line is inserted" \
  || fail "B reads '$(pane_b)'"

# --- edit -------------------------------------------------------------------------

open "$B" && pick alpha ctrl+e
# Twice: as typed, and from cat once Enter ended the line.
edited() { [ "$(pane_b | grep -c '$EDITOR -- alpha$')" = 2 ]; }
until_ok 5 edited && pass "Ctrl-e types the editor's command line there, and Enter" \
  || fail "after Ctrl-e, B reads '$(pane_b)'"
before=$(pane_b)

# --- closing ----------------------------------------------------------------------

open "$B" && rx "do" -s a -b "$K" extrakto
until_ok 5 no_picker && pass "the action run from the picker closes it" \
  || fail "picker still open: $(picker)"
b_is "$before" && pass "without inserting" || fail "B reads '$(pane_b)'"
grep -q 'captured 4 panes of the server' "$H"/.dotfiles/.logs/*_extrakto_rex/events.log \
  && pass "each capture is in the day's log" || fail "no log of the captures"

finish
