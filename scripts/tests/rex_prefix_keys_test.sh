#!/usr/bin/env bash
#
# rex_prefix_keys_test.sh -- the Ctrl-A keys of home/.config/rex/init.lua on a
# real Rex server with no app attached: that the config has no error, that the
# keys whose spelling is not plain are bound, and that Ctrl-A / asks the app
# for copy mode and then the search, which fails with no app to do it. Needs
# rex; ~1 s.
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

rx new prompt --shell none -- cat >/dev/null
out=$(rx "do" -s prompt search_history 2>&1)
case $out in
  *"2 client actions were not delivered: no client"*) pass "Ctrl-A / asks the app for copy mode and the search" ;;
  *) fail "Ctrl-A /: '$out'" ;;
esac

finish
