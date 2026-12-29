#!/usr/bin/env bash
# hov_shared_sync.sh -- keep ~/hov-shared on a Mac in step with the folder of
# a Dropbox app, through rclone's remote "dropbox".
#
#   launchd, every 5 minutes --> hov_shared_sync.sh
#     ~/hov-shared  <--rclone bisync-->  dropbox:
#
# A synced folder, not the mount a Linux box has (dropbox-mount.service): a
# program in a terminal may read neither the Dropbox app's own folder nor a
# network volume, which an rclone nfsmount is, without a macOS permission that
# opens far more than this one folder.
#
#   hov_shared_sync.sh setup   once per machine, after `rclone config`: the
#                              first sync, which deletes nothing (of two
#                              versions of a file the newer stays), then the
#                              launch agent. Run it again where a failed sync
#                              says so.
#   hov_shared_sync.sh         one sync. A file changed on both sides is kept
#                              twice, as <name>.conflict1 and .conflict2. More
#                              than half the files gone on one side stops it.
#   hov_shared_sync.sh force   one sync that lets those deletions through.
#
# State: ~/.local/state/hov-shared-sync/, bisync's listings and `failing`,
# there while syncs fail.
# Log: ~/.dotfiles/.logs/<UTC day>_hov_shared_sync/events.log, a line per file
# moved and per failure, with a failed sync's output beside it. The first
# failure and the recovery are notifications too.
set -uo pipefail

REMOTE=dropbox:
FOLDER=$HOME/hov-shared
STATE=$HOME/.local/state/hov-shared-sync
LABEL=com.hovnatan.hov-shared-sync

# shellcheck source=scripts/lib/event_log.sh
. "$(dirname "$0")/../lib/event_log.sh"
event_log_daily hov_shared_sync || exit 1

die() {
  log "ERROR $*" >&2
  exit 1
}

notify() {
  osascript -e 'on run argv' -e 'display notification (item 2 of argv) with title (item 1 of argv)' -e 'end run' "$1" "$2" >/dev/null \
    || log "ERROR notification failed: $1: $2"
}

# The listings are what tells a deletion from a new file: not in rclone's
# default place, ~/Library/Caches, which macOS may empty.
bisync() {
  rclone bisync "$FOLDER" "$REMOTE" --workdir "$STATE" --exclude .DS_Store \
    --resilient --recover --max-lock 10m --log-level INFO --stats 0 --color NEVER "$@"
}

sync() {
  local out kept why
  out=$(mktemp) || return 1
  if bisync "$@" >"$out" 2>&1; then
    sed -nE 's/^[^ ]+ [^ ]+ INFO +: (.*: (Copied|Deleted|Moved|Renamed|Updated).*)$/\1/p' "$out" | while IFS= read -r line; do log "$line"; done
    rm "$out"
    if [ -e "$STATE/failing" ]; then
      rm "$STATE/failing"
      log "recovered"
      notify "hov-shared: syncing again" "the last sync passed"
    fi
    return 0
  fi

  # A crashed sync's lock runs out by itself (--max-lock).
  if grep -q 'prior lock file found' "$out"; then
    rm "$out"
    log "another sync is running; leaving"
    return 0
  fi

  kept="$(dirname "$EVENT_LOG_FILE")/$(date -u +%H%M%S)_bisync.log"
  mv "$out" "$kept"
  why=$(sed -nE 's/^[^ ]+ [^ ]+ (ERROR|CRITICAL|NOTICE) *: //p' "$kept" | head -n 1 | cut -c1-200)
  why=${why:-rclone gave no reason}
  if grep -q 'too many deletes' "$kept"; then
    why="more than half the files are gone on one side. Put them back, or if you meant it: $0 force"
  elif grep -q 'Must run --resync' "$kept"; then
    why="$why. To start over: $0 setup"
  fi
  log "FAIL $why; output: $kept"
  [ -e "$STATE/failing" ] || notify "hov-shared: sync failed" "$why"
  : >"$STATE/failing"
  return 1
}

command -v rclone >/dev/null || die "rclone is not on PATH (nix/packages.nix: run dotup)"

case ${1:-} in
  "" | force)
    [ -d "$STATE" ] || die "not set up on this machine: $0 setup"
    sync ${1:+--force}
    ;;
  setup)
    [ "$(uname)" = Darwin ] || die "macOS only: a Linux box mounts the folder (README.md)"
    rclone listremotes | grep -qx "$REMOTE" || die "rclone has no remote '$REMOTE' here: rclone config (README.md)"
    mkdir -p "$FOLDER" "$STATE" ~/Library/LaunchAgents || exit 1
    sync --resync --resync-mode newer || exit 1
    ln -sf ~/.dotfiles/home/Library/LaunchAgents/"$LABEL".plist ~/Library/LaunchAgents/
    if launchctl print "gui/$(id -u)/$LABEL" >/dev/null 2>&1; then
      log "set up; the launch agent runs already"
    else
      launchctl bootstrap "gui/$(id -u)" ~/Library/LaunchAgents/"$LABEL".plist || die "launchd did not take $LABEL (above)"
      log "set up; syncs every 5 minutes"
    fi
    ;;
  *) die "usage: $0 [setup|force]" ;;
esac
