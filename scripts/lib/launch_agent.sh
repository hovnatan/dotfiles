# shellcheck shell=bash
#
#   . "$(dirname "$0")/lib/launch_agent.sh"
#   load_agent com.hovnatan.periodic || warn "..."

# load_agent <label>: link home/Library/LaunchAgents/<label>.plist into place and
# (re)load it, which picks up an edited plist. bootout returns before the old process has
# exited, and a bootstrap until then fails with "5: Input/output error",
# leaving the agent unloaded.
load_agent() {
  local agent
  agent="gui/$(id -u)/$1"
  mkdir -p ~/Library/LaunchAgents
  ln -sf ~/.dotfiles/home/Library/LaunchAgents/"$1".plist ~/Library/LaunchAgents/
  if launchctl print "$agent" >/dev/null 2>&1; then
    launchctl bootout "$agent"
    for _ in $(seq 100); do
      launchctl print "$agent" >/dev/null 2>&1 || break
      sleep 0.1
    done
  fi
  launchctl bootstrap "${agent%/*}" ~/Library/LaunchAgents/"$1".plist
}
