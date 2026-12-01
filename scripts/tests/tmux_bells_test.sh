#!/usr/bin/env bash
#
# tmux_bells_test.sh -- end-to-end checks of bells: where they are marked,
# how they are logged, and prefix C-s.
# A window server of its own, started from the whole
# home/.config/tmux/tmux.conf (the window rules are spread over it), with a
# client in a pty typing what a terminal would (tmux_hooks_lib.sh's
# start_windows). Needs tmux, python3 and fzf.
#
#   a bell in a window out of view    -> its label on a yellow background
#   a bell in solo (no client)        -> a yellow " solo:N! " first on the
#                                        right of w's bar, a log line, and
#                                        no message over the bar; solo the
#                                        session picker's second row, with
#                                        the label, and prefix s, Enter goes
#                                        to the window that rang; none on
#                                        solo itself; gone once shown. The
#                                        bell in w (its client focused)
#                                        logs "watched"
#   a bell in the window bg's client  -> " bg:0! " on w's bar by @bell
#   shows, its terminal unfocused        (tmux keeps no alert); gone at its
#                                        focus-in
#   the same, bg's client focused but -> unwatched, marked; a key typed in
#   idle past TMUX_WATCHED_STALE_SECONDS bg hides the marker, no focus-in
#   bells in w (out of view), q2, q1, -> prefix C-s from w: w's window, q2,
#   a second apart                       q1, each at the window that rang;
#                                        then, no bell left, back to q2 and
#                                        to q1 (used last, no client on
#                                        them); a session with no bell
#                                        time first
#   prefix C-s with no bell, the one  -> the client goes there
#   other session never attached to
#   prefix C-s with no bell, no other -> the client stays; no message is
#   session                              drawn for either
#
# Exit 0 = all passed; on failure the work dir is kept and printed.

# shellcheck source=scripts/tests/tmux_hooks_lib.sh
. "$(dirname "$0")/tmux_hooks_lib.sh"

start_windows

# A bell in a window out of view: its label is drawn on a yellow background (#d79921, as
# the RGB parameters the client is sent).
tw new-window -d -t =w: "printf '\\a'; exec sleep 100"
sleep 0.5
grep -aq '48;2;215;153;33' "$WORK/screen" && pass "a bell paints its window's label yellow in the bar" \
  || fail "no yellow background drawn; flags: $(tw list-windows -t =w -F '#{window_index}:#{window_bell_flag}' | tr '\n' ' ')"

# A bell in solo, which no client is attached to (bell-elsewhere.sh): the
# bar of the client on w gets a yellow marker and the log a line. The
# window's name holds "#S" (-n expands formats, hence ##S), which the log
# has as typed: the hook's run-shell line expands formats once, not twice.
ring=$(tw new-window -d -P -F '#{window_index}' -t =solo: -n 'ring ##S' "printf '\\a'; exec sleep 100")
[ "$(tw display -p -t "=solo:$ring" '#{window_name}')" = 'ring #S' ] \
  || fail "the ringing window is named '$(tw display -p -t "=solo:$ring" '#{window_name}')', not 'ring #S'"
wait_for " bell session=solo window=$ring \(ring #S\): unwatched \(no client attached\), marked$" \
  && pass "a bell in a session with no client is logged as unwatched and marked" \
  || fail "no bell line for solo:$ring: $(hooks_log | tail -3)"
# The marker is the whole notice: no message is put over w's bar (one "bell:
# solo:N <name>" for 5 s, until 2026-11-19). The log line above is the
# script's last act, so a message would have been sent by now; the wait is
# for the client to draw the marker, after which a message would be drawn too.
until_ok 5 grep -aqF " solo:$ring! " "$WORK/screen" && ! grep -aqF "bell: solo:" "$WORK/screen" \
  && pass "w's client draws the marker ' solo:$ring! ' and no 'bell: solo:...' message" \
  || fail "w's client drew: marker $(grep -acF " solo:$ring! " "$WORK/screen") time(s), message '$(grep -aoF "bell: solo:$ring ring #S" "$WORK/screen" | head -1)'"
