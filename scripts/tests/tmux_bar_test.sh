#!/usr/bin/env bash
#
# tmux_bar_test.sh -- end-to-end checks of the bar, the titles, the window
# names and the window keys.
# A window server of its own, started from the whole
# home/.config/tmux/tmux.conf (the window rules are spread over it), with a
# client in a pty typing what a terminal would (tmux_hooks_lib.sh's
# start_windows). Needs tmux, python3 and fzf.
#
#   one window, two windows           -> the bar on, on top, "(box) [<session>] |
#                                        cpu N% mem N% | <date time zone>"
#                                        ("box" is the machine's name, from
#                                        its file in the throwaway HOME)
#                                        on the right (a stub
#                                        tmux-mem-cpu-load in the throwaway
#                                        HOME); closing a middle window
#                                        renumbers the rest
#   a machine name of two words, the  -> the line stops with the reason,
#   config's naming line run again       the bar has "[<session>]" alone
#   a session of a 40-column name     -> the title cut to 32 columns (an
#                                        80-column client) and "...", the
#                                        clock still drawn
#   status-stats.sh                   -> no tool, or output of another
#                                        form: the reason, exit 1
#   panes setting titles; one that    -> each window named after its
#   sets none                            pane's title, glyph and all, and
#                                        renamed when it changes; the
#                                        titleless one after its program
#   prefix c C n p l w s S C-s 0-9,   -> bound; c new window, C new
#   User0/1                              session, l last window, s the
#                                        session picker
#   prefix s, Enter; then "solo",     -> fzf in a popup (session-pick.sh),
#   Enter; then Up, Enter; then Esc      its own session the first row and
#                                        the second, solo, used last, the
#                                        one it opens on; solo again, by
#                                        name, though a newer session is the
#                                        second row; its own row, staying;
#                                        the client left where it is
#   a second client on a session      -> the picker's last row, "(attached)"
#   Cmd-K Cmd-K Cmd-J (\e[5;30002~,   -> windows 1, 2, 1, nothing typed into
#   \e[5;30001~ as Ghostty sends them)   the pane; in a one-window session
#                                        nothing moves and nothing is shown
#   prefix L, L after w -> solo -> w  -> solo, then w
#   prefix c from window 0 of 3       -> new window at 1, the rest move up
#   prefix S                          -> bar off for that session only, kept
#                                        off while windows come and go;
#                                        prefix S -> back on
#
# Exit 0 = all passed; on failure the work dir is kept and printed.

# shellcheck source=scripts/tests/tmux_hooks_lib.sh
. "$(dirname "$0")/tmux_hooks_lib.sh"

out=$(stats)
rc=$?
[ "$rc" = 0 ] && [ "$out" = "cpu  8%  mem 74%" ] && pass "status-stats.sh labels the tool's numbers: '$out'" \
  || fail "status-stats.sh: rc=$rc '$out'"
touch "$WORK/stats_odd"
out=$(stats)
rc=$?
rm -f "$WORK/stats_odd"
[ "$rc" = 1 ] && grep -qF "printed '1.2 GB', not" <<<"$out" && pass "status-stats.sh refuses output of another form: '$out'" \
  || fail "status-stats.sh on odd output: rc=$rc '$out'"
out=$(env -i HOME="$WORK/nohome" PATH=/usr/bin:/bin "$H/.dotfiles/home/.config/tmux/status-stats.sh" 2>&1)
rc=$?
[ "$rc" = 1 ] && grep -qF "no $WORK/nohome/.nix-profile/bin/tmux-mem-cpu-load" <<<"$out" \
  && pass "status-stats.sh without the tool says so: '$out'" || fail "status-stats.sh without the tool: rc=$rc '$out'"
start_windows
[ "$(status_of w)" = on ] && [ "$(status_of solo)" = on ] && [ "$(tw show -gv status-position)" = top ] \
  && pass "a session of one window has the bar, on top" \
  || fail "one window: status w=$(status_of w) solo=$(status_of solo), position $(tw show -gv status-position), right '$(tw show -gv status-right)'"

