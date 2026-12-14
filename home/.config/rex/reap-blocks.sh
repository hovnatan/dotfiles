#!/usr/bin/env bash
# Run by reap-listen.sh when a Rex block closes and when it starts: end what
# the closed terminals of one server left running. On a Mac, which has no
# cgroups, reap-blocks-macos.sh does what it can instead.
#
#   reap-blocks.sh [server endpoint]     default: the rex command's own
#
# Rex ends a closed terminal's program and its process group itself, so a
# plain `nohup job &` goes with it. What stays is what moved to a session of
# its own: setsid, a tool that makes itself a daemon, node's detached spawn
# (seen 2026-12-14, Rex 1.0.1: `setsid sleep` outlived `rex kill`).
#
# Run by its systemd unit, the server gives each terminal a cgroup named for
# its block (/usr/lib/systemd/user/rex.service), and such a job stays in it:
#
#   rex.service/
#     server/              the server
#     terminal-01a2..c1/   block:01a2..c1 is live                  -> kept
#     terminal-01a2..d7/   no such block: a setsid job             -> ended
#     terminal-01a2..e9/   no such block, a tmux server in it      -> kept:
#                          it has sessions of its own to lose
#
# A server started any other way, such as by a rex command, gives its
# terminals no cgroups, and nothing here could tell a closed one's job by.
# That is refused: `rex server install` puts the server in the unit.
#
# A job meant to outlive its terminal belongs in a unit of its own:
#   systemd-run --user --unit=<name> <command>
#
# Each cgroup ended is logged with what ran in it
# (~/.dotfiles/.logs/<UTC day>_rex_reap/events.log):
#   2026-12-14T20:37:30Z reaped terminal-01a2..d7: 733906 sleep 41002
set -u

[ "$(uname)" != Darwin ] || exec "${0%/*}/reap-blocks-macos.sh" "$@"

# shellcheck source=scripts/lib/event_log.sh
. "${0%/*}/../../../scripts/lib/event_log.sh"

stop() {
  event_log_note rex_reap "FAILED $*"
  echo "reap-blocks.sh: $*" >&2
  exit 1
}

for tool in rex jq; do
  command -v "$tool" >/dev/null || stop "$tool is not on PATH ($PATH)"
done
rex=(rex --autostart=false)
[ $# -eq 0 ] || rex+=(-S "$1")

# No answer is a server gone, or one that cannot be reached: nothing here
# can tell what is live, so stop nothing. systemd ends everything in the
# unit of a server that stops.
status=$("${rex[@]}" server status --json 2>/dev/null) || exit 0
server=$(jq -r .pid <<<"$status")

cgroup=$(sed -n 's/^0:://p' "/proc/$server/cgroup" 2>/dev/null)
[ "${cgroup##*/}" = server ] \
  || stop "server $server runs in cgroup '${cgroup:-none found}', not in a server/ of its own under a unit that delegates one, so its terminals have no cgroups to tell a closed one's job by; run it from its unit: rex server install"
root=/sys/fs/cgroup${cgroup%/server}

# Cgroups first, blocks after: a terminal born in between is then in the list
# of blocks, where the other order would read it as a closed one's.
shopt -s nullglob
dirs=("$root"/terminal-*/)
blocks=$("${rex[@]}" block ls -A -q --short=false 2>&1) \
  || stop "server $server answers but does not list its blocks, so nothing is stopped: $blocks"
blocks=" $(tr '\n' ' ' <<<"$blocks")"

# holds_tmux <pids>: one of them is a tmux server
holds_tmux() {
  local pid
  for pid in $1; do
    [ "$(cat "/proc/$pid/comm" 2>/dev/null)" = "tmux: server" ] && return 0
  done
  return 1
}

for dir in "${dirs[@]}"; do
  dir=${dir%/}
  id=${dir##*/terminal-}
  case $blocks in *" block:$id "*) continue ;; esac
  # Gone since the listing, or empty: Rex removes those itself.
  pids=$(tr '\n' ' ' 2>/dev/null <"$dir/cgroup.procs") || continue
  [ -n "${pids// /}" ] || continue
  holds_tmux "$pids" && continue

  list=${pids% }
  procs=$(ps -o pid=,args= -p "${list// /,}" 2>/dev/null | tr -s ' \n' ' ' | cut -c1-300)
  procs=${procs# }
  procs=${procs% }
  # shellcheck disable=SC2086 # a list of pids
  kill $pids 2>/dev/null
  how=""
  for _ in $(seq 20); do
    [ -z "$(cat "$dir/cgroup.procs" 2>/dev/null)" ] && break
    sleep 0.1
  done
  if [ -n "$(cat "$dir/cgroup.procs" 2>/dev/null)" ]; then
    echo 1 >"$dir/cgroup.kill" || stop "could not end terminal-$id (holding: $procs); see $dir/cgroup.procs"
    how=" with KILL, TERM ignored for 2 s"
  fi
  event_log_note rex_reap "reaped terminal-$id$how: $procs"
  # Rex removes a terminal's cgroup as it closes, which this one's job
  # prevented.
  rmdir "$dir" 2>/dev/null
done
