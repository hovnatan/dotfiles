#!/usr/bin/env bash
#
# terminal_colors_test.sh -- scripts/terminal_colors.sh on a pty whose other
# end plays the terminal: it waits for the script's questions and writes back
# the answers a case names. Then what the script is for, end to end: a real
# interactive fish on such a pty, with the repo's prompt, and the colours of
# the block it draws behind the machine's name.
#
# Exit 0 = all passed; on failure the work dir is kept and printed.

set -uo pipefail

for cmd in python3 fish; do
  command -v "$cmd" >/dev/null || {
    echo "${0##*/}: $cmd not on PATH (nix/packages.nix)" >&2
    exit 1
  }
done

# shellcheck source=scripts/tests/lib.sh
. "$(dirname "$0")/lib.sh"
WORK=$(mktemp -d)
trap drop_work EXIT

# as_terminal <answer, python bytes literal>: run the script with a pty as its
# terminal, under $RUN_WITH when that names a shell; prints
# "<exit status> <seconds, one decimal> <its output>".
as_terminal() {
  python3 - "$1" ${RUN_WITH:+"$RUN_WITH"} "$REPO/scripts/terminal_colors.sh" <<'PY'
import ast, os, pty, select, sys, time

answer, command = ast.literal_eval(sys.argv[1]), sys.argv[2:]
out_r, out_w = os.pipe()
began = time.time()
pid, fd = pty.fork()
if pid == 0:
    os.dup2(out_w, 1)
    os.execv(command[0], command)
os.close(out_w)
asked = b""
while b"\033[c" not in asked:
    if not select.select([fd], [], [], 5)[0]:
        sys.exit("the script asked nothing in 5 s: %r" % asked)
    asked += os.read(fd, 1000)
if asked != b"\033]11;?\033\\\033]10;?\033\\\033[c":
    sys.exit("the script asked %r" % asked)
os.write(fd, answer)
status = os.waitstatus_to_exitcode(os.waitpid(pid, 0)[1])
print(status, "%.1f" % (time.time() - began), os.read(out_r, 1000).decode().strip())
PY
}

# check <what> <answer> <want: exit status and output> [<seconds at most>]
check() {
  local got status seconds out
  got=$(as_terminal "$2" 2>&1)
  read -r status seconds out <<<"$got"
  if [ "$status $out" = "$3 " ] || [ "$status $out" = "$3" ]; then
    if [ -n "${4:-}" ] && ! python3 -c "import sys; sys.exit(not float('$seconds') <= $4)"; then
      fail "$1: took $seconds s, over $4"
    else
      pass "$1 ($seconds s)"
    fi
  else
    fail "$1: got '$got', wanted '$3'"
  fi
}

da1='\033[?62;22c'
check "four-digit parts, ST: both colours, eight bits each" \
  "b'\033]11;rgb:0e0e/1111/1717\033\\\\\033]10;rgb:e7e7/eded/f3f3\033\\\\$da1'" "0 0e1117 e7edf3" 0.5
check "two-digit parts, BEL, rgba" \
  "b'\033]11;rgba:fb/f1/c7/ff\a\033]10;rgb:3c/38/36\a$da1'" "0 fbf1c7 3c3836" 0.5
check "one-digit parts scale to the full range" \
  "b'\033]11;rgb:f/0/8\033\\\\\033]10;rgb:0/f/0\033\\\\$da1'" "0 ff0088 00ff00" 0.5
check "a terminal that keeps its colours to itself: exit 1, and no wait" \
  "b'$da1'" "1" 0.5
check "only the background told: exit 1" \
  "b'\033]11;rgb:0e0e/1111/1717\033\\\\$da1'" "1" 0.5
check "a terminal that answers nothing: exit 1 after a second" \
  "b''" "1" 1.5

# Where `env bash` finds macOS's own, the script must still read its answers:
# one left unread is typed into the shell's next command line.
if [ "$(uname)" = Darwin ]; then
  RUN_WITH=/bin/bash check "under macOS's own bash, 3.2: both colours" \
    "b'\033]11;rgb:0e0e/1111/1717\033\\\\\033]10;rgb:e7e7/eded/f3f3\033\\\\$da1'" "0 0e1117 e7edf3" 0.5
