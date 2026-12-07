#!/usr/bin/env bash
# agy_statusline.sh -- status line for Antigravity CLI (agy), matching
# home/.claude/statusline-command.sh's layout and hue budget:
#
#   ~/.dotfiles (main*)   Ge4 Neon hi   Ctx14%   auto
#
# Wired into ~/.gemini/antigravity-cli/settings.json under `statusLine` by
# scripts/setup_user_symlinks.sh. Whenever session state changes, agy pipes
# its JSON payload to stdin (https://antigravity.google/docs/cli/statusline.md)
# and renders stdout below the prompt box.
#
# Hue budget (shared with home/.claude/statusline-command.sh):
#   blue           abbreviated path (~ + 2-char parents, full leaf)
#   green          git branch ("*" dirty, "?" dirty check timed out)
#   bold magenta   @agent (only for non-default agents)
#   cyan           model
#   weight only    effort ramp: lo / md (plain), hi (1m), xh (1;4m), mx (1;7m)
#   plain/yel/red  Ctx<N>% of the model's window, or Ctx--; yellow from 240K
#                  tokens, red from 340K: Claude Code's points (60% and 85%
#                  of its 400K compact window), as agy compacts at a server
#                  default it does not report. Plain when the window is
#                  unknown (context_window_size 0).
#   plain          cycle_mode (auto / plan / accept-edits) and vim mode
#
# Nothing is written to an event log: pure formatter run on every state change.
set -euo pipefail

command -v jq >/dev/null || {
  echo "agy_statusline.sh: jq not found" >&2
  exit 1
}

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

model_name=""
effort=""
cwd=""
ctx_used=""
ctx_tokens=""
agent_name=""
cycle_mode=""
vim_mode=""
vars=$(jq -r '
  def s(f): (f // "" | tostring);
  @sh "model_name=\(s(.model.display_name // .model.id))",
  @sh "effort=\(s(.model.effort))",
  @sh "cwd=\(s(.workspace.current_dir // .cwd))",
  @sh "ctx_used=\(s(.context_window.used_percentage))",
  @sh "ctx_tokens=\(.context_window // {}
                    | if (.used_percentage | numbers) and (.context_window_size | numbers) > 0
                      then (.used_percentage * .context_window_size / 100 | round | tostring)
                      else "" end)",
  @sh "agent_name=\(s(.agent.name))",
  @sh "cycle_mode=\(s(.cycle_mode))",
  @sh "vim_mode=\(s(.vim.mode))"
')
eval "$vars"

# Strip trailing effort suffix "(Low|Medium|High|XHigh|Max)" from the display
# name so it is not repeated beside the effort ramp (preserving non-effort
# parens such as "Orchestrator (Neon)"). If .model.effort was omitted, keep
# the suffix's level.
if [[ $model_name =~ ^(.*)\ \(([Ll]ow|[Mm]edium|[Hh]igh|[Xx][Hh]igh|[Mm]ax)\)$ ]]; then
  model_name=${BASH_REMATCH[1]}
  if [ -z "$effort" ]; then
    effort=${BASH_REMATCH[2],,}
  fi
fi

# Contract model names to match home/.claude/statusline-command.sh:
#   "Claude Opus 5.5"  -> "Op5.5"
#   "Gemini 4 Neon"    -> "Ge4 Neon"
#   "Gemini 3.8 Flash" -> "Ge3.8 Flash"
# Anything else ("Orchestrator (Neon)", "GPT-OSS 120B") stays whole.
model=$model_name
if [[ $model_name =~ ^Claude\ ([A-Za-z]{2})[^[:space:]]*\ ([0-9].*)$ ]]; then
  model="${BASH_REMATCH[1]}${BASH_REMATCH[2]}"
elif [[ $model_name =~ ^Gemini\ ([0-9][^[:space:]]*)\ (.+)$ ]]; then
  model="Ge${BASH_REMATCH[1]} ${BASH_REMATCH[2]}"
elif [[ $model_name =~ ^Gemini\ ([0-9].*)$ ]]; then
  model="Ge${BASH_REMATCH[1]}"
fi

# Effort climbs in weight rather than hue (same ramp as Claude Code).
eff=""
if [ -n "$effort" ]; then
  case "${effort,,}" in
    low)
      ecolor=""
      elabel="lo"
      ;;
    medium)
      ecolor=""
      elabel="md"
      ;;
    high)
      ecolor=$BOLD
      elabel="hi"
      ;;
    xhigh)
      ecolor=$BOLD_UNDER
      elabel="xh"
      ;;
    max)
      ecolor=$BOLD_INV
      elabel="mx"
      ;;
    *)
      ecolor=""
      elabel="$effort"
      ;;
  esac
  eff=" ${ecolor}${elabel}${RST}"
