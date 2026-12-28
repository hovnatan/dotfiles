#!/usr/bin/env bash
# The HUD's page (home/.config/Hammerspoon2/hud_page.js) on a fake DOM, and the Chrome
# extension that names windows for it (chrome_extensions/hud/), so no macOS UI is needed
# and it runs in CI on Linux and macOS. The rest of the HUD: hs2_test.sh.
set -euo pipefail
REPO=$(cd "$(dirname "$0")/../.." && pwd)
. "$REPO/scripts/lib/event_log.sh"

EVENT_LOG_ROOT="$REPO/.logs"
event_log_start hud_test --no-prune
log "regression log: $EVENT_LOG_FILE"
command -v node >/dev/null || {
  log "ERROR: node is missing; it is in the Nix package set (nix/flake.nix): nix profile upgrade nix"
  exit 1
}
node "$REPO/scripts/tests/hud_page_test.js" "$REPO" "$EVENT_LOG_FILE"
node "$REPO/scripts/tests/hud_page_icons_test.js" "$REPO" "$EVENT_LOG_FILE"
node "$REPO/scripts/tests/hud_page_shortcuts_test.js" "$REPO" "$EVENT_LOG_FILE"
node "$REPO/scripts/tests/chrome_hud_extension_background_test.mjs" "$REPO" "$EVENT_LOG_FILE"
node "$REPO/scripts/tests/chrome_hud_window_names_test.mjs" "$REPO" "$EVENT_LOG_FILE"
node "$REPO/scripts/tests/chrome_hud_window_sets_test.mjs" "$REPO" "$EVENT_LOG_FILE"
node "$REPO/scripts/tests/chrome_hud_button_test.mjs" "$REPO" "$EVENT_LOG_FILE"
node "$REPO/scripts/tests/chrome_hud_popup_test.mjs" "$REPO" "$EVENT_LOG_FILE"
