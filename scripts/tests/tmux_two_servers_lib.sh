# shellcheck shell=bash
# tmux_two_servers_lib.sh -- what the tests that look at a tmux client from the
# outside share, sourced by each in place of lib.sh, which it sources: two
# throwaway tmux servers, stopped at exit, so no live session is touched.
#
#   outer server: stands in for the terminal; its one pane runs a client of
#   inner server: has the lines under test
#
#   # shellcheck source=scripts/tests/tmux_two_servers_lib.sh
#   . "$(dirname "$0")/tmux_two_servers_lib.sh"
#
#   WORK                       scratch and HOME, kept when a check failed
#   SOCKDIR                    the directory of the sockets, outer and inner
#   TMUX_BIN                   the tmux of both
#   outer <tmux arguments...>  tmux, on the outer server
#   inner <tmux arguments...>  tmux, on the inner server

command -v tmux >/dev/null || {
  echo "${0##*/}: tmux not on PATH" >&2
  exit 1
}

# shellcheck source=scripts/tests/lib.sh
. "${BASH_SOURCE[0]%/*}/lib.sh"
WORK=$(mktemp -d) || exit 1
SOCKDIR=$(socket_dir twoservers) || exit 1
TMUX_BIN=$(command -v tmux)

# Both servers get an empty environment: no TMUX to refuse the nesting, and
# nothing of the machine's own config.
clean() { env -i HOME="$WORK" PATH=/usr/bin:/bin SHELL=/bin/sh TERM=xterm-256color "$@"; }
outer() { clean "$TMUX_BIN" -S "$SOCKDIR/outer" "$@"; }
inner() { clean "$TMUX_BIN" -S "$SOCKDIR/inner" "$@"; }

cleanup() {
  inner kill-server 2>/dev/null
  outer kill-server 2>/dev/null
  rm -rf "$SOCKDIR"
  drop_work
}
trap cleanup EXIT
