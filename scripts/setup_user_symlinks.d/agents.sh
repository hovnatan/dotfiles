# shellcheck shell=bash
#
# agents.sh -- setup_user_symlinks.sh's part for the coding agents: their
# global instructions, Claude Code's settings and themes, the skills folder
# every agent reads, and claude, codex, agy and pi (installed; codex, agy and
# pi also configured).

# Global agent instructions: one canonical file,
# home/AGENTS_global_instructions.md, installed under whatever name each tool
# reads. At user level Claude Code reads only ~/.claude/CLAUDE.md (since
# v2.1.277 it reads AGENTS.md in projects, never at user level); Codex reads
# ~/.codex/AGENTS.md; Antigravity (agy, the app, IDE) and Gemini CLI read
# ~/.gemini/GEMINI.md (Antigravity also reads ~/.gemini/AGENTS.md); pi reads
# ~/.pi/agent/AGENTS.md. Add
# ~/.config/opencode/AGENTS.md if opencode is ever installed. The source is
# not named AGENTS.md: in a project an agent loads every AGENTS.md above the
# files it reads, so work under home/ got the same instructions a second time.
link_file ~/.dotfiles/home/AGENTS_global_instructions.md ~/.codex/AGENTS.md \
  "merge it into ~/.dotfiles/home/AGENTS_global_instructions.md, remove it and re-run"
link_file ~/.dotfiles/home/AGENTS_global_instructions.md ~/.gemini/GEMINI.md \
  "merge it into ~/.dotfiles/home/AGENTS_global_instructions.md, remove it and re-run"
link_file ~/.dotfiles/home/AGENTS_global_instructions.md ~/.claude/CLAUDE.md \
  "merge it into ~/.dotfiles/home/AGENTS_global_instructions.md, remove it and re-run"
link_file ~/.dotfiles/home/.claude/settings.json ~/.claude/settings.json \
  "merge it into ~/.dotfiles/home/.claude/settings.json, remove it and re-run"
link_file ~/.dotfiles/home/.claude/keybindings.json ~/.claude/keybindings.json \
  "merge it into ~/.dotfiles/home/.claude/keybindings.json, remove it and re-run"

# pi keeps its own install, sessions and auth.json in ~/.pi/agent too, so only
# these files are links. models.json adds Qwen4 on vLLM at 127.0.0.1:8000: on
# the GPU box itself, or anywhere else through `ssh -L 8000:127.0.0.1:8000`.
# The server side of that stack is claude_tmux_session/model-serving.md.
link_file ~/.dotfiles/home/AGENTS_global_instructions.md ~/.pi/agent/AGENTS.md \
  "merge it into ~/.dotfiles/home/AGENTS_global_instructions.md, remove it and re-run"
link_file ~/.dotfiles/home/.pi/agent/models.json ~/.pi/agent/models.json \
  "merge it into ~/.dotfiles/home/.pi/agent/models.json, remove it and re-run"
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
# Claude Code watches this directory, and "New custom theme..." in /theme writes
# here, so themes made there land in the repo too.
link_dir ~/.dotfiles/home/.claude/themes ~/.claude/themes \
  "move its themes into ~/.dotfiles/home/.claude/themes or delete them, remove it and re-run"
# settings.json names the theme "custom:current": current.json in there is a
# machine-local link to one of variants/, pointed at the end of
# setup_user_symlinks.sh (scripts/appearance.sh). It was gruvbox.json until
# 2026-12-23; delete the case after 2027-01-31, every machine has run it by then.
# A theme of that name made in /theme is a file, and stays.
case "$(readlink ~/.claude/themes/gruvbox.json || true)" in
  gruvbox-light.json | gruvbox-dark.json) rm ~/.claude/themes/gruvbox.json ;;
esac

# Skills, for every agent. The real folder is home/.agents/skills/ in this repo:
#   ~/.agents/skills   Codex, Antigravity (agy since 1.5.16, and the app), and
#                      any tool that follows that convention
#   ~/.claude/skills   Claude Code: a real directory with one link per skill, so
#                      its own synced/ account-skill cache stays out of this
#                      checkout and out of Codex's recursive ~/.agents/skills
#                      scan
#
# Where each skill comes from (keep this the only place that says so):
#   own       home/.agents/skills/<name>/, written here. A manager's own
#             skill is in its folder instead, not linked:
#             claude_{rex,tmux}_session/.claude/skills/.
#   rex       home/.agents/skills/rex/, written by `rex skill setup`, which
#             also updates it: never edit it by hand.
#   agentsview  agentsview-finding-history, written below by `agentsview
#             skills install` where AgentsView is installed. Claude Code gets
#             its own variant, a real directory in ~/.claude/skills; the other
#             agents' lands in home/.agents/skills/ and git ignores it.
#   plugin    Matt Pocock's (mattpocock/skills), as a plugin in each agent, so
#             they have a namespace (mattpocock-skills:tdd) and leave Claude
#             Code its own /code-review: declared for Claude Code in
#             home/.claude/settings.json, installed for codex and agy below.
#             Not @claude-plugins-official: that catalog's pin lagged upstream
#             by weeks. Never copy them into the skills folder: a copy stops
#             updating.
skills=~/.dotfiles/home/.agents/skills
link_dir "$skills" ~/.agents/skills "move its skills into $skills or delete them, remove it and re-run"

