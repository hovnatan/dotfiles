#!/usr/bin/env bash
#
# tmux_keys_test.sh -- end-to-end checks of the keys and the mouse in panes.
# A window server of its own, started from the whole
# home/.config/tmux/tmux.conf (the window rules are spread over it), with a
# client in a pty typing what a terminal would (tmux_hooks_lib.sh's
# start_windows). Needs tmux, python3 and fzf.
#
#   Shift+Enter as Ghostty sends it   -> CSI 27;2;13~ to a pane that asked
#   under modifyOtherKeys (which tmux    for extended keys (Claude Code
#   asks the terminal for at attach)     does), Enter to any other
#   Ctrl-u, then Ctrl-d, in a plain   -> copy mode half a page up; back at
#   pane                                 the bottom, copy mode gone
#   wheel up, up, down, down          -> copy mode 5 lines up, then 10; back
#                                        at the bottom, copy mode gone
#   click on a window in the bar      -> that window selected
#   Ctrl-click on one                 -> it and the current window swapped
#   prefix K in a pane whose program  -> history and screen both empty (not
#   clears at Ctrl-l                     one screen left in history)
#   prefix / then 123, Enter; q,      -> on line 123 while typing, kept at
#   prefix [, n                          Enter, found again by n
#   in copy mode, g ? 123 and G / 45  -> on 123 and 459 while typing (the
#                                        second from 500, not from where
#                                        the first search started)
#   v, then / 123                     -> the selection kept, up to 123
#   prefix j, then k, in a split      -> the left pane, then the right one
#   prefix z, z; a drag on the border -> zoomed, unzoomed; the left pane 10
#   10 columns left; prefix x, y         columns narrower; the pane closed
#
# Exit 0 = all passed; on failure the work dir is kept and printed.

# shellcheck source=scripts/tests/tmux_hooks_lib.sh
. "$(dirname "$0")/tmux_hooks_lib.sh"

start_windows

# Ctrl-d through a real client, as send-keys skips the key tables. Each pane records
# the bytes it is sent, under a name tmux reports as its command: `claude` on Linux,
# the version on macOS, where Delete (ESC [ 3 ~) replaces Ctrl-d. Anything else keeps it.
# They are copies: macOS reports a link to bash as `bash`.
mkdir "$WORK/named"
for name in claude 2.1.318 agy codex other-program; do cp "$COPY_BASH" "$WORK/named/$name"; done
ctrl_d_reaches() {
  tw new-window -t =w: "'$WORK/named/$1' -c 'stty raw -echo; cat >\"$WORK/ctrl_d_got\"; :'"
  sleep 0.5
  send_keys '\x04'
  od -An -tx1 "$WORK/ctrl_d_got" | tr -d ' '
  tw kill-window
}
for name in claude 2.1.318 agy codex; do
  got=$(ctrl_d_reaches "$name")
  [ "$got" = 1b5b337e ] && pass "Ctrl-d in $name arrives as Delete" || fail "Ctrl-d in $name sent: $got"
done
got=$(ctrl_d_reaches other-program)
[ "$got" = 04 ] && pass "Ctrl-d in any other program stays Ctrl-d" || fail "Ctrl-d in other-program sent: $got"

# Shift+Enter. tmux asks the terminal for modifyOtherKeys at attach (CSI > 4 ; 2 m
# with the extkeys feature on xterm*), and Ghostty then sends Shift+Enter as
# CSI 27;2;13~. A pane that asked for the same (Claude Code does, Ext 2) gets it so,
# and takes it as a newline; with extended-keys off it got a plain CR, which
# submits. A pane that did not ask still gets the CR.
shift_enter_reaches() { # <ask>: the bytes a pane gets, having sent <ask> first
  tw new-window -t =w: "printf '$1'; stty raw -echo; cat >\"$WORK/shift_enter_got\""
  sleep 0.5
  send_keys '\x1b[27;2;13~'
  od -An -tx1 "$WORK/shift_enter_got" | tr -d ' \n'
  tw kill-window
}
# The request comes a few seconds after the attach, which this test starts
# just before: waited for, not looked for once.
until_ok 5 grep -aqF $'\e[>4;2m' "$WORK/screen" && pass "tmux asks the terminal for modifyOtherKeys 2" \
  || fail "tmux never sent the terminal CSI > 4 ; 2 m"
got=$(shift_enter_reaches '\033[>4;2m')
[ "$got" = 1b5b32373b323b31337e ] && pass "Shift+Enter reaches a pane that asked for extended keys as CSI 27;2;13~" \
  || fail "Shift+Enter in a pane that asked for extended keys sent: $got"
