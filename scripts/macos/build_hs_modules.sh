#!/usr/bin/env bash
#
# Build Hammerspoon's native modules, scripts/macos/<name>.m, each into
# ~/.local/share/hammerspoon/site/lib/<name>.so, which sits on Hammerspoon's
# default package.cpath. Invoked by scripts/setup_user_symlinks.d/macos.sh and
# safe to re-run at any time. Hammerspoon keeps a module it has loaded until it
# quits: a rebuilt one takes a relaunch, not a reload.

set -euo pipefail

MODULES=(panel_glass sf_symbols)

[ "$(uname)" = "Darwin" ] || {
  echo "build_hs_modules.sh: macOS only" >&2
  exit 1
}

dir=$(cd "$(dirname "$0")" && pwd)
hs_frameworks="/Applications/Hammerspoon.app/Contents/Frameworks"
luaskin_headers="$hs_frameworks/LuaSkin.framework/Headers"
out_dir="$HOME/.local/share/hammerspoon/site/lib"

[ -d "$luaskin_headers" ] || {
  echo "build_hs_modules.sh: Hammerspoon LuaSkin headers not found at $luaskin_headers (install Hammerspoon first)" >&2
  exit 1
}
command -v clang >/dev/null || {
  echo "build_hs_modules.sh: clang not found (install Xcode Command Line Tools: xcode-select --install)" >&2
  exit 1
}

mkdir -p "$out_dir"
tmp=""
trap 'rm -f "$tmp"' EXIT

for name in "${MODULES[@]}"; do
  src="$dir/$name.m"
  out="$out_dir/$name.so"
  [ -f "$src" ] || {
    echo "build_hs_modules.sh: missing source $src" >&2
    exit 1
  }
  if [ "$out" -nt "$src" ] && [ "$out" -nt "$0" ] && [ "$out" -nt "$hs_frameworks/LuaSkin.framework/LuaSkin" ]; then
    echo "up to date: $out"
    continue
  fi

  tmp="$out.tmp.$$"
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
done