# @bell_marker as tmux expands it for that client: the marker in the bell
# yellow, and it first in status-right, before the session's name.
# list-clients, not display -p -c: display uses -c's client for formats only
# when it is on the target session, by default the latest active client's,
# so with a second client in bg it expanded bg's bar (#{client_session} bg).
left() { tw list-clients -f "#{==:#{client_name},$wname}" -F '#{E:@bell_marker}'; }
no_marker() { [ -z "$(left)" ]; }
right() { tw list-clients -f "#{==:#{client_name},$wname}" -F '#{E:status-right}'; }
want="#[fg=#282828,bg=#d79921] solo:$ring! #[default] "
[ "$(left)" = "$want" ] && pass "w's bell marker marks solo: '$(left)'" \
  || fail "w's bell marker is '$(left)', wanted '$want'"
row=$(picker_rows | sed -n 2p)
[[ $row == "$(sid solo):$ring"$'\t'"solo "*$'\033[38;2;40;40;40;48;2;215;153;33m'" $ring! "$'\033[0m'" "* ]] \
  && pass "the session picker's second row is solo, at the window that rang, labelled in the bar's bell colours" \
  || fail "the session picker's second row is '$(cat -v <<<"$row")'"
# w's own row holds the bell of its window out of view, from the step above.
w_rang=$(tw list-windows -t =w -f '#{window_bell_flag}' -F '#{window_index}')
[[ "$(picker_rows | head -1)" == "$(sid w):$w_rang"$'\t'"w "*" $w_rang! "*" ago  (current)" ]] \
  && pass "the client's own row is at its window out of view that rang, labelled" \
  || fail "w's window $w_rang rang; the session picker's rows are: $(picker_rows | cat -v)"
case $(right) in
  "${want} (box) [w]   "*) pass "the marker opens status-right, before ' (box) [w]'" ;;
  *) fail "status-right on w is '$(right)', wanted it to start '${want} (box) [w]   '" ;;
esac
# The bell rang in w as well (the step above), whose client has focus (tmux
# counts a client focused from its attach until its terminal says otherwise)
# and typed a moment ago: watched, logged with that evidence, nothing marked.
w_bell=$(hooks_log | grep ' bell session=w ')
grep -qE ": watched \(${wname#/dev/} focused, input [0-9]+s ago\)$" <<<"$w_bell" \
  && pass "a bell in a session whose client has focus and fresh input is logged as watched: '${w_bell#* }'" \
  || fail "the bell in w, its client focused, logged '$w_bell'"
# On solo itself solo's marker is left out (its window label shows the
# bell), while w's, from the bell in w above, now shows; shown, the window's
# alert clears, and w's marker is empty again.
tw switch-client -c "$wname" -t =solo
case $(left) in *" solo:"*) false ;; *" w:"*) true ;; *) false ;; esac \
  && [ -n "$(tw display -p -t =solo: '#{session_alerts}')" ] \
  && pass "a client on solo marks w's bell, not solo's own: '$(left)'" \
  || fail "on solo: bell marker '$(left)', solo's alerts '$(tw display -p -t =solo: '#{session_alerts}')'"
tw switch-client -c "$wname" -t =w
pick '\r'
picked "-> solo:$ring" "solo:$ring" "prefix s, Enter: the second row, the session holding a bell, at the window that rang"
tw switch-client -c "$wname" -t =w
# The switch's set-option -qu @bell waits behind client-session-changed[0],
# focus-out-unattached.sh, which runs without -b: the marker clears a moment
# after the switch returns, not at once.
until_ok 5 no_marker && pass "once the window was shown, the marker is gone" \
  || fail "after showing solo:$ring: bell marker '$(left)'"
tw kill-window -t "=solo:$ring"

# A bell in a window with an empty name (a pane title Claude Code cleared,
# under automatic-rename): #{q:} of an empty value expands to nothing, not
# '', and the hook once passed the script 4 arguments: "returned 2". Then
# @bell is unset by hand, as no client looks at solo to clear it.
ring=$(tw new-window -d -P -F '#{window_index}' -t =solo: -n '' "printf '\\a'; exec sleep 100")
wait_for " bell session=solo window=$ring \(\): unwatched \(no client attached\), marked$" \
  && pass "a bell in a window with an empty name is logged and marked" \
  || fail "no bell line for solo:$ring, named '': $(hooks_log | tail -3); messages: $(tw show-messages | tail -3)"
tw kill-window -t "=solo:$ring"
tw set-option -u -t =solo: @bell
tw set-option -u -t =solo: @bell_at

