#!/usr/bin/env bash
#
# appearance.sh -- point the programs that can neither follow the system's
# light or dark appearance nor read ~/.dotfiles/theme (gruvbox or flexoki,
# scripts/theme.sh) by themselves at the right colours. Claude Code (with a
# custom theme) and zathura need both; Ghostty, yazi and agy the theme alone.
#
#   appearance.sh            the system's appearance on macOS; on Linux, which
#                            cannot be asked, the one it is in, dark at first
#   appearance.sh light|dark that one
#   appearance.sh --check <theme>
#                            whether the links can be pointed at that theme,
#                            light and dark; none is moved (scripts/theme.sh)
#
#   Hammerspoon2/appearance.js           home/.config/tmux/theme.conf hooks      by hand,
#   (macOS: the switch, load, wake)      (the attached terminal's    install
#   and appearance_hosts.js, over        theme; reaches over ssh)     /
#   ssh, for the hosts Rex connects to           |                   /
#                     \                          |                  /
#                      v                          v                   v
#                                  appearance.sh <mode>
#                                   |                |
#      ~/.claude/themes/current.json                ~/.config/zathura/theme
#        -> variants/<theme>-<mode>.json              -> <theme>-<mode>
#      Claude Code watches the directory            read by zathura at start;
#      and goes by the file's time, set new         each window that is open is
#      at each flip, so sessions that run           sent the file's `set` lines
#      recolour at once                             over D-Bus
#
#      ~/.config/ghostty/theme  -> theme-<theme>
#      ~/.config/yazi/theme.toml -> theme-<theme>.toml
#      ~/.gemini/antigravity-cli/themes/{light,dark}.json
#        -> variants/<theme>-{light,dark}.json; agy watches the directory, and
#        asks the terminal which of the two at start and at each focus
#
# The links are machine-local (.gitignore): which appearance a machine is
# in is its own state. The tracked configs name the link, never a mode, so
# nothing tracked changes at sunset; settings.json used to, with
# "theme": "custom:gruvbox-dark".
#
# zathura is reached over the session bus that
# scripts/macos/dbus_session.sh keeps at ~/.cache/bus, where it registers as
# org.pwmt.zathura.PID-<pid>. A window opened before that bus ran is not on
# it and keeps its colours until reopened. A window whose recolouring is
# off keeps that state's margins (scripts/lib/zathura_window.sh).
#
# Logs to ~/.dotfiles/.logs/<UTC>_appearance_sh/events.log (scripts/lib/event_log.sh).

set -euo pipefail

# From Hammerspoon and launchd PATH is the system's alone.
PATH="$HOME/.nix-profile/bin:$PATH"

# shellcheck source=scripts/lib/event_log.sh
. "$(dirname "$0")/lib/event_log.sh"
event_log_start appearance_sh
# shellcheck source=scripts/lib/zathura_window.sh
. "$(dirname "$0")/lib/zathura_window.sh"

# --- which theme, which appearance --------------------------------------------

if [ "${1:-}" = --check ]; then
  [ $# -eq 2 ] || die "--check takes a theme: appearance.sh --check <theme>"
  theme=$2
else
  theme=$(cat "$HOME/.dotfiles/theme") || die "$HOME/.dotfiles/theme cannot be read: it holds the theme's name"
  [ -n "$theme" ] || die "$HOME/.dotfiles/theme is empty: it holds the theme's name"
fi

case "${1:-}" in
  light | dark) mode=$1 ;;
  --check) ;; # both, below
  "")
    if [ "$(uname)" = "Darwin" ]; then
      # AppleInterfaceStyle is "Dark" in dark mode and not there at all in light.
      if [ "$(defaults read -g AppleInterfaceStyle 2>/dev/null)" = "Dark" ]; then mode=dark; else mode=light; fi
    else
      link=$(readlink "$ZATHURA_THEME" || true)
      case "$link" in
        *-light) mode=light ;;
        *-dark | "") mode=dark ;;
        *) die "$ZATHURA_THEME -> $link is neither light nor dark: appearance.sh light|dark sets it" ;;
      esac
    fi
    ;;
  *) die "unknown appearance '$1': appearance.sh [light|dark]" ;;
