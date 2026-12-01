#!/usr/bin/env bash
# check.sh runs-on: Linux
#
# claude_tmux_test.sh -- end-to-end checks of the manager's boot start, on a
# real tmux server and real systemd scopes, with a stub claude; the reap of
# what closed panes leave is claude_tmux_reap_test.sh's. The setup both share,
# and why it is safe beside live sessions, is claude_tmux_lib.sh.
#
#   the unit's ExecStart line  -> claude_manager_start.sh -> "manager", window 0
#
# Needs a user systemd manager:
#   XDG_RUNTIME_DIR=/run/user/$(id -u) scripts/tests/claude_tmux_test.sh

# shellcheck source=scripts/tests/claude_tmux_lib.sh
. "$(dirname "$0")/claude_tmux_lib.sh"

if start_unit && t has-session -t =manager 2>/dev/null; then pass "the unit brings up session manager"; else
  fail "session manager never appeared"
  exit 1
fi
state=$(systemctl --user show "$UNIT" -p ActiveState -p SubState --value | paste -sd ' ' -)
[ "$state" = "inactive dead" ] && pass "the unit: $state once start returned" || fail "the unit after start: '$state'"

# Until it execs the shell, a new pane's process is a fork of the server, named
# "tmux: server": the unit returning does not mean the shell has started.
shell_pid=$(t display -p -t =manager:0 '#{pane_pid}')
for _ in $(seq 50); do
  [ "$(ps -o comm= -p "$shell_pid")" = fish ] && break
  sleep 0.1
done
read -r pane_cmd pane_dir < <(t display -p -t =manager:0 '#{pane_current_command} #{pane_current_path}')
[ "$(ps -o comm= -p "$shell_pid")" = fish ] && pass "window 0 runs a shell ($pane_cmd)" \
  || fail "window 0 runs $(ps -o comm= -p "$shell_pid")"
[ "$(readlink -f "$pane_dir")" = "$(readlink -f "$MANAGER_DIR")" ] && pass "in the session folder" \
  || fail "window 0 is in $pane_dir"
if c1=$(claude_of manager); then pass "claude (pid $c1) is the shell's child"; else
  fail "no claude under window 0's shell: $(t capture-pane -p -t =manager:0 | tail -n5)"
  exit 1
fi
args=$(cat "$WORK/args.$c1")
# No file names this machine yet, so it goes by its host name
# (scripts/machine_name.sh).
host=$(hostname)
[ "$args" = "-n ${host%%.*}/manager --dangerously-skip-permissions " ] \
  && pass "typed with its name, the host's, and permission mode" || fail "claude's args: $args"
[ "$(t list-windows -t =manager: -F '#W' | wc -l)" = 1 ] && pass "no folder named, no Remote Control window" \
  || fail "windows with no folder named: $(t list-windows -t =manager: -F '#W' | tr '\n' ' ')"

on_exit=$(t show -gv remain-on-exit)
[ "$on_exit" = off ] && pass "remain-on-exit off with home/.config/tmux/tmux.conf loaded" || fail "remain-on-exit is '$on_exit'"
server=$(t display -p '#{pid}')
cgroup=$(cat "/proc/$server/cgroup")
[[ "$cgroup" == */run-*.scope ]] && pass "the server is in a scope of its own: ${cgroup##*/}" \
  || fail "the server's cgroup: $cgroup"

# Stopping or starting the unit leaves what runs, and a claude that quit leaves
# its shell, the session with it.
systemctl --user stop "$UNIT" 2>/dev/null
kill -0 "$c1" 2>/dev/null && pass "stopping the unit leaves the session" || fail "stopping the unit ended claude"
start_unit
[ "$(claude_of manager)" = "$c1" ] && pass "a second start leaves the running claude" \
  || fail "after a second start: claude $(claude_of manager), was $c1"
kill "$c1"
gone "$c1" || fail "claude $c1 ignored TERM"
sleep 0.3
t has-session -t =manager 2>/dev/null && [ "$(t display -p -t =manager:0 '#{pane_pid}')" = "$shell_pid" ] \
  && pass "claude quitting leaves the shell and the session" || fail "claude quit and the session went"
