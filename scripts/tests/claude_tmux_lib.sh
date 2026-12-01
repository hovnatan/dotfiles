# shellcheck shell=bash
# claude_tmux_lib.sh -- what claude_tmux_test.sh and claude_tmux_reap_test.sh
# share, sourced first by each: a throwaway HOME with a stub claude, its own
# TMUX_TMPDIR, the helpers, cleanup on exit, and start_unit, which runs the
# unit's own ExecStart as systemd does at boot. Safe beside live sessions: every
# server lives under that TMUX_TMPDIR, so `tmux` means the throwaway one.
#
# Needs a user systemd manager:
#   XDG_RUNTIME_DIR=/run/user/$(id -u) scripts/tests/<the test>.sh
set -u

me=${0##*/}
[ "$(uname)" = Linux ] || {
  echo "$me: Linux only (needs systemd --user)" >&2
  exit 1
}
for cmd in tmux fish systemd-run systemctl getent; do
  command -v "$cmd" >/dev/null || {
    echo "$me: $cmd not on PATH" >&2
    exit 1
  }
done
[ -n "${XDG_RUNTIME_DIR:-}" ] || {
  echo "$me: XDG_RUNTIME_DIR is unset; run it from a login with a user systemd session (export XDG_RUNTIME_DIR=/run/user/\$(id -u))" >&2
  exit 1
}

# shellcheck source=scripts/tests/lib.sh
. "$(dirname "$0")/lib.sh"
UNIT="cttest-$$"
WORK=$(mktemp -d)
# Not under $WORK: a socket path has about 100 characters to live in. Every
# `tmux` below rests on these lines: an empty TMUX_TMPDIR, or a TMUX left by a
# pane this runs in, would mean the live server.
TMUX_TMPDIR=$(mktemp -d /tmp/cttest.XXXXXX) || exit 1
export TMUX_TMPDIR
unset TMUX TMUX_PANE
H="$WORK/home"
LOGIN_SHELL=$(getent passwd "$(id -un)" | cut -d: -f7)
# shellcheck disable=SC2034 # read by the tests that source this file
SOCKPATH="$TMUX_TMPDIR/tmux-$(id -u)/default"
MANAGER_DIR="$H/.dotfiles/claude_tmux_session"
# shellcheck disable=SC2034 # read by the tests that source this file
TRANSCRIPTS="$H/.claude/projects/${MANAGER_DIR//[^a-zA-Z0-9]/-}"

# The test's servers read the real config, with ~ the throwaway HOME: the
# hooks are what is under test.
t() { HOME="$H" tmux "$@"; }
reap() { HOME="$H" "$REPO/home/.config/tmux/reap-panes.sh" "$@"; }

# unit_value <key>: the value of the unit file's one <key>= line; a key missing
# or set twice ends the run, as it would no longer test what systemd runs.
unit_value() {
  local v
  v=$(sed -n "s/^$1=//p" "$REPO/home/.config/systemd/user/claude-tmux.service")
  [ -n "$v" ] && [ "$(wc -l <<<"$v")" = 1 ] || {
    echo "the unit file has no single $1= line: '$v'" >&2
    exit 1
  }
  echo "$v"
}

# orphan_in <session> [<window to split>] [<tmux command>]: a new pane whose
# program leaves a job behind (setsid, as a tool's background job is) and then
# idles; prints "<orphan pid> <pane id>".
ORPHAN=$((300000 + $$ % 100000)) # a sleep length nothing else on the box runs
orphan_in() {
  # Earlier orphans run the same command: wait for one that was not there.
  local before p pane tm=${3:-t} cmd="sh -c 'setsid sleep $ORPHAN </dev/null >/dev/null 2>&1 & exec sleep 100000'"
  before=" $(pgrep -f -x "sleep $ORPHAN" | tr '\n' ' ')"
  if [ -n "${2:-}" ]; then
    pane=$($tm split-window -d -P -F '#{pane_id}' -t "$2" "$cmd")
  else
    pane=$($tm new-window -d -P -F '#{pane_id}' -t "=$1:" "$cmd")
  fi
  for _ in $(seq 20); do
    for p in $(pgrep -f -x "sleep $ORPHAN"); do
      case $before in *" $p "*) ;; *) echo "$p $pane" && return ;; esac
    done
    sleep 0.1
  done
}
alive() { [ -n "$1" ] && kill -0 "$1" 2>/dev/null; } # not `kill -0 0`: that succeeds
# gone <pid>: true once it has exited, within 5 s.
gone() {
  for _ in $(seq 50); do
    kill -0 "$1" 2>/dev/null || return 0
    sleep 0.1
  done
  return 1
}
# claude_of <session> [<window>]: the pid of the claude under the shell of that
# window, 0 by default, once up.
claude_of() {
  local shell_pid pid
  for _ in $(seq 100); do
    shell_pid=$(t display -p -t "=$1:${2:-0}" '#{pane_pid}' 2>/dev/null)
    pid=$(pgrep -P "${shell_pid:-0}" -x claude) && echo "$pid" && return
    sleep 0.1
  done
  return 1
}
# stop_server: end the default server and wait for it, as the next client
# would otherwise reach a dying one.
stop_server() {
  local pid
  pid=$(t display -p '#{pid}' 2>/dev/null) || return 0
  t kill-server
  gone "$pid" || fail "server $pid outlived kill-server by 5 s"
}

