#!/usr/bin/env bash
# chrome_extensions/new_tabs/: its content script on a fake DOM and its tab
# mover on a fake chrome.tabs, so no Chrome is needed and it runs in CI on
# Linux and macOS.
set -euo pipefail
REPO=$(cd "$(dirname "$0")/../.." && pwd)
. "$REPO/scripts/lib/event_log.sh"

EVENT_LOG_ROOT="$REPO/.logs"
event_log_start chrome_new_tabs_extension_test --no-prune
log "regression log: $EVENT_LOG_FILE"
command -v node >/dev/null || {
  log "ERROR: node is missing; it is in the Nix package set (nix/flake.nix): nix profile upgrade nix"
  exit 1
}
node "$REPO/scripts/tests/chrome_new_tabs_extension_links_test.mjs" "$REPO" "$EVENT_LOG_FILE"
node "$REPO/scripts/tests/chrome_new_tabs_extension_rightmost_test.mjs" "$REPO" "$EVENT_LOG_FILE"
node "$REPO/scripts/tests/chrome_new_tabs_extension_action_log_test.mjs" "$REPO" "$EVENT_LOG_FILE"
