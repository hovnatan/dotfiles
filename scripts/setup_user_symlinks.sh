#!/usr/bin/env bash

# Installs this repo into $HOME: symlinks for everything under home/, plus
# the few files that are appended to or copied instead. Safe to re-run: it
# is what scripts/update.sh (alias `dotup`) runs after every pull, so a step
# that would prompt, restart something, or stop the script on a re-run must
# be gated on the work actually being needed. A problem that needs a human
# decision is reported with warn() and the script carries on, exiting
# non-zero at the end, rather than leaving the rest of the machine
# half-installed over one unrelated file.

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

# # Check if .bashrc_local is already sourced in .bashrc
# if ! grep -q '\.bashrc_local' ~/.bashrc; then
#     cat <<EOT >> ~/.bashrc
# if [[ -f "\$HOME/.bashrc_local" ]]; then
#     source "\$HOME/.bashrc_local"
# fi
# EOT
# fi
# rm -rf ~/.bashrc_local
# ln -s ~/.dotfiles/home/.bashrc_local ~/.bashrc_local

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

# cd ~
# ssh-keygen -o -a 100 -t ed25519 -f ~/.ssh/id_ed25519
# ssh-keygen -t rsa -b 4096 -f ~/.ssh/id_rsa
#chmod 644 ~/.ssh/config
# touch ~/.ssh/authorized_keys
# chmod 600 ~/.ssh/authorized_keys
mkdir -p ~/.ssh
ln -sfn ../.dotfiles/home/.ssh/config ~/.ssh/config

# To enable passwordless github, go to settings and click 'add SSH key'. Copy the contents of your ~/.ssh/id_ed25519.pub into the field labeled 'Key'. with xclip -i -selection clipboard ~/.ssh/id_ed25519.pub

# cd ~/.dotfiles
# git remote set-url origin git@github.com:hovnatan/dotfiles.git

mkdir -p ~/tmp
mkdir -p ~/Downloads
mkdir -p ~/opt

# sudo gpasswd -a $USER docker

# mkdir -p ~/.config/Cursor/User
# ln -sf ~/Dropbox/scripts/Cursor/User/keybindings.json ~/.config/Cursor/User/keybindings.json
# ln -sf ~/Dropbox/scripts/Cursor/User/settings.json ~/.config/Cursor/User/settings.json

mkdir -p ~/.codex
ln -sf ~/.dotfiles/home/.codex/config.toml ~/.codex/config.toml

# Global agent instructions: one canonical file,
# home/AGENTS_global_instructions.md, installed under whatever name each tool
# reads. At user level Claude Code reads only ~/.claude/CLAUDE.md (since
# v2.1.277 it reads AGENTS.md in projects, never at user level); Codex reads
# ~/.codex/AGENTS.md; Antigravity (agy, the app, IDE) and Gemini CLI read
# ~/.gemini/GEMINI.md (Antigravity also reads ~/.gemini/AGENTS.md). Add
# ~/.config/opencode/AGENTS.md if opencode is ever installed. The source is
# not named AGENTS.md: in a project an agent loads every AGENTS.md above the
# files it reads, so work under home/ got the same instructions a second time.
ln -sf ~/.dotfiles/home/AGENTS_global_instructions.md ~/.codex/AGENTS.md

mkdir -p ~/.gemini
ln -sf ~/.dotfiles/home/AGENTS_global_instructions.md ~/.gemini/GEMINI.md

mkdir -p ~/.claude
ln -sf ~/.dotfiles/home/AGENTS_global_instructions.md ~/.claude/CLAUDE.md
ln -sf ~/.dotfiles/home/.claude/settings.json ~/.claude/settings.json
ln -sf ~/.dotfiles/home/.claude/keybindings.json ~/.claude/keybindings.json
# Claude Code's own idle bell, back on. From 2026-11-19 to 2026-11-20 the
# session-done mod (home/.claude/mods/session-done/) rang in its place, and
# turned it off by setting messageIdleNotifThresholdMs in claude's state file
# to 2^31-1 ms: a key with no settings.json form, which outlives the mod.
# Where that value is still there the key goes, and the engine rings a minute
# after a turn's end again, its default; any other value is the person's own
# and stays. The new copy is renamed into place, so a running claude never
# reads half a file; what one writes between jq's read and the rename is
# lost (a counter, a tip's history), once a machine. Delete this block after
# 2026-12-31: every machine has run it by then, and from then on that value
# in the file would be somebody's own choice.
claude_state="${CLAUDE_CONFIG_DIR:-$HOME}/.claude.json"
if grep -Eqs '"messageIdleNotifThresholdMs": *2147483647' "$claude_state"; then
  if claude_state_new=$(mktemp "$claude_state.XXXXXX") \
    && jq 'del(.messageIdleNotifThresholdMs)' "$claude_state" >"$claude_state_new" \
    && mv "$claude_state_new" "$claude_state"; then
    echo "turned Claude Code's own idle bell back on (messageIdleNotifThresholdMs out of $claude_state)"
  else
    rm -f "$claude_state_new"
    warn "could not turn Claude Code's own idle bell back on: jq 'del(.messageIdleNotifThresholdMs)' on $claude_state failed"
  fi
