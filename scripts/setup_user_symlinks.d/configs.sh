# shellcheck shell=bash
#
# configs.sh -- setup_user_symlinks.sh's part for the command-line tools'
# configs under ~/.config and beside it.

# Directory links get an explicit target with -n: `ln -sf <dir> ~/.config/`
# would follow an existing ~/.config/<name> link on a re-run and drop a
# second link inside the repo directory instead of replacing it.
ln -sfn ~/.dotfiles/home/.config/ghostty ~/.config/ghostty

# fish. Any fish run before this install leaves a real ~/.config/fish
# (fish_variables at least), where ln -sfn would drop the link inside; let the
# user decide.
if [ -d ~/.config/fish ] && [ ! -L ~/.config/fish ]; then
  warn "$HOME/.config/fish is a real directory, not a symlink; move it aside (keep fish_variables if you want its universal variables) and re-run"
else
  ln -sfn ~/.dotfiles/home/.config/fish ~/.config/fish
fi

# fish plugins: bring fisher's installed set in line with the pinned
# fish_plugins (see home/.config/fish/conf.d/plugins.fish). Gated on the two
# lists differing, compared sorted since fisher appends a re-pinned plugin at
# the end of its list, so a dotup with nothing changed downloads nothing.
#   fresh machine   fisher missing -> source fisher.fish at its pinned commit,
#                   then `fisher update` installs everything, fisher included
#   pin changed     `fisher update` swaps the old commit for the new one
# fisher prints download failures but still exits 0, so the lists are
# compared again afterwards. No fish on this machine: nothing to do.
if command -v fish >/dev/null; then
  fish_plugins=~/.dotfiles/home/.config/fish/fish_plugins
  fisher_plugins_differ() {
    # shellcheck disable=SC2016 # $_fisher_plugins is fish's, expanded by fish
    [ "$(tr '[:upper:]' '[:lower:]' <"$fish_plugins" | sort)" != \
      "$(fish -c 'string join \n -- $_fisher_plugins' 2>/dev/null | sort)" ]
  }
  if fisher_plugins_differ; then
    fisher_rev=$(sed -n 's|^jorgebucaran/fisher@||p' "$fish_plugins")
    if [ -z "$fisher_rev" ]; then
      warn "$fish_plugins has no jorgebucaran/fisher@<sha> line; add it back so fisher can be bootstrapped"
    else
      echo "fish plugins: syncing with $fish_plugins"
      fish -c "functions -q fisher; or curl -fsSL https://raw.githubusercontent.com/jorgebucaran/fisher/$fisher_rev/functions/fisher.fish | source; and fisher update"
      fisher_plugins_differ && warn "fisher's installed plugins still differ from $fish_plugins; see the fisher output above, fix, and re-run"
    fi
  fi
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