start_unit
sleep 0.5
pgrep -P "$shell_pid" -x claude >/dev/null && fail "a start typed into a session it should leave alone" \
  || pass "a start leaves a session whose claude quit"

# An earlier conversation and a server gone: the next start is cold, and new.
mkdir -p "$TRANSCRIPTS"
echo '{}' >"$TRANSCRIPTS/some-id.jsonl"
stop_server
start_unit
if c2=$(claude_of manager); then
  [ "$(cat "$WORK/args.$c2")" = "$args" ] && pass "a cold start beside a transcript starts a new conversation" \
    || fail "a cold start beside a transcript: $(cat "$WORK/args.$c2")"
else
  fail "no claude after a cold start"
  exit 1
fi

# The Remote Control window, on a machine that names a folder. Its file stays
# for the rest of the run: the checks below see a session of two windows. A file
# naming no folder stops the start, before anything opens.
RC_FILE="$H/.config/claude-tmux/remote-control-dir"
mkdir -p "${RC_FILE%/*}" "$WORK/rc"
stop_server
for bad in "$WORK/no-such-folder" "relative/folder"; do
  echo "$bad" >"$RC_FILE"
  out=$(HOME="$H" PATH="$H/.local/bin:$PATH" "$REPO/scripts/claude_manager_start.sh" 2>&1)
  rc=$?
  [ "$rc" -ne 0 ] && [[ "$out" == *"$RC_FILE holds '$bad'"* ]] && ! t has-session -t =manager 2>/dev/null \
    && pass "a file holding $bad stops the start and says so" \
    || fail "a file holding $bad: exit $rc, sessions '$(t ls 2>&1)', output: $out"
done
echo "$WORK/rc" >"$RC_FILE"

# The machine named by its file, for the rest of the run: both claudes of the
# next start go by it. A file that is not one word stops the start, like a
# folder that is none.
NAME_FILE="$H/.config/dotfiles/machine-name"
mkdir -p "${NAME_FILE%/*}"
echo "two words" >"$NAME_FILE"
out=$(HOME="$H" PATH="$H/.local/bin:$PATH" "$REPO/scripts/claude_manager_start.sh" 2>&1)
rc=$?
[ "$rc" -ne 0 ] && [[ "$out" == *"$NAME_FILE holds 'two words'"* ]] && ! t has-session -t =manager 2>/dev/null \
  && pass "a machine name of two words stops the start and says so" \
  || fail "a machine name of two words: exit $rc, sessions '$(t ls 2>&1)', output: $out"
echo testbox >"$NAME_FILE"

start_unit
if c4=$(claude_of manager); then
  [ "$(cat "$WORK/args.$c4")" = "-n testbox/manager --dangerously-skip-permissions " ] \
    && pass "the manager's claude goes by the machine's name from its file" \
    || fail "the manager's args with the machine named: $(cat "$WORK/args.$c4")"
else
  fail "no claude under window 0's shell after the machine was named"
fi
if c3=$(claude_of manager remote-control); then
  [ "$(cat "$WORK/args.$c3")" = "remote-control --spawn=same-dir --name testbox/remote-control " ] \
    && pass "window remote-control runs claude remote-control under its shell" \
    || fail "the Remote Control window's args: $(cat "$WORK/args.$c3")"
else
  fail "no claude in window remote-control: $(t list-windows -t =manager: -F '#I #W' | tr '\n' ';')"
fi
rc_path=$(t display -p -t =manager:remote-control '#{pane_current_path}')
[ "$(readlink -f "$rc_path")" = "$(readlink -f "$WORK/rc")" ] && pass "in the machine's folder" \
  || fail "window remote-control is in $rc_path"
[ "$(t display -p -t =manager: '#{window_index}')" = 0 ] && pass "and the session stays on window 0" \
  || fail "the session's current window is $(t display -p -t =manager: '#{window_name}')"
claude_of manager >/dev/null && pass "window 0 has its claude beside it" || fail "no claude in window 0 beside remote-control"

# --- the record -------------------------------------------------------------

ls "$H"/.dotfiles/.logs/*_claude_manager_start/events.log >/dev/null 2>&1 \
  && pass "the start keeps its event log" || fail "no claude_manager_start event log"

finish
