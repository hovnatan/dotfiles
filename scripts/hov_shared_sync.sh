#!/usr/bin/env bash
# hov_shared_sync.sh -- keep ~/hov-shared in step with the folder of a Dropbox
# app, through rclone's remote "dropbox".
#
#   launchd or a systemd timer, every 5 minutes --> hov_shared_sync.sh
#     ~/hov-shared  <--rclone bisync-->  dropbox:
#
# A synced folder and not an rclone mount: on a Mac a program in a terminal may
# read neither a network volume, which an nfsmount is, nor the Dropbox app's
# own folder without a macOS permission that opens far more than this one.
#
#   hov_shared_sync.sh setup   once per machine, after `rclone config`: the
#                              first sync, which deletes nothing (of two
#                              versions of a file the newer stays), then the
#                              launch agent or the timer. Run it again where a
#                              failed sync says so.
#   hov_shared_sync.sh         one sync. A file changed on both sides is kept
#                              twice, as <name>.conflict1 and .conflict2. More
#                              than half the files gone on one side stops it.
#   hov_shared_sync.sh force   one sync that lets those deletions through. Not
#                              all of them: rclone syncs no empty folder.
#
# State: ~/.local/state/hov-shared-sync/, bisync's listings; `failing`, there
# while syncs fail, with the reason; `announced`, there from the notification
# of a failure to the one of the recovery.
# Log: ~/.dotfiles/.logs/<UTC day>_hov_shared_sync/events.log, a line per file
# moved and per failure, with rclone's output beside it once per reason. The
# second failure in a row and the recovery from it are notifications too: on a
# Mac's screen, from Linux on my phone. A single one is mostly Dropbox's, over by
# the next sync. One that is not delivered is tried again by the next sync.
set -uo pipefail

REMOTE=dropbox:
FOLDER=$HOME/hov-shared
STATE=$HOME/.local/state/hov-shared-sync

# shellcheck source=scripts/lib/event_log.sh
. "$(dirname "$0")/lib/event_log.sh"
event_log_daily hov_shared_sync || exit 1
# shellcheck source=scripts/lib/notify.sh
. "$(dirname "$0")/lib/notify.sh"
# shellcheck source=scripts/lib/launch_agent.sh
. "$(dirname "$0")/lib/launch_agent.sh"

announce() {
  if [ "$(uname)" = Darwin ]; then
    notify "$@"
  else
    push "$(uname -n): $1" "$2"
  fi
}

# The listings are what tells a deletion from a new file: not in rclone's
# default place, ~/Library/Caches, which macOS may empty.
bisync() {
  rclone bisync "$FOLDER" "$REMOTE" --workdir "$STATE" --exclude .DS_Store \
    --resilient --recover --max-lock 10m --log-level INFO --stats 0 --color NEVER "$@"
}

sync() {
  local out kept why was page
  out=$(mktemp) || return 1
  if bisync "$@" >"$out" 2>&1; then
    sed -nE 's/^[^ ]+ [^ ]+ INFO +: (.*: (Copied|Deleted|Moved|Renamed|Updated).*)$/\1/p' "$out" | while IFS= read -r line; do log "$line"; done
    rm "$out"
    if [ -e "$STATE/failing" ]; then
      rm "$STATE/failing"
      log "recovered"
    fi
    if [ -e "$STATE/announced" ]; then
      announce "hov-shared: syncing again" "the last sync passed" && rm "$STATE/announced"
    fi
    return 0
  fi

  # A crashed sync's lock runs out by itself (--max-lock).
  if grep -q 'prior lock file found' "$out"; then
    rm "$out"
    [ $# -eq 0 ] || die "another sync is running; try again in a minute"
    log "another sync is running; leaving"
    return 0
  fi

  why=$(sed -nE 's/^[^ ]+ [^ ]+ (ERROR|CRITICAL|NOTICE) *: //p' "$out" | head -n 1)
  if [[ $why = *'<!DOCTYPE html>'* ]]; then
    page=$(sed -nE 's/.*<title>([^<]+).*/\1/p' "$out" | head -n 1 | sed 's/^Dropbox - /Dropbox error /')
    why=${why%%'<!DOCTYPE html>'*}${page:-a web page with no title}
  fi
  why=${why:0:200}
  why=${why:-rclone gave no reason}
  if grep -q 'too many deletes' "$out"; then
    why="more than half the files are gone on one side. Put them back, or if you meant it: $0 force"
  elif grep -q 'Empty current Path' "$out"; then
    why="one side has no files left, and rclone syncs no empty folder. To bring them back: $0 setup"
  elif grep -q 'Must run --resync' "$out"; then
    why="$why. To start over: $0 setup"
  fi
  was=
  [ ! -e "$STATE/failing" ] || was=$(cat "$STATE/failing")
  printf '%s\n' "$why" >"$STATE/failing"
  if [ -n "$was" ] && [ ! -e "$STATE/announced" ]; then
    announce "hov-shared: sync failed" "$why" && : >"$STATE/announced"
  fi
  if [ "$why" = "$was" ]; then
    rm "$out"
  else
    kept="$(dirname "$EVENT_LOG_FILE")/$(date -u +%H%M%S)_bisync.log"
    mv "$out" "$kept"
    why="$why; output: $kept"
  fi
  log "FAIL $why"
  return 1
}

resync() {
  sync --resync --resync-mode newer
}

command -v rclone >/dev/null || die "rclone is not on PATH (nix/packages.nix: run dotup)"

case ${1:-} in
  "" | force)
    [ -d "$STATE" ] || die "not set up on this machine: $0 setup"
    sync ${1:+--force}
    ;;
  setup)
    if [ "$(uname)" = Linux ] && [ "$(loginctl show-user "$(id -un)" -p Linger --value)" != yes ]; then
      die "the timer would stop when you log out: sudo loginctl enable-linger $(id -un), then run this again"
    fi
    rclone listremotes | grep -qx "$REMOTE" || die "rclone has no remote '$REMOTE' here: rclone config (docs/hov-shared.md)"
    if [ "$(uname)" = Linux ] && ! { [ -s "$PUSHOVER/token" ] && [ -s "$PUSHOVER/user" ]; }; then
      die "a failed sync could not be told: $PUSHOVER/token and user are missing (the private dotfiles: run dotup)"
    fi
    mkdir -p "$FOLDER" "$STATE" || exit 1
    # A resync, unlike a plain sync, fails where a file changes under it.
    resync || resync || resync || exit 1
    if [ "$(uname)" = Darwin ]; then
      load_agent com.hovnatan.hov-shared-sync || die "launchd did not take the agent (above)"
    else
      units=~/.dotfiles/home/.config/systemd/user
      systemctl --user link "$units/hov-shared-sync.service" \
        && systemctl --user enable --now "$units/hov-shared-sync.timer" \
        || die "systemd did not take hov-shared-sync (above)"
    fi
    log "set up"
    ;;
  *) die "usage: $0 [setup|force]" ;;
esac