# A bell in the window an unfocused client shows: a second terminal on
# session bg, its tab in the background (focus out). tmux keeps no alert of a
# bell in a shown window, so the marker is @bell's; the client's focus-in
# clears it. Each line written to $WORK/bgkeys is sent as the bytes it spells.
tw new-session -d -s bg 'sleep 300'
mkfifo "$WORK/bgkeys"
python3 "$PTY_CLIENT" "$TMUX_BIN" "$WSOCK" "$H" bg --keys "$WORK/bgkeys" &
bgclient=$!
until_ok 5 attached tw bg || fail "no client attached to bg"
bgname=$(tw list-clients -t =bg -F '#{client_name}')
[[ "$(picker_rows | tail -1)" == "$(sid bg):"$'\t'"bg "*" ago  (attached)" ]] \
  && pass "a session another client is on is the picker's last row, marked (attached)" \
  || fail "with a client on bg, just made, the picker's rows are: $(picker_rows | cat -v)"
bg_flags() { tw list-clients -t =bg -F '#{client_flags}'; }
bg_unfocused() { case ,$(bg_flags), in *,focused,*) return 1 ;; esac }
printf '%s\n' '\x1b[O' >"$WORK/bgkeys"
until_ok 5 bg_unfocused
tw respawn-pane -k -t =bg: "printf '\\a'; exec sleep 100"
wait_for " bell session=bg window=0 \([^)]*\): unwatched \(${bgname#/dev/} not focused, input [0-9]+s ago\), marked$" \
  && pass "a bell where bg's unfocused client looks is logged as unwatched and marked" \
  || fail "no bell line for bg:0 (bg's client flags: $(bg_flags)): $(hooks_log | tail -3)"
want="#[fg=#282828,bg=#d79921] bg:0! #[default] "
[ "$(left)" = "$want" ] && [ -z "$(tw display -p -t =bg: '#{session_alerts}')" ] \
  && pass "w's bell marker marks bg by @bell, tmux holding no alert: '$(left)'" \
  || fail "w's bell marker is '$(left)', wanted '$want'; bg's alerts '$(tw display -p -t =bg: '#{session_alerts}')', @bell '$(tw show -t =bg: -qv @bell)'; clients: $(tw list-clients -F '#{client_name} on #{client_session}' | paste -sd ' ' -); sessions: $(tw list-sessions -F '#{session_name}=#{session_id}@bell[#{@bell}]alerts[#{session_alerts}]' | paste -sd ' ' -)"
printf '%s\n' '\x1b[I' >"$WORK/bgkeys"
until_ok 5 no_marker && [ -z "$(tw show -t =bg: -qv @bell)" ] \
  && pass "bg's client focused again: the marker is gone" \
  || fail "after bg's focus-in: w's bell marker '$(left)', bg's @bell '$(tw show -t =bg: -qv @bell)'"

# Focus gone stale (scripts/tmux_watched.sh's rule): bg's client
# still says focused, as a locked Mac's terminal does, but has had no input for longer than
# TMUX_WATCHED_STALE_SECONDS (1 s here, from the server's environment, which run-shell
# passes on): unwatched. Then a key typed there, its focus flag unchanged as
# when a terminal's focus reports stopped, so no focus-in clears @bell: the
# marker hides by the input alone (@bell_at older than #{session_activity}).
tw set-environment -g TMUX_WATCHED_STALE_SECONDS 1
sleep 2
tw respawn-pane -k -t =bg: "printf '\\a'; exec sleep 100"
wait_for " bell session=bg window=0 \([^)]*\): unwatched \(${bgname#/dev/} focused, input [0-9]+s ago\), marked$" \
  && pass "a focused client with no input past TMUX_WATCHED_STALE_SECONDS leaves its session unwatched" \
  || fail "no stale-focus bell line for bg (bg's client flags: $(bg_flags)): $(hooks_log | tail -3)"
[ "$(left)" = "$want" ] && pass "and w's bell marker marks bg: '$(left)'" \
  || fail "after the stale-focus bell: w's bell marker '$(left)', wanted '$want'"
sleep 1.1 # input in a later second than @bell_at: the compare is by the second
printf '%s\n' 'x' >"$WORK/bgkeys"
until_ok 5 no_marker && [ "$(tw show -t =bg: -qv @bell)" = '0!' ] \
  && pass "a key typed in bg hides the marker, @bell still set (no focus-in came)" \
  || fail "after a key in bg: w's bell marker '$(left)', bg's @bell '$(tw show -t =bg: -qv @bell)'"
tw set-environment -gu TMUX_WATCHED_STALE_SECONDS
kill "$bgclient"
wait "$bgclient" 2>/dev/null
bgclient=
tw kill-session -t =bg

