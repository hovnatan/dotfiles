#!/usr/bin/env bash
# The eye-break timing (when a break is due, what counts as rest, what the
# menu bar and edge tab show, what a reload keeps) on a made-up clock, and
# display_wake.lua's reading of saved hs.caffeinate.currentAssertions() answers. None of
# it makes a Hammerspoon call there, so this needs no macOS UI and runs in CI
# on Linux and macOS. eye_breaks.lua and the canvases it draws
# (eye_breaks_draw.lua) are checked by hand on a Mac.
#
# One Lua file per behaviour, sharing eye_breaks_harness.lua; each stops at
# its first failed check.
set -euo pipefail
REPO=$(cd "$(dirname "$0")/../.." && pwd)
. "$REPO/scripts/lib/event_log.sh"

# Keep CI output in the checkout; an installed ~/.dotfiles is not required.
EVENT_LOG_ROOT="$REPO/.logs"
event_log_start eye_breaks_test --no-prune
log "regression log: $EVENT_LOG_FILE"
command -v lua >/dev/null || {
  log "ERROR: lua is missing; it is in the Nix package set (nix/flake.nix): nix profile upgrade nix"
  exit 1
}
for test in eye_breaks_test eye_breaks_video_test eye_breaks_saved_test display_wake_test; do
  lua "$REPO/scripts/tests/$test.lua" "$REPO" "$EVENT_LOG_FILE"
done
