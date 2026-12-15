#!/usr/bin/env bash

# Start the Claude Code manager in a tmux session "manager" at boot (once:
# nothing restarts it after; claude-tmux.service says why). The session starts in
# ~/.dotfiles/claude_tmux_session, whose AGENTS.md sends it to the
# tmux-session skill (.claude/skills/ in there) for how to start and resume the
# other Claude Code tmux sessions on demand. Opt-in per machine
# -- not part of setup_user_symlinks.sh.
#
#   bash -x ~/.dotfiles/scripts/setup_claude_tmux_service.sh
#
# On a fresh machine, run `claude` once in ~/.dotfiles first and accept the
# workspace trust dialog -- the manager starts inside the repo and would
# otherwise sit at that prompt, invisible, in its detached pane.

set -e

if ! command -v sudo &>/dev/null; then
  SUDO=""
else
  SUDO=sudo
fi

mkdir -p ~/.config/systemd/user
ln -sfn ~/.dotfiles/home/.config/systemd/user/claude-tmux.service ~/.config/systemd/user/claude-tmux.service
# Config files from earlier versions of this service; everything is
# hardcoded now.
rm -f ~/.config/claude-tmux.env ~/.config/claude-tmux.conf

# Without lingering, the user manager only runs while you are logged in, so the
# service would not start at boot and would die when you disconnect.
$SUDO loginctl enable-linger "$USER"

systemctl --user daemon-reload
systemctl --user enable claude-tmux.service
systemctl --user restart claude-tmux.service

echo
systemctl --user --no-pager status claude-tmux.service | head -4
echo
echo "Attach with: tmux attach -t manager"