got=$(shift_enter_reaches '')
[ "$got" = 0d ] && pass "Shift+Enter reaches any other pane as Enter" || fail "Shift+Enter in a plain pane sent: $got"

# Ctrl-u in a plain pane: copy mode, half a page up, the step Ctrl-u and Ctrl-d take
# inside copy mode. Ctrl-d then lands back on the bottom line, which leaves copy mode.
tw new-window -t =w: "seq 500; exec sleep 100"
sleep 0.5
half=$(($(tw display -p -t =w: '#{pane_height}') / 2))
send_keys '\x15'
got=$(tw display -p -t =w: '#{pane_in_mode} #{scroll_position}')
[ "$got" = "1 $half" ] && pass "Ctrl-u: copy mode, half a page up" || fail "Ctrl-u: mode and position $got, wanted 1 $half"
send_keys '\x04'
got=$(tw display -p -t =w: '#{pane_in_mode}')
[ "$got" = 0 ] && pass "Ctrl-d back to the bottom leaves copy mode" || fail "after Ctrl-d: pane_in_mode $got"

# The wheel, as SGR mouse reports (button 64 up, 65 down, at column 10, row 10): the
# notch that opens copy mode moves 5 lines, the same as a notch inside it.
send_keys '\x1b[<64;10;10M'
got=$(tw display -p -t =w: '#{pane_in_mode} #{scroll_position}')
[ "$got" = "1 5" ] && pass "first wheel notch up: copy mode, 5 lines up" || fail "first wheel notch: mode and position $got, wanted 1 5"
send_keys '\x1b[<64;10;10M'
got=$(tw display -p -t =w: '#{pane_in_mode} #{scroll_position}')
[ "$got" = "1 10" ] && pass "next wheel notch up: 5 lines more" || fail "next wheel notch: mode and position $got, wanted 1 10"
send_keys '\x1b[<65;10;10M'
send_keys '\x1b[<65;10;10M'
got=$(tw display -p -t =w: '#{pane_in_mode}')
[ "$got" = 0 ] && pass "wheel back to the bottom leaves copy mode" || fail "after wheel down: pane_in_mode $got"
tw kill-window

# A click on a window's name in the bar (top row, status-left empty, so column 2 is the
# first window's label), as an SGR press and release. The new window is the current one.
tw new-window -t =w: "exec sleep 100"
sleep 0.5
first=$(tw list-windows -t =w -F '#{window_index}' | head -1)
last=$(tw display -p -t =w: '#{window_index}')
send_keys '\x1b[<0;2;1M'
send_keys '\x1b[<0;2;1m'
got=$(tw display -p -t =w: '#{window_index}')
[ "$first" != "$last" ] && [ "$got" = "$first" ] \
  && pass "a click on a window in the bar selects it" \
  || fail "click on the bar: window $got, wanted $first (was on $last)"

# Ctrl-click (SGR button 16) on that label, from the last window: the two trade numbers.
first_id=$(tw display -p -t "=w:$first" '#{window_id}')
last_id=$(tw display -p -t "=w:$last" '#{window_id}')
tw select-window -t "=w:$last"
send_keys '\x1b[<16;2;1M'
send_keys '\x1b[<16;2;1m'
got="$(tw display -p -t "=w:$first" '#{window_id}') $(tw display -p -t "=w:$last" '#{window_id}')"
[ "$got" = "$last_id $first_id" ] && pass "a Ctrl-click on a window in the bar swaps it with the current one" \
  || fail "Ctrl-click on the bar: windows $first and $last hold $got, wanted $last_id $first_id"
tw kill-window -t "$last_id"

# prefix K: the history and the screen both empty afterwards. The pane's
# program clears its screen at Ctrl-l, as a shell does, and tmux scrolls a
# cleared screen into history (scroll-on-clear): history cleared before the
# Ctrl-l kept one screen of it (10 lines of `seq 50` in an 80x10 pane).
cat >"$WORK/clears_at_ctrl_l" <<'EOF'
#!/usr/bin/env bash
seq 500
stty raw -echo
while IFS= read -rsn1 c; do
  [ "$c" = $'\f' ] && printf '\033[H\033[2J'
done
EOF
chmod +x "$WORK/clears_at_ctrl_l"
tw new-window -t =w: "$WORK/clears_at_ctrl_l"
sleep 0.5
before=$(tw display -p -t =w: '#{history_size}')
send_keys '\x01K'
got="$(tw display -p -t =w: '#{history_size}') '$(tw capture-pane -p -t =w: | tr -d ' \n')'"
[ "$before" -gt 0 ] && [ "$got" = "0 ''" ] && pass "prefix K: history ($before lines) and screen both cleared" \
  || fail "prefix K: history before $before; after it, history and screen: $got"