# Until 2026-12-23 Antigravity had a link of its own, and skills.json pointed it
# at Claude Code's checkout of Matt Pocock's skills. Delete this after
# 2027-01-31, every machine has run it by then.
if [ "$(readlink ~/.gemini/config/skills)" = "$skills" ]; then
  rm ~/.gemini/config/skills
fi
if grep -qs 'plugins/marketplaces/mattpocock/' ~/.gemini/config/skills.json; then
  rm ~/.gemini/config/skills.json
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
    [ "$(basename "$skill")" != agentsview-finding-history ] || continue
    # A real directory here is e.g. a skill installed by `npx skills add`: the
    # user decides which copy wins.
    link_dir "${skill%/}" ~/.claude/skills/"$(basename "$skill")" "remove or move it, then re-run"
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
  if command -v agentsview >/dev/null; then
    if agentsview_skills=$(agentsview skills install 2>&1); then
      # Only what changed: not the "up to date" lines, nor the setup tips.
      sed -n -e '/^up to date /d' -e "\\|$HOME/|p" <<<"$agentsview_skills"
    else
      echo "$agentsview_skills" >&2
      warn "agentsview skills install failed (message above)"
    fi
  fi
fi

# claude, codex, agy and pi -- each from its vendor's installer rather than
# nix/flake.nix: the binary it puts in ~/.local/bin updates itself, which a
# copy in the Nix store cannot. vendor_cli NAME URL DOCS RUN downloads the
# installer and calls RUN with the folder that holds install.sh.
vendor_cli() {
  local name=$1 url=$2 docs=$3 run=$4 dir
  [ ! -x ~/.local/bin/"$name" ] || return 0
  echo "$name: installing with $url"
  if dir=$(mktemp -d) \
    && curl -fsSL --connect-timeout 10 --max-time 60 "$url" -o "$dir/install.sh" \
    && "$run" "$dir" \
    && [ -x ~/.local/bin/"$name" ]; then
    echo "$name: installed at $HOME/.local/bin/$name"
  else
    warn "$name did not install (message above); re-run, or see $docs"
  fi
  rm -rf "$dir"
}

# Real HOME: the installer keeps its builds under ~/.local/share/claude and
# edits no shell profile.
claude_install() { bash "$1/install.sh"; }

# codex and agy run with the download folder as a throwaway HOME: each
# installer appends a PATH line to shell profiles under HOME (agy to every
# one, home/.config/fish/config.fish among them through the ~/.config/fish
# link; codex to one, when ~/.local/bin is not on PATH yet or another codex
# is), and home/.profile.shared puts ~/.local/bin on PATH already. `env`, so
# the real HOME is expanded into the other arguments before it changes.
codex_install() {
  env HOME="$1" CODEX_HOME="$HOME/.codex" CODEX_INSTALL_DIR="$HOME/.local/bin" \
    CODEX_NON_INTERACTIVE=1 sh "$1/install.sh"
}
agy_install() { env HOME="$1" bash "$1/install.sh" --dir "$HOME/.local/bin"; }

# pi installs under ~/.pi/agent/install and links its launcher into the first
# of ~/.local/bin and a few others found on PATH, so ~/.local/bin goes first.
# Its stdout goes through cat: on a terminal it ends by offering to start pi,
# Enter accepts, and pi would replace this script. Its install menu still asks
# for one key on a terminal.
pi_install() {
  env PATH="$HOME/.local/bin:$PATH" sh "$1/install.sh" | cat
  return "${PIPESTATUS[0]}"
}

vendor_cli claude https://claude.ai/install.sh https://code.claude.com/docs claude_install
vendor_cli codex https://chatgpt.com/codex/install.sh https://github.com/openai/codex codex_install
vendor_cli agy https://antigravity.google/cli/install.sh \
  https://antigravity.google/docs/cli/install agy_install
vendor_cli pi https://pi.dev/install.sh https://pi.dev pi_install

