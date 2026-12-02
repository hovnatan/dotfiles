#!/usr/bin/env bash
# hud.lua and cmd_switcher.lua (through real panel.lua, alttab.lua and
# shortcuts_registry.lua) against Hammerspoon doubles, so no macOS UI or
# Hammerspoon is needed and it runs in CI on Linux and macOS.
set -euo pipefail
REPO=$(cd "$(dirname "$0")/../.." && pwd)
. "$REPO/scripts/lib/event_log.sh"

EVENT_LOG_ROOT="$REPO/.logs"
event_log_start hud_test --no-prune
log "regression log: $EVENT_LOG_FILE"
command -v lua >/dev/null || {
  log "ERROR: lua is missing; it is in the Nix package set (nix/flake.nix): nix profile upgrade nix"
  exit 1
}
for test in hud_test hud_rows_test hud_switch_test; do
  lua "$REPO/scripts/tests/$test.lua" "$REPO" "$EVENT_LOG_FILE"
done