tw kill-window

# prefix /: incremental search up. Each key typed moves to the nearest match,
# before any Enter: "123" typed -> the cursor on line 123 already; Enter keeps
# it there. Later, after q, prefix [ then n runs that search again.
tw new-window -t =w: "seq 500; exec sleep 100"
sleep 0.5
send_keys '\x01/'
send_keys '123'
a=$(tw display -p -t =w: '#{pane_in_mode} #{copy_cursor_line}')
send_keys '\r'
b=$(tw display -p -t =w: '#{pane_in_mode} #{copy_cursor_line}')
send_keys 'q'
send_keys '\x01['
send_keys 'n'
c=$(tw display -p -t =w: '#{pane_in_mode} #{copy_cursor_line}')
[ "$a|$b|$c" = "1 123|1 123|1 123" ] \
  && pass "prefix /: on line 123 as '123' is typed, kept at Enter, and found again by prefix [, n" \
  || fail "prefix /: mode and cursor line typing '123' '$a', at Enter '$b', prefix [ n '$c'; wanted '1 123' each"

# The same inside copy mode, where ? searches down and / up (vi's swapped):
# from the top (g), ? then "123" is on line 123 before any Enter; from the
# bottom (G), / then "45" is on 459, the nearest match above 500.
send_keys 'g'
send_keys '?'
send_keys '123'
a=$(tw display -p -t =w: '#{copy_cursor_line}')
send_keys '\r'
send_keys 'G'
send_keys '/'
send_keys '45'
b=$(tw display -p -t =w: '#{copy_cursor_line}')
send_keys '\r'
[ "$a|$b" = "123|459" ] && pass "copy mode ? and /: on the match while typing, down and up" \
  || fail "copy mode: ? then 123 on '$a', wanted 123; / then 45 on '$b', wanted 459"

# A selection begun with v and not yet moved is kept by a search, which
# extends it to the match: the search's clear-selection is skipped.
send_keys 'G'
send_keys 'k'
send_keys 'v'
send_keys '/'
send_keys '123'
got=$(tw display -p -t =w: '#{copy_cursor_line} #{selection_present}')
send_keys '\r'
[ "$got" = "123 1" ] && pass "v then /: the selection kept, reaching the match" \
  || fail "v then / 123: cursor line and selection '$got', wanted '123 1'"
tw kill-window

# Panes: in a window split left | right, from the right one, prefix j goes to
# the left pane and k back; prefix z zooms the current pane and back; a drag on the border between them (SGR press, motion with button 1
# held, release; the bar takes row 1) resizes them; prefix x asks, and y
# closes the current pane.
tw new-window -t =w: 'sleep 100'
tw split-window -h -t =w: 'sleep 100'
sleep 0.3
send_keys '\x01j'
got=$(tw display -p -t =w: '#{pane_at_left}#{pane_at_right}')
send_keys '\x01k'
got="$got $(tw display -p -t =w: '#{pane_at_left}#{pane_at_right}')"
[ "$got" = "10 01" ] && pass "prefix j is the left pane, prefix k the right one" \
  || fail "prefix j, then k: at left, at right: $got, wanted 10 01"
send_keys '\x01z'
a=$(tw display -p -t =w: '#{window_zoomed_flag}')
send_keys '\x01z'
b=$(tw display -p -t =w: '#{window_zoomed_flag}')
[ "$a $b" = "1 0" ] && pass "prefix z zooms the pane, and again unzooms" || fail "prefix z, z: zoomed flag $a $b, wanted 1 0"
left_w=$(tw display -p -t =w:.0 '#{pane_width}')
border=$(($(tw display -p -t =w:.0 '#{pane_right}') + 2)) # 0-based right edge -> 1-based border column
send_keys "\\x1b[<0;$border;10M"
send_keys "\\x1b[<32;$((border - 10));10M"
send_keys "\\x1b[<0;$((border - 10));10m"
got=$(tw display -p -t =w:.0 '#{pane_width}')
[ "$got" = "$((left_w - 10))" ] && pass "dragging the pane border 10 columns left: left pane $left_w -> $got wide" \
  || fail "border drag: left pane $left_w -> $got wide, wanted $((left_w - 10))"
send_keys '\x01x'
send_keys 'y'
got=$(tw display -p -t =w: '#{window_panes}')
[ "$got" = 1 ] && pass "prefix x, y: the pane closed" || fail "prefix x, y: $got panes, wanted 1"
tw kill-window