# What the client draws on the right: the stub's numbers labelled and
# rounded, then the server's date, time and zone, groups three spaces apart. The numbers are a #() job, so the
# first draw has the date alone (the job still running): wait for a later one.
# The minute by pattern: it may turn between this line and the draw.
stats_clock="cpu  8%  mem 74%   $(tw display -p '%d %b') [0-9]{2}:[0-9]{2} $(tw display -p '%Z')"
want="\(box\) \[w\]   $stats_clock"
until_ok 5 grep -aqE "$want" "$WORK/screen" \
  && pass "the bar draws '$(grep -aoE "$want" "$WORK/screen" | tail -1)' on the right, the machine's name first" \
  || fail "the bar never drew '$want'; screen: $(tr -c '[:print:]' ' ' <"$WORK/screen" | grep -o '[a-z]* [0-9.]*% [^E]*' | tail -2)"
title() { tw display -p -t =w: '#{T:set-titles-string}'; }
[ "$(title)" = "[w]" ] && pass "the terminal's title is '$(title)'" || fail "the terminal's title is '$(title)', not '[w]'"
bar_title() { tw display -p -t =w: '#{T:@bar_title}'; }

# The config's naming line, run again as a reload runs it: a name the script
# refuses stops the line with the script's reason, and on a server that has
# no name yet (the option unset, as at its start) the bar has the session
# alone. The name put right, the same line brings the lead back.
grep -E "^run-shell -E 'name=.*machine_name\.sh" "$REPO/home/.config/tmux/status.conf" >"$WORK/name.conf"
[ "$(wc -l <"$WORK/name.conf" | tr -d ' ')" = 1 ] || fail "status.conf has no one line that names the machine"
tw set -gu @machine
echo "two words" >"$NAME_FILE"
out=$(tw source-file "$WORK/name.conf" 2>&1)
rc=$?
[ "$rc" -ne 0 ] && [[ "$out" == *"$NAME_FILE holds 'two words'"* ]] && [ "$(bar_title)" = "[w]" ] \
  && pass "a machine name of two words stops the naming line and says why; the bar has '[w]'" \
  || fail "a machine name of two words: exit $rc, the bar has '$(bar_title)', output: $out"
echo box >"$NAME_FILE"
out=$(tw source-file "$WORK/name.conf" 2>&1) && [ "$(bar_title)" = "(box) [w]" ] \
  && pass "the name put right, the naming line leads the bar's title with it again" \
  || fail "after the name was put right: the bar has '$(bar_title)', output: $out"

# A long session name gives way, not the clock: tmux trims status-right from
# its end, so a name left whole would cut the date off instead. The 32
# columns (this client's 80 less 48; 48 on a wide one) hold the "(box) ["
# lead and 25 of the 40 n's.
long=$(printf 'n%.0s' {1..40})
tw new-session -d -s "$long" 'sleep 300'
tw switch-client -t "=$long"
want="\(box\) \[$(printf 'n%.0s' {1..25})\.\.\.   $stats_clock"
until_ok 5 grep -aqE "$want" "$WORK/screen" \
  && pass "a long session name is cut, the clock kept: '$(grep -aoE "$want" "$WORK/screen" | tail -1)'" \
  || fail "the bar never drew '$want'; screen: $(tr -c '[:print:]' ' ' <"$WORK/screen" | grep -o '[a-z]* [0-9.]*% [^E]*' | tail -2)"
tw switch-client -t =w
tw kill-session -t "=$long"

tw new-window -d -t =w: 'sleep 300'
sleep 0.3
[ "$(status_of w)" = on ] && [ "$(status_of solo)" = on ] \
  && pass "a second window keeps the bar" || fail "two windows: w=$(status_of w) solo=$(status_of solo)"
tw new-window -d -t =w: 'sleep 300'
tw kill-window -t =w:1
sleep 0.3
[ "$(tw list-windows -t =w: -F '#I' | tr '\n' ' ')" = "0 1 " ] && [ "$(status_of w)" = on ] \
  && pass "closing a middle window renumbers the rest (0 1), the bar stays" \
  || fail "after closing window 1: windows $(tw list-windows -t =w: -F '#I' | tr '\n' ' '), status $(status_of w)"
tw kill-window -t =w:1
sleep 0.3
[ "$(status_of w)" = on ] && pass "back to one window, the bar stays" || fail "back to one: status $(status_of w)"

