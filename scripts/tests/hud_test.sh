#!/usr/bin/env bash
# hud.lua and cmd_switcher.lua (through real panel.lua, windowd.lua and
# shortcuts_registry.lua) against Hammerspoon doubles, so no macOS UI or
# Hammerspoon is needed and it runs in CI on Linux and macOS.
set -euo pipefail
REPO=$(cd "$(dirname "$0")/../.." && pwd)
. "$REPO/scripts/lib/event_log.sh"

EVENT_LOG_ROOT="$REPO/.logs"
event_log_start hud_test --no-prune
log "regression log: $EVENT_LOG_FILE"
for cmd in lua node; do
  command -v "$cmd" >/dev/null || {
    log "ERROR: $cmd is missing; it is in the Nix package set (nix/flake.nix): nix profile upgrade nix"
    exit 1
  }
done
for test in hud_test hud_panel_test hud_eye_breaks_test hud_rows_test hud_rex_test hud_palette_test hud_windows_test hud_switch_test hud_app_switch_test hud_search_test hud_icons_test chrome_tabs_test chrome_tabs_links_test chrome_names_test; do
  lua "$REPO/scripts/tests/$test.lua" "$REPO" "$EVENT_LOG_FILE"
done
node "$REPO/scripts/tests/hud_page_test.js" "$REPO" "$EVENT_LOG_FILE"
node "$REPO/scripts/tests/hud_page_icons_test.js" "$REPO" "$EVENT_LOG_FILE"
node "$REPO/scripts/tests/chrome_hud_extension_test.mjs" "$REPO" "$EVENT_LOG_FILE"
node "$REPO/scripts/tests/chrome_hud_extension_background_test.mjs" "$REPO" "$EVENT_LOG_FILE"
node "$REPO/scripts/tests/chrome_hud_window_names_test.mjs" "$REPO" "$EVENT_LOG_FILE"
node "$REPO/scripts/tests/chrome_hud_window_sets_test.mjs" "$REPO" "$EVENT_LOG_FILE"
node "$REPO/scripts/tests/chrome_hud_button_test.mjs" "$REPO" "$EVENT_LOG_FILE"
