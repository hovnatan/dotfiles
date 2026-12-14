#!/usr/bin/env bash
#
# check_configs.sh -- parse checks for the config formats no other CI job
# covers; scripts/check.sh runs it as its `configs` check, in CI
# (.github/workflows/configs.yml) and before every push. dotup links these
# straight into every machine, where a syntax error breaks the shell, Claude
# Code or nvim.
#
#   1. fish   fish -n on every .fish file, and fish_indent --check: the
#             layout fish's own `funced` and `funcsave` write. Fix a failure
#             with:  fish_indent -w <file>
#             home/.config/fish/vendor/ is parsed but exempt from the layout,
#             as its files are kept as upstream wrote them
#   2. json   every .json parses; .devcontainer/ is exempt, as the
#             devcontainer format is JSONC and its comments are deliberate
#   3. nvim   home/.config/nvim starts clean from an empty data dir, as on a
#             new machine: vim.pack installs the locked plugins, no error
#             message is left in v:errmsg, and nvim-pack-lock.json is unchanged
#             (a rewrite means the plugin specs and the lockfile disagree).
#             It starts in a throwaway HOME whose ~/.dotfiles is this
#             checkout, and outside tmux (see the section for why)
#
# Files are read as scripts/lib/lint_files.sh picks them.
#
# Usage: scripts/check_configs.sh      (exit 0 = all passed)
# Needs fish (with fish_indent), nvim, git and python3 on PATH (all in
# nix/flake.nix).

set -uo pipefail

REPO=$(cd "$(dirname "$0")/.." && pwd)
cd "$REPO" || exit 1
# shellcheck source=scripts/lib/lint_files.sh
. scripts/lib/lint_files.sh

for tool in fish fish_indent nvim git python3; do
  command -v "$tool" >/dev/null \
    || {
      echo "check_configs.sh: $tool not on PATH (it comes from nix/flake.nix: run dotup)" >&2
      exit 1
    }
done

failures=0
log() { printf '%s %s\n' "$(date -u +%H:%M:%S)" "$*"; }
fail() {
  log "FAIL $*"
  failures=$((failures + 1))
}
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT

# --- 1. fish ------------------------------------------------------------------

n=0
while IFS= read -r -d '' f; do
  n=$((n + 1))
  fish -n "$f" 2>"$tmp/err" || fail "fish: $f: $(head -n 3 "$tmp/err")"
  case "$f" in home/.config/fish/vendor/*) continue ;; esac
  fish_indent --check "$f" 2>/dev/null || fail "fish: $f is not fish_indent's layout (fish_indent -w $f)"
done < <(lint_files '*.fish')
log "fish: $n files parsed and formatted"

# --- 2. json ------------------------------------------------------------------

n=0
while IFS= read -r -d '' f; do
  case "$f" in .devcontainer/*) continue ;; esac
  n=$((n + 1))
  python3 -m json.tool "$f" >/dev/null 2>"$tmp/err" || fail "json: $f: $(tail -n 1 "$tmp/err")"
done < <(lint_files '*.json')
log "json: $n files parsed"

# --- 3. nvim ------------------------------------------------------------------

lock=home/.config/nvim/nvim-pack-lock.json
data="$tmp/nvim"

# The config calls the repo's scripts by their installed path
# (core/options.lua asks ~/.dotfiles/scripts/machine_name.sh for the title),
# so nvim gets a HOME where that path is this checkout:
#
#   $tmp/home/.dotfiles -> $REPO     a CI runner's checkout   (no ~/.dotfiles)
#                                    the pre-push worktree    (not the live one)
#
# Without it the check failed on every CI run for a path the runner never
# has (2026-11-19), and before a push it ran the live ~/.dotfiles scripts
# instead of the pushed commit's. TMUX is unset for the same reason: the
# title asks for the machine's name only outside tmux, so a check started
# from a tmux pane skipped that code and passed what CI then failed.
mkdir -p "$tmp/home"
ln -s "$REPO" "$tmp/home/.dotfiles"

if ! env -u TMUX HOME="$tmp/home" \
  XDG_CONFIG_HOME="$REPO/home/.config" XDG_DATA_HOME="$data/data" \
  XDG_STATE_HOME="$data/state" XDG_CACHE_HOME="$data/cache" \
  nvim --headless -c 'if v:errmsg != "" | cquit | endif' -c 'qall!' >"$tmp/nvim.log" 2>&1; then
  fail "nvim: startup reported an error: $(grep -v '^vim.pack' "$tmp/nvim.log" | head -n 5)"
elif ! git diff --quiet -- "$lock"; then
  fail "nvim: vim.pack rewrote $lock (plugin specs in core/plugins.lua and the lockfile disagree); git diff it"
else
  log "nvim: config loaded, $(find "$data/data/nvim/site/pack/core/opt" -mindepth 1 -maxdepth 1 | wc -l | tr -d ' ') locked plugins installed"
fi

log "$([ "$failures" -eq 0 ] && echo "all checks passed" || echo "$failures check(s) failed")"
exit $((failures > 0))
