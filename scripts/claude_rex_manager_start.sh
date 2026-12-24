#!/usr/bin/env bash
# claude-rex.service's ExecStart: see that the Rex session "Manager" is up on
# the personal Rex server, with claude running in it. The Rex counterpart of
# claude_manager_start.sh, with one difference that shapes it: Rex brings its
# sessions back itself when its server starts, and resumes a Claude Code in
# the conversation it had (Rex's SessionStart hook in
# home/.claude/settings.json reports it). So after a boot the session is
# usually there already, and this fills in what Rex could not bring back.
#
#   window "claude", and window "remote-control" on a machine that names a
#   folder for it:
#     no such window (or no session)   -> opened, the command typed
#     there, running something         -> nothing: claude is up, resumed by
#                                         Rex or never gone, or the terminal
#                                         is in other use
#     there, at its own shell          -> the command typed: claude quit, or
#                                         Rex had nothing to resume (a
#                                         conversation with no message yet;
#                                         `claude remote-control`, which has
#                                         none)
#
#   claude            claude -n <machine>/manager --dangerously-skip-permissions
#                     a new conversation; an earlier one stays on disk
#   remote-control    claude remote-control --spawn=same-dir --name <machine>/remote-control
#
# A window that was there is looked at only once the server has been up
# $settle seconds. Before that a restore may be under way, and either look
# would be wrong: Rex starts a resumed program through the terminal's shell,
# which is in front while its startup files run, and a resume that fails (no
# such conversation) is in front for a second before it leaves the shell.
#
# Typed, not exec'd: claude quitting leaves the shell, and the session with it.
# The rest of a session's setup (Remote Control, the agent view off) is
# home/.claude/settings.json.
set -euo pipefail

session=Manager
dir="$HOME/.dotfiles/claude_rex_session"
settle=${CLAUDE_REX_SETTLE:-30}
# A per-machine file (GLOSSARY.md), one line, an absolute path: the folder this
# machine's Remote Control server runs from. No file, no window; a file naming
# no folder stops the start below, before anything opens, so fixing it and
# starting again works.
rc_file="$HOME/.config/claude-rex/remote-control-dir"

# shellcheck source=scripts/lib/event_log.sh
. "${0%/*}/lib/event_log.sh"
# --no-prune: the manager's start must not fail with a prune; the day's falls to
# the next script that starts a log with one.
event_log_start claude_rex_manager_start --no-prune

# On macOS a terminal's own program is login, never its shell, so the look
# below would take every prompt for a running program.
[ "$(uname)" = Linux ] || die "Linux only: it is claude-rex.service's start"
for tool in rex jq; do
  command -v "$tool" >/dev/null || die "$tool is not on PATH ($PATH)"
done
# Never a server of the rex command's own making: one outside rex.service is
# not started at boot, and its terminals have no cgroups (reap-blocks.sh).
rex=(rex --autostart=false)
status=$("${rex[@]}" server status --json 2>/dev/null) \
  || die "no Rex server answers; the personal one comes from its unit: rex server install"
server=$(jq -r .pid <<<"$status")

rc_dir=""
if [ -e "$rc_file" ]; then
  rc_dir=$(<"$rc_file")
  [[ "$rc_dir" == /* ]] && [ -d "$rc_dir" ] \
    || die "$rc_file holds '$rc_dir', not the absolute path of a folder; fix or remove it, then start again"
fi

# The first half of each claude's name here ("mbp/manager"). Asked before
# anything opens, like the folder above; machine_name.sh has said why on stderr.
machine=$("${0%/*}/machine_name.sh") \
  || die "scripts/machine_name.sh could not name this machine; see its message, then start again"

# In any case, as Rex finds a session by name: a second "manager" beside
# "Manager" would leave both out of reach by name. Not `rex session inspect`,
# whose exit code is the same for no such session and for two of them.
has_session=$("${rex[@]}" ls --json \
  | jq -r --arg label "${session,,}" 'first(.sessions[].label | select(ascii_downcase == $label)) // empty')

# block_of <label>: the terminal of the manager's window of that label; empty
# when the session has no such window.
block_of() {
  "${rex[@]}" window ls -s "$session" --json \
    | jq -r --arg label "$1" 'first(.windows[] | select(.label == $label) | .focused_block_id) // empty'
}
type_into() {
  "${rex[@]}" send -b "$1" -- "$2"
  "${rex[@]}" send-key -b "$1" enter
}
wait_settled() {
  local age
  age=$(ps -o etimes= -p "$server" | tr -d ' ') || die "the Rex server, pid $server, is gone"
  [ "$age" -lt "$settle" ] || return 0
  log "the server is $age s old; looking at window $1 once it is $settle"
  sleep $((settle - age))
}

# see_to <label> <folder> <command>: the table above, for one window
see_to() {
  local label=$1 folder=$2 command=$3 block="" process
  [ -z "$has_session" ] || block=$(block_of "$label")
  if [ -z "$block" ]; then
    if [ -z "$has_session" ]; then
      "${rex[@]}" new "$session" --cwd "$folder" --window "$label" >/dev/null
      has_session=1
    else
      "${rex[@]}" window new "$label" -s "$session" --cwd "$folder" --focus=false >/dev/null
    fi
    block=$(block_of "$label")
    [ -n "$block" ] || die "window $label of session $session was opened and is not listed"
    # At once, before the shell has drawn a prompt: the terminal holds the keys.
    type_into "$block" "$command"
    log "window $label opened in $folder, typed: $command"
    return
  fi
  wait_settled "$label"
  process=$("${rex[@]}" block call -b "$block" process)
  # By pid, not by name: `bash script.sh` in front is not the terminal's shell.
  if jq -e '.child.pid != null and .foreground.pid == .child.pid' <<<"$process" >/dev/null; then
    type_into "$block" "$command"
    log "window $label is at its shell, typed: $command"
  else
    log "window $label runs $(jq -r .foreground.name <<<"$process"); leaving it"
  fi
}

see_to claude "$dir" "claude -n $machine/manager --dangerously-skip-permissions"
[ -z "$rc_dir" ] || see_to remote-control "$rc_dir" "claude remote-control --spawn=same-dir --name $machine/remote-control"
