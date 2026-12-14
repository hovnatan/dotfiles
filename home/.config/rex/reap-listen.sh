#!/usr/bin/env bash
# What a Rex block left running ends with it: listens to one Rex server and
# runs reap-blocks.sh (its header says what that stops) when a block closes.
# tmux runs reap-panes.sh from a hook; Rex has no hooks, only a stream of
# events, so this stays running beside the server.
#
#   reap-listen.sh [server endpoint]     default: the rex command's own
#
#   Linux  rex-reap.service (home/.config/systemd/user/), started and
#          stopped with the personal server's rex.service
#   Mac    com.hovnatan.rex-reap (home/Library/LaunchAgents/), kept alive:
#          it waits here while no server runs
#
#   rex events --all --json
#     {"type":"session_event", ... {"type":"block_closed", ...}}
#        |  2 s after the last one: Rex gives a closed terminal's program a
#        v  second to exit, and a session closing sends one a block
#     reap-blocks.sh, which looks at every closed block, not that one alone
#
#   at start    reap-blocks.sh once: what closed while nothing listened
#   stream end  the server stopped. Exit 1, for the service to start again
#
# Not a Lua script with rex.on, Rex's own way to follow events: `rex do`
# needs a session to start in, and a server may have none (Rex 1.0.1).
#
# Starts, ends and failed sweeps go to the log reap-blocks.sh writes
# (~/.dotfiles/.logs/<UTC day>_rex_reap/events.log), and to stderr.
set -u

# shellcheck source=scripts/lib/event_log.sh
. "${0%/*}/../../../scripts/lib/event_log.sh"

note() {
  event_log_note rex_reap "$*"
  echo "reap-listen.sh: $*" >&2
}

command -v rex >/dev/null || {
  note "FAILED rex is not on PATH ($PATH)"
  exit 1
}
rex=(rex --autostart=false)
[ $# -eq 0 ] || rex+=(-S "$1")

until "${rex[@]}" server status >/dev/null 2>&1; do sleep 5; done

sweep() {
  "${0%/*}/reap-blocks.sh" "$@" || note "FAILED sweep: reap-blocks.sh exited $?"
}

# Only the closes reach the loop: a line each, so its timed read never
# takes half of one.
exec 3< <("${rex[@]}" events --all --json | grep --line-buffered -F '"type":"block_closed"')
stream=$!
# Stopped by hand, the stream would wait for its next event to notice.
trap 'pkill -P "$stream"; kill "$stream" 2>/dev/null' EXIT
trap 'exit 143' TERM INT
note "listening to ${1:-the default server}"
sweep "$@"

due=""
while :; do
  if [ -n "$due" ]; then
    left=$((due - SECONDS))
    if [ "$left" -le 0 ]; then
      sweep "$@"
      due=""
      continue
    fi
    IFS= read -r -t "$left" _ <&3
  else
    IFS= read -r _ <&3
  fi
  rc=$?
  [ "$rc" -gt 128 ] && continue
  [ "$rc" -eq 0 ] || break
  due=$((SECONDS + 2))
done

note "the event stream of ${1:-the default server} ended"
exit 1
