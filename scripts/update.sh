#!/usr/bin/env bash
#
# update.sh -- bring this machine's dotfiles up to date after another machine
# pushed changes, then re-run the installer so anything new under home/ gets
# linked. Run on the machine being updated; aliased as `dotup` in
# home/.zshrc.shared.
#
#   origin/main --fetch, ff-only--> ~/.dotfiles -------------------.
#   origin/main --fetch, ff-only--> ~/.dotfiles-private (opt) ------+
#   origin/main --fetch, ff-only--> ~/.hov-dotfiles-private (opt) --+
#                                                                  v
#                                       scripts/setup_user_symlinks.sh
#                                                                  v
#                              macOS only: Brewfile drift report (advisory)
#                              Ubuntu only: Aptfile drift report (advisory)
#                              apply the pinned Nix package set (if installed)
#                              macOS only: copy its apps where Spotlight looks
#                              put nvim's plugins at their pins (if nvim is there)
#                                                                  v
#                              reminders: tmux, Hammerspoon, open shells
#
# Local state on this machine, and what happens to it:
#   dirty tracked file   stashed around the pull and popped after it. A pop
#                        conflict stops the run non-zero with the stash kept
#                        and the paths listed: either side may hold the edit
#                        you want, only you know which.
#   untracked file       never touched. A pulled commit creating the same
#                        path makes git refuse, naming the path.
#   local commit         ff-only refuses. Push or rebase it yourself: it is
#                        an edit you made here and forgot to publish.
# Only published commits travel; nothing is copied machine to machine.

set -euo pipefail

# Fetch and fast-forward one repo, stashing local edits around the pull.
# Prints the pulled commit range, or one line when already current.
update_repo() {
  local dir=$1
  cd "$dir"

  # A conflicted pop from an earlier run leaves unmerged paths; git refuses
  # every step below on them, so say what is going on instead.
  if [ -n "$(git ls-files --unmerged)" ]; then
    echo "error: $dir: unresolved conflicts from an earlier run, resolve them first:" >&2
    git diff --name-only --diff-filter=U | sed 's/^/       /' >&2
    exit 1
  fi

  local old
  old=$(git rev-parse HEAD)

  local stashed=0
  if [ -n "$(git status --porcelain --untracked-files=no)" ]; then
    git stash push --quiet -m "dotup $(date -u +%Y%m%dT%H%M%SZ)"
    stashed=1
  fi

  # On a refused pull put the edits back where they were before reporting,
  # so a diverged branch or no network never leaves them hidden in a stash.
  if ! git pull --ff-only --quiet; then
    [ "$stashed" -eq 1 ] && git stash pop --quiet
    echo "error: $dir: pull failed; local commits not on origin (push or rebase them), or no network" >&2
    exit 1
  fi

  if [ "$stashed" -eq 1 ] && ! git stash pop --quiet; then
    echo "error: $dir: local edits conflict with the pulled changes in:" >&2
    git diff --name-only --diff-filter=U | sed 's/^/       /' >&2
    echo "       resolve them, then 'git stash drop' (the stash entry is kept)" >&2
    exit 1
  fi

  local new
  new=$(git rev-parse HEAD)
  if [ "$old" = "$new" ]; then
    echo "$dir: already up to date at ${new:0:8}"
  else
    echo "$dir: ${old:0:8}..${new:0:8}"
    git log --oneline "$old..$new" | sed 's/^/  /'
  fi
}

# Report where this Mac and the curated Brewfile disagree, both directions:
#   check    listed in the Brewfile, not installed (or brew thinks outdated)
#   cleanup  installed, not listed (dry run: without --force it removes nothing)
# Advisory only: drift is a prompt to edit the Brewfile or the machine, not a
# failed update, so neither command's "found drift" exit fails the run.
# cleanup's dry run also lists what `brew cleanup` would prune (old kegs,
# caches) - hundreds of lines of noise here, so that tail is cut off.
# `brew missing` catches broken dependency links: an autoremove can take a
# dep's current version and leave an older keg behind that still needs it.
brew_drift() {
  command -v brew >/dev/null || {
    echo "error: brew not on PATH; install Homebrew (https://brew.sh) or fix PATH" >&2
    return 1
  }
  local file=~/.dotfiles/Brewfile
  echo "--- Brewfile drift (advisory)"
  HOMEBREW_NO_AUTO_UPDATE=1 brew bundle check --file="$file" --verbose 2>&1 | sed 's/^/  /' || true
  HOMEBREW_NO_AUTO_UPDATE=1 brew bundle cleanup --file="$file" 2>&1 \
    | sed '/^Would `brew cleanup`/,$d' | sed 's/^/  /' || true
  HOMEBREW_NO_AUTO_UPDATE=1 brew missing 2>&1 | sed 's/^/  missing dep: /' || true
}

