#!/usr/bin/env bash
# terminal_colors.sh -- print the background and the foreground of the
# terminal this runs in, as it draws them now, whatever its theme:
#
#   $ scripts/terminal_colors.sh
#   0e1117 e7edf3          <background rrggbb> <foreground rrggbb>
#
# It asks the terminal itself (OSC 11 and OSC 10) on /dev/tty, so it works the
# same in Rex, Ghostty and tmux, here and over ssh, and nothing names a theme.
# fish's prompt mixes the two for the block behind the machine's name
# (home/.config/fish/functions/fish_prompt.fish).
#
# Exit 1, nothing printed: no terminal, or one that does not tell its colours.
# That costs no wait: a third question follows the two (DA1, which every
# terminal answers), and its answer ends the reading. A terminal that answers
# nothing at all is given a second.
#
# What was typed before the answers arrive is read with them, and lost.
set -u

{ exec 3<>/dev/tty; } 2>/dev/null || exit 1
saved=$(stty -g <&3) || exit 1
trap 'stty "$saved" <&3' EXIT
stty -echo -icanon min 1 time 0 <&3

printf '\033]11;?\033\\\033]10;?\033\\\033[c' >&3
reply=""
# -n with an empty delimiter, not -N: macOS's own bash, 3.2, has no -N, and an
# answer left unread is typed into the shell's next command line.
while IFS= read -r -n 1 -d '' -t 1 -u 3 ch; do
  reply+=$ch
  [[ $reply =~ $'\033'\[\?[0-9\;]*c$ ]] && break
done

# rrggbb <OSC number>: that answer's colour; its parts are 1 to 4 hex digits
rrggbb() {
  local part out=""
  [[ $reply =~ \]$1\;rgba?:([0-9a-fA-F]{1,4})/([0-9a-fA-F]{1,4})/([0-9a-fA-F]{1,4}) ]] || return 1
  for part in "${BASH_REMATCH[@]:1:3}"; do
    out+=$(printf '%02x' $((16#$part * 255 / ((1 << (4 * ${#part})) - 1))))
  done
  echo "$out"
}
background=$(rrggbb 11) && foreground=$(rrggbb 10) || exit 1
echo "$background $foreground"
