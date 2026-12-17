#!/usr/bin/env bash
#
# nvim_plugins_test.sh -- scripts/nvim_plugins.lua, which dotup runs to put
# nvim's plugins at the commits in nvim-pack-lock.json: two local git repos as
# the plugins, in a throwaway HOME, no network:
#
#   nothing installed        both installed at their pins
#   at the pins              says so; the sources are not asked (moved away)
#   a pin moved on, or back  that plugin follows, and the event log has it
#   a source gone            exit 1 naming the plugin and its pin
#   a new plugin, no source  exit 1, and the lockfile still has it
#   dropped from the lock    exit 1 naming it, the lockfile not rewritten
#   the new commit is broken exit 1 with nvim's error
#
# Needs nvim 0.13, git and jq (nix/flake.nix).
set -u

# shellcheck source=scripts/tests/lib.sh
. "$(dirname "$0")/lib.sh"
. "$REPO/scripts/lib/event_log.sh"
event_log_start nvim_plugins_test

for tool in nvim git jq; do
  command -v "$tool" >/dev/null || {
    log "FAIL $tool is not on PATH (it comes from nix/flake.nix: run dotup)"
    exit 1
  }
done

WORK=$(mktemp -d)
trap drop_work EXIT
export HOME="$WORK/home" GIT_CONFIG_GLOBAL="$WORK/gitconfig"
export XDG_CONFIG_HOME="$HOME/.config" XDG_DATA_HOME="$HOME/data"
export XDG_STATE_HOME="$HOME/state" XDG_CACHE_HOME="$HOME/cache"
mkdir -p "$XDG_CONFIG_HOME/nvim" "$WORK/src"
git config --global user.name t
git config --global user.email t@example.com
git config --global init.defaultBranch main
LOCK="$XDG_CONFIG_HOME/nvim/nvim-pack-lock.json"
INSTALLED="$XDG_DATA_HOME/nvim/site/pack/core/opt"

# release <plugin> <lua>: a commit of it whose plugin/ file is that; its hash.
release() {
  local dir="$WORK/src/$1"
  [ -d "$dir" ] || git init -q "$dir"
  mkdir -p "$dir/plugin"
  echo "$2" >"$dir/plugin/$1.lua"
  git -C "$dir" add . && git -C "$dir" commit -qm "$2" && git -C "$dir" rev-parse HEAD
}

# pin <plugin>=<hash>...: the lockfile with these, and a config that loads them.
pin() {
  local p json='{"plugins":{}}'
  echo 'vim.pack.add({' >"$XDG_CONFIG_HOME/nvim/init.lua"
  for p in "$@"; do
    json=$(jq --arg n "${p%%=*}" --arg r "${p#*=}" --arg s "file://$WORK/src/${p%%=*}" \
      '.plugins[$n] = {rev: $r, src: $s}' <<<"$json")
    echo "  'file://$WORK/src/${p%%=*}'," >>"$XDG_CONFIG_HOME/nvim/init.lua"
  done
  echo '}, { confirm = false })' >>"$XDG_CONFIG_HOME/nvim/init.lua"
  echo "$json" >"$LOCK"
  cp "$LOCK" "$WORK/lock"
}

apply() {
  nvim -l "$REPO/scripts/nvim_plugins.lua" >"$WORK/out" 2>&1 </dev/null
  status=$?
}
# check <what> <status> <text in the output>
check() {
  if [ "$status" -eq "$2" ] && grep -qF -- "$3" "$WORK/out"; then pass "$1"; else
    fail "$1: exit $status, wanted $2 and '$3' in: $(cat "$WORK/out")"
  fi
}
at() {
  if [ "$(git -C "$INSTALLED/$1" rev-parse HEAD)" = "$2" ]; then pass "  $1 at ${2:0:8}"; else
    fail "  $1 is not at ${2:0:8}"
  fi
}
lock_kept() {
  if cmp -s "$LOCK" "$WORK/lock"; then
    pass "  the lockfile is as it was"
  else fail "  the lockfile was rewritten: $(cat "$LOCK")"; fi
}

one1=$(release one 'vim.g.one = 1')
one2=$(release one 'vim.g.one = 2')
two1=$(release two 'vim.g.two = 1')

pin "one=$one1" "two=$two1"
apply
check "missing plugins are installed" 0 "one: not installed, now at ${one1:0:8}"
at one "$one1"
at two "$two1"
lock_kept

mv "$WORK/src" "$WORK/away"
apply
check "at the pins: nothing to do, no source asked" 0 "already applied: 2 plugins"
mv "$WORK/away" "$WORK/src"

pin "one=$one2" "two=$two1"
apply
check "a pin moved on is followed" 0 "one: at ${one1:0:8}, now at ${one2:0:8}"
at one "$one2"
lock_kept
if grep -q "one: at ${one1:0:8}, now at ${one2:0:8}" "$HOME"/.dotfiles/.logs/*_nvim_plugins/events.log; then
  pass "  the event log has it"
else fail "  the event log lacks it"; fi

pin "one=$one1" "two=$two1"
apply
check "a pin moved back is followed" 0 "one: at ${one2:0:8}, now at ${one1:0:8}"
at one "$one1"

one3=$(release one 'vim.g.one = 3')
pin "one=$one3" "two=$two1"
mv "$WORK/src/one" "$WORK/one_away"
apply
check "a source gone is an error" 1 "one is at ${one1:0:8}, its pin is ${one3:0:8}"
at one "$one1"
lock_kept
mv "$WORK/one_away" "$WORK/src/one"

three1=$(release three 'vim.g.three = 1')
pin "one=$one1" "two=$two1" "three=$three1"
mv "$WORK/src/three" "$WORK/three_away"
apply
check "a new plugin that cannot be fetched is an error" 1 "three is not installed, its pin is ${three1:0:8}"
lock_kept

pin "one=$one1"
apply
check "a plugin dropped from the lockfile is an error" 1 "not in the lockfile: two"
lock_kept

one4=$(release one 'error("broken release")')
pin "one=$one4" "two=$two1"
apply
check "a commit that breaks nvim's start is an error" 1 "broken release"

finish
