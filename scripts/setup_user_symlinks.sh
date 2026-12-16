#!/usr/bin/env bash

# Installs this repo into $HOME: symlinks for everything under home/, plus
# the few files that are appended to or copied instead, and the agent CLIs
# fetched from their vendors where missing. Safe to re-run: it
# is what scripts/update.sh (alias `dotup`) runs after every pull, so a step
# that would prompt, restart something, or stop the script on a re-run must
# be gated on the work actually being needed. A problem that needs a human
# decision is reported with warn() and the script carries on, exiting
# non-zero at the end, rather than leaving the rest of the machine
# half-installed over one unrelated file.

# The rest is in parts by topic (setup_user_symlinks.d/), sourced below in
# this order so they share warn().
parts=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/setup_user_symlinks.d
part() {
  [ -f "$parts/$1.sh" ] || {
    echo "setup_user_symlinks.sh: $parts/$1.sh is missing; restore it from git" >&2
    exit 1
  }
  # shellcheck source=/dev/null # each part is linted on its own
  . "$parts/$1.sh"
}

failed=0
warn() {
  echo -e "\033[33mwarning: $*\033[0m" >&2
  failed=1
}

cd ~ || exit 1

# tmux reads ~/.config/tmux/tmux.conf; ~/.tmux.conf, its home until 2026-11-05, goes
# so a machine is not left with a dead link. The file is linked rather than the
# directory, as ~/.config/tmux can be a real one. Where it is already a link into
# this repo the config is reached through it, and a link here would point at itself.
rm -rf ~/.tmux.conf
mkdir -p ~/.config/tmux
[ -L ~/.config/tmux ] || ln -sfn ~/.dotfiles/home/.config/tmux/tmux.conf ~/.config/tmux/tmux.conf

[ -L ~/.zshrc ] && rm -f ~/.zshrc
if ! grep -qs '\.dotfiles/home/\.zshrc\.shared' ~/.zshrc; then
  cat <<EOT >>~/.zshrc
if [[ -f "\$HOME/.dotfiles/home/.zshrc.shared" ]]; then
  source "\$HOME/.dotfiles/home/.zshrc.shared"
fi
EOT
fi

if ! grep -qs '\.dotfiles/home/\.zprofile' ~/.zprofile; then
  cat <<EOT >>~/.zprofile
if [[ -f "\$HOME/.dotfiles/home/.zprofile" ]]; then
  source "\$HOME/.dotfiles/home/.zprofile"
fi
EOT
fi

# The shell-neutral environment (EDITOR, MAKEFLAGS, ~/.local/bin, ...) for
# every login shell: bash reads ~/.profile directly, zsh through .zprofile.
# POSIX sh, since dash and sh read ~/.profile too.
if ! grep -qs '\.dotfiles/home/\.profile\.shared' ~/.profile; then
  cat <<EOT >>~/.profile
if [ -f "\$HOME/.dotfiles/home/.profile.shared" ]; then
  . "\$HOME/.dotfiles/home/.profile.shared"
fi
EOT
fi

rm -rf ~/.vimrc
ln -s ~/.dotfiles/home/.vimrc ~/.vimrc

rm -rf ~/.config/git
ln -s ~/.dotfiles/home/.config/git ~/.config/git

# Machine-local git config — not tracked in dotfiles. It pulls in the shared,
# tracked config.shared via [include], and also receives `git config --global`
# writes and tool injections (safe.directory, ...), keeping config.shared clean.
if ! grep -qs 'config\.shared' ~/.gitconfig; then
  echo -e "\033[33mAdd email to ~/.gitconfig\033[0m"
  cat <<EOT >>~/.gitconfig
[include]
  path = ~/.config/git/config.shared
[user]
  email =
# [core]
#   sshCommand = ssh -i ~/.ssh/hk_dev.pem -F /dev/null
[credential]
  helper = "!f() { echo \"username=x-access-token\"; echo \"password=\$GH_TOKEN\"; }; f"
# [url "https://github.com/"]
#   insteadOf = git@github.com:
EOT
fi

# This repo's own git hooks (scripts/git-hooks/): pre-push lints what is
# being pushed (scripts/check.sh lint). Set in the repo's config, so it
# holds for every push from this clone, whatever directory started it.
git -C ~/.dotfiles config core.hooksPath scripts/git-hooks

# `git blame` here skips the bulk reformatting commits listed in
# .git-blame-ignore-revs (shfmt, fish_indent), so a line shows its last real
# change.
git -C ~/.dotfiles config blame.ignoreRevsFile .git-blame-ignore-revs

mkdir -p ~/.config
rm -rf ~/.config/htop
ln -s ~/.dotfiles/home/.config/htop ~/.config/

# atuin: only its config file is linked; its history (~/.atuin/data) stays
# machine-local. Since 18.24 atuin's home is ~/.atuin, mode 700 like atuin
# makes it; a ~/.atuin/config.toml shadows the legacy ~/.config/atuin one.
# An atuin run before this install writes a default config.toml there, which
# -f replaces.
[ -d ~/.atuin ] || mkdir -m 700 ~/.atuin
ln -sf ~/.dotfiles/home/.atuin/config.toml ~/.atuin/config.toml

mkdir -p ~/.ssh
ln -sfn ../.dotfiles/home/.ssh/config ~/.ssh/config

mkdir -p ~/tmp
mkdir -p ~/Downloads
mkdir -p ~/opt
mkdir -p ~/.local/bin

part agents
part private
part configs
part macos

# Light or dark, for Claude Code's theme and zathura (scripts/appearance.sh).
# A Mac is asked for its appearance, and Hammerspoon keeps the links in step
# from then on (home/.hammerspoon/appearance.lua). Linux cannot be asked, so
# the links are made once, dark; from then on they follow the terminal
# attached to tmux (home/.config/tmux/theme.conf), the Mac whose Rex has this
# machine as a host (home/.hammerspoon/appearance_hosts.lua), or
# `scripts/appearance.sh light`.
if [ "$(uname)" = "Darwin" ]; then
  ~/.dotfiles/scripts/appearance.sh >/dev/null || warn "scripts/appearance.sh failed (message above)"
elif [ ! -L ~/.claude/themes/gruvbox.json ] || [ ! -L ~/.config/zathura/theme ]; then
  ~/.dotfiles/scripts/appearance.sh dark >/dev/null || warn "scripts/appearance.sh dark failed (message above)"
fi

if [ "$failed" -ne 0 ]; then
  echo "Done, with warnings above" >&2
  exit 1
fi
echo "Done"
