#!/usr/bin/env bash
#
# agy_title_test.sh -- scripts/agy_title.sh against synthetic agy JSON
# payloads, inside and outside tmux.
set -u

# shellcheck source=scripts/tests/lib.sh
. "$(dirname "$0")/lib.sh"
. "$REPO/scripts/lib/event_log.sh"
event_log_start agy_title_test --no-prune

WORK=$(mktemp -d)
trap 'rm -rf "$WORK"' EXIT
H="$WORK/home"
mkdir -p "$H/.config/dotfiles"
echo mbp >"$H/.config/dotfiles/machine-name"

run_in_tmux() {
  HOME="$H" TMUX="/tmp/tmux-test,1,0" "$REPO/scripts/agy_title.sh" <<<"$1"
}

run_no_tmux() {
  HOME="$H" TMUX="" "$REPO/scripts/agy_title.sh" <<<"$1"
}

expect_tmux() { # <what> <json> <wanted>
  local got
  got=$(run_in_tmux "$2" 2>&1) && [ "$got" = "$3" ] && pass "tmux: $1 -> $3" \
    || fail "tmux: $1: wanted '$3', got '$got'"
}

expect_no_tmux() { # <what> <json> <wanted>
  local got
  got=$(run_no_tmux "$2" 2>&1) && [ "$got" = "$3" ] && pass "no-tmux: $1 -> $3" \
    || fail "no-tmux: $1: wanted '$3', got '$got'"
}

expect_tmux "idle with title" \
  '{"agent_state":"idle","conversation_title":"Review mpv commit","cwd":"/tmp/proj"}' \
  "agy: Review mpv commit"

expect_tmux "working state" \
  '{"agent_state":"working","conversation_title":"Review mpv commit"}' \
  "* agy: Review mpv commit"

expect_tmux "tool_use state" \
  '{"agent_state":"tool_use","conversation_title":"Review mpv commit"}' \
  "* agy: Review mpv commit"

expect_tmux "reviewing state" \
  '{"agent_state":"reviewing","conversation_title":"Review mpv commit"}' \
  "? agy: Review mpv commit"

expect_tmux "authenticating state" \
  '{"agent_state":"authenticating","conversation_title":"Review mpv commit"}' \
  "? agy: Review mpv commit"

expect_tmux "error state" \
  '{"agent_state":"error","conversation_title":"Review mpv commit"}' \
  "! agy: Review mpv commit"

expect_tmux "no title falls back to workspace.current_dir basename" \
  '{"agent_state":"idle","workspace":{"current_dir":"/tmp/work/.dotfiles"}}' \
  "agy: .dotfiles"

expect_tmux "no title with cwd = HOME uses ~" \
  "{\"agent_state\":\"idle\",\"cwd\":\"$H\"}" \
  "agy: ~"

expect_tmux "no title and no cwd" \
  '{"agent_state":"idle"}' \
  "agy"

expect_tmux "long title truncated to 36 chars" \
  '{"agent_state":"idle","conversation_title":"1234567890123456789012345678901234567890"}' \
  "agy: 123456789012345678901234567890123..."

expect_tmux "shell metacharacters stay literal" \
  '{"agent_state":"idle","conversation_title":"$(echo pwn) '\''q'\'' \"dq\""}' \
  "agy: \$(echo pwn) 'q' \"dq\""

expect_no_tmux "prepends machine name outside tmux" \
  '{"agent_state":"working","conversation_title":"Review mpv commit"}' \
  "(mbp) * agy: Review mpv commit"

if run_in_tmux "not json" >/dev/null 2>&1; then
  fail "invalid JSON should fail"
else
  pass "invalid JSON exits non-zero"
fi

finish
