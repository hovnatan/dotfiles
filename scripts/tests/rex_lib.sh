# shellcheck shell=bash
# rex_lib.sh -- what the Rex tests share, sourced by each in place of lib.sh,
# which it sources: a Rex server of the test's own, on a socket of its own, with
# a throwaway HOME that holds the repo at ~/.dotfiles, so the logs land there
# and nothing of a live server is looked at.
#
#   # shellcheck source=scripts/tests/rex_lib.sh
#   . "$(dirname "$0")/rex_lib.sh"
#   need jq fzf                end the run unless they are on PATH (rex is
#                              checked here)
#   P=...                      the PATH of all that follows, when rex's own
#                              directory and the system's are not enough
#   own_cleanup() { ...; }     at exit, before the server stops, if defined
#   serve --restore=false --config "$WORK/init.lua"
#
#   WORK                       scratch, kept when a check failed
#   H                          the throwaway HOME, $WORK/home
#   SOCKDIR, EP                the sockets' directory; the server's endpoint
#   clean <command...>         run with HOME, PATH and TERM alone
#   rx <rex arguments...>      rex, on the test's server
#   serve <start arguments...> start the server and wait for it
#   await_server               wait for one started another way; a server that
#                              does not answer ends the run
#   says <what> <part> <text>  pass when the text holds the part

# shellcheck source=scripts/tests/lib.sh
. "${BASH_SOURCE[0]%/*}/lib.sh"

need() {
  local cmd
  for cmd in "$@"; do
    command -v "$cmd" >/dev/null || {
      echo "${0##*/}: $cmd not on PATH (rex: apt/Aptfile or the Brewfile; the rest: nix/packages.nix)" >&2
      exit 1
    }
  done
}
need rex

WORK=$(mktemp -d) || exit 1
H="$WORK/home"
# Unix socket paths are capped near 104 bytes, so not under $WORK.
SOCKDIR=$(mktemp -d /tmp/rextest.XXXXXX) || exit 1
EP="unix://$SOCKDIR/s.sock"
P="$(dirname "$(command -v rex)"):/usr/bin:/bin"

clean() { env -i HOME="$H" PATH="$P" TERM=xterm-256color "$@"; }
rx() { clean rex -S "$EP" --autostart=false "$@"; }

cleanup() {
  if declare -F own_cleanup >/dev/null; then own_cleanup; fi
  rx server stop >/dev/null 2>&1
  rm -rf "$SOCKDIR"
  drop_work
}
trap cleanup EXIT

mkdir -p "$H/.dotfiles" "$WORK/state"
for entry in "$REPO"/* "$REPO"/.[!.]*; do
  [ "${entry##*/}" = .logs ] || ln -s "$entry" "$H/.dotfiles/"
done

await_server() {
  until_ok 10 rx server status >/dev/null 2>&1 && return
  fail "no Rex server came up at $EP: $(cat "$WORK/serve.out" 2>/dev/null)"
  exit 1
}
says() {
  case $3 in
    *"$2"*) pass "$1" ;;
    *) fail "$1: '$3'" ;;
  esac
}
serve() {
  rx server start --state-dir "$WORK/state" "$@" >"$WORK/serve.out" 2>&1
  await_server
}