# prefix C-s (bell-next.sh). Three bells a second apart (the times are by
# the second): in w, the client's own session, in a window out of view
# ("watched", so held by tmux's alert alone), then in q2, then in q1. The
# order is by time, not by name (q1 lists first). w's earlier alerts are
# shown first, so w holds this bell alone.
wcur=$(current w)
for i in $(tw list-windows -t =w -f '#{window_bell_flag}' -F '#{window_index}'); do
  tw select-window -t "=w:$i"
done
tw select-window -t "=w:$wcur"
tw new-session -d -s q1 'sleep 300'
tw new-session -d -s q2 'sleep 300'
# ring_in <session> <window name> <the log line's verdict>: a new window out
# of view rings, and its index is in $rang once the hook has logged it
ring_in() {
  rang=$(tw new-window -d -P -F '#{window_index}' -t "=$1:" -n "$2" "printf '\\a'; exec sleep 100")
  wait_for " bell session=$1 window=$rang \($2\): $3" || fail "no bell line for $1:$rang ($2): $(hooks_log | tail -3)"
}
unwatched='unwatched .*, marked$'
held() { tw list-sessions -F '#{session_name}=#{E:@bell_held}' | paste -sd ' ' -; }
ring_in w next-w 'watched '
rw=$rang
sleep 1.1
ring_in q2 next-q2 "$unwatched"
r2=$rang
sleep 1.1
ring_in q1 next-q1 "$unwatched"
r1=$rang
[ "$(held)" = "q1=$r1! q2=$r2! solo= w=$rw!" ] || fail "before prefix C-s the sessions hold '$(held)', wanted 'q1=$r1! q2=$r2! solo= w=$rw!'"
# The picker lists the same order below its own session, w: the bells by
# when they rang, then the rest.
want="$(sid w):$rw $(sid q2):$r2 $(sid q1):$r1 $(sid solo):"
got=$(picker_rows | cut -f1 | paste -sd ' ' -)
[ "$got" = "$want" ] && pass "the session picker's rows: w, q2 and q1 by their bells' times, then solo" \
  || fail "the session picker's rows are '$got', wanted '$want'"
# next_bell <where the client lands> <the log line's end>: press prefix C-s
next_bell() {
  send_keys '\x01\x13'
  wait_for " bell-next ${wname#/dev/}: $2\$" && [ "$(where)" = "$1" ] \
    && pass "prefix C-s: $1 ($2)" \
    || fail "prefix C-s: the client is on $(where), wanted $1; log: $(hooks_log | grep ' bell-next ' | tail -2); held: $(held)"
}
next_bell "w:$rw" "-> w:$rw \(rang [0-9]+s ago, 3 held\)"
next_bell "q2:$r2" "-> q2:$r2 \(rang [0-9]+s ago, 2 held\)"
# q2 is used a second after w, for the way back below.
sleep 1.1
next_bell "q1:$r1" "-> q1:$r1 \(rang [0-9]+s ago, 1 held\)"
next_bell "q2:$r2" "no bell held, -> q2 \(used [0-9]+s ago\)"
next_bell "q1:$r1" "no bell held, -> q1 \(used [0-9]+s ago\)"
# A session that holds a bell with no time (its hook not yet done) goes
# first, though solo rings after q2 here.
ring_in q2 next-q2b "$unwatched"
r2=$rang
ring_in solo next-solo "$unwatched"
rs=$rang
tw set-option -u -t =solo: @bell_at
next_bell "solo:$rs" "-> solo:$rs \(rang at a time not recorded, 2 held\)"
next_bell "q2:$r2" "-> q2:$r2 \(rang [0-9]+s ago, 1 held\)"
tw switch-client -c "$wname" -t =w
tw kill-window -t "=w:$rw"
tw select-window -t "=w:$wcur"
tw kill-session -t =q1
tw kill-session -t =q2
# A session never attached to is one to go to as well: a new solo, the one
# other session. With it gone there is nowhere to go.
tw kill-session -t =solo
tw new-session -d -s solo 'sleep 300'
next_bell "solo:0" "no bell held, -> solo \(used [0-9]+s ago\)"
tw switch-client -c "$wname" -t =w
tw kill-session -t =solo
next_bell "w:$wcur" "no bell held, and no detached session to go to"
grep -aqF "no bell held" "$WORK/screen" && fail "a 'no bell held' message was drawn for the client" \
  || pass "with no bell held, no message is drawn: the log has it"

log_stamped

finish
