#!/usr/bin/env bash
# machine_name.sh -- print this machine's name, the one its prompt, its
# titles, its claude sessions and its phone notifications show:
#
#   claude session   mbp/eye-breaks   (<machine>/<tmux session>)
#   notification     CC: mbp/eye-breaks
#   terminal title   (mbp) [eye-breaks] in tmux, (mbp) fish: ~/x outside it
#
# The rule, in order:
#
#   ~/.config/dotfiles/machine-name there   -> its one line          "mbp"
#   absent  -> the host name up to its first dot   "vm.internal" -> "vm"
#
# The file is for a machine whose host name says nothing (a Mac's own is
# "Mac") or is long. It is a per-machine file (GLOSSARY.md): kept in the
# private repo, under machines/<name>/home/.config/dotfiles/, since this repo
# is public and names no machine.
#
# Each title asks this script once and keeps the answer: tmux as its config
# loads (@machine, for the title and the bar), zsh at a shell's first title
# (home/.zshrc.shared), nvim at its start (core/options.lua). fish alone
# reads the file itself, by the same rule and with builtins
# (machine_name.fish): its prompt asks at every line, in every pane. It
# shows what it finds; this script is the one that checks it.
#
# The Mac's HUD asks once too, as Hammerspoon loads, and reads the name back
# out of a Ghostty window's title to tag the window with its machine
# (home/.hammerspoon/hud_rows.lua). ghostty.lua there matches the name by the
# pattern below: change the two together.
#
# Every login shell asks as well (home/.profile.shared), for the name
# Claude Code makes up for a session with none: "mbp-enumerated-harbor" in
# Remote Control, where it would lead with the host name.
#
# A /rename in a claude session asks this script too, through the mod that
# puts the machine in front of the new name (an empty /rename makes up
# "fix-login", the session is named "mbp/fix-login"):
# home/.claude/mods/session-rename/.
set -euo pipefail

file="$HOME/.config/dotfiles/machine-name"

if [ -e "$file" ]; then
  # One word: it becomes the first half of "<machine>/<session>", typed into
  # a shell as an argument and sent as an HTTP header.
  name=$(<"$file")
  [[ "$name" =~ ^[A-Za-z0-9._-]+$ ]] || {
    echo "machine_name.sh: $file holds '$name', not one word of letters, digits, '.', '_' or '-'; fix it, or remove it to go by the host name" >&2
    exit 1
  }
else
  name=$(hostname)
  name=${name%%.*}
  [ -n "$name" ] || {
    echo "machine_name.sh: hostname prints nothing; name this machine in $file" >&2
    exit 1
  }
fi

printf '%s\n' "$name"
