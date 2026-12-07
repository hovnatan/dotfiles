# shellcheck shell=bash
#
#   . "$REPO/scripts/lib/lint_files.sh"
#   lint_files '*.lua' | xargs -0 stylua --check
#
# lint_files <pathspec>...: the files lint judges, NUL-separated, as the
# working tree holds them: tracked or untracked-but-not-ignored, less a
# tracked file deleted and not yet staged so. Run from the repo root.

lint_files() {
  local f
  while IFS= read -r -d '' f; do
    if [ -e "$f" ] || [ -L "$f" ]; then
      printf '%s\0' "$f"
    fi
  done < <(git ls-files -z --deduplicate --cached --others --exclude-standard -- "$@")
}
