#!/usr/bin/env bash
#
# rex_scroll_keys_test.sh -- end-to-end check of Ctrl-U and Ctrl-D in
# home/.config/rex/init.lua: what reaches the program in the pane, on a real
# Rex server with no app attached. Needs rex; ~1 s.
#
# Each pane runs a `cat -v` on a raw tty, which prints the bytes it is sent:
# ^U and ^D for the keys themselves, ^[[5~ PgUp, ^[[6~ PgDn, ^[[3~ Delete. An
# agent is one whose argv[0] basename is claude, agy or codex.
#
# Ctrl-D is sent as the app sends a key bound to a function. Ctrl-U is bound to
# an action, which the app runs by name, so here `rex do` does. Copy mode is the
# app's: at a prompt Ctrl-U is checked only as far as asking for it, which
# fails with no app attached, and not being passed on.
#
# Exit 0 = all passed; on failure the work dir is kept and printed.

set -uo pipefail

# shellcheck source=scripts/tests/rex_lib.sh
. "$(dirname "$0")/rex_lib.sh"

# The connection that sends a key has to be attached to the session.
ctrl_d='assert(rex.call("session.attach", { session_id = rex.session_id }))
assert(rex.call("client.key", {
  session_id = rex.session_id,
  key = {
    key = "key_d", mods = "ctrl", consumed_mods = "", text = "",
    unshifted_codepoint = ("d"):byte(), composing = false, action = "press",
  },
}))'
press() {
  case $2 in
    u) rx "do" -s "$1" scroll_up ;;
    d) rx "do" -s "$1" -e "$ctrl_d" ;;
  esac
}
screen() { rx capture -s "$1" --trim; }
shows() { [ "$(screen "$1")" = "$2" ]; }

# pane <session> <argv0> <alternate|normal>
pane() {
  local enter=''
  [ "$3" = alternate ] && enter='\033[?1049h'
  rx new "$1" --shell none -- /bin/bash -c \
    "stty raw -echo; printf '${enter}ready'; exec -a '$2' cat -v" >/dev/null
  until_ok 5 shows "$1" ready || fail "no pane $1: $(screen "$1")"
}

# gets <what> <session> <letter> <bytes as cat -v shows them>
gets() {
  local before out
  before=$(screen "$2")
  out=$(press "$2" "$3" 2>&1) || fail "$1: $out"
  until_ok 5 shows "$2" "$before$4" && pass "$1" \
    || fail "$1: the pane reads '$(screen "$2")', not '$before$4'"
}

serve --restore=false --config "$REPO/home/.config/rex/init.lua"

rx keymap >"$WORK/keymap" 2>&1
grep -Eq '^ctrl\+u +scroll_up ' "$WORK/keymap" && pass "Ctrl-U runs scroll_up" \
  || fail "Ctrl-U is not bound to scroll_up: $(cat "$WORK/keymap")"

pane full claude alternate
gets "full-screen claude: Ctrl-U is PgUp" full u '^[[5~'
gets "Ctrl-D is PgDn" full d '^[[6~'

pane agy_full agy alternate
gets "full-screen agy: Ctrl-U is PgUp" agy_full u '^[[5~'
gets "Ctrl-D is PgDn" agy_full d '^[[6~'

pane codex_full codex alternate
gets "full-screen codex: Ctrl-U is PgUp" codex_full u '^[[5~'
gets "Ctrl-D is PgDn" codex_full d '^[[6~'

pane path /opt/bin/claude alternate
gets "a claude started by its path: Ctrl-U is PgUp" path u '^[[5~'

pane agy_path /opt/bin/agy alternate
gets "agy started by its path: Ctrl-U is PgUp" agy_path u '^[[5~'

pane codex_path /opt/bin/codex alternate
gets "codex started by its path: Ctrl-U is PgUp" codex_path u '^[[5~'

pane inline claude normal
gets "claude on the normal screen: Ctrl-D is Delete" inline d '^[[3~'

pane agy_inline agy normal
gets "agy on the normal screen: Ctrl-D is Delete" agy_inline d '^[[3~'

pane codex_inline codex normal
gets "codex on the normal screen: Ctrl-D is Delete" codex_inline d '^[[3~'

pane editor vim alternate
gets "another full-screen program: Ctrl-U is itself" editor u '^U'
gets "and Ctrl-D" editor d '^D'

pane prompt fish normal
out=$(press prompt u 2>&1)
case $out in
  *"2 client actions were not delivered: no client"*) pass "at a prompt: Ctrl-U asks the app for copy mode" ;;
  *) fail "Ctrl-U at a prompt: '$out'" ;;
esac
# Against 'ready' and not the screen, where a late ^U would count as before.
press prompt d >/dev/null 2>&1
until_ok 5 shows prompt 'ready^D' && pass "and is not passed on, where Ctrl-D is" \
  || fail "after Ctrl-U and Ctrl-D at a prompt, the pane reads '$(screen prompt)'"

finish
