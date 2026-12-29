# shellcheck shell=bash
#
#   . "$(dirname "$0")/lib/notify.sh"    after event_log.sh, whose log it uses
#   notify "periodic: atuin failed" "exit 1: no route to host"

# notify <title> <message>: a desktop notification. Through argv, so quotes
# in a message cannot break the AppleScript.
notify() {
  if [ "$(uname)" = Darwin ]; then
    osascript -e 'on run argv' -e 'display notification (item 2 of argv) with title (item 1 of argv)' -e 'end run' "$1" "$2" >/dev/null \
      || log "ERROR notification failed: $1: $2"
  else
    notify-send "$1" "$2" || log "ERROR notification failed (notify-send): $1: $2"
  fi
}