# Report what apt/Aptfile lists and this Ubuntu box lacks: a repository not
# configured, a package not installed (scripts/apt_bundle.sh check; one
# direction only). Advisory like the Brewfile report, and never installed
# from here: the Aptfile's header says why. check exits 1 on drift, which is
# not a failed update; 2 is an error (a malformed Aptfile) and is one.
apt_drift() {
  echo "--- Aptfile drift (advisory)"
  local rc=0
  ~/.dotfiles/scripts/apt_bundle.sh check 2>&1 | sed 's/^/  /' || rc=$?
  [ "$rc" -le 1 ]
}

# Whether this is an Ubuntu box, the only kind the Aptfile is for. Asked the
# way scripts/apt_bundle.sh asks, so the two cannot disagree: that script
# exits 2 on any other box, which would fail the update.
is_ubuntu() {
  # shellcheck disable=SC1091  # the box's own file, not part of the repo
  [ -r /etc/os-release ] && (. /etc/os-release && [ "${ID:-}" = ubuntu ])
}

# Apply nix/flake.nix + flake.lock to this machine's Nix profile, so a pulled
# change to the package list or the nixpkgs pin lands on every machine that
# runs dotup, not only the one where it was made (README.md, "Nix packages"):
#   Nix not installed           skip: Nix is opt-in per machine
#   installed but not on PATH   error: the shell hooks are broken
#   set not in the profile      note how to opt in; not an error
#   set in the profile, current one line; nothing is evaluated or built
#   set in the profile, stale   nix profile upgrade <its entry>
# The entry is found by its original URL, not assumed to be named `nix`:
# `nix profile upgrade` with a name that matches nothing only warns and
# exits 0, which would make this step a silent no-op. The profile JSON is
# read by nix itself, so the step needs nothing beyond Nix (a fresh Mac has
# no jq until this very set is installed).
nix_apply() {
  local flake="path:$HOME/.dotfiles/nix"
  if ! command -v nix >/dev/null; then
    if [ -e /nix/var/nix/profiles/default/bin/nix ]; then
      echo "error: Nix is installed but not on PATH; open a login shell (exec zsh -l) or see README.md \"Nix packages\"" >&2
      return 1
    fi
    return 0
  fi
  echo "--- Nix package set ($flake)"
  local entries
  # shellcheck disable=SC2016  # ${n} is Nix interpolation, not the shell's
  entries=$(PROFILE_JSON=$(nix profile list --json) FLAKE_URL=$flake nix eval --impure --raw --expr '
    let elements = (builtins.fromJSON (builtins.getEnv "PROFILE_JSON")).elements;
    in builtins.concatStringsSep "\n" (builtins.filter
      (n: elements.${n}.originalUrl == builtins.getEnv "FLAKE_URL")
      (builtins.attrNames elements))') || return 1

  case $(printf '%s' "$entries" | grep -c .) in
    0)
      echo "  not installed on this machine; opt in with: nix profile add $flake"
      ;;
    1)
      # `nix profile upgrade` prints "upgrading ... from <url> to <url>" even
      # when both locked URLs are identical (Nix 2.35, path: flakes) and then
      # changes nothing, so compare them here: the locked URL carries nix/'s
      # narHash, so an equal one means the same flake.nix and flake.lock.
      local installed locked
      # shellcheck disable=SC2016
      installed=$(PROFILE_JSON=$(nix profile list --json) ENTRY=$entries nix eval --impure --raw --expr '
        (builtins.fromJSON (builtins.getEnv "PROFILE_JSON")).elements.${builtins.getEnv "ENTRY"}.url') || return 1
      locked=$(META_JSON=$(nix flake metadata --json "$flake") nix eval --impure --raw --expr '
        (builtins.fromJSON (builtins.getEnv "META_JSON")).url') || return 1
      if [ "$installed" = "$locked" ]; then
        echo "  already applied: nix/ unchanged since profile entry '$entries' was built"
      else
        nix profile upgrade "$entries" 2>&1 | sed 's/^/  /'
      fi
      # Every run, not only after an upgrade: one made by hand is caught up
      # here.
      if [ "$(uname)" = Darwin ]; then
        ~/.dotfiles/scripts/macos/nix_apps.sh | sed 's/^/  /'
      fi
      ;;
    *)
      echo "error: several profile entries come from $flake: $entries; 'nix profile remove' all but one" >&2
      return 1
      ;;
  esac
}

