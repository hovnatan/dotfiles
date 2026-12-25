#!/usr/bin/env bash
# Hammerspoon 2's config (home/.config/Hammerspoon2/) against doubles, so no macOS UI is
# needed and it runs on Linux and macOS: scripts/tests/hs2_*_test.js, one after another.
set -euo pipefail
REPO=$(cd "$(dirname "$0")/../.." && pwd)
. "$REPO/scripts/lib/event_log.sh"

EVENT_LOG_ROOT="$REPO/.logs"
event_log_start hs2_test --no-prune
log "regression log: $EVENT_LOG_FILE"
command -v node >/dev/null || {
  log "ERROR: node is missing; it is in the Nix package set (nix/flake.nix): nix profile upgrade nix"
  exit 1
}
status=0
for test in "$REPO"/scripts/tests/hs2_*_test.js; do
  node "$test" "$REPO" "$EVENT_LOG_FILE" || status=1
done
exit "$status"