# Window names: each window takes its pane's title as the program reports
# it. Stand-ins: a pane setting a title as Claude Code does (glyph first),
# one setting nvim's and then fish's (the change must rename the window),
# and one that sets none (tmux's initial title, the host name, so the
# window is named after the program). tmux re-checks a name only after the
# pane prints, so the titleless one is a copy of bash named "notitle" that
# keeps printing with builtins: no child, the pane's command stays notitle.
# A copy of the real file: macOS kills a copied wrapper or system binary.
mkdir -p "$WORK/cc"
cp "$COPY_BASH" "$WORK/cc/notitle"
# title_then <title> <command...>: set the pane title, then run the command.
# The glyph as UTF-8 bytes: this file stays ASCII.
cat >"$WORK/cc/title_then" <<'EOF'
#!/bin/sh
printf '\033]2;%s\033\\' "$1"
shift
exec "$@"
EOF
chmod +x "$WORK/cc/title_then"
cc_title=$'\342\234\263'" vm/backend/fix-ci"
tw new-session -d -s cc "$WORK/cc/title_then '$cc_title' sleep 300"
tw new-window -d -t =cc: "$WORK/cc/title_then 'nvim: init.lua' sh -c 'sleep 1; exec $WORK/cc/title_then fish:~/x sleep 300'"
tw new-window -d -t =cc: "$WORK/cc/notitle -c 'while :; do echo .; read -r -t 0.3; done'"
# -u: the client tw starts has no locale (env -i), and without it tmux
# prints the glyph as "_"
names() { tw -u list-windows -t =cc: -F '#{window_name}' | paste -sd '|' -; }
names_are() { [ "$(names)" = "$1" ]; }
wait_names() { until_ok 4 names_are "$1"; }
wait_names "$cc_title|nvim: init.lua|notitle" \
  && pass "windows are named after their pane's title as reported (glyph kept), a titleless one after its program" \
  || fail "window names: '$(names)', titles $(tw list-panes -s -t =cc: -F '#{pane_title}' | paste -sd '|' -)"
wait_names "$cc_title|fish:~/x|notitle" && pass "a new title renames the window" \
  || fail "after window 1's title changed: '$(names)'"
tw kill-session -t =cc

# what_key <table> <key>: the command that key runs, nothing when unbound.
# From the whole table: `list-keys -T <table> <key>` prints nothing and
# exits 0 for a bound and an unbound key alike (tmux 3.7c), so it cannot
# tell them apart.
what_key() {
  tw list-keys -T "$1" | awk -v k="$2" '{
    i = ($2 == "-r") ? 3 : 2 # "bind-key [-r] -T <table> <key> <command>"
    if ($1 == "bind-key" && $i == "-T" && $(i + 2) == k) {
      sub(/^bind-key +(-r +)?-T +[^ ]+ +[^ ]+ +/, ""); print; exit
    }
  }'
}
missing=""
for k in c C n p l w s S C-s 0 1 2 3 4 5 6 7 8 9; do
  [ -n "$(what_key prefix "$k")" ] || missing+=" prefix-$k"
done
for k in User0 User1; do
  [ -n "$(what_key root "$k")" ] || missing+=" $k"
done
[ -z "$missing" ] && pass "window bindings: prefix c C n p l w s S C-s 0-9, User0 User1" || fail "unbound:$missing"
[ -z "$(what_key prefix t)" ] || fail "what_key reads prefix t, which the config leaves unbound, as bound: '$(what_key prefix t)'"
[[ "$(what_key prefix c)" == "new-window -a -c "* ]] && [[ "$(what_key prefix C)" == *"new-session -s "* ]] \
  && [ "$(what_key prefix l)" = last-window ] \
  && [ "$(what_key prefix s)" = "run-shell \"$H/.dotfiles/home/.config/tmux/session-pick.sh #{q:socket_path} #{q:client_name} #{q:session_id}\"" ] \
  && pass "prefix c: new window, C: new session, l: last window, s: session picker" \
  || fail "prefix c '$(what_key prefix c)', C '$(what_key prefix C)', l '$(what_key prefix l)', s '$(what_key prefix s)'"

# Cmd-J / Cmd-K, as Ghostty sends them. In a one-window session
# nothing moves, and tmux draws no "No next window" (an unguarded
# next-window does, on the client's screen, not in show-messages).
send_keys '\x1b[5;30002~'
send_keys '\x1b[5;30001~'
[ "$(current w)" = 0 ] && ! grep -aq 'No \(next\|previous\) window' "$WORK/screen" \
  && pass "Cmd-J/K in a one-window session: nothing moves, no message" \
  || fail "one window: current $(current w), screen: $(grep -ao 'No [a-z]* window' "$WORK/screen" | head -2)"
