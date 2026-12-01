#!/usr/bin/env bash
# check.sh runs-on: Darwin
#
# tmux_reap_macos_test.sh -- end-to-end checks of reap-panes-macos.sh by way
# of the real hooks: what a closed pane left on a Mac, which has no systemd
# scopes. The setup the tmux hook tests share is tmux_hooks_lib.sh.
#
# Exit 0 = all passed; on failure the work dir is kept and printed.

# shellcheck source=scripts/tests/tmux_hooks_lib.sh
. "$(dirname "$0")/tmux_hooks_lib.sh"

[ "$(uname)" = Darwin ] || {
  echo "tmux_reap_macos_test.sh: macOS only" >&2
  exit 1
}
mkfifo "$WORK/never"

# reap-panes-macos.sh by way of the real hooks. The job is a bash that is not
# an Apple binary, whose environment ps would hide: COPY_BASH, as macOS lets
# only those run copied (`command -v bash` can be /bin/bash). Its parent
# exits, so it is detached. Each carries a number of its own, to be found by.
BASH_BIN=$COPY_BASH
GONE=$((300000 + $$ % 100000)) STAY=$((GONE + 100000)) RETRY=$((GONE + 200000)) # numbers no other run holds
# detached_job <timeout>: a pane that leaves a job behind and idles; prints
# the pane's id.
detached_job() {
  tw new-window -d -P -F '#{pane_id}' -t =w: \
    "sh -c '(nohup $BASH_BIN -c \"read -r -t $1 <>$WORK/never\" </dev/null >/dev/null 2>&1 &) ; exec sleep 300'"
}
job_of() { # <timeout>: the job's pid, once it is up. Anchored: the pane's
  # own sh -c line holds the same words until it execs.
  until_ok 3 pgrep -f -- "^$BASH_BIN -c read -r -t $1 "
}
ended() { until_ok 6 gone "$1"; } # <pid>: true once it has exited, within 6 s

tw -f "$H/.dotfiles/home/.config/tmux/tmux.conf" new-session -d -s w -x 120 -y 30 'sleep 300'
gone_pane=$(detached_job "$GONE")
stay_pane=$(detached_job "$STAY")
gone_job=$(job_of "$GONE")
stay_job=$(job_of "$STAY")
tw kill-pane -t "$gone_pane"
[ -n "$gone_job" ] && ended "$gone_job" && pass "a closed pane's detached job ended with it" \
  || fail "job ${gone_job:-none} outlived its pane: $(ps -o command= -p "${gone_job:-0}")"
kill -0 "$stay_job" 2>/dev/null && [ "$(tw display -p -t "$stay_pane" '#{pane_id}')" = "$stay_pane" ] \
  && pass "a live pane's job stayed" || fail "job ${stay_job:-none} of the live pane $stay_pane is gone"
hooks_log | grep -q "reaped pid $gone_job (pane %" && pass "the stop is logged with the pane" \
  || fail "no reap line for $gone_job: $(hooks_log | tail -n2)"

# A failed list-panes is not "no live panes": the server answers, the list
# does not, the live pane's job stays and the failure is said. $WORK/fails
# holds how many list-panes calls fail.
mkdir "$WORK/flaky"
cat >"$WORK/flaky/tmux" <<STUB
#!/bin/sh
case "\$*" in *list-panes*)
n=\$(cat "$WORK/fails")
[ "\$n" -gt 0 ] && { echo \$((n - 1)) >"$WORK/fails"; exit 1; } ;;
esac
exec "$TMUX_BIN" "\$@"
STUB
chmod +x "$WORK/flaky/tmux"
flaky_reap() { HOME="$H" PATH="$WORK/flaky:$PATH" "$H/.dotfiles/home/.config/tmux/reap-panes.sh" "$WSOCK" 2>&1; }
echo 100 >"$WORK/fails"
out=$(flaky_reap)
rc=$?
sleep 1.5
[ "$rc" -ne 0 ] && [[ "$out" == *"lists no panes"* ]] && kill -0 "$stay_job" 2>/dev/null \
  && pass "a list-panes that keeps failing stops nothing, and says so" \
  || fail "a list-panes that keeps failing: exit $rc, job ${stay_job:-none}, output: $out"
hooks_log | grep -q 'FAILED to list the panes' && pass "and the failure is logged" \
  || fail "no FAILED line for list-panes: $(hooks_log | tail -n2)"

# A socket file lost, and a new server on its path: the old server runs on,
# so its pane's job is not a dead server's, however the new one's sweep reads it.
mv "$WSOCK" "$WSOCK.away"
tw -f "$H/.dotfiles/home/.config/tmux/tmux.conf" new-session -d -s w3 -x 120 -y 30 'sleep 300'
sleep 1.5
kill -0 "$stay_job" 2>/dev/null && pass "a new server on a lost socket leaves the old server's job" \
  || fail "job ${stay_job:-none} of a live server ended in a new server's sweep"
tw_stop
mv "$WSOCK.away" "$WSOCK"

# The server goes with its last session and no hook is left to run: its
# job ends at the next server's start.
tw_stop
tw -f "$H/.dotfiles/home/.config/tmux/tmux.conf" new-session -d -s w2 -x 120 -y 30 'sleep 300'
[ -n "$stay_job" ] && ended "$stay_job" && pass "the next server's start ended what the last one left" \
  || fail "job $stay_job outlived its server and the next start"
tw_stop

# The start sweep on a server with no session yet: its list-panes fails at
# first, and the job is stopped all the same. No config, so no sweep but this.
tw -f /dev/null new-session -d -s w -x 120 -y 30 'sleep 300'
detached_job "$RETRY" >/dev/null
retry_job=$(job_of "$RETRY")
tw_stop
tw -f /dev/null new-session -d -s w -x 120 -y 30 'sleep 300'
echo 3 >"$WORK/fails"
out=$(flaky_reap)
[ -n "$retry_job" ] && ended "$retry_job" && pass "a list-panes that fails at first is waited for" \
  || fail "job ${retry_job:-none} outlived a reap whose list-panes failed 3 times: $out"
tw_stop
pkill -f -- "read -r -t ($GONE|$STAY|$RETRY) " # a failure above leaves them

log_stamped

finish
