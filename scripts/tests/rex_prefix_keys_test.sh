#!/usr/bin/env bash
#
# rex_prefix_keys_test.sh -- the keys of home/.config/rex/init.lua on a real Rex
# server with no app attached: that the config has no error, that a sample of
# them is bound, and that Ctrl-A / and copy mode's Y each ask the app for their
# two steps, which fails with no app to do them. Needs rex; ~1 s.
#
# Not checked: a misspelled action of the app's, which a server takes as it is.
#
# Exit 0 = all passed; on failure the work dir is kept and printed.

set -uo pipefail

# shellcheck source=scripts/tests/rex_lib.sh
. "$(dirname "$0")/rex_lib.sh"

serve --restore=false --config "$REPO/home/.config/rex/init.lua"

rx keymap >"$WORK/keymap.raw" 2>&1 && pass "the config has no error" \
  || fail "the config has errors: $(cat "$WORK/keymap.raw")"
tr -s ' ' <"$WORK/keymap.raw" >"$WORK/keymap"
# `rex keymap` writes a sequence as its keys with a space between.
bound() {
  grep -qF "ctrl+a $1 $2 " "$WORK/keymap" && pass "Ctrl-A $1 is $2" \
    || fail "Ctrl-A $1 is not $2: $(grep -F "ctrl+a $1 " "$WORK/keymap" || echo unbound)"
}
bound ctrl+a pane.send_key
bound 'shift+\' pane.split.right
bound / search_history
bound w pane.focus_next
bound o pane.focus_previous
bound j pane.focus.left
bound k pane.focus.right
bound shift+k com.superlogical.terminal.clear
bound shift+x pane.close_others
bound c new_tab
bound m move_here
bound shift+m move_out
bound shift+1 pane.move_to_new_tab

grep -qF "copy/shift+y yank_and_paste " "$WORK/keymap" && pass "copy mode's Y is yank_and_paste" \
  || fail "copy mode's Y is not yank_and_paste: $(grep -F copy/ "$WORK/keymap")"
for pair in "cmd+t new_tab" "cmd+up client.prompt.previous" "cmd+down client.prompt.next" \
  "copy/[ client.prompt.previous" "copy/] client.prompt.next"; do
  grep -qF "$pair " "$WORK/keymap" && pass "$pair" \
    || fail "$pair not bound: $(grep -F "${pair%% *} " "$WORK/keymap" || echo unbound)"
done

rx new prompt --shell none -- cat >/dev/null
asks_twice() {
  says "$2" "2 client actions were not delivered: no client" "$(rx "do" -s prompt "$1" 2>&1)"
}
asks_twice search_history "Ctrl-A / asks the app for copy mode and the search"
asks_twice yank_and_paste "Y asks the app to copy and to paste"

finish
