# shellcheck shell=bash
# tmux_hooks_lib.sh -- what the tmux hook tests share, sourced first by each:
# a throwaway HOME holding the repo at ~/.dotfiles, where the hook lines expect
# their scripts, so the logs land in its .logs; the first server's t and the
# window server's tw; cleanup on exit; and start_windows, which starts a
# window server from the whole home/.config/tmux/tmux.conf with sessions w
# and solo and a client on w in a pty that types what it is told.

set -uo pipefail

for cmd in tmux python3 fzf; do
  command -v "$cmd" >/dev/null || {
    echo "${0##*/}: $cmd not on PATH" >&2
    exit 1
  }
done

# shellcheck source=scripts/tests/lib.sh
. "$(dirname "$0")/lib.sh"
WORK=$(mktemp -d)
H="$WORK/home"
# Unix socket paths are capped near 104 bytes, so not under $WORK.
SOCKDIR=$(mktemp -d /tmp/hooktest.XXXXXX)
SOCK="$SOCKDIR/hooks"
TMUX_BIN=$(command -v tmux)

cleanup() {
  [ -n "${client:-}" ] && kill "$client" 2>/dev/null
  [ -n "${bystander:-}" ] && kill "$bystander" 2>/dev/null
  [ -n "${wclient:-}" ] && kill "$wclient" 2>/dev/null
  [ -n "${bgclient:-}" ] && kill "$bgclient" 2>/dev/null
  t kill-server 2>/dev/null
  [ -n "${WSOCK:-}" ] && tw kill-server 2>/dev/null
  rm -rf "$SOCKDIR"
  drop_work
}
trap cleanup EXIT

find_copy_bash "$SOCKDIR"

