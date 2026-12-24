#!/usr/bin/env bash

# See to the Claude Code manager in a Rex session "Manager" at boot (once:
# nothing restarts it after; claude-rex.service says why). Its window starts in
# ~/.dotfiles/claude_rex_session, whose AGENTS.md sends it to the rex-session
# skill (.claude/skills/ in there) for how to start and resume the other Claude
# Code sessions on demand. The Rex counterpart of setup_claude_tmux_service.sh;
# opt-in per machine -- not part of setup_user_symlinks.sh.
#
#   bash -x ~/.dotfiles/scripts/setup_claude_rex_service.sh
#
# Before it, once per machine:
#   scripts/apt_bundle.sh install   Rex itself (apt/Aptfile)
#   rex server install              the personal server under its systemd unit
#   claude, run once in ~/.dotfiles, the workspace trust dialog accepted: the
#   manager starts inside the repo and would otherwise sit at that prompt,
#   unseen until someone opens the session.

set -euo pipefail

die() {
  echo "setup_claude_rex_service.sh: $*" >&2
  exit 1
}

[ "$(uname)" = Linux ] || die "Linux only: the service is a systemd user unit"
command -v rex >/dev/null || die "rex is not installed: ~/.dotfiles/scripts/apt_bundle.sh install"
systemctl --user is-enabled --quiet rex.socket || systemctl --user is-enabled --quiet rex.service \
  || die "the personal Rex server is not under its systemd unit: rex server install"

if command -v sudo &>/dev/null; then SUDO=sudo; else SUDO=""; fi

mkdir -p ~/.config/systemd/user
ln -sfn ~/.dotfiles/home/.config/systemd/user/claude-rex.service ~/.config/systemd/user/claude-rex.service

# Without lingering, the user manager only runs while you are logged in, so the
# service would not start at boot, and the Rex server would stop when you
# disconnect.
$SUDO loginctl enable-linger "$USER"

systemctl --user daemon-reload
systemctl --user enable claude-rex.service
systemctl --user restart claude-rex.service

echo
# 3 is status's "not active", which a oneshot is once it has run.
systemctl --user --no-pager status claude-rex.service | head -4 || [ $? -eq 3 ]
echo
echo "See it with: rex capture -s Manager -w claude --trim, or open this host in the Rex app"
