#!/usr/bin/env bash
#
# nas_pget_test.sh -- tests scripts/nas_pget.py against the machine's own
# sftp-server, behind an ssh of the test's own (nas_pget_test.py has the
# list). No NAS and no network. Needs python3 and OpenSSH's sftp-server;
# under 10 s, its checks side by side.
set -euo pipefail
REPO=$(cd "$(dirname "$0")/../.." && pwd)
# shellcheck source=scripts/lib/event_log.sh
. "$REPO/scripts/lib/event_log.sh"

# Keep the log in the checkout; an installed ~/.dotfiles is not required.
EVENT_LOG_ROOT="$REPO/.logs"
event_log_start nas_pget_test --no-prune
log "regression log: $EVENT_LOG_FILE"
python3 "$REPO/scripts/tests/nas_pget_test.py" "$REPO" "$EVENT_LOG_FILE"
