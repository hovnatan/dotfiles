#!/usr/bin/env bash
# check.sh runs-on: Linux
#
# claude_tmux_reap_test.sh -- end-to-end checks of the reap of what closed panes
# leave, on a real tmux server and real systemd scopes, with a stub claude. The
# setup it shares with claude_tmux_test.sh, and why it is safe beside live
# sessions, is claude_tmux_lib.sh.
#
#   a pane closes              -> tmux hook -> reap-panes.sh -> its scope stopped
#
# Needs a user systemd manager:
#   XDG_RUNTIME_DIR=/run/user/$(id -u) scripts/tests/claude_tmux_reap_test.sh

# shellcheck source=scripts/tests/claude_tmux_lib.sh
. "$(dirname "$0")/claude_tmux_lib.sh"

# The manager, started as at boot: a server on the real config whose last
# session going (below) leaves the sweep to the next start.
if start_unit && claude_of manager >/dev/null; then pass "the unit brings up the manager"; else
  fail "no claude in session manager after the start"
  exit 1
fi

# --- what a closed pane left ------------------------------------------------

# A process a session detached (setsid, nohup, a tool's background job)
# outlives its pane in that scope; the hooks stop that scope, here for each way
# a pane closes.
t new-session -d -s cl1 sleep 100000
t new-session -d -s cl2 sleep 100000
read -r o1 _ < <(orphan_in cl1)
read -r o2 _ < <(orphan_in cl2)
t kill-session -t =cl1
if [ -n "$o1" ] && gone "$o1"; then pass "closing a session stops what it left in the background (pid $o1)"; else
  fail "pid ${o1:-none} outlived its session cl1 ($(ps -o args= -p "${o1:-0}"))"
fi
alive "${o2:-}" && pass "and leaves another session's (pid $o2) running" \
  || fail "closing cl1 also ended cl2's background job (pid ${o2:-none})"

read -r o pane < <(orphan_in cl2)
kill "$(t display -p -t "$pane" '#{pane_pid}')" # its program exits: pane-exited
gone "${o:-0}" && pass "a pane whose program exits: its orphan (pid $o) stopped" \
  || fail "a pane whose program exited left its orphan (pid ${o:-none}) running"

# A window of two orphan panes: kill-pane closes one (after-kill-pane, the
# window kept), kill-window the other (window-unlinked).
read -r o_a pane_a < <(orphan_in cl2)
w=$(t display -p -t "$pane_a" '#{window_id}')
read -r o_b pane_b < <(orphan_in cl2 "$w")
t kill-pane -t "$pane_b"
gone "${o_b:-0}" && alive "${o_a:-}" \
  && pass "kill-pane: its orphan (pid $o_b) stopped, the other pane's kept" \
  || fail "kill-pane: orphans ${o_b:-none} (should go), ${o_a:-none} (should stay)"
t kill-window -t "$w"
gone "${o_a:-0}" && pass "kill-window: the orphan of the pane it closed (pid $o_a) stopped" \
  || fail "kill-window left its orphan (pid ${o_a:-none}) running"

# Several at once: a reap per window and one for the session, side by side.
t new-session -d -s cl5 sleep 100000
read -r a _ < <(orphan_in cl5)
read -r b _ < <(orphan_in cl5)
read -r c _ < <(orphan_in cl5)
t kill-session -t =cl5
gone "${a:-0}" && gone "${b:-0}" && gone "${c:-0}" && pass "a three-window session closed: all three orphans stopped" \
  || fail "a three-window session closed: left: $(ps -o pid=,args= -p "${a:-0},${b:-0},${c:-0}" | tr '\n' ';')"

# A session started as another closes is not taken for a leftover: tmux moves a
# pane into its scope only a moment after starting it. The new session comes
# 0 to 0.45 s after the close, across the hook's own run.
for i in $(seq 0 15); do
  t new-session -d -s "clr$i" sleep 100000
  t kill-session -t "=clr$i"
  sleep "$(printf '0.%02d' $((i * 3)))"
  t new-session -d -s "cln$i" sleep 100000
done
sleep 3
born=$(t list-sessions -F '#S' | grep -c '^cln')
[ "$born" -eq 16 ] && pass "16 sessions started as another closed all survive its reap" \
  || fail "of 16 sessions started as another closed, $born survive its reap"
for i in $(seq 0 15); do t kill-session -t "=cln$i" 2>/dev/null; done

