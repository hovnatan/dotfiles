#!/usr/bin/env bash
#
# appearance_test.sh -- end-to-end checks for scripts/appearance.sh, which
# points the colours of Claude Code, Ghostty, yazi, agy and zathura. Runs the
# script for real in a throwaway HOME; zathura and the session bus are stood
# in for, so no window opens and the machine's own links stay as they are.
# Needs python3 and a tmux with theme hooks (3.6 or later); about 15 s.
#
#   throwaway HOME
#     .dotfiles/theme                             gruvbox, but for one check
#     .claude/themes/variants/                    a copy of the repo's
#     .config/{ghostty,yazi}/theme-*              copies of the repo's
#     .gemini/antigravity-cli/themes/variants/    a copy of the repo's
#     .config/zathura/{gruvbox,flexoki,plain}-*   copies of the repo's
#     .cache/bus                                  a socket nobody answers on
#     bin/zathura                                 only has to exist
#     bin/dbus-send                               lib.sh's dbus_send_stub
#
#   links        light, dark, light again; a second run changes nothing; the
#                theme file a link moves to gets a new modification time
#   theme        flexoki in the theme file moves all six links; a name that is
#                no theme fails and moves none, as an empty file does; the name
#                may end without a newline
#   arguments    an unknown one fails; none, on Linux, keeps the appearance the
#                links are at, dark where there are none, and fails on a link
#                that is neither
#   in the way   a file where the last link goes fails, is left alone, and no
#                other link has moved
#   no zathura   links only
#   windows      no bus fails; one that comes up a second into the run is
#                waited for, and each window gets each `set` line of the
#                theme, in order
#   plain        a window noted as plain (recolouring off, by
#                scripts/zathura_recolor.sh) gets the theme's plain settings
#                after the theme's, in light and in dark
#   refused      a window answering false fails the run
#   theme file   a line that is not a `set` fails the run
#   tmux         the theme lines of home/.config/tmux/{colors-gruvbox,theme,status}.conf (six hooks, the
#                dim colours and bar styles, the bar's default, four reload
#                lines, the `theme` option), in a throwaway server: a client in
#                a pty reports its theme as a terminal does (CSI ? 997 ; 2 n = light, ; 1 n =
#                dark), the links, the inactive panes' background (window-style)
#                and the bar's colours (status-style, and what the client is
#                sent to draw) follow; a reload from that client's keys sets
#                both styles again
#   stale report a client reports the old theme and then the new one, as a
#                terminal does at a switch (three reports each, old first),
#                and the old one's run is slow: the links end on the new
#                theme, as a run that finishes last must not undo a later report
#
# Exit 0 = all passed; on failure the work dir is kept and printed.

set -uo pipefail

for cmd in python3 tmux; do
  command -v "$cmd" >/dev/null || {
    echo "appearance_test.sh: $cmd not on PATH" >&2
    exit 1
  }
done

# shellcheck source=scripts/tests/lib.sh
. "$(dirname "$0")/lib.sh"
SCRIPT="$REPO/scripts/appearance.sh"
WORK=$(mktemp -d)
H="$WORK/home"
# Unix socket paths are capped near 104 bytes, so not under $WORK.
SOCKDIR=$(mktemp -d /tmp/apptest.XXXXXX)
TMUX_BIN=$(command -v tmux)

cleanup() {
  [ -n "${listener:-}" ] && kill "$listener" 2>/dev/null
  "$TMUX_BIN" -S "$SOCKDIR/tmux" kill-server 2>/dev/null
  rm -rf "$SOCKDIR"
  drop_work
}
trap cleanup EXIT

# --- the throwaway HOME -------------------------------------------------------

mkdir -p "$H/.dotfiles" "$H/bin"
theme_home "$H"
echo gruvbox >"$H/.dotfiles/theme"

dbus_send_stub "$H/bin"

