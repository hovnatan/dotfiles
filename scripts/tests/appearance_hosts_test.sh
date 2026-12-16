#!/usr/bin/env bash
# What a switch between light and dark on the Mac runs, here and on the
# hosts Rex connects to (appearance.lua, appearance_hosts.lua), against
# Hammerspoon doubles, so no Mac, host or Hammerspoon is needed and it runs
# in CI on Linux and macOS.
set -euo pipefail
REPO=$(cd "$(dirname "$0")/../.." && pwd)
. "$REPO/scripts/lib/event_log.sh"

# Keep CI output in the checkout; an installed ~/.dotfiles is not required.
EVENT_LOG_ROOT="$REPO/.logs"
event_log_start appearance_hosts_test --no-prune
log "regression log: $EVENT_LOG_FILE"
command -v lua >/dev/null || {
  log "ERROR: lua is missing; it is in the Nix package set (nix/flake.nix): nix profile upgrade nix"
  exit 1
}
lua "$REPO/scripts/tests/appearance_hosts_test.lua" "$REPO" "$EVENT_LOG_FILE"
