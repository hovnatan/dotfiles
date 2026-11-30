#!/usr/bin/env bash
# What mic_mute.lua does on Option+M tap/hold, menubar click, device hotplug,
# external mute changes, and screen lock, against Hammerspoon doubles, so no
# macOS audio hardware or Hammerspoon is needed and it runs in CI on Linux and
# macOS.
set -euo pipefail
REPO=$(cd "$(dirname "$0")/../.." && pwd)
. "$REPO/scripts/lib/event_log.sh"

# Keep CI output in the checkout; an installed ~/.dotfiles is not required.
EVENT_LOG_ROOT="$REPO/.logs"
event_log_start mic_mute_test --no-prune
log "regression log: $EVENT_LOG_FILE"
command -v lua >/dev/null || {
  log "ERROR: lua is missing; it is in the Nix package set (nix/flake.nix): nix profile upgrade nix"
  exit 1
}
lua "$REPO/scripts/tests/mic_mute_test.lua" "$REPO" "$EVENT_LOG_FILE"
