#!/usr/bin/env bash
# agy_title.sh -- dynamic terminal window title for Antigravity CLI (agy).
#
# Wired into ~/.gemini/antigravity-cli/settings.json under `title` by
# scripts/setup_user_symlinks.sh. Whenever session state changes, agy pipes
# its JSON state payload to stdin and sets the terminal title (OSC 0/2) to
# stdout. Inside tmux that title names the window (home/.config/tmux/status.conf,
# automatic-rename-format); outside tmux the machine name leads it, matching
# fish_title.fish:
#
#   in tmux        agy: Review mpv commit      (idle)
#                  * agy: Review mpv commit    (working / tool_use)
#                  ? agy: Review mpv commit    (reviewing / authenticating)
#                  ! agy: Review mpv commit    (error)
#                  agy: .dotfiles              (before a conversation title exists)
#   outside tmux   (<machine>) agy: Review mpv commit
#
# Nothing is written to an event log: this is a pure formatter run on every
# agent state transition, like home/.config/tmux/status-stats.sh.
set -euo pipefail

command -v jq >/dev/null || {
  echo "agy_title.sh: jq not found" >&2
  exit 1
}

# One jq pass with @sh so quotes, backslashes, or $(...) in a conversation
# title cannot run as shell code. Assigning before eval keeps set -e catching a
# jq failure (eval "$(...)" would mask it).
state=""
title=""
cwd=""
vars=$(jq -r '
  def s(f): (f // "" | tostring);
  @sh "state=\(s(.agent_state))",
  @sh "title=\(s(.conversation_title))",
  @sh "cwd=\(s(.workspace.current_dir // .cwd))"
')
eval "$vars"

prefix=""
case "$state" in
  working | tool_use | thinking) prefix="* " ;;
  reviewing | authenticating) prefix="? " ;;
  error | failed) prefix="! " ;;
esac

label=$title
if [ -z "$label" ] && [ -n "$cwd" ]; then
  if [ "$cwd" = "$HOME" ]; then
    label="~"
  else
    trimmed=${cwd%/}
    label=${trimmed##*/}
    [ -n "$label" ] || label="/"
  fi
fi

# Keep the tmux window tab bounded: tmux does not truncate #W.
max_len=36
if [ "${#label}" -gt "$max_len" ]; then
  label="${label:0:$((max_len - 3))}..."
fi

if [ -n "$label" ]; then
  out="${prefix}agy: ${label}"
else
  out="${prefix}agy"
fi

if [ -z "${TMUX:-}" ]; then
  machine=$("$(dirname "$0")/machine_name.sh")
  out="(${machine}) ${out}"
fi

printf '%s\n' "$out"
