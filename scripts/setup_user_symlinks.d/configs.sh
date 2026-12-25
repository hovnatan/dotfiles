# shellcheck shell=bash
#
# configs.sh -- setup_user_symlinks.sh's part for the command-line tools'
# configs under ~/.config and beside it.

link_dir ~/.dotfiles/home/.config/ghostty ~/.config/ghostty "move it aside and re-run"
# Rex (key bindings; `rex config reload` applies a change)
link_dir ~/.dotfiles/home/.config/rex ~/.config/rex "move it aside and re-run"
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
# (fish_variables at least).
link_dir ~/.dotfiles/home/.config/fish ~/.config/fish \
  "move it aside (keep fish_variables if you want its universal variables) and re-run"

# Neovim (see its init.lua). vim.pack writes nvim-pack-lock.json into the
# config dir, which through this link lands in the repo, as intended.
link_dir ~/.dotfiles/home/.config/nvim ~/.config/nvim "move it aside and re-run"

# zathura (macOS, from nix/flake.nix). An older install left a real
# ~/.config/zathura holding a link to the since-renamed zathura_light/zathurarc.
link_dir ~/.dotfiles/home/.config/zathura ~/.config/zathura "move it aside and re-run"
# The line between zathura's pages is GTK CSS (the file says why). The file is
# linked, not the directory: GTK and desktop themes keep their own files there.
link_file ~/.dotfiles/home/.config/gtk-4.0/gtk.css ~/.config/gtk-4.0/gtk.css \
  "merge it into ~/.dotfiles/home/.config/gtk-4.0/gtk.css, remove it and re-run"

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
link_dir ~/.dotfiles/home/.config/fd ~/.config/fd "move it aside and re-run"
# ripgrep's defaults; RIPGREP_CONFIG_PATH in home/.profile.shared points here
link_dir ~/.dotfiles/home/.config/ripgrep ~/.config/ripgrep "move it aside and re-run"
# yazi: light or dark by the terminal's background, and image previews
link_dir ~/.dotfiles/home/.config/yazi ~/.config/yazi "move it aside and re-run"
# ruff's user config, used only where a project has no ruff settings of its
# own; ~/.config/ruff on macOS too (checked with ruff 0.15.7 and 0.16.8)
link_dir ~/.dotfiles/home/.config/ruff ~/.config/ruff "move it aside and re-run"
# markdownlint-cli2's user config, used only where a project has none of its
# own; the tool reads no user-level file by itself, so the global agent
# instructions pass it with --config
link_dir ~/.dotfiles/home/.config/markdownlint ~/.config/markdownlint "move it aside and re-run"
link_file ~/.dotfiles/home/.npmrc ~/.npmrc "move it aside and re-run"

link_dir ~/.dotfiles/home/.config/uv ~/.config/uv "move it aside and re-run"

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

# AgentsView config: ~/.agentsview/config.toml stays a machine-local file
# because AgentsView writes generated auth_token / cursor_secret and UI
# settings there. Merge the public defaults (agentsview/config.toml) and any
# private agentsview/remote_hosts.toml files when AgentsView is installed or
# configured on this machine.
machine=$(machine_name)
agentsview_sources=()
for agentsview_src in \
  ~/.dotfiles-private/agentsview/remote_hosts.toml \
  ~/.dotfiles-private/machines/"$machine"/agentsview/remote_hosts.toml \
  ~/.hov-dotfiles-private/agentsview/remote_hosts.toml; do
  [ -f "$agentsview_src" ] && agentsview_sources+=("$agentsview_src")
done
if command -v agentsview >/dev/null || [ -d /Applications/AgentsView.app ] || [ -f ~/.agentsview/config.toml ]; then
  if agentsview_out=$(python3 ~/.dotfiles/scripts/agentsview_config_merge.py \
    --skip-host "$machine" \
    --skip-host "$(hostname -s)" \
    ~/.agentsview/config.toml \
    ~/.dotfiles/agentsview/config.toml \
    "${agentsview_sources[@]}"); then
    if [ -n "$agentsview_out" ]; then
      echo "$agentsview_out"
      if command -v agentsview >/dev/null \
        && agentsview daemon status 2>/dev/null | grep -q 'running at'; then
        agentsview daemon restart >/dev/null \
          || warn "agentsview daemon restart failed; restart AgentsView to load updated config"
      fi
    fi
  else
    warn "could not update ~/.agentsview/config.toml (message above)"
  fi
fi