tw new-window -d -t =w: 'sleep 300'
tw new-window -d -t =w: 'sleep 300'
sleep 0.3
send_keys '\x1b[5;30002~'
a=$(current w)
send_keys '\x1b[5;30002~'
b=$(current w)
send_keys '\x1b[5;30001~'
c=$(current w)
[ "$a $b $c" = "1 2 1" ] && pass "Cmd-K, Cmd-K, Cmd-J: window 1, 2, 1" || fail "Cmd-K, Cmd-K, Cmd-J landed on $a $b $c"
pane_text=$(tw capture-pane -p -t =w:1)
[ -z "$(tr -d ' \n' <<<"$pane_text")" ] && pass "and nothing leaks into the pane" || fail "pane shows: $pane_text"

# prefix S hides the bar for its session only, and it stays hidden while
# windows come and go; prefix S again brings it back.
send_keys '\x01S'
[ "$(status_of w)" = off ] && [ "$(status_of solo)" = on ] \
  && pass "prefix S hides the bar at once, in that session only" || fail "after prefix S: status w=$(status_of w) solo=$(status_of solo)"
tw new-window -d -t =w: 'sleep 300'
tw kill-window -t =w:3
tw kill-window -t =w:2
sleep 0.3
[ "$(status_of w)" = off ] && pass "hidden, adding and closing windows leaves it off" || fail "hidden, after window changes: status $(status_of w)"
send_keys '\x01S'
[ "$(status_of w)" = on ] && pass "prefix S again: the bar is back (2 windows)" || fail "after prefix S again: status $(status_of w)"

# prefix L flips the client back to the session it showed before, and again.
tw switch-client -c "$wname" -t =solo
tw switch-client -c "$wname" -t =w
send_keys '\x01L'
a=$(tw display -p -c "$wname" '#{client_session}')
send_keys '\x01L'
b=$(tw display -p -c "$wname" '#{client_session}')
[ "$a $b" = "solo w" ] && pass "prefix L, L: sessions solo, w" || fail "prefix L, L: sessions $a $b, wanted solo w"

# prefix s: the picker's first row is the client's own session, w, and it
# opens on the second, the session used last, solo, so Enter alone goes
# there. Typed letters narrow the rows: "solo" picks solo though pk, made a
# second later, is now the second row. Up is w's own row: the client stays.
# Esc picks nothing.
solo_at="solo:$(current solo)"
[[ "$(picker_rows | head -1)" == "$(sid w):"$'\t'"w "*" ago  (current)" ]] \
  && pass "the session picker's first row is the client's own session, marked (current)" \
  || fail "the session picker's rows are: $(picker_rows | cat -v)"
pick '\r'
picked "-> $solo_at" "$solo_at" "prefix s, Enter: the second row, the session used last, solo"
tw switch-client -c "$wname" -t =w
sleep 1.1
tw new-session -d -s pk 'sleep 300'
[ "$(picker_rows | sed -n 2p | cut -f1)" = "$(sid pk):" ] || fail "pk, just made, is not the picker's second row: $(picker_rows | cat -v)"
pick 'solo' '\r'
picked "-> $solo_at" "$solo_at" "prefix s, 'solo', Enter: solo, not the row it opens on"
tw switch-client -c "$wname" -t =w
w_at="w:$(current w)"
pick '\x1b[A' '\r'
picked "-> $w_at" "$w_at" "prefix s, Up, Enter: its own row, the client stays where it is"
pick '\x1b'
picked "closed, nothing picked" "w:$(current w)" "prefix s, Esc: the client stays where it is"
tw kill-session -t =pk

# prefix c from window 0 of three: the new window takes number 1, the old 1 moves to
# 2. The panes need no shell, so the new one runs sleep in place of the config's fish.
tw set-option -g default-command 'sleep 300'
tw select-window -t =w:0
was_1=$(tw display -p -t =w:1 '#{window_id}')
send_keys '\x01c'
got="$(current w) $(tw display -p -t =w:2 '#{window_id}')"
[ "$got" = "1 $was_1" ] && pass "prefix c opens the new window next to the current one" \
  || fail "prefix c: current window and window 2 are $got, wanted 1 $was_1"

log_stamped

finish
