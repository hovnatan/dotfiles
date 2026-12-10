#!/usr/bin/env bash
#
# Build scripts/macos/panel_glass.m into ~/.local/share/hammerspoon/site/lib/panel_glass.so,
# which sits on Hammerspoon's default package.cpath. Invoked by
# scripts/setup_user_symlinks.d/macos.sh and safe to re-run at any time.

set -euo pipefail

[ "$(uname)" = "Darwin" ] || {
  echo "build_panel_glass.sh: macOS only" >&2
  exit 1
}

dir=$(cd "$(dirname "$0")" && pwd)
src="$dir/panel_glass.m"
hs_frameworks="/Applications/Hammerspoon.app/Contents/Frameworks"
luaskin_headers="$hs_frameworks/LuaSkin.framework/Headers"
out_dir="$HOME/.local/share/hammerspoon/site/lib"
out="$out_dir/panel_glass.so"

[ -f "$src" ] || {
  echo "build_panel_glass.sh: missing source $src" >&2
  exit 1
}
[ -d "$luaskin_headers" ] || {
  echo "build_panel_glass.sh: Hammerspoon LuaSkin headers not found at $luaskin_headers (install Hammerspoon first)" >&2
  exit 1
}
command -v clang >/dev/null || {
  echo "build_panel_glass.sh: clang not found (install Xcode Command Line Tools: xcode-select --install)" >&2
  exit 1
}

if [ "$out" -nt "$src" ] && [ "$out" -nt "$0" ] && [ "$out" -nt "$hs_frameworks/LuaSkin.framework/LuaSkin" ]; then
  echo "up to date: $out"
  exit 0
fi

mkdir -p "$out_dir"
tmp="$out.tmp.$$"
trap 'rm -f "$tmp"' EXIT

clang \
  -fobjc-arc \
  -shared \
  -O2 \
  -Wall -Wextra -Werror \
  -mmacosx-version-min=26.0 \
  -I "$luaskin_headers" \
  -F "$hs_frameworks" \
  -framework AppKit \
  -framework LuaSkin \
  -o "$tmp" \
  "$src"

mv "$tmp" "$out"
echo "built $out"
