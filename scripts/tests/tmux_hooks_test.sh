#!/usr/bin/env bash
#
# tmux_hooks_test.sh -- end-to-end checks for the tmux hooks' log: the hook
# lines of home/.config/tmux/hooks.conf and the scripts they run, in a throwaway tmux
# server and HOME, with a client in a pty that reports focus as a terminal
# does. Needs tmux (3.6 or later, for the focus hooks), python3 and fzf;
# does. Needs tmux (3.6 or later, for the focus hooks) and python3. The
# window rules are tmux_bar_test.sh's, tmux_keys_test.sh's and
# tmux_bells_test.sh's, the Mac's reap tmux_reap_macos_test.sh's; the setup
# all share is tmux_hooks_lib.sh.
#
#   sessions   a: sleep           b: a stand-in "claude" (a copy of bash,
#                                    idle on a FIFO; the name and the
#                                    foreground are all
#                                    focus-out-unattached.sh looks at)
#              c: the same stand-in, suspended under a shell
#
#   client attaches to a                  -> attached ... session=a
#   a bystander client attaches to b, and reports nothing
#   reports focus in, out, in             -> focus-in, focus-out, focus-in,
#                                            each naming this client's tty,
#                                            not the bystander's (the format
#                                            client_tty named whichever
#                                            client tmux had last, so every
#                                            line of two tabs read the same)
#   switch-client to b                    -> session-changed ... session=b
#   client dies                           -> detached ... session=b
#                                            synthetic focus-out to %N (b)
#
#
# Exit 0 = all passed; on failure the work dir is kept and printed.

# shellcheck source=scripts/tests/tmux_hooks_lib.sh
. "$(dirname "$0")/tmux_hooks_lib.sh"

# bash, not sleep: Ubuntu 26.04's sleep is uutils' multi-call binary, which
# refuses to run under another name (a copy: "coreutils: unknown program
# 'claude'"). The FIFO has no writer, so read just waits.
cp "$COPY_BASH" "$WORK/claude"
mkfifo "$WORK/never"
grep -E '^set-hook -g (client-(attached|detached|session-changed|focus-in|focus-out)|pane-title-changed)' \
  "$REPO/home/.config/tmux/hooks.conf" >"$WORK/hooks.conf"
grep -E '^set-option -g @claude_pane ' "$REPO/home/.config/tmux/keys.conf" >"$WORK/claude_pane.conf"
t -f /dev/null new-session -d -s a 'sleep 300'
t new-session -d -s b "$WORK/claude -c 'read -r -t 300 <>$WORK/never'"
t source-file "$WORK/claude_pane.conf"
# c: a claude suspended under its shell, which a focus-out must not reach.
t new-session -d -s c "$COPY_BASH --norc --noprofile -i"
pane_runs() { [ "$(t display-message -p -t "=$1:" '#{E:@claude_pane}')" = "$2" ]; }
t send-keys -t =c: "$WORK/claude -c 'read -r -t 300 <>$WORK/never'" Enter
until_ok 5 pane_runs c 1 || fail "the claude of session c never came to the foreground"
t send-keys -t =c: C-z
until_ok 5 pane_runs c 0 || fail "the claude of session c was not suspended"
t set -g focus-events on
if t source-file "$WORK/hooks.conf" 2>"$WORK/out"; then
  pass "$("$TMUX_BIN" -V) takes the $(wc -l <"$WORK/hooks.conf" | tr -d ' ') hook lines of hooks.conf"
else
  fail "hook lines refused: $(cat "$WORK/out")"
fi

# --- the clients ------------------------------------------------------------------

# The client under test, on a: a terminal (pty_client.py) that is sent each
# line written to its fifo as the bytes the line spells.
mkfifo "$WORK/akeys"
python3 "$PTY_CLIENT" "$TMUX_BIN" "$SOCK" "$H" a --keys "$WORK/akeys" &
client=$!

wait_for ' attached [^ ]+ session=a$' \
  && pass "attach is logged" || fail "no attach line: $(hooks_log)"
client_tty=$(t list-clients -t =a -F '#{client_tty}')
# A bystander on b that never reports focus, attached after the client under
# test: it is then the client tmux had last, which is the one a wrong format
# names. With a single client, or with the bystander first, every format
# names the right one.
python3 "$PTY_CLIENT" "$TMUX_BIN" "$SOCK" "$H" b &
bystander=$!
until_ok 5 attached t b || fail "the bystander never attached to b"
bystander_tty=$(t list-clients -t =b -F '#{client_tty}')

# Focus in, out, in, a second apart, as a terminal with focus reporting on
# sends them.
for report in '\x1b[I' '\x1b[O' '\x1b[I'; do
  printf '%s\n' "$report" >"$WORK/akeys"
  sleep 1
done
focus=$(hooks_log | sed -n -E 's/.* (focus-(in|out)) [^ ]+ session=a$/\1/p' | tr '\n' ' ')
case "$focus" in
  *"focus-in focus-out focus-in ") pass "focus in, out, in are logged in order ($focus)" ;;
  *) fail "focus lines: '$focus'" ;;
esac
wrong=$(hooks_log | grep -E 'Z focus-(in|out) ' | grep -c -v -F " $client_tty session=a")
[ "$wrong" = 0 ] && [ "$client_tty" != "$bystander_tty" ] \
  && pass "each names the client that reported it ($client_tty, not the bystander $bystander_tty)" \
  || fail "$wrong focus line(s) name another client than $client_tty: $(hooks_log | grep -E 'Z focus-(in|out) ')"

# --- session switch, detach ---------------------------------------------------------

t switch-client -c "$client_tty" -t b
wait_for " session-changed $client_tty session=b\$" \
  && pass "a session switch is logged, naming the client" || fail "no session-changed line: $(hooks_log)"

# wait: without it bash prints the killed job, heredoc and all.
kill "$client"
wait "$client" 2>/dev/null
client=
wait_for " detached $client_tty session=b\$" && pass "the detach is logged, naming the client" || fail "no detached line: $(hooks_log)"
# b keeps its bystander until now: only with it gone is the claude pane
# without a client.
kill "$bystander"
wait "$bystander" 2>/dev/null
bystander=
wait_for ' synthetic focus-out to %[0-9]+ \(b\): no client attached$' \
  && pass "the focus-out sent to the clientless claude pane, and not to a suspended claude's, is logged" \
  || fail "no synthetic focus-out line for b alone: $(hooks_log)"

t set -gu @claude_pane
if out=$("$REPO/home/.config/tmux/focus-out-unattached.sh" "$SOCK" 2>&1); then
  fail "the sweep on a server without @claude_pane did not fail: $out"
else
  case "$out" in
    *"@claude_pane is not set"*) pass "the sweep on a server without @claude_pane fails and says so" ;;
    *) fail "the sweep on a server without @claude_pane failed with: $out" ;;
  esac
fi
t source-file "$WORK/claude_pane.conf"

log_stamped

finish