esac

# --- the links ----------------------------------------------------------------

# The variants are a directory down, where /theme does not list them: picking one
# in Claude Code would put its name in the tracked settings.json, and in agy the
# variants share the names "dotfiles light" and "dotfiles dark" with the links.
CLAUDE_THEME="$HOME/.claude/themes/current.json"
AGY_THEMES="$HOME/.gemini/antigravity-cli/themes"

# each_link <command>: run it with each link and its target, a file next to it
# or below.
each_link() {
  "$1" "$CLAUDE_THEME" "variants/$theme-$mode.json"
  "$1" "$HOME/.config/ghostty/theme" "theme-$theme"
  "$1" "$HOME/.config/yazi/theme.toml" "theme-$theme.toml"
  "$1" "$AGY_THEMES/light.json" "variants/$theme-light.json"
  "$1" "$AGY_THEMES/dark.json" "variants/$theme-dark.json"
  "$1" "$ZATHURA_THEME" "$theme-$mode"
}

# Whether link $1 can be pointed at $2.
check() {
  local link=$1 file=${1%/*}/$2
  [ -d "${file%/*}" ] || die "${file%/*} missing: is ${link%/*} linked to ~/.dotfiles? Run ~/.dotfiles/scripts/setup_user_symlinks.sh"
  [ -f "$file" ] || die "$file missing: is '$theme' a theme?"
  if [ -e "$link" ] && [ ! -L "$link" ]; then
    die "$link is a file, not a link: move it aside"
  fi
}

# Point link $1 at $2. Renamed into place, so a reader never finds the link
# missing; from a dotfile, as agy loads any other file in the directory.
point() {
  local link=$1 target=$2 dir=${1%/*}
  if [ -L "$link" ] && [ "$link" -ef "$dir/$target" ]; then
    log "$link -> $target already"
    return
  fi
  # Claude Code reloads a theme when the modification time it reads through
  # the link changes. A pull that writes both theme files leaves them with one
  # time, and a flip between them went unseen (2026-11-24). Before the link
  # moves, as that is the change it is sure to see: the file is a directory down.
  if [ "$link" = "$CLAUDE_THEME" ]; then touch "$dir/$target"; fi
  local tmp="$dir/.${link##*/}.new.$$"
  ln -s "$target" "$tmp"
  mv -f "$tmp" "$link"
  log "$link -> $target"
}

if [ "${1:-}" = --check ]; then
  for mode in light dark; do each_link check; done
  log "the links can be pointed at $theme"
  exit 0
fi
# All are checked before one is moved, so a failure leaves no mix of themes.
each_link check
each_link point

# --- the zathura windows that are open ----------------------------------------

if ! command -v zathura >/dev/null; then
  log "no zathura on this machine"
  exit 0
fi
command -v dbus-send >/dev/null || die "dbus-send missing: apply the Nix package set (dotup)"
# At a login launchd starts the bus beside whatever runs this (Hammerspoon,
# a tmux server), and this got there first by 0.04 s (2026-11-10).
BUS_WAIT=5 # seconds
for ((i = 0; i < BUS_WAIT * 10; i++)); do
  [ -S "$ZATHURA_BUS" ] && break
  sleep 0.1
done
[ -S "$ZATHURA_BUS" ] || die "no session bus at $ZATHURA_BUS after $BUS_WAIT s: on macOS scripts/macos/dbus_session.sh keeps it (its log: ~/.dotfiles/.logs/*_dbus_session/events.log), installed by ~/.dotfiles/scripts/setup_user_symlinks.sh"

names=$(zathura_bus_send --dest=org.freedesktop.DBus /org/freedesktop/DBus org.freedesktop.DBus.ListNames \
  | sed -n 's/.*"\(org\.pwmt\.zathura\.PID-[0-9]*\)".*/\1/p')
if [ -z "$names" ]; then
  log "no zathura window on the bus (one opened before the bus ran has to be reopened)"
  exit 0
fi

for name in $names; do
  zathura_apply "$name"
  log "$name recoloured $theme-$mode"
done
