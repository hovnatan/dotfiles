#!/usr/bin/env bash
#
# agy_statusline_test.sh -- scripts/agy_statusline.sh against synthetic agy
# JSON payloads and temporary git repositories.
set -u

# shellcheck source=scripts/tests/lib.sh
. "$(dirname "$0")/lib.sh"
. "$REPO/scripts/lib/event_log.sh"
event_log_start agy_statusline_test --no-prune

WORK=$(mktemp -d)
trap 'rm -rf "$WORK"' EXIT
H="$WORK/home"
mkdir -p "$H/.dotfiles/home/.config/fish" "$H/cleanrepo" "$H/dirtyrepo"

for d in "$H/cleanrepo" "$H/dirtyrepo"; do
  git -C "$d" init -q -b main
  git -C "$d" config user.email test@example.com
  git -C "$d" config user.name Test
  echo hi >"$d/file.txt"
  git -C "$d" add file.txt
  git -C "$d" commit -q -m init
done
echo dirty >>"$H/dirtyrepo/file.txt"

RST=$'\033[0m'
BLUE=$'\033[34m'
GREEN=$'\033[32m'
CYAN=$'\033[36m'
YELLOW=$'\033[33m'
RED=$'\033[31m'
BOLD=$'\033[1m'
BOLD_UNDER=$'\033[1;4m'
BOLD_INV=$'\033[1;7m'
BOLD_MAGENTA=$'\033[1;35m'

run_sl() {
  HOME="$H" "$REPO/scripts/agy_statusline.sh" <<<"$1"
}

expect_eq() { # <what> <json> <wanted>
  local got
  got=$(run_sl "$2" 2>&1) && [ "$got" = "$3" ] && pass "$1" \
    || fail "$1: wanted $(printf '%q' "$3"), got $(printf '%q' "$got")"
}

expect_eq "clean git repo, Gemini 4 Neon (High), low ctx, auto mode" \
  "{\"workspace\":{\"current_dir\":\"$H/cleanrepo\"},\"model\":{\"display_name\":\"Gemini 4 Neon (High)\",\"effort\":\"high\"},\"context_window\":{\"used_percentage\":14.24,\"context_window_size\":1048576},\"cycle_mode\":\"auto\"}" \
  "${BLUE}~/cleanrepo${RST} ${GREEN}(main)${RST}   ${CYAN}Ge4 Neon${RST} ${BOLD}hi${RST}   Ctx14%${RST}   auto"

expect_eq "dirty git repo, yellow ctx, plan mode" \
  "{\"workspace\":{\"current_dir\":\"$H/dirtyrepo\"},\"model\":{\"display_name\":\"Gemini 3.8 Flash (Medium)\",\"effort\":\"medium\"},\"context_window\":{\"used_percentage\":25.4,\"context_window_size\":1048576},\"cycle_mode\":\"plan\"}" \
  "${BLUE}~/dirtyrepo${RST} ${GREEN}(main*)${RST}   ${CYAN}Ge3.8 Flash${RST} md${RST}   ${YELLOW}Ctx25%${RST}   plan"

expect_eq "abbreviated hidden parent dirs, red ctx, xhigh effort, agent" \
  "{\"workspace\":{\"current_dir\":\"$H/.dotfiles/home/.config/fish\"},\"model\":{\"display_name\":\"Gemini 4 Hydrogen (XHigh)\",\"effort\":\"xhigh\"},\"context_window\":{\"used_percentage\":82.1,\"context_window_size\":1048576},\"agent\":{\"name\":\"reviewer\"}}" \
  "${BLUE}~/.do/ho/.co/fish${RST} ${BOLD_MAGENTA}@reviewer${RST}   ${CYAN}Ge4 Hydrogen${RST} ${BOLD_UNDER}xh${RST}   ${RED}Ctx82%${RST}"

expect_eq "red from 340K tokens, though only 34% of a 1M window" \
  "{\"cwd\":\"$H\",\"model\":{\"display_name\":\"Gemini 4 Neon (High)\",\"effort\":\"high\"},\"context_window\":{\"used_percentage\":34,\"context_window_size\":1048576}}" \
  "${BLUE}~${RST}   ${CYAN}Ge4 Neon${RST} ${BOLD}hi${RST}   ${RED}Ctx34%${RST}"

expect_eq "window size unknown (0): the number, no colour" \
  "{\"cwd\":\"$H\",\"model\":{\"display_name\":\"Gemini 4 Neon (High)\",\"effort\":\"high\"},\"context_window\":{\"used_percentage\":90,\"context_window_size\":0}}" \
  "${BLUE}~${RST}   ${CYAN}Ge4 Neon${RST} ${BOLD}hi${RST}   Ctx90%${RST}"

expect_eq "Claude model contracts identically to Claude Code statusline" \
  "{\"cwd\":\"$H\",\"model\":{\"display_name\":\"Claude Opus 5.5 (Low)\",\"effort\":\"low\"},\"context_window\":{\"used_percentage\":null}}" \
  "${BLUE}~${RST}   ${CYAN}Op5.5${RST} lo${RST}   Ctx--"

expect_eq "max effort inverted chip and vim mode" \
  "{\"cwd\":\"$H\",\"model\":{\"display_name\":\"Claude Sonnet 5.5 (Max)\",\"effort\":\"max\"},\"vim\":{\"mode\":\"NORMAL\"}}" \
  "${BLUE}~${RST}   ${CYAN}So5.5${RST} ${BOLD_INV}mx${RST}   Ctx--   NORMAL"

expect_eq "non-effort parens kept on Orchestrator; effort inferred when .model.effort omitted" \
  "{\"cwd\":\"$H\",\"model\":{\"display_name\":\"Orchestrator (Neon)\"}}" \
  "${BLUE}~${RST}   ${CYAN}Orchestrator (Neon)${RST}   Ctx--"

expect_eq "effort inferred from display_name suffix when .model.effort absent" \
  "{\"cwd\":\"$H\",\"model\":{\"display_name\":\"GPT-OSS 120B (Medium)\"}}" \
  "${BLUE}~${RST}   ${CYAN}GPT-OSS 120B${RST} md${RST}   Ctx--"

expect_eq "model null before selection" \
  "{\"cwd\":\"$H\",\"model\":null}" \
  "${BLUE}~${RST}   Ctx--"

expect_eq "shell metacharacters and backslashes stay literal" \
  '{"cwd":"/tmp/a\\nb","model":{"display_name":"$(echo pwn)"},"agent":{"name":"a'\''b"}}' \
  "${BLUE}/tm/a\\nb${RST} ${BOLD_MAGENTA}@a'b${RST}   ${CYAN}\$(echo pwn)${RST}   Ctx--"

if run_sl "not json" >/dev/null 2>&1; then
  fail "invalid JSON should fail"
else
  pass "invalid JSON exits non-zero"
fi

finish