cleanup() {
  systemctl --user stop "$UNIT" 2>/dev/null
  systemctl --user reset-failed "$UNIT" 2>/dev/null
  for name in default other hand nested; do
    tmux -L "$name" kill-server 2>/dev/null
  done
  pkill -f -x "sleep $ORPHAN"
  # A hook still running writes under $H; the servers' sockets are here.
  for _ in $(seq 50); do
    pgrep -f "$WORK" >/dev/null || break
    sleep 0.1
  done
  rm -rf "$TMUX_TMPDIR"
  drop_work
}
trap cleanup EXIT

# --- throwaway HOME ---------------------------------------------------------

# The stub must win over the real claude on every PATH a login shell builds, or
# the manager below would resume a real conversation. Its idle process is a copy
# of bash named claude, waiting on a FIFO nobody writes. Not a copy of sleep:
# Ubuntu 26.04's is uutils' multi-call binary, which runs under its own name only.
mkdir -p "$H/.local/bin" "$H/.claude/projects" "$WORK/idle"
# ~/.dotfiles holds the repo, entry by entry, so the hooks and scripts that name
# ~/.dotfiles/... run this checkout -- but a .logs of its own, out of the one
# the live server writes to.
mkdir "$H/.dotfiles"
for e in "$REPO"/* "$REPO"/.[!.]*; do
  [ "${e##*/}" = .logs ] || ln -s "$e" "$H/.dotfiles/"
done
# The real Nix profile, so login shells here pick the tmux the service does:
# the distro's (3.4 on Ubuntu 24.04) makes no scope per pane, and the checks
# below would have nothing to test.
[ -e "$HOME/.nix-profile" ] && ln -s "$(readlink -f "$HOME/.nix-profile")" "$H/.nix-profile"
cp "$(command -v bash)" "$WORK/idle/claude"
mkfifo "$WORK/idle/never"
cat >"$H/.local/bin/claude" <<STUB
#!/bin/bash
echo "\$* " >"$WORK/args.\$\$"
exec "$WORK/idle/claude" -c "read -r -t 100000 <>'$WORK/idle/never'"
STUB
chmod +x "$H/.local/bin/claude"

# ~/.profile as setup_user_symlinks.sh appends it.
cat >"$H/.profile" <<'PROFILE'
if [ -f "$HOME/.dotfiles/home/.profile.shared" ]; then
  . "$HOME/.dotfiles/home/.profile.shared"
fi
PROFILE
mkdir -p "$H/.config/tmux"
ln -s "$REPO/home/.config/tmux/tmux.conf" "$H/.config/tmux/tmux.conf"

resolved=$(env -i HOME="$H" USER="$USER" PATH=/usr/bin:/bin "$LOGIN_SHELL" -lc 'command -v claude')
if [ "$resolved" != "$H/.local/bin/claude" ]; then
  log "ABORT: a login shell in the throwaway HOME resolves claude to '$resolved', not the stub"
  failures=1
  exit 1
fi
log "work dir $WORK, tmux dir $TMUX_TMPDIR, login shell $LOGIN_SHELL"

# --- the boot start, from the unit's own lines ------------------------------

# The unit's ExecStart with systemd's %h filled in, and the keys that decide
# how it runs: a transient unit of those is what systemd runs at boot.
start_script=$(unit_value ExecStart) || exit 1
start_script=$(sed -n "s/^\/bin\/sh -c '\(.*\)'\$/\1/p" <<<"$start_script")
[ -n "$start_script" ] || {
  log "ABORT: ExecStart is not /bin/sh -c '...'"
  failures=1
  exit 1
}
start_script=${start_script//%h/$H}
props=()
for key in Type RemainAfterExit KillMode; do
  val=$(unit_value "$key") || exit 1
  props+=(-p "$key=$val")
done
start_unit() {
  systemd-run --user --quiet --unit="$UNIT" "${props[@]}" \
    -E HOME="$H" -E SHELL="$LOGIN_SHELL" -E TMUX_TMPDIR="$TMUX_TMPDIR" /bin/sh -c "$start_script"
}
