#!/usr/bin/env bash
#
# rex_reap_test.sh -- end-to-end checks of what a closed Rex block left
# running: a real Rex server, the listener and real jobs, on a Mac and on
# Linux.
#
#   a block closes -> rex events -> reap-listen.sh -> reap-blocks.sh -> its
#                                   (home/.config/rex/)                 job ended
#
# The server is the test's own, on a socket of its own, with a throwaway HOME
# that holds the repo at ~/.dotfiles, so the logs land there and nothing of a
# live server is looked at.
#   Linux  in a transient unit that delegates its cgroup as rex.service does;
#          needs a user systemd manager:
#            XDG_RUNTIME_DIR=/run/user/$(id -u) scripts/tests/rex_reap_test.sh
#   Mac    by `rex server start`, which gives it REX_SERVER as the app does
#
# Exit 0 = all passed; on failure the work dir is kept and printed.

set -uo pipefail

for cmd in rex jq tmux python3; do
  command -v "$cmd" >/dev/null || {
    echo "${0##*/}: $cmd not on PATH (rex: apt/Aptfile or the Brewfile; the rest: nix/packages.nix)" >&2
    exit 1
  }
done

# shellcheck source=scripts/tests/lib.sh
. "$(dirname "$0")/lib.sh"
OS=$(uname)
WORK=$(mktemp -d)
H="$WORK/home"
# Unix socket paths are capped near 104 bytes, so not under $WORK.
SOCKDIR=$(mktemp -d /tmp/rexreap.XXXXXX)
EP="unix://$SOCKDIR/s.sock"
EP2="unix://$SOCKDIR/s2.sock"
UNIT="rex-reap-test-$$"
mkdir -p "$H/.dotfiles" "$WORK/state" "$WORK/state2"
ln -s "$REPO/home" "$H/.dotfiles/home"
ln -s "$REPO/scripts" "$H/.dotfiles/scripts"
: >"$WORK/init.lua"
mkfifo "$WORK/never"

# The jobs are a bash that is not an Apple binary, whose environment ps would
# hide; its directory leads PATH, for the scripts' `env bash` too.
find_copy_bash "$SOCKDIR"
P=$(dirname "$COPY_BASH")
for cmd in rex jq tmux python3; do P="$P:$(dirname "$(command -v "$cmd")")"; done
P="$P:/usr/bin:/bin"
REX_BIN=$(command -v rex)
TMUX_SOCK="$SOCKDIR/tmux"

