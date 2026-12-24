#!/usr/bin/env bash
#
# theme.sh -- put the colour theme that ~/.dotfiles/theme names on screen.
#
#   theme.sh                   the one the file names, as after an edit by hand
#   theme.sh gruvbox|flexoki   write that name to the file first
#
#   program              gets the theme from          an open one changes
#   Claude Code          links that appearance.sh     at once
#   zathura                points                     at once
#   agy                                               at once, but for code blocks
#   Ghostty                                           at once (told below)
#   yazi                                              when reopened
#   tmux                 the file, as it loads        at once (told below)
#   Rex                  the file (init.lua's         at once (told below)
#                          apply_theme action)
#   fish                 the file, at every prompt    at the next prompt
#   nvim                 the file, at start           when reopened
#
# This machine only. The file is tracked, so dotup brings it to the others and
# points the links there; this script, run there, does the rest. A new theme
# needs a file or an entry in each program's config, listed by
# `git ls-files '*flexoki*'` and `git grep -il flexoki`.
#
# Logs to ~/.dotfiles/.logs/<UTC>_theme_sh/events.log (scripts/lib/event_log.sh).

set -euo pipefail

# shellcheck source=scripts/lib/event_log.sh
. "$(dirname "$0")/lib/event_log.sh"
event_log_start theme_sh

FILE="$HOME/.dotfiles/theme"
TMUX_DIR="$HOME/.dotfiles/home/.config/tmux"

case $# in
  0) theme=$(cat "$FILE") || die "$FILE cannot be read: theme.sh gruvbox|flexoki writes it" ;;
  1) theme=$1 ;;
  *) die "one theme at most: theme.sh [gruvbox|flexoki]" ;;
esac
[ -f "$TMUX_DIR/colors-$theme.conf" ] || die "no theme '$theme': theme.sh [gruvbox|flexoki]"
if [ $# -eq 1 ]; then
  # Before the name is written: fish and nvim read it from then on.
  "$(dirname "$0")/appearance.sh" --check "$theme"
  printf '%s\n' "$theme" >"$FILE.new.$$"
  mv -f "$FILE.new.$$" "$FILE"
fi
log "theme: $theme"

"$(dirname "$0")/appearance.sh"

if command -v tmux >/dev/null; then
  for socket in "${TMUX_TMPDIR:-/tmp}/tmux-$(id -u)"/*; do
    # Empty for a server that has ended and for one with a config of its own.
    [ -n "$(tmux -S "$socket" show-options -gqv @bar_dark 2>/dev/null)" ] || continue
    tmux -S "$socket" source-file "$TMUX_DIR/tmux.conf"
    log "tmux: ${socket##*/} loaded its config again"
  done
fi

[ "$(uname)" = Darwin ] || exit 0

# -a: without it the terminal this runs in, an ancestor, is left out.
if pgrep -aq -x ghostty; then
  pkill -USR2 -a -x ghostty
  log "ghostty: told to load its config again"
fi
if pgrep -aq -x Rex; then
  command -v rex >/dev/null || die "Rex is open, but its rex command is not on PATH"
  # The app on this Mac: a phone can be connected as well, and with two apps
  # Rex wants to be told which.
  app=$(rex client list --json | jq -r '[.clients[] | select(.info.kind == "app" and .principal.transport == "unix")][0].client_id // empty')
  [ -n "$app" ] || die "Rex is open, but its server lists no app on this Mac: rex client list"
  rex config reload >/dev/null
  rex -C "$app" "do" apply_theme || die "Rex did not take the theme (message above). It needs Remote Control on in its settings and, once a Mac for each theme: rex -C $app do import_theme"
  log "rex: apply_theme"
fi
