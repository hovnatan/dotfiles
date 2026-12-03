# shellcheck shell=bash
#
#   . "$(dirname "$0")/lib/event_log.sh"
#   event_log_start appearance_sh
#   log "theme -> gruvbox-dark"
#   -> ~/.dotfiles/.logs/20260930_002944_appearance_sh/events.log
#      2026-09-30T00:29:44Z theme -> gruvbox-dark
#
# One directory per run, named by its UTC start, or per UTC day for what
# runs many times a day (event_log_daily). The first log started on a UTC
# day also prunes the old ones (prune_logs.sh).
#
# Runs under bash 3.2 too: from Hammerspoon and launchd `env bash` finds
# macOS's own.

EVENT_LOG_ROOT="$HOME/.dotfiles/.logs"

_event_log_time() {
  if [ "${BASH_VERSINFO[0]}" -gt 4 ] \
    || { [ "${BASH_VERSINFO[0]}" -eq 4 ] && [ "${BASH_VERSINFO[1]}" -ge 2 ]; }; then
    TZ=UTC printf -v "$1" "%($2)T" -1
  else
    printf -v "$1" '%s' "$(date -u "+$2")"
  fi
}

# event_log_pruned <YYYYMMDD>: whether the logs were pruned on that UTC day.
event_log_pruned() {
  local last=
  if [ -f "$EVENT_LOG_ROOT/.pruned" ]; then
    IFS= read -r last <"$EVENT_LOG_ROOT/.pruned" || true
  fi
  [ "$last" = "$1" ]
}

# event_log_prune: prune the old logs unless that was done today.
event_log_prune() {
  local today
  _event_log_time today '%Y%m%d'
  event_log_pruned "$today" || "$(dirname "${BASH_SOURCE[0]}")/../prune_logs.sh"
}

# event_log_start <name> [--no-prune]: make this run's directory and its
# events.log, empty until the first line; sets EVENT_LOG_FILE. A prune that
# fails fails the caller.
event_log_start() {
  local now dir
  _event_log_time now '%Y%m%d_%H%M%S'
  dir="$EVENT_LOG_ROOT/${now}_$1"
  EVENT_LOG_FILE="$dir/events.log"
  mkdir -p "$dir" || return 1
  : >>"$EVENT_LOG_FILE" || return 1
  [ "${2:-}" = "--no-prune" ] || event_log_prune || return 1
}

# event_log_daily <name> [--no-prune]: as event_log_start, but one directory
# per UTC day, named by the day's first event.
#
#   13:40 first event today  -> 20260930_134002_claude_ntfy/ is made
#   13:52, 18:07, ...        -> the same directory, found by its day
#   00:03 tomorrow           -> 20261001_000311_claude_ntfy/
event_log_daily() {
  local today dir
  _event_log_time today '%Y%m%d'
  for dir in "$EVENT_LOG_ROOT/${today}_"[0-9][0-9][0-9][0-9][0-9][0-9]"_$1"; do
    if [ -d "$dir" ]; then
      EVENT_LOG_FILE="$dir/events.log"
      return 0
    fi
  done
  event_log_start "$@"
}

# event_log_note <name> <message...>: one line in today's log of <name>,
# nothing on stdout, no prune.
event_log_note() {
  local name=$1
  shift
  event_log_daily "$name" --no-prune || return 1
  log "$@" >/dev/null
}

# log <message>: a UTC-stamped line, to the log and to stdout.
log() {
  local stamp
  _event_log_time stamp '%Y-%m-%dT%H:%M:%SZ'
  printf '%s %s\n' "$stamp" "$*" >>"$EVENT_LOG_FILE"
  printf '%s %s\n' "$stamp" "$*"
}

# die <message>: how a script with a log ends on a state it did not expect:
# the message as an ERROR line, in the log and on stderr, and exit 1. Calls
# log, so a log must be started first (event_log_start or event_log_daily).
die() {
  log "ERROR $*" >&2
  exit 1
}