# The throwaway HOME holds the repo at ~/.dotfiles, where the hook lines
# expect their scripts; the logs land in its .logs, not the checkout's.
#
# The server's PATH is tmux's own directory, then the system's: the hook
# scripts run `tmux`, and it has to be the server's own. A distro tmux found
# first cannot talk to it (Ubuntu's /usr/bin/tmux 3.4 against a 3.7c server:
# "server exited unexpectedly" on every command), which failed every hook
# that calls tmux on the Ubuntu runner while macOS, with no /usr/bin/tmux,
# passed.
mkdir -p "$H/.dotfiles"
ln -s "$REPO/home" "$H/.dotfiles/home"
ln -s "$REPO/scripts" "$H/.dotfiles/scripts"
echo gruvbox >"$H/.dotfiles/theme" # the colours the tests look for
t() { env -i HOME="$H" PATH="$(dirname "$TMUX_BIN"):/usr/bin:/bin" TERM=xterm-256color "$TMUX_BIN" -S "$SOCK" "$@"; }
hooks_log() { cat "$H"/.dotfiles/.logs/*_tmux_hooks/events.log 2>/dev/null; }
log_has() { hooks_log | grep -q -E -- "$1"; }
# wait_for <pattern>: until the log has a line matching it, 5 s at most
wait_for() { until_ok 5 log_has "$1"; }
# attached <t|tw> <session>: a client is on the session
attached() { [ -n "$("$1" list-clients -t "=$2" -F x)" ]; }
# gone <pid>: no such process
gone() { ! kill -0 "$1" 2>/dev/null; }

# log_stamped: every line of the hooks' log is UTC-stamped (one file for all
# the hooks).
log_stamped() {
  local odd
  odd=$(hooks_log | grep -c -v -E '^[0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9]{2}:[0-9]{2}:[0-9]{2}Z ')
  [ "$odd" = 0 ] && pass "every line is UTC-stamped ($(hooks_log | wc -l | tr -d ' ') lines, one file for all the hooks)" \
    || fail "$odd line(s) without a UTC stamp"
}

# --- the window server ------------------------------------------------------------

# A server of its own, started from the whole home/.config/tmux/tmux.conf (the window
# rules are spread over it), with a client in a pty that types what it is
# told: each line written to $WORK/keys is sent as the bytes it spells
# (Python escapes, "\x01S" = prefix S). Panes run sleep: the config's
# default-command is fish, and nothing here needs a shell.
WSOCK="$SOCKDIR/win"
# The server's PATH: this tmux, and fzf for prefix s (session-pick.sh).
SERVER_PATH="$(dirname "$TMUX_BIN"):$(dirname "$(command -v fzf)"):/usr/bin:/bin"
tw() { env -i HOME="$H" PATH="$SERVER_PATH" TERM=xterm-256color "$TMUX_BIN" -S "$WSOCK" "$@"; }
# status_of <session>: the bar as the session sees it, its own value or the
# global one it inherits
status_of() { tw display -p -t "$1": '#{status}' 2>&1; }
current() { tw display -p -t "$1": '#{window_index}'; }
mkfifo "$WORK/keys"
# The machine's name, which the bar shows before the session
# (scripts/machine_name.sh, asked as the config loads). A fixed short one,
# not this machine's host name: the bar cuts the title at 32 columns here,
# and GitHub's macOS runners are named like "iad20-fj920-<uuid>-<hex>" (70
# characters, no dot), which the bar rightly draws as "(iad20-...".
NAME_FILE="$H/.config/dotfiles/machine-name"
mkdir -p "${NAME_FILE%/*}"
echo box >"$NAME_FILE"
# The bar's CPU and memory: status-stats.sh runs $HOME/.nix-profile/bin/
# tmux-mem-cpu-load, here a stub printing what 3.8.3 prints (memory first,
# then CPU, a NUL byte before the newline) or, with $WORK/stats_odd there,
# something else.
mkdir -p "$H/.nix-profile/bin"
cat >"$H/.nix-profile/bin/tmux-mem-cpu-load" <<EOF
#!/bin/sh
[ -e "$WORK/stats_odd" ] && { echo "1.2 GB"; exit 0; }
printf '73.98%%   7.8%%\000\n'
EOF
chmod +x "$H/.nix-profile/bin/tmux-mem-cpu-load"
# tw_stop: end the server and wait until it has gone: a client started while
# it dies gets "server exited unexpectedly".
tw_stop() {
  local pid
  pid=$(tw display-message -p '#{pid}' 2>/dev/null) || return 0
  tw kill-server
  until_ok 5 gone "$pid" || fail "tmux server $pid outlived kill-server by 5 s"
}
stats() { env -i HOME="$H" PATH=/usr/bin:/bin "$H/.dotfiles/home/.config/tmux/status-stats.sh" 2>&1; }

# start_windows: the window server, its sessions w (120x30) and solo, and the
# client on w, whose name is $wname. Panes run sleep: the config's
# default-command is fish, and nothing here needs a shell.
start_windows() {
  tw -f "$H/.dotfiles/home/.config/tmux/tmux.conf" new-session -d -s w -x 120 -y 30 'sleep 300' 2>"$WORK/out" \
    || fail "the server would not start from home/.config/tmux/tmux.conf: $(cat "$WORK/out")"
  tw new-session -d -s solo 'sleep 300'
  python3 "$PTY_CLIENT" "$TMUX_BIN" "$WSOCK" "$H" w --keys "$WORK/keys" --screen "$WORK/screen" &
  wclient=$!
  until_ok 5 attached tw w || fail "no client attached to w"
  wname=$(tw list-clients -t =w -F '#{client_name}')
}

# send_keys <python escapes>: what the terminal would send; tmux handles it at once,
# the pause lets the commands it runs (run-shell -C) finish
send_keys() {
  printf '%s\n' "$1" >"$WORK/keys"
  sleep 0.5
}
# The session picker, prefix s (session-pick.sh), for the client on w.
# picker_rows: its rows, as <target> TAB <text>
picker_rows() {
  env -i HOME="$H" PATH="$SERVER_PATH" "$H/.dotfiles/home/.config/tmux/session-pick.sh" \
    --rows "$WSOCK" "$wname" "$(sid w)"
}
sid() { tw display -p -t "=$1:" '#{session_id}'; }
# rows_drawn: how many times a row's end, " ago", was sent to the terminal
rows_drawn() { grep -aoF ' ago' "$WORK/screen" | wc -l; }
more_rows_drawn() { [ "$(rows_drawn)" -gt "$1" ]; }
# pick <keys>...: prefix s, then each of the keys once the popup has drawn
# its rows
pick() {
  local keys n
  n=$(rows_drawn)
  printf '%s\n' '\x01s' >"$WORK/keys"
  until_ok 5 more_rows_drawn "$n" || fail "prefix s: no row of the picker was drawn"
  for keys in "$@"; do send_keys "$keys"; done
}
# where: the session and window w's client shows
where() { tw list-clients -f "#{==:#{client_name},$wname}" -F '#{client_session}:#{window_index}'; }
is_where() { [ "$(where)" = "$1" ]; }
# picked <the log line's end> <where the client lands> <what>
picked() {
  until_ok 5 is_where "$2" && wait_for " session-pick ${wname#/dev/}: $1\$" && pass "$3" \
    || fail "$3: the client is on $(where), wanted $2; log: $(hooks_log | grep ' session-pick ' | tail -2); rows: $(picker_rows | cat -v)"
}
