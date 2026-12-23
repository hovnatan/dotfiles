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
#             new machine: vim.pack installs the locked plugins,
#             nvim-treesitter builds its parsers, no error
#             message is left in v:errmsg, and nvim-pack-lock.json is unchanged
#             (a rewrite means the plugin specs and the lockfile disagree).
#             It starts once with each theme (scripts/theme.sh), light and then
#             dark, in a throwaway HOME and outside tmux, as on a CI runner,
#             wherever the check is run from
#
# Files are read as scripts/lib/lint_files.sh picks them.
#
# Usage: scripts/check_configs.sh      (exit 0 = all passed)
# Needs fish (with fish_indent), nvim, tree-sitter, git and python3 (all in
# nix/flake.nix) and cc on PATH.

set -uo pipefail

REPO=$(cd "$(dirname "$0")/.." && pwd)
cd "$REPO" || exit 1
# shellcheck source=scripts/lib/lint_files.sh
. scripts/lib/lint_files.sh

for tool in fish fish_indent nvim tree-sitter git python3; do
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

mkdir -p "$tmp/home/.dotfiles"
for f in home/.config/tmux/colors-*.conf; do
  theme=${f##*/colors-}
  theme=${theme%.conf}
  echo "$theme" >"$tmp/home/.dotfiles/theme"
  if ! env -u TMUX HOME="$tmp/home" \
    XDG_CONFIG_HOME="$REPO/home/.config" XDG_DATA_HOME="$data/data" \
    XDG_STATE_HOME="$data/state" XDG_CACHE_HOME="$data/cache" \
    nvim --headless -c 'set background=light' -c 'set background=dark' -c 'if v:errmsg != "" | cquit | endif' -c 'qall!' >"$tmp/nvim.log" 2>&1; then
    fail "nvim: startup with the theme $theme reported an error:
$(cat "$tmp/nvim.log")"
  elif ! git diff --quiet -- "$lock"; then
    fail "nvim: vim.pack rewrote $lock (plugin specs in core/plugins.lua and the lockfile disagree); git diff it"
  else
    log "nvim: config loaded with the theme $theme, $(find "$data/data/nvim/site/pack/core/opt" -mindepth 1 -maxdepth 1 | wc -l | tr -d ' ') locked plugins installed"
  fi
done

log "$([ "$failures" -eq 0 ] && echo "all checks passed" || echo "$failures check(s) failed")"
exit $((failures > 0))
