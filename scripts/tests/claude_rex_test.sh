#!/usr/bin/env bash
# check.sh runs-on: Linux
#
# claude_rex_test.sh -- end-to-end checks of scripts/claude_rex_manager_start.sh,
# what claude-rex.service runs: a real Rex server, a stub claude.
#
#   the unit's ExecStart -> claude_rex_manager_start.sh -> Rex session
#   "manager": window claude, and window remote-control where a folder is
#   named for it, each a shell with its command typed
#
# The server is the test's own, on a socket of its own (`rex server start`),
# with a throwaway HOME that holds the repo at ~/.dotfiles and a stub claude
# first on PATH, so no real claude starts and nothing of a live server is
# looked at. The stub is a copy of bash named claude, idle on a FIFO; it
# reports nothing to Rex, so a restarted server brings its windows back as
# shells, the case the start script is for. For the other case, a claude Rex
# resumes itself, a `detect` resume rule in the test server's config stands in
# for the report a real Claude Code makes.
#
# Exit 0 = all passed; on failure the work dir is kept and printed.

set -uo pipefail

for cmd in rex jq python3; do
  command -v "$cmd" >/dev/null || {
    echo "${0##*/}: $cmd not on PATH (rex: apt/Aptfile or the Brewfile; the rest: nix/packages.nix)" >&2
    exit 1
  }
done

# shellcheck source=scripts/tests/lib.sh
. "$(dirname "$0")/lib.sh"
WORK=$(mktemp -d)
H="$WORK/home"
# Unix socket paths are capped near 104 bytes, so not under $WORK.
SOCKDIR=$(mktemp -d /tmp/clauderex.XXXXXX)
EP="unix://$SOCKDIR/s.sock"
MANAGER_DIR="$H/.dotfiles/claude_rex_session"
RC_FILE="$H/.config/claude-rex/remote-control-dir"
mkdir -p "$H/.dotfiles" "$H/.local/bin" "$H/.config/dotfiles" "$H/.config/claude-rex" "$WORK/state" "$WORK/idle" "$WORK/rc"
for e in "$REPO"/* "$REPO"/.[!.]*; do
  [ "${e##*/}" = .logs ] || ln -s "$e" "$H/.dotfiles/"
done
echo box >"$H/.config/dotfiles/machine-name"
: >"$WORK/init.lua"
mkfifo "$WORK/idle/never"

# The stub: its arguments and folder go to a file named for its pid, then it
# idles as a program named claude. As remote-control it idles with one word
# more, which the resume rule below does not allow. Once $WORK/resume-fails is
# there, a stub Rex resumes exits after a second, as a claude whose
# conversation is gone does.
find_copy_bash "$SOCKDIR"
cp "$COPY_BASH" "$WORK/idle/claude"
cat >"$H/.local/bin/claude" <<STUB
#!/bin/sh
printf '%s\n%s\n' "\$*" "\$PWD" >"$WORK/started.\$\$"
[ ! -e "$WORK/resume-fails" ] || [ "\${1:-}" != -c ] || exec "$WORK/idle/claude" -c "sleep 1; exit 1"
[ "\${1:-}" != remote-control ] || exec "$WORK/idle/claude" -c "read -r -t 100000 <>'$WORK/idle/never'" server
exec "$WORK/idle/claude" -c "read -r -t 100000 <>'$WORK/idle/never'"
STUB
chmod +x "$H/.local/bin/claude"

