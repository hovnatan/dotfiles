#!/usr/bin/env bash
# force_us_layout.lua: the Spotlight panel opening switches to the U.S. keyboard,
# after a Siri AI restart too. Against Hammerspoon doubles, so it runs in CI on
# Linux and macOS.
set -euo pipefail
REPO=$(cd "$(dirname "$0")/../.." && pwd)
. "$REPO/scripts/lib/event_log.sh"

# Keep CI output in the checkout; an installed ~/.dotfiles is not required.
EVENT_LOG_ROOT="$REPO/.logs"
event_log_start force_us_layout_test --no-prune
log "regression log: $EVENT_LOG_FILE"
command -v lua >/dev/null || {
  log "ERROR: lua is missing; it is in the Nix package set (nix/flake.nix): nix profile upgrade nix"
  exit 1
}
lua "$REPO/scripts/tests/force_us_layout_test.lua" "$REPO" "$EVENT_LOG_FILE"
