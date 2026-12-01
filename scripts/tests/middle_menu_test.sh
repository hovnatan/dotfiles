#!/usr/bin/env bash
# middle_menu.lua and cmd_switcher.lua (through real panel.lua, alttab.lua and
# shortcuts_registry.lua) against Hammerspoon doubles, so no macOS UI or
# Hammerspoon is needed and it runs in CI on Linux and macOS.
set -euo pipefail
REPO=$(cd "$(dirname "$0")/../.." && pwd)
. "$REPO/scripts/lib/event_log.sh"

EVENT_LOG_ROOT="$REPO/.logs"
event_log_start middle_menu_test --no-prune
log "regression log: $EVENT_LOG_FILE"
command -v lua >/dev/null || {
  log "ERROR: lua is missing; it is in the Nix package set (nix/flake.nix): nix profile upgrade nix"
  exit 1
}
lua "$REPO/scripts/tests/middle_menu_test.lua" "$REPO" "$EVENT_LOG_FILE"