fi

# Abbreviate cwd: $HOME -> ~, then shorten every parent component to two
# characters (keeping a leading dot on hidden dirs) and leave the leaf full.
path=""
if [ -n "$cwd" ]; then
  case "$cwd" in
    "$HOME") full_path="~" ;;
    "$HOME"/*) full_path="~${cwd#"$HOME"}" ;;
    *) full_path="$cwd" ;;
  esac

  old_ifs=$IFS
  IFS='/'
  set -f
  # shellcheck disable=SC2086  # intentional split on / with globbing disabled
  set -- $full_path
  set +f
  IFS=$old_ifs

  if [ "$#" -le 1 ]; then
    path="$full_path"
  else
    first="$1"
    shift
    if [ "$first" = "~" ]; then
      # shellcheck disable=SC2088  # display text, not a path to expand
      path="~/"
    else
      path="/"
    fi
    while [ "$#" -gt 1 ]; do
      part="$1"
      if [ -n "$part" ]; then
        case $part in
          .??*) part=${part%"${part#???}"} ;;
          ??*) part=${part%"${part#??}"} ;;
        esac
        path="${path}${part}/"
      else
        path="${path}/"
      fi
      shift
    done
    path="${path}${1}"
  fi
fi

# Git branch, always green, with "*" dirty or "?" if the 1 s status check times
# out (--no-optional-locks never writes the index).
timeout_bin=""
if command -v timeout >/dev/null 2>&1; then
  timeout_bin=$(command -v timeout)
elif command -v gtimeout >/dev/null 2>&1; then
  timeout_bin=$(command -v gtimeout)
fi

branch=""
if [ -n "$cwd" ] && git -C "$cwd" --no-optional-locks rev-parse --is-inside-work-tree >/dev/null 2>&1; then
  ref=$(git -C "$cwd" --no-optional-locks symbolic-ref --short HEAD 2>/dev/null || true)
  [ -z "$ref" ] && ref=$(git -C "$cwd" --no-optional-locks rev-parse --short HEAD 2>/dev/null || true)
  if [ -n "$ref" ]; then
    dirty=""
    rc=0
    if [ -n "$timeout_bin" ]; then
      status=$("$timeout_bin" 1 git -C "$cwd" --no-optional-locks status --porcelain 2>/dev/null) || rc=$?
    else
      status=$(git -C "$cwd" --no-optional-locks status --porcelain 2>/dev/null) || rc=$?
    fi
    if [ "$rc" -eq 124 ]; then
      dirty="?"
    elif [ -n "$status" ]; then
      dirty="*"
    fi
    branch=" ${GREEN}(${ref}${dirty})${RST}"
  fi
fi

agent=""
if [ -n "$agent_name" ]; then
  agent=" ${BOLD_MAGENTA}@${agent_name}${RST}"
fi

if [ -n "$ctx_used" ]; then
  ctx_pct=$(printf '%.0f' "$ctx_used")
  ccolor=""
  if [ -n "$ctx_tokens" ] && [ "$ctx_tokens" -ge 340000 ]; then
    ccolor=$RED
  elif [ -n "$ctx_tokens" ] && [ "$ctx_tokens" -ge 240000 ]; then
    ccolor=$YELLOW
  fi
  ctx="${ccolor}Ctx${ctx_pct}%${RST}"
else
  ctx="Ctx--"
fi

# Assemble groups separated by three spaces.
groups=()
loc=""
if [ -n "$path" ]; then
  loc="${BLUE}${path}${RST}"
fi
loc="${loc}${branch}${agent}"
[ -n "$loc" ] && groups+=("$loc")

model_group=""
if [ -n "$model" ]; then
  model_group="${CYAN}${model}${RST}${eff}"
elif [ -n "$eff" ]; then
  model_group="${eff# }"
fi
[ -n "$model_group" ] && groups+=("$model_group")

groups+=("$ctx")
[ -n "$cycle_mode" ] && groups+=("$cycle_mode")
[ -n "$vim_mode" ] && groups+=("$vim_mode")

out=""
for g in "${groups[@]}"; do
  if [ -n "$out" ]; then
    out="${out}   ${g}"
  else
    out="$g"
  fi
done

printf '%s\n' "$out"
