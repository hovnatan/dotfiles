# shellcheck shell=bash
#
# skills.sh -- setup_user_symlinks.sh's part for the agents' skills: one link
# per skill, from this repo and the private ones that are cloned, in
#
#   ~/.claude/skills   Claude Code, which keeps a synced/ of its own there
#   ~/.agents/skills   Codex, Antigravity (agy since 1.5.16, and the app), and
#                      any tool that follows that convention
#
#   ~/.agents/skills/pushover     -> ~/.dotfiles/home/.agents/skills/pushover
#   ~/.agents/skills/<private>    -> <private repo>/home/.agents/skills/<private>
#   ~/.agents/skills/agentsview-finding-history/    a tool's own, not a link
#
# Both are real directories, so what a tool writes there stays out of the repos
# and a private skill out of the public one.
#
# Where each skill comes from (keep this the only place that says so):
#   own       home/.agents/skills/<name>/, written here. A manager's own
#             skill is in its folder instead, not linked:
#             claude_{rex,tmux}_session/.claude/skills/.
#   private   home/.agents/skills/<name>/ of a private repo. Every agent's
#             vendor is sent its name and description.
#   rex       home/.agents/skills/rex/, written by `rex skill setup`, which
#             also updates it: never edit it by hand.
#   agentsview  agentsview-finding-history, written below by `agentsview
#             skills install` where AgentsView is installed, a variant for
#             Claude Code and one for the others.
#   plugin    Matt Pocock's (mattpocock/skills), as a plugin in each agent, so
#             they have a namespace (mattpocock-skills:tdd) and leave Claude
#             Code its own /code-review: declared for Claude Code in
#             home/.claude/settings.json, installed for codex and agy in
#             agents.sh. Not @claude-plugins-official: that catalog's pin
#             lagged upstream by weeks. Never copy them into the skills
#             folder: a copy stops updating.
public_skills=~/.dotfiles/home/.agents/skills

link_skills() {
  local folder=$1 link repo skill name holder
  if [ -L "$folder" ]; then
    if [ "$(readlink "$folder")" != "$public_skills" ]; then
      warn "$folder is a symlink, not a real directory; remove it and re-run"
      return 1
    fi
    rm "$folder"
  fi
  if ! mkdir -p "$folder"; then
    warn "could not make $folder (message above)"
    return 1
  fi
  for link in "$folder"/*; do
    [ -L "$link" ] && [ ! -e "$link" ] || continue
    for repo in ~/.dotfiles "${PRIVATE_REPOS[@]}"; do
      case $(readlink "$link") in
        "$repo"/home/.agents/skills/*)
          rm "$link" && echo "removed $link (its skill left the repo)"
          ;;
      esac
    done
  done
  for repo in ~/.dotfiles "${PRIVATE_REPOS[@]}"; do
    for skill in "$repo"/home/.agents/skills/*/; do
      [ -f "${skill}SKILL.md" ] || continue
      name=$(basename "$skill")
      if holder=$(earlier_repo_with "$repo" ".agents/skills/$name/SKILL.md"); then
        warn "the skill $name of $repo is not linked, as $holder has one of that name; rename it and re-run"
        continue
      fi
      link_dir "${skill%/}" "$folder/$name" "remove or move it, then re-run"
    done
  done
}

# Until 2026-12-31 ~/.agents/skills was a link to the public folder, so
# AgentsView wrote its skill there. Delete this after 2027-01-31, every machine
# has run it by then.
rm -rf "$public_skills/agentsview-finding-history"

link_skills ~/.claude/skills
link_skills ~/.agents/skills

if command -v agentsview >/dev/null; then
  if agentsview_skills=$(agentsview skills install 2>&1); then
    # Only what changed: not the "up to date" lines, nor the setup tips.
    sed -n -e '/^up to date /d' -e "\\|$HOME/|p" <<<"$agentsview_skills"
  else
    echo "$agentsview_skills" >&2
    warn "agentsview skills install failed (message above)"
  fi
fi

# Until 2026-12-23 Antigravity had a link of its own, and skills.json pointed it
# at Claude Code's checkout of Matt Pocock's skills. Delete this after
# 2027-01-31, every machine has run it by then.
if [ "$(readlink ~/.gemini/config/skills)" = "$public_skills" ]; then
  rm ~/.gemini/config/skills
fi
if grep -qs 'plugins/marketplaces/mattpocock/' ~/.gemini/config/skills.json; then
  rm ~/.gemini/config/skills.json
fi
