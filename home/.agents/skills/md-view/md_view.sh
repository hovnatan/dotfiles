#!/usr/bin/env bash
#
# md_view.sh -- markdown files as folded HTML pages, opened in my browser.
#
#   md_view.sh [--no-open] <file.md>...
#
# pandoc renders each file into one page that needs nothing else: page.html
# is the template (the type), page.js its script (the folds' keys, the
# sorting), fold.lua makes the structure, and the script and the file's
# images are embedded. A page goes to ${TMPDIR:-/tmp}/md_view/ under its
# file's own path, so no two files share one, and a line says where.
#
# Then the pages are opened: in a Rex terminal with `rex open`, which shows
# them on the computer the Rex app runs on, however far that is from this
# one; on a Mac outside Rex with open_clean.sh. Anywhere else no browser is
# in reach, which is said before anything is rendered: --no-open renders only.
set -euo pipefail

here=$(cd "$(dirname "$0")" && pwd)
# shellcheck source=scripts/lib/event_log.sh
. "$here/../../../../scripts/lib/event_log.sh"
event_log_start md_view

open=1
if [ "${1:-}" = --no-open ]; then
  open=0
  shift
fi
[ $# -gt 0 ] || die "usage: md_view.sh [--no-open] <file.md>..."
for src in "$@"; do
  [ -f "$src" ] || die "no such file: $src"
done
command -v pandoc >/dev/null || die "pandoc is not on PATH (it is in ~/.dotfiles/nix/packages.nix)"

opener=()
if [ "$open" = 1 ]; then
  if [ -n "${REX_BLOCK:-}" ]; then
    opener=(rex open)
  elif [ "$(uname)" = Darwin ]; then
    opener=("$here/../../../../scripts/macos/open_clean.sh")
  else
    die "not in a Rex terminal and not on a Mac, so no browser is in reach: run with --no-open and hand the page over"
  fi
fi

out=${TMPDIR:-/tmp}/md_view
pages=()
for src in "$@"; do
  dir=$(cd "$(dirname "$src")" && pwd)
  name=$(basename "$src")
  page=$out$dir/${name%.*}.html
  mkdir -p "$out$dir"
  # smart: curly quotes. --wrap=none: a paragraph is one line of the page's
  # source, as md_view_test.sh's searches take it to be.
  pandoc --from=gfm+smart+yaml_metadata_block --to=html5 --standalone --wrap=none \
    --math-method=mathml --syntax-highlighting=none --embed-resources --resource-path="$dir" \
    --template="$here/page.html" --variable=assets="$here" --lua-filter="$here/fold.lua" \
    --output="$page.tmp" "$src"
  mv "$page.tmp" "$page"
  log "page $page"
  pages+=("$page")
done

if [ "$open" = 1 ]; then
  log "opening with ${opener[*]##*/}"
  "${opener[@]}" "${pages[@]}"
fi
