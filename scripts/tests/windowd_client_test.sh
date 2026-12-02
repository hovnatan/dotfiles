#!/usr/bin/env bash
# home/.hammerspoon/windowd.lua against a double of hs.ipc's message port,
# so neither Hammerspoon nor the daemon is needed and it runs in CI on Linux
# and macOS: what each call sends, what it makes of each reply, and that a
# daemon that is down, silent or refusing is raised with what to do.
set -euo pipefail
REPO=$(cd "$(dirname "$0")/../.." && pwd)
. "$REPO/scripts/lib/event_log.sh"

# Keep CI output in the checkout; an installed ~/.dotfiles is not required.
EVENT_LOG_ROOT="$REPO/.logs"
event_log_start windowd_client_test --no-prune
log "regression log: $EVENT_LOG_FILE"
command -v lua >/dev/null || {
  log "ERROR: lua is missing; it is in the Nix package set (nix/flake.nix): nix profile upgrade nix"
  exit 1
}
lua "$REPO/scripts/tests/windowd_client_test.lua" "$REPO" "$EVENT_LOG_FILE"