# Run the script in the throwaway HOME. PATH is the system's plus bin/, so
# the machine's own zathura and dbus-send are out of reach; $1 says whether
# bin/ is on it at all.
run() {
  local with_zathura=$1
  shift
  local path=/usr/bin:/bin
  [ "$with_zathura" = zathura ] && path="$H/bin:$path"
  env -i HOME="$H" PATH="$path" XDG_RUNTIME_DIR="$SOCKDIR" CALLS="$WORK/calls" ANSWER="${ANSWER:-true}" \
    SECOND="${SECOND:-22}" \
    "$SCRIPT" "$@" >"$WORK/out" 2>&1
}
points_at() { [ "$(readlink "$1")" = "$2" ]; }
# all_point_at <mode> [theme]
all_point_at() {
  local theme=${2:-gruvbox} agy=$H/.gemini/antigravity-cli/themes
  points_at "$H/.claude/themes/current.json" "variants/$theme-$1.json" && points_at "$H/.config/zathura/theme" "$theme-$1" \
    && points_at "$H/.config/ghostty/theme" "theme-$theme" && points_at "$H/.config/yazi/theme.toml" "theme-$theme.toml" \
    && points_at "$agy/light.json" "variants/$theme-light.json" && points_at "$agy/dark.json" "variants/$theme-dark.json"
}

# --- links --------------------------------------------------------------------

want_already=0
for mode in light dark light; do
  if run no-zathura "$mode" && all_point_at "$mode" && [ "$(grep -c ' already$' "$WORK/out")" -eq "$want_already" ]; then
    pass "links: $mode"
  else
    fail "links: $mode (exit $?, $(cat "$WORK/out"))"
  fi
  want_already=4
done
if run no-zathura light && all_point_at light && [ "$(grep -c ' already$' "$WORK/out")" -eq 6 ]; then
  pass "links: a second run finds all six in place"
else
  fail "links: a second run: $(cat "$WORK/out")"
fi
# One time on both theme files, as after a pull that wrote both: Claude Code
# goes by the time it reads through the link, and saw no flip (2026-11-24).
touch -t 202601010000 "$H"/.claude/themes/variants/gruvbox-{light,dark}.json
if run no-zathura dark && [ "$H/.claude/themes/variants/gruvbox-dark.json" -nt "$H/.claude/themes/variants/gruvbox-light.json" ]; then
  pass "links: the theme file the link moves to gets a new modification time"
else
  fail "links: gruvbox-dark.json is no newer than gruvbox-light.json after a flip to it: $(cat "$WORK/out")"
fi
run no-zathura light || fail "links: back to light: $(cat "$WORK/out")"
if grep -q 'no zathura on this machine' "$WORK/out"; then
  pass "no zathura: links only"
else
  fail "no zathura: $(cat "$WORK/out")"
fi

# --- the theme file -------------------------------------------------------------

echo flexoki >"$H/.dotfiles/theme"
if run no-zathura light && all_point_at light flexoki; then
  pass "theme: flexoki"
else
  fail "theme: flexoki: $(cat "$WORK/out")"
fi
echo solarized >"$H/.dotfiles/theme"
if run no-zathura light; then
  fail "theme: 'solarized' was taken"
elif grep -q "is 'solarized' a theme?" "$WORK/out" && all_point_at light flexoki; then
  pass "theme: 'solarized' refused, links untouched"
else
  fail "theme: 'solarized': $(cat "$WORK/out")"
fi
: >"$H/.dotfiles/theme"
if run no-zathura light; then
  fail "theme: an empty file was taken"
elif grep -q 'theme is empty' "$WORK/out" && all_point_at light flexoki; then
  pass "theme: an empty file refused, links untouched"
else
  fail "theme: an empty file: $(cat "$WORK/out")"
fi
printf gruvbox >"$H/.dotfiles/theme"
if run no-zathura light && all_point_at light; then
  pass "theme: gruvbox, with no newline after it"
else
  fail "theme: gruvbox with no newline: $(cat "$WORK/out")"
fi
echo gruvbox >"$H/.dotfiles/theme"

# --- arguments ----------------------------------------------------------------

if run no-zathura blue; then
  fail "arguments: 'blue' was taken"
elif grep -q "unknown appearance 'blue'" "$WORK/out" && all_point_at light; then
  pass "arguments: 'blue' refused, links untouched"
else
  fail "arguments: 'blue': $(cat "$WORK/out")"