# Matt Pocock's skills for codex and agy, their latest at every run: agy does not
# update a plugin by itself, and codex was seen to only as its app server starts.
codex_skills() {
  ~/.local/bin/codex plugin marketplace add mattpocock/skills \
    && ~/.local/bin/codex plugin marketplace upgrade mattpocock \
    && ~/.local/bin/codex plugin add mattpocock-skills@mattpocock
}
agy_skills() { ~/.local/bin/agy plugin install https://github.com/mattpocock/skills; }
for agent in codex agy; do
  skills_out=$("${agent}_skills" </dev/null 2>&1) \
    || warn "$agent: Matt Pocock's skills did not install or update: $skills_out"
done

# codex settings (~/.codex/config.toml): a local file, as Codex and the ChatGPT
# app keep machine-local state in it; the script's header has the rest.
codex_config=~/.codex/config.toml

# Until 2026-12-12 it was a link into this repo. Where it still is, it becomes
# a file holding what the link's target held, or goes, where the pull that
# removed the target left it dangling. Delete this block after 2027-01-31:
# every machine has run it by then.
if [ "$(readlink "$codex_config")" = ~/.dotfiles/home/.codex/config.toml ]; then
  if [ -e "$codex_config" ]; then
    install -m 600 "$codex_config" "$codex_config.detached" \
      && mv "$codex_config.detached" "$codex_config"
  else
    rm "$codex_config"
  fi
fi

python3 ~/.dotfiles/scripts/codex_config_merge.py "$codex_config" \
  model=gpt-6.3-astra model_reasoning_effort=high \
  approval_policy=on-request approvals_reviewer=auto_review \
  || warn "could not update $codex_config (message above)"

# agy colour schemes (~/.gemini/antigravity-cli/themes). light.json and
# dark.json in there, named "dotfiles light" and "dotfiles dark", are
# machine-local links into variants/, pointed at the end of
# setup_user_symlinks.sh (scripts/appearance.sh).
agy_schemes='{}'
if link_dir ~/.dotfiles/home/.gemini/antigravity-cli/themes ~/.gemini/antigravity-cli/themes \
  "move its themes into ~/.dotfiles/home/.gemini/antigravity-cli/themes or delete them, remove it and re-run"; then
  agy_schemes='{"colorScheme":"adaptive","lightColorScheme":"dotfiles light","darkColorScheme":"dotfiles dark"}'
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
if ! command -v jq >/dev/null; then
  warn "jq is not installed; skipping $agy_settings defaults"
else
  if ! agy_defaults=$(jq -n \
    --arg title_cmd "$agy_title_cmd" \
    --arg statusline_cmd "$agy_statusline_cmd" \
    --argjson schemes "$agy_schemes" \
    '{
       altScreenMode: "always",
       model: "Gemini 4 Neon (XHigh)",
       title: {type: "command", command: $title_cmd, enabled: true},
       statusLine: {type: "command", command: $statusline_cmd, enabled: true}
     } + $schemes'); then
    warn "could not build $agy_settings defaults"
  elif ! jq -e --argjson defaults "$agy_defaults" \
    '. == (. + $defaults)' "$agy_settings" >/dev/null 2>&1; then
    mkdir -p "$(dirname "$agy_settings")"
    agy_settings_in=/dev/null
    [ -f "$agy_settings" ] && agy_settings_in=$agy_settings
    if agy_settings_new=$(mktemp "$agy_settings.XXXXXX") \
      && jq -s --argjson defaults "$agy_defaults" \
        '(.[0] // {}) + $defaults' "$agy_settings_in" >"$agy_settings_new" \
      && chmod 600 "$agy_settings_new" \
      && mv "$agy_settings_new" "$agy_settings"; then
      echo "agy: updated $agy_settings ($(jq -r 'keys_unsorted | join(", ")' <<<"$agy_defaults"))"
    else
      rm -f "${agy_settings_new:-}"
      warn "could not update $agy_settings"
    fi
  fi

  # Until 2026-12-28 this script merged command(git push/add/commit) into
  # permissions.allow; Auto mode runs git add/commit in the sandbox, and
  # command(git push) prefix-matched --force/--delete and skipped Auto's review.
  # Delete this block after 2027-02-28: every machine has run it by then, and
  # from then on those rules would be somebody's own choice.
  agy_drop_allow='["command(git push)","command(git add)","command(git commit)"]'
  if [ -f "$agy_settings" ] && jq -e --argjson drop "$agy_drop_allow" \
    '(.permissions.allow | type == "array") and ((.permissions.allow - $drop) != .permissions.allow)' \
    "$agy_settings" >/dev/null 2>&1; then
    if agy_settings_new=$(mktemp "$agy_settings.XXXXXX") \
      && jq --argjson drop "$agy_drop_allow" \
        '.permissions.allow -= $drop
         | if .permissions.allow == [] then del(.permissions.allow) else . end
         | if .permissions == {} then del(.permissions) else . end' \
        "$agy_settings" >"$agy_settings_new" \
      && chmod 600 "$agy_settings_new" \
      && mv "$agy_settings_new" "$agy_settings"; then
      echo "agy: removed stale git rules from $agy_settings (permissions.allow)"
    else
      rm -f "${agy_settings_new:-}"
      warn "could not remove stale git rules from $agy_settings"
    fi
  fi
fi
