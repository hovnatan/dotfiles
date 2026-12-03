#!/usr/bin/env bash
#
# `open` hands the calling shell's environment to an app it starts, and the
# app hands it on to everything it starts in turn. With an empty environment
# launchd fills in the app's, as for a Dock launch: the standard set (HOME,
# USER, LOGNAME, SHELL from the directory, TMPDIR, PATH, ...) plus the user
# domain's `launchctl setenv` variables, SSH_AUTH_SOCK among them. Passing
# none of the caller's keeps each value launchd's own: a kept SHELL was the
# caller's (Nix bash from a Claude Code Bash tool) where the Dock gives /bin/zsh.

set -euo pipefail

[ "$(uname)" = "Darwin" ] || {
  echo "open_clean.sh: macOS only" >&2
  exit 1
}
[ $# -gt 0 ] || {
  echo "usage: open_clean.sh <open(1) arguments>, e.g. -a Hammerspoon" >&2
  exit 1
}

. "$(dirname "$0")/../lib/event_log.sh"
event_log_start open_clean

log "open $* (empty env; launchd fills it in)"
env -i /usr/bin/open "$@"
log "launched"
