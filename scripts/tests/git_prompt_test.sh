#!/usr/bin/env bash
#
# git_prompt_test.sh -- the git part of fish's prompt (home/.config/fish/
# conf.d/git_prompt.fish) in a fish pane on a tmux server of its own. A stub
# git holds `git status` until the test opens a gate, as a large repo would:
#
#   gate shut  -> "(main)" is drawn and the line takes typing
#   gate open  -> "(main *%>)" replaces it, the typed text still there
#   a command  -> the held git status is killed; `jobs` is empty, $last_pid is
#                 the user's own job, one `exit` closes the shell
#   a key that changes directory -> the other repo's branch
#
# Needs tmux, fish and git.
set -u

# shellcheck source=scripts/tests/lib.sh
. "$(dirname "$0")/lib.sh"
. "$REPO/scripts/lib/event_log.sh"
event_log_start git_prompt_test

WORK=$(mktemp -d)
SOCK="git_prompt_test_$$"
tm() { tmux -L "$SOCK" "$@"; }
trap 'touch "$WORK/gate"; tm kill-server 2>/dev/null; drop_work' EXIT
mkdir -p "$WORK/home/.dotfiles" "$WORK/bin" "$WORK/tmp"
echo gruvbox >"$WORK/home/.dotfiles/theme"
GIT=$(command -v git)

export GIT_CONFIG_GLOBAL="$WORK/gitconfig" GIT_CONFIG_NOSYSTEM=1
git config --global user.name test
git config --global user.email test@example.invalid
git config --global init.defaultBranch main
git init -q --bare "$WORK/origin"
git init -q "$WORK/busy"
(
  cd "$WORK/busy" || exit 1
  echo one >tracked
  git add tracked
  git commit -qm one
  git remote add origin "$WORK/origin"
  git push -qu origin main
  git commit -qm two --allow-empty
  echo two >tracked
  touch untracked
) || exit 1
git init -q -b other "$WORK/clean"
git -C "$WORK/clean" commit -qm one --allow-empty

cat >"$WORK/bin/git" <<STUB
#!/bin/sh
case " \$* " in
  *" status "*)
    echo \$\$ >>"$WORK/status_pids"
    while [ ! -e "$WORK/gate" ]; do sleep 0.05; done ;;
esac
exec "$GIT" "\$@"
STUB
chmod +x "$WORK/bin/git"

init="set -p fish_function_path $REPO/home/.config/fish/functions
source $REPO/home/.config/fish/conf.d/git_prompt.fish
function other_repo; cd $WORK/clean; commandline -f repaint; end
bind ctrl-t other_repo
cd $WORK/busy"
HOME="$WORK/home" TMPDIR="$WORK/tmp" PATH="$WORK/bin:$PATH" \
  tm -f /dev/null new-session -d -s t -x 200 -y 40 fish --no-config -C "$init"

screen() { tm capture-pane -p -t t; }
# <git part> <command line>: the last prompt has exactly these
prompt_is() {
  local lines
  lines=$(screen | grep -v '^$' | tail -2)
  [[ "$(head -1 <<<"$lines")" =~ (busy|clean)\ +"$1"(\ |$) ]] && [ "$(tail -1 <<<"$lines")" = "$2" ]
}
shows() { screen | grep -qF -- "$1"; }
status_held() { [ -s "$WORK/status_pids" ]; }
statuses_gone() { ! ps -p "$(paste -sd, "$WORK/status_pids")" >/dev/null; }
# <what> <command...>: each step needs the one before, so a failure ends the run
expect() {
  local what=$1
  shift
  until_ok 5 "$@" && pass "$what" && return
  fail "$what; pane: $(screen | grep -v '^$')"
  finish
}
type_line() { tm send-keys -t t -l "$1" && tm send-keys -t t Enter; }

expect "git status is held by the gate" status_held
expect "the branch alone while git status runs" prompt_is "(main)" ">"
tm send-keys -t t -l "echo typed"
expect "the line takes typing meanwhile" prompt_is "(main)" "> echo typed"
touch "$WORK/gate"
expect "the markers follow, the typed text kept" prompt_is "(main *%>)" "> echo typed"

rm "$WORK/gate" "$WORK/status_pids"
type_line ""
expect "a new prompt starts a new git status" status_held
type_line "command sleep 98 & set -g mine \$last_pid"
expect "the next prompt" prompt_is "(main)" ">"
type_line "test \$last_pid = \$mine; and echo last_pid_(echo kept)"
expect "\$last_pid is the user's own job" shows last_pid_kept
type_line "kill \$mine; wait; jobs; echo jobs_(jobs | count)"
expect "jobs lists nothing of the prompt's" shows jobs_0

rm "$WORK/status_pids"
type_line ""
expect "git status is held again" status_held
tm send-keys -t t C-t
expect "a key that changes directory: the other branch" prompt_is "(other)" ">"
type_line "exit"
tmux_gone() { ! tm has-session 2>/dev/null; }
expect "one exit closes the shell" tmux_gone
expect "no git status outlives it" statuses_gone
[ -z "$(ls -A "$WORK/tmp")" ] && pass "no temporary file left" || fail "left in TMPDIR: $(ls -A "$WORK/tmp")"

finish