clean() { env -i HOME="$H" PATH="$P" "$@"; }
rx() { clean rex -S "$EP" --autostart=false "$@"; }
rx2() { clean rex -S "$EP2" --autostart=false "$@"; }
reap() { clean "$H/.dotfiles/home/.config/rex/reap-blocks.sh" "$@" 2>&1; }
reap_log() { cat "$H"/.dotfiles/.logs/*_rex_reap/events.log 2>/dev/null; }
gone() { ! kill -0 "$1" 2>/dev/null; }
alive() { [ -n "$1" ] && kill -0 "$1" 2>/dev/null; }
ended() { [ -n "$1" ] && until_ok 10 gone "$1"; }

BASE=$((400000 + $$ % 100000)) # numbers no other run holds
JOB="python3 -c 'import os, sys; os.setsid(); os.execv(sys.argv[1], sys.argv[1:])' $COPY_BASH -c"
# session_with_job <label> <n> [idle seconds]: a session whose block leaves a
# job in a session of its own, which Rex does not end, and idles.
session_with_job() {
  rx new "$1" --shell none -- sh -c \
    "($JOB 'read -r -t $((BASE + $2)) <>$WORK/never' </dev/null >/dev/null 2>&1 &); exec sleep ${3:-300}" >/dev/null
}
job_of() { until_ok 5 pgrep -f -- "^$COPY_BASH -c read -r -t $((BASE + $1)) "; }

listens=0
listen() {
  # env itself, not the function: $! is then the listener, for the kill.
  env -i HOME="$H" PATH="$P" "$H/.dotfiles/home/.config/rex/reap-listen.sh" "$EP" >>"$WORK/listen.out" 2>&1 &
  listener=$!
  listens=$((listens + 1))
  until_ok 10 listening || fail "the listener did not start: $(tail -n3 "$WORK/listen.out")"
}
listening() { [ "$(reap_log | grep -c ' listening to ')" -ge "$listens" ]; }
stop_listening() {
  kill "$listener"
  wait "$listener" 2>/dev/null
  pgrep -f -- "reap-listen.sh $EP" >/dev/null && fail "a listener to $EP outlived its kill"
  listener=""
}

cleanup() {
  [ -n "${listener:-}" ] && kill "$listener" 2>/dev/null
  clean tmux -S "$TMUX_SOCK" kill-server 2>/dev/null
  rx server stop >/dev/null 2>&1
  rx2 server stop >/dev/null 2>&1
  [ "$OS" = Linux ] && systemctl --user stop "$UNIT" 2>/dev/null
  pkill -f -- "^$COPY_BASH -c read -r -t ($(seq $((BASE + 1)) $((BASE + 7)) | paste -sd '|' -)) " # a failure leaves them
  rm -rf "$SOCKDIR"
  drop_work
}
trap cleanup EXIT

if [ "$OS" = Linux ]; then
  systemd-run --user --quiet --collect --unit="$UNIT" -p Type=notify -p NotifyAccess=main \
    -p KillMode=mixed -p Delegate=yes -p DelegateSubgroup=server \
    -E REX_CGROUP_DELEGATED=1 -E HOME="$H" -E PATH="$P" \
    "$REX_BIN" server run --listen "$EP" --state-dir "$WORK/state" --restore=false --config "$WORK/init.lua"
else
  clean rex -S "$EP" server start --state-dir "$WORK/state" --restore=false --config "$WORK/init.lua" >/dev/null
fi
until_ok 10 rx server status >/dev/null 2>&1 || {
  fail "no Rex server came up at $EP"
  exit 1
}

# --- with the listener: each way a block closes ---------------------------------

listen
session_with_job stay 1
session_with_job killed 2
session_with_job closed 3
session_with_job exits 4 4
stay=$(job_of 1) killed=$(job_of 2) closed=$(job_of 3) exits=$(job_of 4)
rx kill killed
ended "$killed" && pass "a session killed: the job its block left ended (pid $killed)" \
  || fail "job ${killed:-none} outlived its session: $(ps -o command= -p "${killed:-0}")"
rx block close "$(rx block ls -s closed -q --short=false)"
ended "$closed" && pass "a block closed: its job ended (pid $closed)" \
  || fail "job ${closed:-none} outlived its closed block"
ended "$exits" && pass "a block whose program exits: its job ended (pid $exits)" \
  || fail "job ${exits:-none} outlived the block whose program exited"
alive "$stay" && pass "a live block's job stayed (pid $stay)" \
  || fail "job ${stay:-none} of the live block is gone"
reap_log | grep -q -E "reaped .*\b$killed\b" && pass "the stop is logged with the job" \
  || fail "no reap line for $killed: $(reap_log | tail -n3)"

# A tmux server started in a block has sessions of its own to lose, and a job
# in one of its panes is tmux's to end: both outlive the block.
rx new nest --shell none -- sh -c \
  "tmux -S $TMUX_SOCK -f /dev/null new-session -d -s n \"($JOB 'read -r -t $((BASE + 5)) <>$WORK/never' </dev/null >/dev/null 2>&1 &); exec sleep 300\"; exec sleep 300" >/dev/null
in_tmux=$(job_of 5)
nested=$(clean tmux -S "$TMUX_SOCK" display -p '#{pid}')
rx kill nest
sleep 5
alive "$nested" && clean tmux -S "$TMUX_SOCK" has-session -t =n 2>/dev/null \
  && pass "a tmux server started in a closed block keeps running (pid $nested)" \
  || fail "the tmux server ${nested:-none} went with the block that started it"
alive "$in_tmux" && pass "and so does a job in its pane (pid $in_tmux)" \
  || fail "job ${in_tmux:-none} in a pane of that tmux server was ended"
clean tmux -S "$TMUX_SOCK" kill-server
kill "$in_tmux" 2>/dev/null

# --- without it: what closes meanwhile, and the sweep at its start --------------

stop_listening
session_with_job late 6
late=$(job_of 6)
rx kill late
sleep 4
alive "$late" && pass "with no listener, a closed block's job runs on (pid $late)" \
  || fail "job ${late:-none} ended with nothing listening: Rex ends these itself now?"

# A list of blocks that fails is not "no live blocks": nothing is stopped,
# and it is said.
mkdir "$WORK/flaky"
cat >"$WORK/flaky/rex" <<STUB
#!/bin/sh
case "\$*" in *"block ls"*) echo "stub: no list" >&2; exit 1 ;; esac
exec "$REX_BIN" "\$@"
STUB
chmod +x "$WORK/flaky/rex"
out=$(env -i HOME="$H" PATH="$WORK/flaky:$P" "$H/.dotfiles/home/.config/rex/reap-blocks.sh" "$EP" 2>&1)
rc=$?
sleep 1.5
[ "$rc" -ne 0 ] && [[ "$out" == *"does not list its blocks"* ]] && alive "$late" && alive "$stay" \
  && pass "a list of blocks that fails stops nothing, and says so" \
  || fail "a list of blocks that fails: exit $rc, jobs ${late:-none} ${stay:-none}, output: $out"
reap_log | grep -q 'FAILED .*does not list its blocks' && pass "and the failure is logged" \
  || fail "no FAILED line for the list: $(reap_log | tail -n2)"

# A server that does not answer is not a server gone.
out=$(reap "unix://$SOCKDIR/none.sock")
rc=$?
[ "$rc" -eq 0 ] && [ -z "$out" ] && alive "$late" \
  && pass "a reap of a server that does not answer stops nothing" \
  || fail "a reap of a server that does not answer: exit $rc, output: $out"

if [ "$OS" = Darwin ]; then
  # Another server's block, by its REX_SERVER: not this one's to judge.
  (env -i HOME="$H" PATH="$P" REX_SERVER="$EP2" REX_BLOCK=block:01a20000-0000-7000-8000-000000000000 \
    sh -c "$JOB 'read -r -t $((BASE + 7)) <>$WORK/never' </dev/null >/dev/null 2>&1 &")
  other=$(job_of 7)
fi

listen
ended "$late" && pass "the listener's start ended what closed meanwhile (pid $late)" \
  || fail "job ${late:-none} outlived the listener's start"
alive "$stay" && pass "and left the live block's job" || fail "job ${stay:-none} of the live block is gone"
if [ "$OS" = Darwin ]; then
  alive "$other" && pass "a job of another server's block is left (pid $other)" \
    || fail "job ${other:-none} of another server's block was ended"
  kill "$other" 2>/dev/null
fi

# --- a server whose blocks' jobs cannot be told apart is refused ---------------

if [ "$OS" = Linux ]; then
  # Started by a rex command: no unit, so no cgroup for each terminal.
  clean rex -S "$EP2" server start --state-dir "$WORK/state2" --restore=false --config "$WORK/init.lua" >/dev/null
  want="rex server install"
else
  # A bare `rex server run` has no REX_SERVER to pass on.
  clean rex server run --listen "$EP2" --state-dir "$WORK/state2" --restore=false --config "$WORK/init.lua" \
    >"$WORK/server2.out" 2>&1 &
  want="has no REX_SERVER="
fi
until_ok 10 rx2 server status >/dev/null 2>&1 || fail "no second server came up at $EP2"
out=$(reap "$EP2")
rc=$?
[ "$rc" -ne 0 ] && [[ "$out" == *"$want"* ]] && pass "a server that marks no block's jobs is refused, with the way out" \
  || fail "a server that marks no block's jobs: exit $rc, output: $out"
rx2 server stop >/dev/null

odd=$(reap_log | grep -c -v -E '^[0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9]{2}:[0-9]{2}:[0-9]{2}Z ')
[ "$odd" = 0 ] && pass "every line of the log is UTC-stamped ($(reap_log | wc -l | tr -d ' ') lines)" \
  || fail "$odd line(s) of the log without a UTC stamp"

finish