fi
if [ "$(uname)" = "Linux" ]; then
  if run no-zathura && all_point_at light; then
    pass "arguments: none, on Linux, keeps light"
  else
    fail "arguments: none on Linux, in light: $(cat "$WORK/out")"
  fi
  rm "$H/.config/zathura/theme"
  if run no-zathura && all_point_at dark; then
    pass "arguments: none, on Linux with no link yet, is dark"
  else
    fail "arguments: none on Linux, no link: $(cat "$WORK/out")"
  fi
  ln -sfn gruvbox "$H/.config/zathura/theme"
  if run no-zathura; then
    fail "arguments: none on Linux took a link that is neither light nor dark"
  elif grep -q 'neither light nor dark' "$WORK/out"; then
    pass "arguments: none, on Linux with a link that is neither, fails"
  else
    fail "arguments: none on Linux, link to gruvbox: $(cat "$WORK/out")"
  fi
  ln -sfn gruvbox-dark "$H/.config/zathura/theme"
fi

# --- a file in the way ----------------------------------------------------------

rm "$H/.config/zathura/theme"
echo "mine" >"$H/.config/zathura/theme"
before=$(readlink "$H/.claude/themes/current.json")
echo flexoki >"$H/.dotfiles/theme"
if run no-zathura dark; then
  fail "in the way: the file was replaced"
elif grep -q 'is a file, not a link' "$WORK/out" && [ "$(cat "$H/.config/zathura/theme")" = "mine" ] \
  && points_at "$H/.claude/themes/current.json" "$before"; then
  pass "in the way: refused, file left alone, the other links where they were"
else
  fail "in the way: $(cat "$WORK/out")"
fi
echo gruvbox >"$H/.dotfiles/theme"
rm "$H/.config/zathura/theme"

# --- the windows ----------------------------------------------------------------

touch "$H/bin/zathura" && chmod +x "$H/bin/zathura"
if run zathura dark; then
  fail "windows: ran without a bus"
elif grep -q 'no session bus at' "$WORK/out"; then
  pass "windows: no bus is an error"
else
  fail "windows: no bus: $(cat "$WORK/out")"
fi

# The bus comes up a second into the run, as at a login, where launchd
# starts it beside whatever runs the script (2026-11-10: 0.04 s too late).
(
  sleep 1
  exec python3 -c 'import socket, sys, time
s = socket.socket(socket.AF_UNIX); s.bind(sys.argv[1]); time.sleep(60)' "$SOCKDIR/bus"
) &
listener=$!
[ ! -S "$SOCKDIR/bus" ] || fail "late bus: the socket was there before the run"

: >"$WORK/calls"
# sets_for <pid> <file...>: the calls that send that window those files' set lines
sets_for() {
  local pid=$1 f
  shift
  for f in "$@"; do
    sed -n "s/^set /org.pwmt.zathura.PID-$pid | string:set /p" "$H/.config/zathura/$f"
  done
}
{
  echo "org.freedesktop.DBus | org.freedesktop.DBus.ListNames"
  sets_for 11 gruvbox-dark
  sets_for 22 gruvbox-dark
} >"$WORK/expected"
if run zathura dark && diff "$WORK/expected" "$WORK/calls" >"$WORK/diff"; then
  pass "windows: a bus up 1 s into the run is waited for, and both got the $(grep -c '^set ' "$H/.config/zathura/gruvbox-dark") set lines of the dark theme"
else
  fail "windows: $(cat "$WORK/out" "$WORK/diff")"
fi

# The second window is this test's own process, noted as plain the way
# zathura_recolor.sh notes one.
(
  die() { exit 1; }
  HOME=$H
  unset XDG_CACHE_HOME
  # shellcheck source=scripts/lib/zathura_window.sh
  . "$REPO/scripts/lib/zathura_window.sh"
  zathura_plain_note "org.pwmt.zathura.PID-$$"
) || fail "plain: noting the window"
for mode in light dark; do
  : >"$WORK/calls"
  {
    echo "org.freedesktop.DBus | org.freedesktop.DBus.ListNames"
    sets_for 11 "gruvbox-$mode"
    sets_for $$ "gruvbox-$mode" "plain-$mode"
  } >"$WORK/expected"
  if SECOND=$$ run zathura "$mode" && diff "$WORK/expected" "$WORK/calls" >"$WORK/diff"; then
    pass "plain: $mode, the plain window gets $(grep '^set ' "$H/.config/zathura/plain-$mode") after the theme, the other the theme alone"
  else
    fail "plain: $mode: $(cat "$WORK/out" "$WORK/diff")"
  fi
