# shellcheck shell=bash
#
# configs.sh -- setup_user_symlinks.sh's part for the command-line tools'
# configs under ~/.config and beside it.

# Directory links get an explicit target with -n: `ln -sf <dir> ~/.config/`
# would follow an existing ~/.config/<name> link on a re-run and drop a
# second link inside the repo directory instead of replacing it.
ln -sfn ~/.dotfiles/home/.config/ghostty ~/.config/ghostty
# Rex (key bindings; `rex config reload` applies a change)
ln -sfn ~/.dotfiles/home/.config/rex ~/.config/rex
# What a closed Rex block left running ends with it (reap-listen.sh, beside
# that config). A Mac's launch agent for it is in macos.sh. On Linux it is a
# user unit bound to the personal server's, where the rex package
# (apt/Aptfile) brought that one; restarted beside a running server, which
# picks up a pulled script.
if [ "$(uname)" = Linux ] && [ -e /usr/lib/systemd/user/rex.service ]; then
  # The package's entry is in /usr/share/terminfo, where Nix's programs do not
  # look: without this one, tmux in a Rex terminal stops at "missing or
  # unsuitable terminal: xterm-rex".
  rex terminfo setup --entry-only || warn "xterm-rex is not in ~/.terminfo (rex terminfo setup, above), so Nix's tmux does not run in a Rex terminal"
  mkdir -p ~/.config/systemd/user
  ln -sfn ~/.dotfiles/home/.config/systemd/user/rex-reap.service ~/.config/systemd/user/rex-reap.service
  if ! systemctl --user daemon-reload || ! systemctl --user --quiet enable rex-reap.service; then
    warn "rex-reap.service could not be enabled (systemctl --user, above), so what a closed Rex terminal leaves running stays"
  elif ! systemctl --user --quiet is-enabled rex.socket && ! systemctl --user --quiet is-enabled rex.service; then
    warn "Rex's personal server is not run by its systemd unit here, so rex-reap.service has nothing to start beside:
       rex server install"
  elif systemctl --user --quiet is-active rex.service && ! systemctl --user restart rex-reap.service; then
    warn "rex-reap.service did not start; see: systemctl --user status rex-reap.service"
  fi
fi

# fish. Any fish run before this install leaves a real ~/.config/fish
# (fish_variables at least), where ln -sfn would drop the link inside; let the
# user decide.
if [ -d ~/.config/fish ] && [ ! -L ~/.config/fish ]; then
  warn "$HOME/.config/fish is a real directory, not a symlink; move it aside (keep fish_variables if you want its universal variables) and re-run"
else
  ln -sfn ~/.dotfiles/home/.config/fish ~/.config/fish
fi

# Neovim (see its init.lua). Same real-directory guard as fish: an older
# hand-made config dir may exist. vim.pack writes nvim-pack-lock.json into the
# config dir, which through this link lands in the repo, as intended.
if [ -d ~/.config/nvim ] && [ ! -L ~/.config/nvim ]; then
  warn "$HOME/.config/nvim is a real directory, not a symlink; move it aside and re-run"
else
  ln -sfn ~/.dotfiles/home/.config/nvim ~/.config/nvim
fi

# zathura (macOS, from nix/flake.nix). Same guard: an older install left a real
# ~/.config/zathura holding a link to the since-renamed zathura_light/zathurarc.
if [ -d ~/.config/zathura ] && [ ! -L ~/.config/zathura ]; then
  warn "$HOME/.config/zathura is a real directory, not a symlink; move it aside and re-run"
else
  ln -sfn ~/.dotfiles/home/.config/zathura ~/.config/zathura
fi
# The line between zathura's pages is GTK CSS (the file says why). The file is
# linked, not the directory: GTK and desktop themes keep their own files there.
if [ -e ~/.config/gtk-4.0/gtk.css ] && [ ! -L ~/.config/gtk-4.0/gtk.css ]; then
  warn "$HOME/.config/gtk-4.0/gtk.css is a real file, not a symlink; merge it into ~/.dotfiles/home/.config/gtk-4.0/gtk.css, remove it and re-run"
else
  mkdir -p ~/.config/gtk-4.0
  ln -sf ~/.dotfiles/home/.config/gtk-4.0/gtk.css ~/.config/gtk-4.0/gtk.css
fi

# glow (nix/flake.nix) reads glow.yml from ~/Library/Preferences/glow on macOS
# and ~/.config/glow elsewhere. The file is linked, not the directory: glow
# writes a default glow.yml there on first run, and that generated copy holds
# nothing to keep, so -f replaces it.
if [ "$(uname)" = "Darwin" ]; then
  glow_dir="$HOME/Library/Preferences/glow"
else
  glow_dir=~/.config/glow
fi
mkdir -p "$glow_dir"
ln -sf ~/.dotfiles/home/.config/glow/glow.yml "$glow_dir"/glow.yml

# fd's global ignore file; fish's fzf_find_file (ctrl-o) also passes it explicitly
ln -sfn ~/.dotfiles/home/.config/fd ~/.config/fd
# ripgrep's defaults; RIPGREP_CONFIG_PATH in home/.profile.shared points here
ln -sfn ~/.dotfiles/home/.config/ripgrep ~/.config/ripgrep
# yazi: gruvbox, light or dark by the terminal's background, and image previews
ln -sfn ~/.dotfiles/home/.config/yazi ~/.config/yazi
# ruff's user config, used only where a project has no ruff settings of its
# own; ~/.config/ruff on macOS too (checked with ruff 0.15.7 and 0.16.8)
ln -sfn ~/.dotfiles/home/.config/ruff ~/.config/ruff
# markdownlint-cli2's user config, used only where a project has none of its
# own; the tool reads no user-level file by itself, so the global agent
# instructions pass it with --config
ln -sfn ~/.dotfiles/home/.config/markdownlint ~/.config/markdownlint
ln -sf ~/.dotfiles/home/.npmrc ~/.npmrc

ln -sfn ~/.dotfiles/home/.config/uv ~/.config/uv

# docker's zsh completion, where home/.zshrc.shared's fpath looks for it.
# Regenerated on every run, so it follows the docker installed (apt/Aptfile
# on Ubuntu, Docker Desktop on macOS); written beside and renamed in, so a
# docker that fails leaves the old file. No docker on this machine: nothing
# to do.
if command -v docker >/dev/null; then
  mkdir -p ~/.docker/completions
  if docker completion zsh >~/.docker/completions/_docker.new; then
    mv ~/.docker/completions/_docker.new ~/.docker/completions/_docker
  else
    rm -f ~/.docker/completions/_docker.new
    warn "'docker completion zsh' failed (message above); $HOME/.docker/completions/_docker left as it was"
  fi
fi
