#!/usr/bin/env bash
# task_runner.lua, the one way the Hammerspoon modules run a command, against
# an hs.task double, so no Hammerspoon is needed and it runs in CI on Linux
# and macOS: streamed output handed to done, and a command that hangs, cannot
# start, writes what is not UTF-8 or is cancelled.
set -euo pipefail
REPO=$(cd "$(dirname "$0")/../.." && pwd)
. "$REPO/scripts/lib/event_log.sh"

EVENT_LOG_ROOT="$REPO/.logs"
event_log_start task_runner_test --no-prune
log "regression log: $EVENT_LOG_FILE"
command -v lua >/dev/null || {
  log "ERROR: lua is missing; it is in the Nix package set (nix/flake.nix): nix profile upgrade nix"
  exit 1
}
lua "$REPO/scripts/tests/task_runner_test.lua" "$REPO" "$EVENT_LOG_FILE"
