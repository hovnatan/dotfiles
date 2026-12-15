#!/usr/bin/env bash
#
# agy_title_test.sh -- scripts/agy_title.sh against synthetic agy JSON
# payloads.
set -u

# shellcheck source=scripts/tests/lib.sh
. "$(dirname "$0")/lib.sh"
. "$REPO/scripts/lib/event_log.sh"
event_log_start agy_title_test --no-prune

WORK=$(mktemp -d)
trap 'rm -rf "$WORK"' EXIT
H="$WORK/home"
mkdir -p "$H"

title_of() {
  HOME="$H" "$REPO/scripts/agy_title.sh" <<<"$1"
}

expect() { # <what> <json> <wanted>
  local got
  got=$(title_of "$2" 2>&1) && [ "$got" = "$3" ] && pass "$1 -> $3" \
    || fail "$1: wanted '$3', got '$got'"
}

expect "idle with title" \
  '{"agent_state":"idle","conversation_title":"Review mpv commit","cwd":"/tmp/proj"}' \
  "agy: Review mpv commit"

expect "working state" \
  '{"agent_state":"working","conversation_title":"Review mpv commit"}' \
  "* agy: Review mpv commit"

expect "tool_use state" \
  '{"agent_state":"tool_use","conversation_title":"Review mpv commit"}' \
  "* agy: Review mpv commit"

expect "reviewing state" \
  '{"agent_state":"reviewing","conversation_title":"Review mpv commit"}' \
  "? agy: Review mpv commit"

expect "authenticating state" \
  '{"agent_state":"authenticating","conversation_title":"Review mpv commit"}' \
  "? agy: Review mpv commit"

expect "error state" \
  '{"agent_state":"error","conversation_title":"Review mpv commit"}' \
  "! agy: Review mpv commit"

expect "no title falls back to workspace.current_dir basename" \
  '{"agent_state":"idle","workspace":{"current_dir":"/tmp/work/.dotfiles"}}' \
  "agy: .dotfiles"

expect "no title with cwd = HOME uses ~" \
  "{\"agent_state\":\"idle\",\"cwd\":\"$H\"}" \
  "agy: ~"

expect "no title and no cwd" \
  '{"agent_state":"idle"}' \
  "agy"

expect "long title truncated to 36 chars" \
  '{"agent_state":"idle","conversation_title":"1234567890123456789012345678901234567890"}' \
  "agy: 123456789012345678901234567890123..."

expect "shell metacharacters stay literal" \
  '{"agent_state":"idle","conversation_title":"$(echo pwn) '\''q'\'' \"dq\""}' \
  "agy: \$(echo pwn) 'q' \"dq\""

if title_of "not json" >/dev/null 2>&1; then
  fail "invalid JSON should fail"
else
  pass "invalid JSON exits non-zero"
fi

finish
