#!/usr/bin/env bash
#
# rex_move_panes_test.sh -- the `move_here`, `move_out`, `move_this_out` and
# `new_tab` actions of home/.config/rex/init.lua (Ctrl-A m, Ctrl-A M, Ctrl-A !,
# Cmd-T) on a real Rex server: what they ask the app for, where a new tab goes,
# what the pickers list, where the picked pane and the focus go, and what a closed
# picker and a list of nothing do. Needs rex and jq; ~2 s.
#
# The picker and the queue are the app's, and no app is attached: a script puts
# stand-ins in place of rex.ui.pick and rex.client.queue and runs the action from
# the file. Not checked: the picker on screen, and the app opening the tab.
#
# Exit 0 = all passed; on failure the work dir is kept and printed.

set -uo pipefail

# shellcheck source=scripts/tests/rex_lib.sh
. "$(dirname "$0")/rex_lib.sh"
need jq

INIT="$REPO/home/.config/rex/init.lua"
serve --restore=false --config "$INIT"

# <action> <Lua body of the picker's stand-in, given `asked`> [<arg>=<value>...]:
# run from the pane `here`; what it queues for the app is printed
act() {
  local action=$1 answer=$2
  shift 2
  cat >"$WORK/run.lua" <<LUA
rex.ui.pick = function(asked)
  for _, item in ipairs(asked.items) do print(item.title .. "|" .. item.detail) end
  $answer
end
rex.client.queue = function(action, args)
  args = args or {}
  print(action, args.last, args.before, args.tries)
end
dofile("$INIT")
LUA
  rx "do" -s work -b here "$WORK/run.lua" --action "$action" "$@" 2>&1
}
# The labels of each tab's panes, left to right, a tab a line.
tabs() {
  rx api call -s work session.view | jq -r '.windows[] | [.layers[].blocks[].label] | join(" ")'
}
focused() { rx block inspect -s work --json | jq -r .block.label; }
is() { # <what> <wanted> <got>
  [ "$2" = "$3" ] && pass "$1" || fail "$1: wanted '$2', got '$3'"
}
CANCEL='return nil, "cancelled"'

rx new work --shell none -- cat >/dev/null || fail "no session"
rx block rename -s work here >/dev/null || fail "no label"
says "move_here in a session of one tab" "no other tab to move here" "$(act move_here "$CANCEL")"
says "move_out in a tab of one pane" "this tab has no other pane" "$(act move_out "$CANCEL")"
says "move_this_out in a tab of one pane" "this tab has no other pane" "$(act move_this_out '')"

rx run -s work --focus=false --label titled --shell none -- \
  sh -c 'printf "\033]2;NeogitStatus\007"; exec cat' >/dev/null
rx run -s work --focus=false --label plain --shell none -- cat >/dev/null
titled() { rx block call -s work -b titled title | jq -e '.title == "NeogitStatus"' >/dev/null; }
until_ok 5 titled || fail "the tab has no title"

is "move_here lists the other tabs, by title or else program" \
  $'NeogitStatus|Tab 2\ncat|Tab 3' "$(act move_here "$CANCEL")"
is "a closed picker moves nothing" $'here\ntitled\nplain' "$(tabs)"
says "no app to ask is an error" no_client "$(act move_here 'return nil, "no_client"')"

act move_here 'return asked.items[1].id' >/dev/null || fail "move_here failed"
is "the picked one is a pane on the right, its tab gone" $'here titled\nplain' "$(tabs)"
is "the focus stays" here "$(focused)"

is "move_out lists this tab's panes, this one last" $'NeogitStatus|Tab 1\ncat|This pane' \
  "$(act move_out "$CANCEL")"
act move_out 'return asked.items[1].id' >/dev/null || fail "move_out failed"
is "the picked one has a tab to itself, right after this one" $'here\ntitled\nplain' "$(tabs)"
is "the focus stays" here "$(focused)"

rx move -s work here left titled >/dev/null || fail "no second pane"
rx focus -s work here >/dev/null
is "this pane is the app's to move, its tab then put in place" \
  $'pane.move_to_new_tab\nplace_new_tab' \
  "$(act move_out 'return asked.items[2].id' | grep -v '|' | cut -f1)"
is "move_this_out does that without a picker" $'pane.move_to_new_tab\nplace_new_tab' \
  "$(act move_this_out '' | cut -f1)"

# The test opens the tab itself, after the first try to place it.
queued=$(act new_tab '')
is "new_tab has the app open a tab, then place it" $'client.tab.new\nplace_new_tab' \
  "$(cut -f1 <<<"$queued")"
read -r _ last before tries < <(tail -1 <<<"$queued")
place() { act place_new_tab '' last="$last" before="$before" tries="$1"; } # <tries>
is "with no tab yet, placing it is queued again" \
  "place_new_tab"$'\t'"$last"$'\t'"$before"$'\t'"$((tries - 1))" "$(place "$tries")"
says "a tab that never comes is an error" "the app opened no tab" "$(place 1)"
rx run -s work --focus=false --label new --shell none -- cat >/dev/null || fail "no new tab"
is "with the tab there, nothing more is queued" "" "$(place "$tries")"
is "and it is right after this one" $'here titled\nnew\nplain' "$(tabs)"
rx block close -s work plain >/dev/null && rx block close -s work new >/dev/null || fail "no close"
is "from the last tab there is nothing to place" client.tab.new \
  "$(act new_tab '' | cut -f1)"

finish
