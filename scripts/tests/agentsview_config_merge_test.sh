#!/usr/bin/env bash
#
# agentsview_config_merge_test.sh -- tests scripts/agentsview_config_merge.py
# (merging public defaults and [[remote_hosts]] into ~/.agentsview/config.toml
# while preserving secrets/tables, skipping self, refusing symlinks and
# malformed configs). Needs python3 (3.11+); under 1 s.
set -euo pipefail
REPO=$(cd "$(dirname "$0")/../.." && pwd)
# shellcheck source=scripts/lib/event_log.sh
. "$REPO/scripts/lib/event_log.sh"

# Keep the log in the checkout; an installed ~/.dotfiles is not required.
EVENT_LOG_ROOT="$REPO/.logs"
event_log_start agentsview_config_merge_test --no-prune
log "regression log: $EVENT_LOG_FILE"
command -v python3 >/dev/null || {
  log "ERROR: python3 is missing; it is in the Nix package set (nix/flake.nix): nix profile upgrade nix"
  exit 1
}
python3 "$REPO/scripts/tests/agentsview_config_merge_test.py" "$REPO" "$EVENT_LOG_FILE"
