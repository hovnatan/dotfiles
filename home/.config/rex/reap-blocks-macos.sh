#!/usr/bin/env bash
# The Mac half of reap-blocks.sh, which hands over here: end what a closed
# Rex block left running, as well as a Mac allows.
#
#   reap-blocks-macos.sh [server endpoint]     default: the rex command's own
#
# A Mac has no cgroups, so nothing records which block a job came from. What
# it keeps is the environment Rex gave the block's program, inherited by the
# job:
#
#   ps -E: pid 812, ppid 1, REX_SERVER=<endpoint> REX_BLOCK=block:01a2..d7
#     parent is launchd               -> detached: nothing else will end it
#     no REX_SERVER, or another's     -> not this server's:  keep
#     block:01a2..d7 is a live block  -> its block's:        keep
#     it has a TMUX variable          -> a tmux pane's, for
#                                        reap-panes-macos.sh: keep
#     it is a tmux server             -> sessions to lose:   keep
#     otherwise                       -> block gone:         stop
#
# REX_SERVER is the server's own variable, set by what started it (the app,
# `rex server start`, a rex command) and passed on to every block. A server
# from a bare `rex server run` has none, so its blocks' jobs cannot be told
# from another server's: refused below.
#
# Best effort, and the gaps are a Mac's, as in reap-panes-macos.sh:
#   - ps hides the environment of Apple-signed binaries (/bin/sleep,
#     /usr/bin/ssh): such a job is not seen and runs on. Nix-built ones are.
#   - a job that clears its environment is not seen either.
#   - a helper shared with other blocks (gpg-agent, an ssh control master)
#     goes with the block that first started it, and so does an app opened
#     there with plain `open` (scripts/macos/open_clean.sh gives it none of
#     the block's environment). Each stop is logged for that reason.
#
# Each stop goes to the log, the job's arguments but not its environment,
# which may hold secrets (~/.dotfiles/.logs/<UTC day>_rex_reap/events.log):
#   2026-12-14T20:37:30Z reaped pid 812 (block:01a2..d7): node proxy.js
set -u

# shellcheck source=scripts/lib/event_log.sh
. "${0%/*}/../../../scripts/lib/event_log.sh"

stop() {
  event_log_note rex_reap "FAILED $*"
  echo "reap-blocks-macos.sh: $*" >&2
  exit 1
}

for tool in rex jq; do
  command -v "$tool" >/dev/null || stop "$tool is not on PATH ($PATH)"
done
rex=(rex --autostart=false)
[ $# -eq 0 ] || rex+=(-S "$1")

# Processes first, Rex after: a block born in between is then in the list of
# blocks, where the other order would read its first job as a closed block's.
listing=$(ps -Eww -U "$(id -u)" -o pid=,ppid=,command=) \
  || stop "ps could not list this user's processes"

# No answer is a server gone, or one that cannot be reached: nothing here can
# tell what is live, so stop nothing. The listener's next start comes back.
status=$("${rex[@]}" server status --json 2>/dev/null) || exit 0
server=$(jq -r .pid <<<"$status")
endpoint=$(jq -r '.listeners[] | select(.primary) | .endpoint' <<<"$status")

case " $(ps -Eww -o command= -p "$server") " in
  *" REX_SERVER=$endpoint "*) ;;
  *) stop "server $server at $endpoint has no REX_SERVER=$endpoint in its environment, so its blocks pass none on and their jobs cannot be told from another server's; nothing stopped. Start it from the app or with: rex server start" ;;
esac

blocks=$("${rex[@]}" block ls -A -q --short=false 2>&1) \
  || stop "server $server at $endpoint answers but does not list its blocks, so nothing is stopped: $blocks"
blocks=" $(tr '\n' ' ' <<<"$blocks")"

block_re=' REX_BLOCK=(block:[0-9a-f-]+) '
stopped=""
while read -r pid ppid rest; do
  [ "$ppid" = 1 ] || continue
  case " $rest " in *" REX_SERVER=$endpoint "*) ;; *) continue ;; esac
  case " $rest" in *" TMUX="*) continue ;; esac
  [[ " $rest " =~ $block_re ]] || continue
  block=${BASH_REMATCH[1]}
  case $blocks in *" $block "*) continue ;; esac

  args=$(ps -o command= -p "$pid") || continue
  case ${args%% *} in tmux | tmux: | */tmux) continue ;; esac

  kill "$pid" 2>/dev/null || continue
  event_log_note rex_reap "reaped pid $pid ($block): $(cut -c1-300 <<<"$args")"
  stopped+=" $pid"
done <<<"$listing"

# What ignored the TERM. launchd reaps it, so the pid does not linger.
[ -n "$stopped" ] || exit 0
sleep 1
for pid in $stopped; do
  kill -0 "$pid" 2>/dev/null || continue
  kill -KILL "$pid" 2>/dev/null && event_log_note rex_reap "reaped pid $pid with KILL: it ignored TERM"
done