# A tmux server started from a pane stays in that pane's scope, with sessions
# of its own to lose: the pane closing must not end it.
nest() { tmux -L nested "$@"; }
pane=$(t new-window -d -P -F '#{pane_id}' -t =cl2: \
  "sh -c 'tmux -L nested -f /dev/null new-session -d -s n sleep 100000; exec sleep 100000'")
for _ in $(seq 30); do
  nested=$(nest display -p '#{pid}' 2>/dev/null) && break
  sleep 0.1
done
t kill-pane -t "$pane"
sleep 1.5
[ -n "$nested" ] && kill -0 "$nested" 2>/dev/null && nest has-session -t =n 2>/dev/null \
  && pass "a tmux server started from a closed pane keeps running (pid $nested)" \
  || fail "the nested server ${nested:-none} went with the pane that started it"
nest kill-server

# A server that runs but cannot be reached is not a server gone: its scopes are
# still its own, and the reap stops none of them.
shell_pid=$(t display -p -t =manager:0 '#{pane_pid}')
mv "$SOCKPATH" "$SOCKPATH.away"
reap "$SOCKPATH"
rc=$?
mv "$SOCKPATH.away" "$SOCKPATH"
[ "$rc" -eq 0 ] && kill -0 "$shell_pid" 2>/dev/null && alive "${o2:-}" \
  && pass "a reap with the server unreachable stops nothing" \
  || fail "a reap with the server unreachable: exit $rc, shell $shell_pid, orphan $o2"

# Another socket's leftovers are not this one's, with their server up or gone.
# That server has no hooks, so its orphan stays until the reap of its own socket.
tmux_other() { tmux -L other -f /dev/null "$@"; }
tmux_other new-session -d -s keep sleep 100000
read -r o_other pane < <(orphan_in keep "" tmux_other)
tmux_other kill-pane -t "$pane"
reap "$SOCKPATH"
sleep 0.5
alive "${o_other:-}" && pass "a reap leaves another live server's leftover" \
  || fail "the reap of one socket took another live server's job"
other_pid=$(tmux_other display -p '#{pid}')
tmux_other kill-server
gone "$other_pid" || fail "server $other_pid outlived kill-server by 5 s"
reap "$SOCKPATH"
sleep 0.5
alive "${o_other:-}" && pass "and that server's once it is gone" \
  || fail "the reap of one socket took a dead server's job"
reap "${SOCKPATH%/*}/other"
gone "${o_other:-0}" && pass "the reap of its own socket stops it" \
  || fail "the reap of its own socket left job ${o_other:-none}"

# A hand-started server, without the variable a login gives: the hook finds
# systemd all the same. A login's bus address stays: tmux reaches systemd through
# it to give panes scopes, and a CI runner, which has none of its own, would leave
# this server's panes with no scope for the hook to stop.
hand() {
  env -u XDG_RUNTIME_DIR DBUS_SESSION_BUS_ADDRESS="unix:path=$XDG_RUNTIME_DIR/bus" \
    HOME="$H" tmux -L hand "$@"
}
hand new-session -d -s h1 sleep 100000
hand new-session -d -s h2 sleep 100000
read -r o_h _ < <(orphan_in h1 "" hand)
hand kill-session -t =h1
gone "${o_h:-0}" && pass "a hand-started server's closed session: its orphan (pid $o_h) stopped" \
  || fail "a hand-started server's closed session left job ${o_h:-none}"
hand kill-server

# The last session: the server exits with it (exit-empty) with nothing left to
# run the hook, so the next server's start sweeps. This ends the manager too.
read -r o_last _ < <(orphan_in cl2)
t kill-session -t =manager
t kill-session -t =cl2
sleep 0.5
start_unit
if [ -n "$o2" ] && gone "$o2" && gone "${o_last:-0}"; then pass "the next start sweeps what the last session left"; else
  fail "pids $o2, ${o_last:-none} survived the server and the next start"
fi
claude_of manager >/dev/null && pass "and comes up" || fail "no claude after the sweep's start"

reaped=$(cat "$H"/.dotfiles/.logs/*_tmux_hooks/events.log 2>/dev/null | grep -c 'reaped tmux-spawn-')
[ "$reaped" -ge 2 ] && pass "each reap is logged with what it stopped ($reaped lines)" \
  || fail "reaps logged: $reaped, expected at least 2 (tmux hooks log)"
# A FAILED line is a reap that picked a live pane's scope, or one another took.
failed_reaps=$(grep -h 'FAILED to stop' "$H"/.dotfiles/.logs/*_tmux_hooks/events.log 2>/dev/null)
[ -z "$failed_reaps" ] && pass "no reap failed during the run" || fail "reaps failed: $failed_reaps"

finish