done
rm -r "$H/.cache/zathura_plain"

if ANSWER=false run zathura light; then
  fail "refused: a window answering false passed"
elif grep -q 'org.pwmt.zathura.PID-11 refused' "$WORK/out"; then
  pass "refused: a window answering false fails the run"
else
  fail "refused: $(cat "$WORK/out")"
fi

echo 'map r recolor' >>"$H/.config/zathura/gruvbox-dark"
if run zathura dark; then
  fail "theme file: a map line passed"
elif grep -q 'not a set line: map r recolor' "$WORK/out"; then
  pass "theme file: a line that is not a set fails the run"
else
  fail "theme file: $(cat "$WORK/out")"
fi

# --- tmux ---------------------------------------------------------------------

# The hooks as home/.config/tmux/{colors-gruvbox,theme,status}.conf have them, and nothing else. They name
# ~/.dotfiles/scripts/appearance.sh, so the throwaway HOME gets that path.
# The server's PATH is the system's: the machine's zathura stays out of reach.
sed -i.bak '$d' "$H/.config/zathura/gruvbox-dark" # the map line from above
rm "$H/bin/zathura"
ln -s "$REPO/scripts" "$H/.dotfiles/scripts"
grep -hE "^(set-hook -g client-(dark|light)-theme(\[[0-9]+\])? |set-option -g @(dim|bar)_(dark|light) |set-option -gF status-style |set-option -s theme |if-shell -F '#\{==:#\{client_theme\})" \
  "$REPO"/home/.config/tmux/{colors-gruvbox,theme,status}.conf >"$WORK/hooks.conf"
if [ "$(wc -l <"$WORK/hooks.conf")" -eq 16 ]; then
  pass "tmux: colors-gruvbox.conf, theme.conf and status.conf have the sixteen theme lines"
else
  fail "tmux: theme lines in colors-gruvbox.conf, theme.conf and status.conf: $(cat "$WORK/hooks.conf")"
fi
t() { env -i HOME="$H" PATH=/usr/bin:/bin XDG_RUNTIME_DIR="$SOCKDIR" TERM=xterm-256color "$TMUX_BIN" -S "$SOCKDIR/tmux" "$@"; }
t -f /dev/null new-session -d -s t
# the reload as prefix r does it, from a client's keys (C-b R here)
t bind-key R source-file "$WORK/hooks.conf"
# RGB, so the bar's colours reach the pty as written, not as a 256-colour match
t set-option -as terminal-features ',xterm*:RGB'
if t source-file "$WORK/hooks.conf" 2>"$WORK/out"; then
  pass "tmux: $("$TMUX_BIN" -V) takes the hooks"
else
  fail "tmux: $("$TMUX_BIN" -V) refused the hooks: $(cat "$WORK/out")"
fi

# A client in a pty, reporting light, then dark, then light; after each it
# waits for both links, both styles (window-style, status-style) and the bar
# drawn in its new colour, as an option can change with nothing redrawn, and
# prints "<mode> ok" or what it found instead. Then it clears the styles, as
# a server reloaded after the attach's report had them, and reloads from its
# keys: "reload ok" once the light ones are back. The reload runs the lines
# in file order, so a reload line above the bar's default would lose to it.
python3 - "$TMUX_BIN" "$SOCKDIR/tmux" "$H" >"$WORK/client.out" 2>&1 <<'PYEOF'
import os, pty, select, subprocess, sys, time
tmux, sock, home = sys.argv[1:]
links = {home + "/.claude/themes/current.json": "variants/gruvbox-%s.json", home + "/.config/zathura/theme": "gruvbox-%s"}
want = {"light": {"window-style": "bg=#ebdbb2", "status-style": "fg=#3c3836,bg=#d5c4a1"},
        "dark": {"window-style": "bg=#1d2021", "status-style": "fg=#ebdbb2,bg=#504945"}}