P="$H/.local/bin:$(dirname "$COPY_BASH")"
for cmd in rex jq python3; do P="$P:$(dirname "$(command -v "$cmd")")"; done
P="$P:/usr/bin:/bin"
clean() { env -i HOME="$H" PATH="$P" TERM=xterm-256color "$@"; }
rx() { clean rex -S "$EP" --autostart=false "$@"; }
# What the unit runs, with systemd's %h filled in.
unit_exec=$(unit_value "$REPO/home/.config/systemd/user/claude-rex.service" ExecStart) || exit 1
start() { clean REX_SERVER="$EP" CLAUDE_REX_SETTLE=3 "${unit_exec//%h/$H}" >"$WORK/start.out" 2>&1; }
start_log() { cat "$H"/.dotfiles/.logs/*_claude_rex_manager_start/events.log 2>/dev/null; }
logged() { start_log | grep -q -- "$1"; }

# What a stub was started with: typed by the start, or run again by Rex.
typed="-n box/manager --dangerously-skip-permissions"
typed_rc="remote-control --spawn=same-dir --name box/remote-control"
resumed="-c read -r -t 100000 <>'$WORK/idle/never'"
# starts_of <arguments> [<folder>]: how many stubs were started with exactly
# those, in that folder when one is given
starts_of() {
  local f n=0
  for f in "$WORK"/started.*; do
    [ "$(sed -n 1p "$f" 2>/dev/null)" = "$1" ] || continue
    [ -z "${2:-}" ] || [ "$(sed -n 2p "$f")" = "$2" ] || continue
    n=$((n + 1))
  done
  echo "$n"
}
have_starts_of() { [ "$(starts_of "$1")" -ge "$2" ]; }
kill_stubs() { pkill -f -- "^$WORK/idle/claude "; }

windows() { rx window ls -s manager --json | jq -r '[.windows[].label] | join(" ")'; }
block_of() { rx window ls -s manager --json | jq -r --arg l "$1" 'first(.windows[] | select(.label == $l) | .focused_block_id)'; }
front() { rx block call -b "$(block_of "$1")" process | jq -r .foreground.name; }
is_front() { [ "$(front "$1")" = "$2" ]; }
not_front() { [ "$(front "$1")" != "$2" ]; }
resumable() { rx block call -b "$(block_of "$1")" program_resume_records | jq -e '.records | any(.chosen and .trusted)' >/dev/null; }
# type_in <rex target...> <text>: the text and Enter, into that terminal
type_in() {
  rx send "${@:1:$#-1}" "${!#}"
  rx send-key "${@:1:$#-1}" enter
}
serve() {
  clean rex -S "$EP" server start --state-dir "$WORK/state" --config "$WORK/init.lua" >/dev/null
  until_ok 10 rx server status >/dev/null 2>&1
}
restart_server() {
  rx server stop >/dev/null
  serve || fail "the server did not come back at $EP"
}

cleanup() {
  rx server stop --discard >/dev/null 2>&1
  kill_stubs # a failure leaves them
  rm -rf "$SOCKDIR"
  drop_work
}
trap cleanup EXIT

# --- before anything opens ------------------------------------------------------

start
rc=$?
[ "$rc" -ne 0 ] && grep -q "no Rex server answers" "$WORK/start.out" \
  && pass "with no Rex server the start fails, and names the way to one" \
  || fail "with no Rex server: exit $rc, output: $(cat "$WORK/start.out")"

serve || {
  fail "no Rex server came up at $EP"
  exit 1
}

# The stub must be the claude a shell in a Rex terminal finds, or the start
# below would run a real one, permissions bypassed.
rx new probe >/dev/null
type_in -s probe "command -v claude >$WORK/resolved"
until_ok 10 test -s "$WORK/resolved"
resolved=$(cat "$WORK/resolved" 2>/dev/null)
rx kill probe
[ "$resolved" = "$H/.local/bin/claude" ] || {
  fail "ABORT: a shell in a Rex terminal resolves claude to '$resolved', not the stub"
  exit 1
}

echo "$WORK/none" >"$RC_FILE"
start
rc=$?
[ "$rc" -ne 0 ] && grep -q "not the absolute path of a folder" "$WORK/start.out" && [ -z "$(rx ls -q)" ] \
  && pass "a remote-control file naming no folder fails the start before anything opens" \
  || fail "a bad remote-control file: exit $rc, sessions: $(rx ls -q | tr '\n' ' '), output: $(cat "$WORK/start.out")"
rm "$RC_FILE"

# --- a server with no session ---------------------------------------------------

start
rc=$?
until_ok 10 have_starts_of "$typed" 1
[ "$rc" -eq 0 ] && [ "$(starts_of "$typed" "$MANAGER_DIR")" = 1 ] \
  && pass "no session: manager opened in its folder, claude typed with the machine's name" \
  || fail "no session: exit $rc, started: $(cat "$WORK"/started.* 2>/dev/null | tr '\n' '|'), output: $(cat "$WORK/start.out")"
[ "$(windows)" = claude ] \
  && pass "and no remote-control window, with no folder named for it" \
  || fail "windows without a remote-control file: $(windows)"

echo "$WORK/rc" >"$RC_FILE"
start
rc=$?
until_ok 10 have_starts_of "$typed_rc" 1
[ "$rc" -eq 0 ] && [ "$(starts_of "$typed_rc" "$WORK/rc")" = 1 ] \
  && pass "a folder named: window remote-control opened there, claude remote-control typed" \
  || fail "a folder named: exit $rc, started: $(cat "$WORK"/started.* 2>/dev/null | tr '\n' '|'), output: $(cat "$WORK/start.out")"
until_ok 5 is_front claude claude && until_ok 5 is_front remote-control claude \
  || fail "the stubs are not in front: $(front claude) / $(front remote-control)"

# --- a session that is up -------------------------------------------------------

start
rc=$?
[ "$rc" -eq 0 ] && logged "window claude runs claude; leaving it" && logged "window remote-control runs claude; leaving it" \
  && pass "both up: nothing typed, and it is said" \
  || fail "both up: exit $rc, log: $(start_log | tail -n3)"

# claude quits: its window is a shell at its prompt, and gets claude again.
kill_stubs
until_ok 5 not_front claude claude && until_ok 5 not_front remote-control claude \
  || fail "the stubs outlived their kill: $(front claude) / $(front remote-control)"
start
until_ok 10 have_starts_of "$typed" 2 && until_ok 10 have_starts_of "$typed_rc" 2
[ "$(starts_of "$typed")" = 2 ] && [ "$(starts_of "$typed_rc")" = 2 ] && logged "window claude is at its shell, typed: claude -n box/manager" \
  && pass "claude gone from both windows: typed again into each shell" \
  || fail "claude gone: $(starts_of "$typed") and $(starts_of "$typed_rc") starts, wanted 2 and 2; log: $(start_log | tail -n3)"

# Another program in front is not typed into, a shell that runs a script
# included: only the terminal's own shell is one at its prompt.
kill_stubs
until_ok 5 not_front claude claude && until_ok 5 not_front remote-control claude
type_in -s manager -w claude "bash -c 'sleep 300; :'"
type_in -s manager -w remote-control "sleep 300"
until_ok 5 is_front remote-control sleep
start
[ "$(starts_of "$typed")" = 2 ] && logged "window claude runs bash; leaving it" && logged "window remote-control runs sleep; leaving it" \
  && pass "a window running something else, a script's shell too, is left alone" \
  || fail "a window running something else: $(starts_of "$typed") starts, wanted 2; log: $(start_log | tail -n3)"

# --- the server restarts, as at a boot ------------------------------------------

restart_server
[ "$(windows)" = "claude remote-control" ] \
  && pass "a restarted server brings the session back, its windows by their labels" \
  || fail "after a restart the windows are: $(windows 2>&1)"
start
until_ok 10 have_starts_of "$typed" 3 && until_ok 10 have_starts_of "$typed_rc" 3
[ "$(starts_of "$typed")" = 3 ] && [ "$(starts_of "$typed_rc")" = 3 ] \
  && pass "and the start types claude into the windows Rex brought back as shells" \
  || fail "after a restart: $(starts_of "$typed") and $(starts_of "$typed_rc") starts, wanted 3 and 3; log: $(start_log | tail -n3)"

# --- Rex resumes a claude itself ------------------------------------------------

echo 'rex.set("resume.trust.stub", { command = { "claude", "-c", rex.match.any }, detect = true })' >"$WORK/init.lua"
rx config reload >/dev/null
until_ok 15 resumable claude || fail "Rex has no resume record for the stub in window claude"
resumable remote-control && fail "Rex has a resume record for the stub in window remote-control"
restart_server
start
until_ok 10 have_starts_of "$typed_rc" 4
[ "$(starts_of "$resumed")" = 1 ] && [ "$(starts_of "$typed")" = 3 ] \
  && [ "$(start_log | grep -c "window claude runs claude; leaving it")" -ge 2 ] \
  && pass "a claude Rex resumed with its server is left as it is, nothing typed after it" \
  || fail "a resumed claude: $(starts_of "$resumed") resumed, $(starts_of "$typed") typed (wanted 3); log: $(start_log | tail -n4)"
[ "$(starts_of "$typed_rc")" = 4 ] \
  && pass "and the window Rex could not resume gets its command" \
  || fail "the window Rex could not resume: $(starts_of "$typed_rc") typed, wanted 4; log: $(start_log | tail -n4)"

# A resume that fails is in front for a second after the server starts, and
# the start comes in that second, as at a boot: it must not take it for a
# claude that is up. From a claude typed anew: a server restarted twice in a
# few seconds does not resume again the program it had just resumed.
kill_stubs
until_ok 5 not_front claude claude || fail "the resumed stub outlived its kill: $(front claude)"
start
until_ok 10 have_starts_of "$typed" 4
until_ok 15 resumable claude || fail "Rex has no resume record for the stub typed into window claude"
: >"$WORK/resume-fails"
restart_server
start
until_ok 10 have_starts_of "$typed" 5
[ "$(starts_of "$resumed")" = 2 ] && [ "$(starts_of "$typed")" = 5 ] \
  && logged "the server is [0-9]* s old; looking at window claude once it is 3" \
  && pass "a resume that fails as the start looks: waited out, then claude typed into the shell it left" \
  || fail "a failing resume: $(starts_of "$resumed") resumed (wanted 2), $(starts_of "$typed") typed (wanted 5); log: $(start_log | tail -n4)"

odd=$(start_log | grep -c -v -E '^[0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9]{2}:[0-9]{2}:[0-9]{2}Z ')
[ "$odd" = 0 ] && pass "every line of the log is UTC-stamped ($(start_log | wc -l | tr -d ' ') lines)" \
  || fail "$odd line(s) of the log without a UTC stamp"

finish
