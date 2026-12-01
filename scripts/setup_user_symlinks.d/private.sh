# shellcheck shell=bash
#
# private.sh -- setup_user_symlinks.sh's part for the private companion
# repos: what each one links in when it is cloned.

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