bar_sgr = {"light": b"48;2;213;196;161", "dark": b"48;2;80;73;69"}  # the bg above, as the pty sees it
drawn = b""  # what the client was sent since the last report
pid, fd = pty.fork()
if pid == 0:
    env = {"HOME": home, "PATH": "/usr/bin:/bin", "TERM": "xterm-256color"}
    os.execve(tmux, [tmux, "-S", sock, "attach", "-t", "=t"], env)

def drain(seconds):
    global drawn
    end = time.time() + seconds
    while time.time() < end:
        if select.select([fd], [], [], 0.1)[0]:
            try: drawn += os.read(fd, 65536)
            except OSError: return

def found():
    return {l: (os.readlink(l) if os.path.islink(l) else None) for l in links}

def styles():
    # window-style is a window option, status-style a session one
    get = lambda flags, name: subprocess.run([tmux, "-S", sock, "show-options", flags, name], capture_output=True,
                                             text=True, env={"HOME": home, "PATH": "/usr/bin:/bin"}).stdout.strip()
    return {"window-style": get("-gwv", "window-style"), "status-style": get("-gv", "status-style")}

drain(1)
for mode, report in (("light", b"\x1b[?997;2n"), ("dark", b"\x1b[?997;1n"), ("light", b"\x1b[?997;2n")):
    drawn = b""
    os.write(fd, report)
    end = time.time() + 5
    while time.time() < end and (any(found()[l] != links[l] % mode for l in links) or styles() != want[mode]
                                 or bar_sgr[mode] not in drawn):
        drain(0.1)
    wrong = {l: t for l, t in found().items() if t != links[l] % mode}
    if styles() != want[mode]:
        wrong.update(styles())
    if bar_sgr[mode] not in drawn:
        wrong["drawn"] = "no %r" % bar_sgr[mode]
    print(mode, "ok" if not wrong else "not followed: %s" % wrong, flush=True)

subprocess.run([tmux, "-S", sock, "set-option", "-wgu", "window-style"], env={"HOME": home, "PATH": "/usr/bin:/bin"})
subprocess.run([tmux, "-S", sock, "set-option", "-gu", "status-style"], env={"HOME": home, "PATH": "/usr/bin:/bin"})
os.write(fd, b"\x02R")
end = time.time() + 5
while time.time() < end and styles() != want["light"]:
    drain(0.1)
print("reload", "ok" if styles() == want["light"] else "left the styles at %r" % styles(), flush=True)
PYEOF
if [ "$(tr '\n' ' ' <"$WORK/client.out")" = "light ok dark ok light ok reload ok " ]; then
  pass "tmux: the links, the dimmed panes and the bar's colours follow the client's theme, light, dark, light, and a reload"
else
  fail "tmux: $(cat "$WORK/client.out")"
fi

# --- a stale report that finishes last --------------------------------------------

# Seen on a box with three clients: a switch to light ran the script nine
# times in one second, three of them dark. tmux's own styles ended light; the
# link ended dark, as the runs were in the background and a dark one finished
# last. The stand-in below makes that dark run the slow one every time.
rm "$H/.dotfiles/scripts"
mkdir "$H/.dotfiles/scripts"
cat >"$H/.dotfiles/scripts/appearance.sh" <<SH
#!/usr/bin/env bash
if [ "\$1" = dark ]; then sleep 1; fi
exec "$REPO/scripts/appearance.sh" "\$@"
SH
chmod +x "$H/.dotfiles/scripts/appearance.sh"
# The client reports dark, light, light, at once.
mkfifo "$WORK/stale_keys"
python3 "$PTY_CLIENT" "$TMUX_BIN" "$SOCKDIR/tmux" "$H" t --keys "$WORK/stale_keys" &
stale=$!
sleep 1
printf '%s\n' '\x1b[?997;1n\x1b[?997;2n\x1b[?997;2n' >"$WORK/stale_keys"
sleep 3 # past the slow run, however the runs are ordered
kill "$stale"
ended=$(readlink "$H/.claude/themes/current.json")
if [ "$ended" = variants/gruvbox-light.json ]; then
  pass "tmux: a stale report's slow run does not undo the theme reported after it"
else
  fail "tmux: dark then light reported, the link ended at: $ended"
fi

finish