# Prompt jumping (OSC 133): User2 (Cmd-Up) from a two-line prompt skips the
# live prompt's own header line and lands on the previous command's prompt in
# one press; [ and ] step inside copy mode without leaving it; User3 (Cmd-Down)
# back to the live prompt exits copy mode, and at the live prompt sends nothing
# to the pane.
tw new-window -t =w: "printf '\033]133;A\aprompt1\n> cmd1\n'; seq 1 30; printf '\033]133;A\aprompt2\n> cmd2\n'; seq 101 130; printf '\033]133;A\aprompt3\n> '; exec sleep 100"
sleep 0.5
send_keys '\x1b[5;30003~'
got=$(tw display -p -t =w: '#{pane_in_mode} #{copy_cursor_line}')
[ "$got" = "1 prompt2" ] && pass "User2 (Cmd-Up) skips live two-line prompt header to prompt2" \
  || fail "User2 from live prompt: '$got', wanted '1 prompt2'"
send_keys '['
got=$(tw display -p -t =w: '#{pane_in_mode} #{copy_cursor_line}')
[ "$got" = "1 prompt1" ] && pass "copy mode [: previous prompt (prompt1)" \
  || fail "copy mode [: '$got', wanted '1 prompt1'"
send_keys ']'
got=$(tw display -p -t =w: '#{pane_in_mode} #{copy_cursor_line}')
[ "$got" = "1 prompt2" ] && pass "copy mode ]: next prompt (prompt2)" \
  || fail "copy mode ]: '$got', wanted '1 prompt2'"
send_keys ']'
got=$(tw display -p -t =w: '#{pane_in_mode} #{copy_cursor_line}')
[ "$got" = "1 prompt3" ] && pass "copy mode ] to live prompt stays in copy mode" \
  || fail "copy mode ] at live prompt: '$got', wanted '1 prompt3'"
send_keys '\x1b[5;30003~'
send_keys '\x1b[5;30004~'
got=$(tw display -p -t =w: '#{pane_in_mode}')
[ "$got" = 0 ] && pass "User3 (Cmd-Down) back to the live prompt leaves copy mode" \
  || fail "User3 at live prompt: pane_in_mode '$got', wanted 0"
send_keys '\x1b[5;30004~'
got="$(tw display -p -t =w: '#{pane_in_mode}') $(tw capture-pane -p -t =w: | grep -v '^$' | tail -1)"
[ "$got" = "0 >" ] && pass "User3 (Cmd-Down) outside copy mode is swallowed cleanly" \
  || fail "User3 outside copy mode: '$got', wanted '0 >'"
tw kill-window

# Same from a tall prompt with a multi-line command being typed: the jump does
# not depend on how far the cursor is below the live prompt's mark.
tw new-window -t =w: "printf '\033]133;A\atop1\n\nprompt1\n> cmd1\n'; seq 1 30; printf '\033]133;A\atop2\n\nprompt2\n> cmd2\n'; seq 101 130; printf '\033]133;A\atop3\n\nprompt3\n> begin\n  a\n  b\nend'; exec sleep 100"
sleep 0.5
send_keys '\x1b[5;30003~'
got=$(tw display -p -t =w: '#{pane_in_mode} #{copy_cursor_line}')
[ "$got" = "1 top2" ] && pass "User2 (Cmd-Up) skips the live prompt above a multi-line command" \
  || fail "User2 from a multi-line command: '$got', wanted '1 top2'"
send_keys '\x1b[5;30004~'
got=$(tw display -p -t =w: '#{pane_in_mode}')
[ "$got" = 0 ] && pass "User3 (Cmd-Down) back to it leaves copy mode" \
  || fail "User3 at the prompt of a multi-line command: pane_in_mode '$got', wanted 0"
tw kill-window

# While a command runs (133;C) the last prompt is that command's own: User2
# lands on it, and User3 there stays in copy mode.
tw new-window -t =w: "printf '\033]133;A\aprompt1\n> cmd1\n'; seq 1 30; printf '\033]133;A\aprompt2\n> cmd2\n\033]133;C\a'; seq 101 103; exec sleep 100"
sleep 0.5
send_keys '\x1b[5;30003~'
got=$(tw display -p -t =w: '#{pane_in_mode} #{copy_cursor_line}')
[ "$got" = "1 prompt2" ] && pass "User2 (Cmd-Up) while a command runs: its own prompt" \
  || fail "User2 while a command runs: '$got', wanted '1 prompt2'"
send_keys '\x1b[5;30004~'
got=$(tw display -p -t =w: '#{pane_in_mode} #{copy_cursor_line}')
[ "$got" = "1 prompt2" ] && pass "User3 (Cmd-Down) there stays in copy mode" \
  || fail "User3 while a command runs: '$got', wanted '1 prompt2'"
tw kill-window

log_stamped

finish
