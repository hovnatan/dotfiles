#!/usr/bin/env bash
#
# Build glass_backdrop.swift, the glass behind Hammerspoon 2's panels, into
# ~/.local/share/hammerspoon2/glass_backdrop. Invoked by
# scripts/setup_user_symlinks.d/macos.sh and safe to re-run: Hammerspoon 2 runs a rebuilt
# one from its next config reload.

set -euo pipefail

[ "$(uname)" = "Darwin" ] || {
  echo "build_glass_backdrop.sh: macOS only" >&2
  exit 1
}
command -v swiftc >/dev/null || {
  echo "build_glass_backdrop.sh: swiftc not found (install Xcode Command Line Tools: xcode-select --install)" >&2
  exit 1
}

src="$(cd "$(dirname "$0")" && pwd)/glass_backdrop.swift"
out="$HOME/.local/share/hammerspoon2/glass_backdrop"

if [ "$out" -nt "$src" ] && [ "$out" -nt "$0" ]; then
  echo "up to date: $out"
  exit 0
fi

mkdir -p "$(dirname "$out")"
tmp="$out.tmp.$$"
trap 'rm -f "$tmp"' EXIT
swiftc -O -warnings-as-errors -target "$(uname -m)-apple-macos26.0" -o "$tmp" "$src"
mv "$tmp" "$out"
echo "built $out"
