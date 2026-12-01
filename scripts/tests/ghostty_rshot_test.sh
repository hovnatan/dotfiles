#!/usr/bin/env bash
# Ghostty SSH Ctrl+V image upload (ghostty_rshot_core.lua and ghostty_rshot.lua)
# against Hammerspoon doubles, so no macOS UI, Ghostty, ssh or Hammerspoon is
# needed and it runs in CI on Linux and macOS.
set -euo pipefail
REPO=$(cd "$(dirname "$0")/../.." && pwd)
. "$REPO/scripts/lib/event_log.sh"

# Keep CI output in the checkout; an installed ~/.dotfiles is not required.
EVENT_LOG_ROOT="$REPO/.logs"
event_log_start ghostty_rshot_test --no-prune
log "regression log: $EVENT_LOG_FILE"
command -v lua >/dev/null || {
  log "ERROR: lua is missing; it is in the Nix package set (nix/flake.nix): nix profile upgrade nix"
  exit 1
}
for test in ghostty_rshot_core_test ghostty_rshot_test; do
  lua "$REPO/scripts/tests/$test.lua" "$REPO" "$EVENT_LOG_FILE"
done