fi

out=$("$REPO/scripts/terminal_colors.sh" </dev/null 2>/dev/null)
rc=$?
if (: </dev/tty) 2>/dev/null; then
  log "skip  no-terminal case: this run has a terminal"
else
  [ "$rc" -eq 1 ] && [ -z "$out" ] && pass "with no terminal: exit 1, nothing printed" \
    || fail "with no terminal: exit $rc, output '$out'"
fi

# --- the prompt ------------------------------------------------------------------

H="$WORK/home"
mkdir -p "$H/.config/fish/functions" "$H/.config/dotfiles"
ln -s "$REPO" "$H/.dotfiles"
for f in fish_prompt blend_color machine_name; do
  ln -s "$REPO/home/.config/fish/functions/$f.fish" "$H/.config/fish/functions/"
done
echo box >"$H/.config/dotfiles/machine-name"

# prompt_on [<background rrggbb> <foreground rrggbb>]: start fish on a pty that
# answers as a terminal of those colours does, or as one that tells none;
# prints how the machine's name was drawn at each prompt, e.g.
# "38;2;231;237;243;48;2;57;61;67" or "plain", and "asked <n>", the times the
# foreground was asked for (fish itself asks only for the background).
prompt_on() {
  python3 - "$H" "$@" <<'PY'
import fcntl, os, pty, re, select, struct, sys, termios, time

home, colours = sys.argv[1], sys.argv[2:]
pid, fd = pty.fork()
if pid == 0:
    os.chdir(home)
    os.execvpe("fish", ["fish", "-i"], {"HOME": home, "PATH": os.environ["PATH"], "TERM": "xterm-256color"})
# Without a size fish redraws its prompt for ever.
fcntl.ioctl(fd, termios.TIOCSWINSZ, struct.pack("HHHH", 40, 120, 0, 0))


def answer(number, colour):
    parts = "/".join(colour[i : i + 2] * 2 for i in (0, 2, 4))
    return ("\033]%d;rgb:%s\033\\" % (number, parts)).encode()


answers = [(rb"\033\[0?c", b"\033[?62;22c"), (rb"\033\[6n", b"\033[1;1R")]
if colours:
    answers += [(rb"\033\]11;\?\033\\", answer(11, colours[0])), (rb"\033\]10;\?\033\\", answer(10, colours[1]))]
seen = pending = b""
quiet_since = time.time()
while time.time() - quiet_since < 1.5:
    if not select.select([fd], [], [], 0.1)[0]:
        continue
    data = os.read(fd, 4096)
    quiet_since = time.time()
    seen += data
    pending += data
    # In the order asked: the answer to DA1 is what ends a reader's wait.
    while asked := sorted((m.start(), m.end(), reply) for pattern, reply in answers if (m := re.search(pattern, pending))):
        os.write(fd, asked[0][2])
        pending = pending[asked[0][1] :]
os.write(fd, b"exit\r")
drawn = re.findall(rb"(?:\033\[([0-9;]*)m)? box ", seen)
print(*sorted({d.decode() or "plain" for d in drawn}), "asked", len(re.findall(rb"\033\]10;\?", seen)))
PY
}

got=$(prompt_on 0e1117 e7edf3)
[ "$got" = "38;2;231;237;243;48;2;57;61;67 asked 1" ] \
  && pass "a dark terminal: the name in its foreground, on its background a fifth of the way there, asked once" \
  || fail "a dark terminal: the prompt drew '$got'"
got=$(prompt_on ffffff 20232a)
[ "$got" = "38;2;32;35;42;48;2;210;211;212 asked 1" ] \
  && pass "a light terminal: the same rule, its own colours" \
  || fail "a light terminal: the prompt drew '$got'"
got=$(prompt_on)
[ "$got" = "plain asked 0" ] \
  && pass "a terminal that tells no colours: the name in plain text, and nothing asked of it" \
  || fail "a terminal that tells no colours: the prompt drew '$got'"

finish
