#!/usr/bin/env bash
#
# Build app_icons.swift, which renders macOS light/dark app icons for the HUD, into
# ~/.local/share/hammerspoon2/app_icons. Invoked by scripts/setup_user_symlinks.d/macos.sh
# and safe to re-run.

set -euo pipefail

[ "$(uname)" = "Darwin" ] || {
  echo "build_app_icons.sh: macOS only" >&2
  exit 1
}
command -v swiftc >/dev/null || {
  echo "build_app_icons.sh: swiftc not found (install Xcode Command Line Tools: xcode-select --install)" >&2
  exit 1
}

src="$(cd "$(dirname "$0")" && pwd)/app_icons.swift"
out="$HOME/.local/share/hammerspoon2/app_icons"

if [ "$out" -nt "$src" ] && [ "$out" -nt "$0" ]; then
  echo "up to date: $out"
  exit 0
fi

mkdir -p "$(dirname "$out")"
tmp="$out.tmp.$$"
trap 'rm -f "$tmp"' EXIT
swiftc -O -warnings-as-errors -o "$tmp" "$src"
mv "$tmp" "$out"
echo "built $out"