fi
# Custom /theme presets (gruvbox-light, gruvbox-dark). Claude Code watches this
# directory, and "New custom theme..." in /theme writes here, so themes made
# there land in the repo too.
ln -sfn ~/.dotfiles/home/.claude/themes ~/.claude/themes
# settings.json names the theme "custom:gruvbox": gruvbox.json in there is a
# machine-local link to the light or the dark one, pointed at the end of this
# script (scripts/appearance.sh).

# Private companion repos, both OPTIONAL: a machine without a clone still
# installs cleanly, it just goes without what that clone carries.
#
#   ~/.dotfiles-private      personal: the hunspell word list, the grammar-drill bank,
#                            Pushover credentials (home/.config/pushover/), and
#                            machines/<name>/home/, files for one machine only
#   ~/.hov-dotfiles-private  work: claude-worklog (the work log routine),
#                            anything naming an internal document or host
#
# Each mirrors $HOME under home/, like this repo; every home/.config/<dir>
# in either is linked whole into ~/.config, and in the work repo every other
# file is linked to its own path (link_private_files).
link_private_config() {
  local repo=$1 d target
  mkdir -p ~/.config
  for d in "$repo"/home/.config/*/; do
    [ -d "$d" ] || continue
    target=~/.config/"$(basename "$d")"
    # ln -sfn would drop the link INSIDE a real directory of the same name
    if [ -d "$target" ] && [ ! -L "$target" ]; then
      warn "$target is a real directory; move its contents into $repo and re-run"
      continue
    fi
    ln -sfn "${d%/}" "$target"
  done
}

# Files elsewhere under home/ are linked one by one to the same path under
# $HOME, creating parent directories, e.g. a project's .claude settings:
#   <repo>/home/<dir>/.claude/settings.local.json -> ~/<dir>/.claude/settings.local.json
# A real file in the way is reported, never replaced: it may hold changes
# made since the copy in the repo.
link_private_files() {
  local repo=$1 f target
  while IFS= read -r -d '' f; do
    target=~/"${f#"$repo"/home/}"
    if [ -e "$target" ] && [ ! -L "$target" ]; then
      warn "$target is a real file; merge it into $f, delete it and re-run"
      continue
    fi
    mkdir -p "$(dirname "$target")"
    ln -sfn "$f" "$target"
  done < <(find "$repo"/home -path "$repo/home/.config" -prune -o -type f -print0)
}

# Until 2026-09-28 the work repo was cloned at ~/.dotfiles-private. Left
# there, its config would be linked as if personal and the personal repo
# could not be cloned; moving it relinks everything on the re-run.
if git -C ~/.dotfiles-private remote get-url origin 2>/dev/null | grep -q '/hov-dotfiles-private'; then
  warn "$HOME/.dotfiles-private is the work repo; mv ~/.dotfiles-private ~/.hov-dotfiles-private, then re-run"
elif [ -d ~/.dotfiles-private/home ]; then
  # Hunspell personal word list (technical terms). The name matches the en_US
  # dictionary so hunspell finds it by default; WORDLIST in .profile.shared
  # points here too, covering other locales. Interactive saves write through
  # the link.
  ln -sf ~/.dotfiles-private/home/.hunspell_en_US ~/.hunspell_en_US

  # The same list is nvim's spellfile (core/options.lua), so zg and a
  # hunspell save add to one list. nvim wants the name to end in
  # .utf-8.add, hence a second link rather than ~/.hunspell_en_US itself;
  # its compiled .spl lands next to this link, outside every repo. A real
  # file here holds words zg added before the link - merge them first.
  nvim_spell=~/.local/share/nvim/spell/en.utf-8.add
  if [ -e "$nvim_spell" ] && [ ! -L "$nvim_spell" ]; then
    warn "$nvim_spell is a real file; append its words to ~/.dotfiles-private/home/.hunspell_en_US, delete it and re-run"
  else
    mkdir -p "$(dirname "$nvim_spell")"
    ln -sf ~/.dotfiles-private/home/.hunspell_en_US "$nvim_spell"
  fi

  link_private_config ~/.dotfiles-private

  # Per-machine files: machines/<name>/home/ mirrors $HOME for one machine
  # only (its ssh hosts in ~/.ssh/local_config, Hammerspoon's Chrome
  # profiles), linked one by one; and its home/.config/<dir> whole, like the
  # shared ones above, which a machine's own replaces. <name> is the Mac's
  # LocalHostName (Sharing
  # settings; `hostname` there can be a generic "Mac") or `hostname -s`
  # elsewhere. A machine without a directory has none. Until 2026-11-16
  # these were links into Dropbox, which a launchd job cannot read: macOS
  # holds its open() forever (scripts/periodic.sh's ssh hung on it).
  if [ "$(uname)" = Darwin ]; then
    machine=$(scutil --get LocalHostName)
  else
    machine=$(hostname -s)
  fi
  if [ -d ~/.dotfiles-private/machines/"$machine"/home ]; then
    link_private_config ~/.dotfiles-private/machines/"$machine"
    link_private_files ~/.dotfiles-private/machines/"$machine"
  else
    echo "no per-machine files for $machine (~/.dotfiles-private/machines/$machine/home)"
  fi
else
  # The word list used to live in this repo; drop the link left dangling by
  # the move rather than let a hunspell save recreate it here untracked.
  if [ -L ~/.hunspell_en_US ] && [ ! -e ~/.hunspell_en_US ]; then
    rm ~/.hunspell_en_US
  fi
  echo "$HOME/.dotfiles-private not cloned - hunspell and nvim have no personal word list"
fi

if [ -d ~/.hov-dotfiles-private/home ]; then
  link_private_config ~/.hov-dotfiles-private
  link_private_files ~/.hov-dotfiles-private
else
  echo "$HOME/.hov-dotfiles-private not cloned - no work log routine"
fi

# Skills, for every agent. The real folder is home/.agents/skills/ in this repo:
#   ~/.agents/skills          Codex, and any tool that follows that convention
#   ~/.gemini/config/skills   Antigravity (agy and the app; also reads
#                             ~/.gemini/skills, never ~/.agents/skills globally)
#   ~/.claude/skills          Claude Code: a real directory with one link per
#                             skill, so its own synced/ account-skill cache
#                             stays out of this checkout and out of Codex's
#                             recursive ~/.agents/skills scan
#
# Where each skill comes from (keep this the only place that says so):
#   own       home/.agents/skills/<name>/, written here.
#   plugin    mattpocock-skills@mattpocock, from the author's own marketplace
#             (mattpocock/skills), both declared in home/.claude/settings.json;
#             its skills resolve by bare name (/grill-me, /tdd, /retro, ...).
#             ~/.gemini/config/skills.json points Antigravity at that same
#             auto-updated marketplace checkout (skills/engineering and
#             skills/productivity); rendered with $HOME below because agy's
#             skills.json loader requires absolute paths and does not expand ~.
#             Not @claude-plugins-official: that catalog's pin lagged upstream
#             by weeks. Never copy them into the skills folder: a loose copy
#             shadows the plugin and stops updating.
# Gotcha: `npx skills add <repo> --skill=<name>` with a non-interactive flag
# copies EVERY skill in the repo, not just <name>. Copy the one in by hand.
skills=~/.dotfiles/home/.agents/skills
for link in ~/.agents/skills ~/.gemini/config/skills; do
  if [ -d "$link" ] && [ ! -L "$link" ]; then
    warn "$link is a real directory holding skills of its own; move them into $skills or delete them, remove it and re-run"
    continue
  fi
  mkdir -p "$(dirname "$link")"
  ln -sfn "$skills" "$link"
done

agy_skills_json=~/.gemini/config/skills.json
agy_skills_root=$HOME/.claude/plugins/marketplaces/mattpocock/skills
if command -v jq >/dev/null; then
  agy_skills_want=$(jq -n --arg root "$agy_skills_root" \
    '{entries: [{path: ($root + "/engineering")}, {path: ($root + "/productivity")}]}')
  if [ -L "$agy_skills_json" ] || [ ! -f "$agy_skills_json" ] \
    || [ "$(cat "$agy_skills_json")" != "$agy_skills_want" ]; then
    agy_skills_new=$(mktemp "$agy_skills_json.XXXXXX") \
      && printf '%s\n' "$agy_skills_want" >"$agy_skills_new" \
      && mv "$agy_skills_new" "$agy_skills_json"
  fi
else
  warn "jq is not installed; skipping $agy_skills_json"
fi

if [ -L ~/.claude/skills ]; then
  if [ "$(readlink ~/.claude/skills)" = "$skills" ]; then
    rm ~/.claude/skills
  else
    warn "$HOME/.claude/skills is a symlink, not a real directory; remove it and re-run"
  fi
fi
if [ ! -L ~/.claude/skills ]; then
  mkdir -p ~/.claude/skills
  for skill in "$skills"/*/; do
    [ -f "${skill}SKILL.md" ] || continue
    link=~/.claude/skills/"$(basename "$skill")"
    # A real directory here (e.g. a skill installed by `npx skills add`)
    # would make ln -sfn drop the link *inside* it rather than replace it.
    # Stop and let the user decide which copy wins.
    if [ -d "$link" ] && [ ! -L "$link" ]; then
      warn "$link is a real directory, not a symlink; remove or move it first"
      continue
    fi
    ln -sfn "${skill%/}" "$link"
  done
  # A skill removed from (or moved within) the repo leaves its link dangling:
  # drop only links into this repo's skills dirs; anything else is not ours
  # to judge.
  for old in ~/.claude/skills/*; do
    [ -L "$old" ] && [ ! -e "$old" ] || continue
    case $(readlink "$old") in
      "$HOME"/.dotfiles/home/.agents/skills/* | "$HOME"/.dotfiles/home/.claude/skills/*)
        rm "$old" && echo "removed $old (its skill left the repo)"
        ;;
    esac
  done
fi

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

# fd's global ignore file; fish's FZF_FIND_FILE_COMMAND also passes it explicitly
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

mkdir -p ~/.local/bin
ln -sf ~/.dotfiles/home/.npmrc ~/.npmrc

# agy -- Google's Antigravity CLI, from Google's installer rather than
# nix/flake.nix: the binary it puts at ~/.local/bin/agy updates itself, which
# a copy in the Nix store cannot. Gated on the binary being absent, so a
# re-run downloads nothing. The installer runs with a throwaway HOME: its last
# step (`agy install`) appends a PATH line to every shell profile under HOME,
# home/.config/fish/config.fish among them through the ~/.config/fish link,
# and ~/.local/bin is on PATH already (home/.profile.shared).
if [ ! -x ~/.local/bin/agy ]; then
  echo "agy: installing with https://antigravity.google/cli/install.sh"
  agy_bin=$HOME/.local/bin
  agy_home=$(mktemp -d)
  curl -fsSL https://antigravity.google/cli/install.sh -o "$agy_home/install.sh" \
    && HOME="$agy_home" bash "$agy_home/install.sh" --dir "$agy_bin"
  rm -rf "$agy_home"
  if [ -x "$agy_bin/agy" ]; then
    echo "agy: installed at $agy_bin/agy (the path the installer names above is in its throwaway HOME)"
  else
    warn "agy did not install (message above); re-run, or see https://antigravity.google/docs/cli/install"
  fi
fi

# agy settings (~/.gemini/antigravity-cli/settings.json). The file is not
# linked into this repo: agy writes machine-local state there (trustedWorkspaces,
# /config and /permissions changes) and replaces the file atomically (0600),
# which would drop a symlink. Merge just the shared defaults when missing or
# different; Remote Control has no settings.json key, so --remote-control stays
# in home/.config/fish/functions/agy.fish.
agy_settings=~/.gemini/antigravity-cli/settings.json
agy_title_cmd=$HOME/.dotfiles/scripts/agy_title.sh
agy_statusline_cmd=$HOME/.dotfiles/scripts/agy_statusline.sh
agy_allow='["command(git push)","command(git add)","command(git commit)"]'
if ! command -v jq >/dev/null; then
  warn "jq is not installed; skipping $agy_settings defaults"
elif [ ! -f "$agy_settings" ] \
  || ! jq -e --arg title_cmd "$agy_title_cmd" --arg statusline_cmd "$agy_statusline_cmd" --argjson allow "$agy_allow" \
    '(.permissions.allow // []) as $cur
     | .altScreenMode == "always"
       and .model == "Gemini 4 Neon (High)"
       and .title == {type: "command", command: $title_cmd, enabled: true}
       and .statusLine == {type: "command", command: $statusline_cmd, enabled: true}
       and (($allow - $cur) | length == 0)' \
    "$agy_settings" >/dev/null 2>&1; then
  mkdir -p "$(dirname "$agy_settings")"
  agy_settings_in=/dev/null
  [ -f "$agy_settings" ] && agy_settings_in=$agy_settings
  if agy_settings_new=$(mktemp "$agy_settings.XXXXXX") \
    && jq -s --arg title_cmd "$agy_title_cmd" --arg statusline_cmd "$agy_statusline_cmd" --argjson allow "$agy_allow" \
      '(.[0] // {})
       | . + {
           altScreenMode: "always",
           model: "Gemini 4 Neon (High)",
           title: {type: "command", command: $title_cmd, enabled: true},
           statusLine: {type: "command", command: $statusline_cmd, enabled: true}
         }
       | .permissions = ((.permissions // {}) | .allow = ((.allow // []) + ($allow - (.allow // []))))' \
      "$agy_settings_in" >"$agy_settings_new" \
    && chmod 600 "$agy_settings_new" \
    && mv "$agy_settings_new" "$agy_settings"; then
    echo "agy: updated $agy_settings (altScreenMode, model, title, statusLine, permissions.allow)"
  else
    rm -f "${agy_settings_new:-}"
    warn "could not update $agy_settings"
  fi
fi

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

# macOS only
if [ "$(uname)" = "Darwin" ]; then
  # mpv (nix/flake.nix). ~/.config/mpv is a real directory, not a link into
  # the repo: mpv writes its watch-later files there.
  mkdir -p ~/.config/mpv
  ln -sf ~/.dotfiles/home/.config/mpv/mpv.conf ~/.config/mpv/mpv.conf
  ln -sf ~/.dotfiles/home/.config/mpv/input.conf ~/.config/mpv/input.conf
  ln -sfn ~/.dotfiles/home/.config/mpv/scripts ~/.config/mpv/scripts
  ln -sfn ~/.dotfiles/home/.config/mpv/shaders ~/.config/mpv/shaders

  # IINA's config used to live in this repo (removed 2026-11-23, mpv took its
  # place); drop the link left dangling.
  if [ -L ~/.config/iina ] && [ ! -e ~/.config/iina ]; then
    rm ~/.config/iina
  fi

  # colima's config used to live in this repo (removed 2026-10-07, colima
  # unused); drop the link left dangling rather than let colima trip on it.
  if [ -L ~/.colima/default/colima.yaml ] && [ ! -e ~/.colima/default/colima.yaml ]; then
    rm ~/.colima/default/colima.yaml
  fi

  ln -sfn ~/.dotfiles/home/.hammerspoon ~/.hammerspoon
  # Machine-private Hammerspoon settings (Chrome profiles, work URLs) stay out
  # of this repo: ~/.dotfiles-private/machines/<name>/ links them in, like
  # ~/.ssh/local_config (above). The link is git-ignored; init.lua simply requires "local_hammerspoon", since
  # Hammerspoon already searches ~/.hammerspoon/?.lua.

  # Login key remaps (caps lock -> ctrl, PC menu key -> right option)
  mkdir -p ~/Library/LaunchAgents
  keyremap_label=com.hovnatan.keyremap
  ln -sf ~/.dotfiles/home/Library/LaunchAgents/"$keyremap_label".plist ~/Library/LaunchAgents/
  launchctl bootout "gui/$(id -u)/$keyremap_label" 2>/dev/null
  launchctl bootstrap "gui/$(id -u)" ~/Library/LaunchAgents/"$keyremap_label".plist

  # Recurring tasks (scripts/periodic.sh): hourly, and at load, so this
  # install runs whatever is overdue. Reloaded every install, which picks
  # up an edited plist.
  periodic_label=com.hovnatan.periodic
  ln -sf ~/.dotfiles/home/Library/LaunchAgents/"$periodic_label".plist ~/Library/LaunchAgents/
  launchctl bootout "gui/$(id -u)/$periodic_label" 2>/dev/null
  launchctl bootstrap "gui/$(id -u)" ~/Library/LaunchAgents/"$periodic_label".plist

  # D-Bus session bus, over which scripts/appearance.sh recolours the zathura
  # windows that are open (scripts/macos/dbus_session.sh). Started only if
  # it does not run: zathura joins the bus once, at its start, so a restart
  # would cut every open window off from it.
  dbus_label=com.hovnatan.dbus-session
  ln -sf ~/.dotfiles/home/Library/LaunchAgents/"$dbus_label".plist ~/Library/LaunchAgents/
  if [ ! -x ~/.nix-profile/bin/dbus-daemon ]; then
    warn "dbus is not installed yet, so open zathura windows will not follow light/dark:
       nix profile upgrade nix (dotup does it after this script), then re-run this script"
  elif ! launchctl print "gui/$(id -u)/$dbus_label" 2>/dev/null | grep -q 'state = running'; then
    launchctl bootout "gui/$(id -u)/$dbus_label" 2>/dev/null
    launchctl bootstrap "gui/$(id -u)" ~/Library/LaunchAgents/"$dbus_label".plist
    for _ in $(seq 50); do
      [ -S ~/.cache/bus ] && break
      sleep 0.1
    done
    [ -S ~/.cache/bus ] || warn "the D-Bus session bus did not come up at ~/.cache/bus; see the newest ~/.dotfiles/.logs/*_dbus_session/events.log"
  fi

  # Preview markup colors (magenta annotations for LLM screenshot review) are
  # not applied here: the script has to quit Preview, which declines with
  # open documents, and a warning on every run whenever Preview was open cost
  # more than the colors are worth. Run it by hand when wanted:
  #   ~/.dotfiles/scripts/macos/setup_preview_markup.sh

  # Keyboard navigation (System Settings > Keyboard): Tab moves focus to
  # every button in a dialog and Space presses it, not only Return (default
  # button) and Esc (Cancel). E.g. a three-button dialog: Tab, Tab, Space
  # reaches the third button without the mouse. Apps launched afterwards
  # pick it up; restart the ones already running.
  defaults write -g AppleKeyboardUIMode -int 2

  # Ctrl+Return is Claude Code's "send queued prompt now" (chat:sendNow), but
  # macOS binds it system-wide to "Show contextual menu" (symbolic hotkey 159,
  # System Settings > Keyboard > Keyboard Shortcuts > Keyboard), so the key
  # opened the terminal's context menu and never reached the program. Disable
  # that shortcut; parameters keep the stock key (65535 = no char, 36 = Return,
  # 262144 = ctrl) so re-enabling it in System Settings restores it as it was.
  # activateSettings applies it to the running session without a re-login.
  defaults write com.apple.symbolichotkeys AppleSymbolicHotKeys -dict-add 159 \
    '<dict><key>enabled</key><false/><key>value</key><dict><key>parameters</key><array><integer>65535</integer><integer>36</integer><integer>262144</integer></array><key>type</key><string>standard</string></dict></dict>'
  /System/Library/PrivateFrameworks/SystemAdministration.framework/Resources/activateSettings -u \
    || warn "activateSettings failed; log out and back in for the Ctrl+Return shortcut change"

  # iTerm2's profile used to live in this repo (removed 2026-11-10, Ghostty
  # only); drop the link left dangling. The com.googlecode.iterm2 defaults it
  # wrote stay until iTerm2 itself is uninstalled.
  iterm_profile="$HOME/Library/Application Support/iTerm2/DynamicProfiles/dotfiles.json"
  if [ -L "$iterm_profile" ] && [ ! -e "$iterm_profile" ]; then
    rm "$iterm_profile"
  fi

  # ~/Applications/Zathura.app: Finder/"Open With" front end for the Nix
  # zathura (the script says why not homebrew-zathura's). Rebuilt each run,
  # about a second, so the app follows the script.
  ~/.dotfiles/scripts/macos/build_zathura_app.sh >/dev/null \
    || warn "Zathura.app build failed (scripts/macos/build_zathura_app.sh)"

fi

# Light or dark, for Claude Code's theme and zathura (scripts/appearance.sh).
# A Mac is asked for its appearance, and Hammerspoon keeps the links in step
# from then on (home/.hammerspoon/appearance.lua). Linux cannot be asked, so
# the links are made once, dark; from then on they follow the terminal
# attached to tmux (home/.config/tmux/tmux.conf), or `scripts/appearance.sh light`.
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