# Put nvim's plugins at the commits nvim-pack-lock.json pins. After
# nix_apply, which brings the nvim, git and tree-sitter this runs on. A
# machine without nvim uses plain vim by design.
nvim_plugins_apply() {
  command -v nvim >/dev/null || return 0
  echo "--- nvim plugins (nvim-pack-lock.json)"
  nvim -l ~/.dotfiles/scripts/nvim_plugins.lua 2>&1 | sed 's/^/  /'
}

main() {
  update_repo ~/.dotfiles

  # Optional private companion repos, personal and work; either may be
  # absent by design.
  local repo
  for repo in ~/.dotfiles-private ~/.hov-dotfiles-private; do
    if [ -d "$repo/.git" ]; then
      update_repo "$repo"
    fi
  done

  # Re-install so new files under home/ get their links. Its warnings are
  # non-fatal for the install itself but make this run exit non-zero too.
  echo "--- setup_user_symlinks.sh"
  local status=0
  bash ~/.dotfiles/scripts/setup_user_symlinks.sh || status=$?

  # systemd runs a unit as it last read it: a pulled change to an installed
  # claude-tmux.service (opt-in, scripts/setup_claude_tmux_service.sh) would
  # otherwise wait for a manual reload, and the next boot would run the old
  # ExecStart against the new script. Cheap and idempotent. claude-rex.service
  # needs none here: the installer reloads on every machine with Rex.
  if [ "$(uname)" = Linux ] && [ -e ~/.config/systemd/user/claude-tmux.service ]; then
    echo "--- systemctl --user daemon-reload (claude-tmux.service is installed)"
    systemctl --user daemon-reload || status=1
  fi

  # Each tmux server runs a tmux_server_arrangement.py snapshot run
  # (tmux.conf), a long-running Python process on the code it started with.
  # SIGHUP makes it run itself again, on the pulled code. pkill: 1 is "none
  # running", only above that a failure.
  echo "--- SIGHUP to the tmux snapshot runs (they pick up the pulled code)"
  local rc=0
  pkill -HUP -u "$(id -u)" -f 'scripts/tmux_server_arrangement\.py run ' || rc=$?
  [ "$rc" -le 1 ] || status=1

  if [ "$(uname)" = "Darwin" ]; then
    brew_drift || status=1
  elif is_ubuntu; then
    apt_drift || status=1
  fi
  nix_apply || status=1
  nvim_plugins_apply || status=1

  # Nothing running re-reads its config on its own; say what to poke.
  echo "--- reload as needed"
  echo "  tmux:        tmux source-file ~/.config/tmux/tmux.conf"
  [ "$(uname)" = "Darwin" ] && echo "  hammerspoon: hs.reload() in Hammerspoon 2's console"
  echo "  shells:      exec zsh"
  echo "  theme:       ~/.dotfiles/scripts/theme.sh   (if the theme file changed)"
  [ -e ~/.config/systemd/user/claude-tmux.service ] || [ -e ~/.config/systemd/user/claude-rex.service ] \
    && echo "  claude:      /exit in a session's claude, wait for its shell prompt, then claude --resume <id> -n $(~/.dotfiles/scripts/machine_name.sh)/<name> there, starts it afresh (a new binary, settings, hooks)"
  return "$status"
}

# The pull replaces this very file mid-run. Bash reads a script as it goes,
# so keep the call and the exit on one line: both are parsed before main
# starts and nothing is read from the file afterwards.
main "$@"
exit $?
