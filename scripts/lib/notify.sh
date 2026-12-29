# shellcheck shell=bash
#
#   . "$(dirname "$0")/lib/notify.sh"    after event_log.sh, whose log it uses
#   notify "periodic: atuin failed" "exit 1: no route to host"
#   push "vm: sync failed" "no route to host"
#
# Both log a failure to deliver and return 1.

# notify <title> <message>: a desktop notification. Through argv, so quotes
# in a message cannot break the AppleScript.
notify() {
  if [ "$(uname)" = Darwin ]; then
    osascript -e 'on run argv' -e 'display notification (item 2 of argv) with title (item 1 of argv)' -e 'end run' "$1" "$2" >/dev/null \
      || {
        log "ERROR notification failed: $1: $2"
        return 1
      }
  else
    notify-send "$1" "$2" || {
      log "ERROR notification failed (notify-send): $1: $2"
      return 1
    }
  fi
}

PUSHOVER=~/.config/pushover

# push <title> <message>: a notification on my phone, through Pushover.
push() {
  local token user
  token=$(cat "$PUSHOVER/token") && user=$(cat "$PUSHOVER/user") \
    && curl -sS --fail --max-time 10 -o /dev/null \
      --form-string "token=$token" --form-string "user=$user" \
      --form-string "title=$1" --form-string "message=$2" \
      https://api.pushover.net/1/messages.json \
    || {
      log "ERROR push to the phone failed: $1: $2"
      return 1
    }
}
