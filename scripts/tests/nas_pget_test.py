#!/usr/bin/env python3
"""scripts/nas_pget.py, run as a person runs it, against a local sftp-server.

python3 nas_pget_test.py <repo> <event log>

An ssh of the test's own is first on PATH. It runs the machine's sftp-server
and passes its answers on, or as FAULT says:
  cut:N     four connections end after N bytes, as one that dies
  silent:N  four pass N bytes and then nothing, as one that hangs
  stuck:N   all do, so that a run is still under way when it is stopped
  refuse:0  no connection at all, the listing's included
  noshell   the NAS has SFTP and refuses a shell
"""

# A test script, not a package: asserts are its checks.
# Each check is named for what it shows, so its name is its docstring.
# ruff: noqa: S101, CPY001, D103, S603

import json
import os
import re
import shutil
import signal
import subprocess
import sys
import tempfile
import time
from collections.abc import Callable
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path

sys.path.insert(0, f"{sys.argv[1]}/scripts/lib")
from event_log import EventLog
from nas_queue import CHUNK, MIB, TAIL

REPO, LOG = Path(sys.argv[1]), Path(sys.argv[2])
log = EventLog(LOG.open("a", buffering=1, encoding="utf-8"), sys.stdout).note
SCRIPT = REPO / "scripts/nas_pget.py"

SSH = """#!{python}
import os, subprocess, sys, time
kind, _, n = os.environ.get("FAULT", "").partition(":")
if "sftp" not in sys.argv:
    if kind == "noshell":
        sys.exit("Permission denied, please try again.")
    os.execvp("sh", ["sh", "-c", sys.argv[-1]])
fd = os.open(os.environ["COUNT"], os.O_WRONLY | os.O_CREAT | os.O_APPEND)
os.write(fd, b"x")
number = os.lseek(fd, 0, os.SEEK_CUR)
if kind == "refuse":
    sys.exit("subsystem request failed")
is_faulty = kind == "stuck" or (kind in ("cut", "silent") and 2 <= number <= 5)
if not is_faulty:
    os.execv("{server}", ["sftp-server"])
server = subprocess.Popen(["{server}"], stdout=subprocess.PIPE, bufsize=0)
left = int(n)
while left and (data := server.stdout.read(min(65536, left))):
    os.write(1, data)
    left -= len(data)
if kind != "cut" and not left:
    time.sleep(600)
server.kill()
"""


def sftp_server() -> str:
    for path in (
        Path.home() / ".nix-profile/libexec/sftp-server",
        Path("/usr/libexec/sftp-server"),
        Path("/usr/lib/openssh/sftp-server"),
        Path("/usr/libexec/openssh/sftp-server"),
    ):
        if path.exists():
            return str(path)
    sys.exit("no sftp-server found: install OpenSSH (nixpkgs#openssh)")


WORK = Path(tempfile.mkdtemp())
NAS = WORK / "nas"
SHOW = NAS / "show [x]"
EP_01 = SHOW / "Season 1/ep 01.mkv"
EP_02 = SHOW / "Season 1/ep 02.mkv"
FILM = SHOW / "a's [1080p].mkv"
TEXT = SHOW / 'it\'s "x" é.txt'


def set_up() -> None:
    ssh = WORK / "bin/ssh"
    ssh.parent.mkdir()
    text = SSH.format(python=sys.executable, server=sftp_server())
    ssh.write_text(text, encoding="utf-8")
    ssh.chmod(0o755)
    (SHOW / "Season 1").mkdir(parents=True)
    (SHOW / "empty").mkdir()
    for path, size in {
        EP_01: 230 * MIB + 12345,
        EP_02: 30 * MIB,
        EP_01.with_suffix(".srt"): 3,
        EP_01.with_name("none.nfo"): 0,
        FILM: 17 * MIB + 1,
        TEXT: 5000,
    }.items():
        path.write_bytes(os.urandom(size))
        os.utime(path, (1_700_000_000, 1_700_000_000))


def connections(dest: Path) -> Path:
    return dest.with_name(f"{dest.name}.connections")


def url(remote: Path, host: str = "nas") -> str:
    return f"sftp://u@{host}:22{remote}"


def start(
    remote: Path | list[str],
    dest: Path,
    fault: str = "",
) -> Callable[..., str]:
    """Start a download; what is returned ends it, by a signal if given one."""
    urls = remote if isinstance(remote, list) else [url(remote)]
    connections(dest).unlink(missing_ok=True)
    # A file: nothing reads a pipe while the download runs, and macOS lets one
    # hold as little as 512 bytes when many are open.
    printed = tempfile.TemporaryFile("w+", dir=WORK, encoding="utf-8")  # noqa: SIM115
    process = subprocess.Popen(
        [sys.executable, SCRIPT, *urls, dest],
        env={
            **os.environ,
            "HOME": str(WORK),
            "PATH": f"{WORK}/bin:{os.environ['PATH']}",
            "FAULT": fault,
            "COUNT": str(connections(dest)),
        },
        stdout=printed,
        stderr=subprocess.STDOUT,
    )

    def end(status: int, sent: signal.Signals | None = None) -> str:
        if sent:
            process.send_signal(sent)
        process.wait(timeout=20 if sent else 120)
        with printed:
            printed.seek(0)
            out = printed.read()
        assert process.returncode == status, f"status {process.returncode}:\n{out}"
        return out

    return end


def pget(
    remote: Path | list[str],
    dest: Path,
    fault: str = "",
    status: int = 0,
) -> str:
    return start(remote, dest, fault)(status)


def new_dest() -> Path:
    return Path(tempfile.mkdtemp(dir=WORK))


def until(what: Callable[[], bool]) -> None:
    deadline = time.monotonic() + 30
    while not what():
        assert time.monotonic() < deadline, "not within 30 s"
        time.sleep(0.05)


def assert_same(source: Path, copy: Path) -> None:
    r = subprocess.run(
        ["diff", "-r", source, copy],  # noqa: S607
        capture_output=True,
        text=True,
        check=False,
    )
    assert r.returncode == 0, r.stdout


def folder_comes_whole_with_a_notice_for_each_film() -> None:
    dest = new_dest()
    out = pget(SHOW, dest)
    assert_same(SHOW, dest / SHOW.name)
    copy = dest / EP_01.relative_to(NAS)
    assert copy.stat().st_mtime == EP_01.stat().st_mtime
    notices = re.findall(r">>> READY TO WATCH, (.*?): .*/(.*)", out)
    assert sorted(notices) == [
        ("all 17 MiB", FILM.name),
        ("all 30 MiB", EP_02.name),
        ("the first 200 MiB", EP_01.name),
    ], out
    # Runs that start in the same second get a number after the name.
    logs = (WORK / ".dotfiles/.logs").glob("*_nas_pget*/events.log")
    assert out in [f.read_text(encoding="utf-8") for f in logs]

    again = pget(SHOW, dest)
    assert " 0 MiB to fetch" in again, again
    assert "READY" not in again, again
    assert connections(dest).stat().st_size == 1, "more than the listing"


def several_come_in_the_order_given_small_ones_first() -> None:
    dest = new_dest()
    given = [FILM, EP_02, SHOW / "empty", TEXT]
    urls = [url(source) for source in given]
    # In the order they are begun: with 16 connections a later one can be done
    # first. What gets through here is less than the first film.
    end = start(urls, dest, "stuck:200000")
    text, state = dest / TEXT.name, dest / f"{FILM.name}.nas-pget-state"
    until(lambda: text.exists() and text.read_bytes() == TEXT.read_bytes())
    until(lambda: state.exists() and json.loads(state.read_text("utf-8"))["have"])
    out = end(130, signal.SIGINT)
    assert not (dest / EP_02.name).exists(), out

    pget(urls, dest)
    for source in given:
        assert_same(source, dest / source.name)


def several_that_cannot_go_together_are_refused() -> None:
    dest = new_dest()
    out = pget([url(EP_01), url(NAS / "other" / EP_01.name)], dest, status=1)
    assert f"two of the URLs would land in {EP_01.name}" in out, out
    out = pget([url(EP_01), url(EP_02, "nas2")], dest, status=1)
    assert "differ in user, host or port" in out, out
    out = pget([url(EP_01), "http://nas/film.mkv"], dest, status=1)
    assert "argument 2 is not a URL" in out, out
    assert not list(dest.iterdir())
    assert not connections(dest).exists(), "connected before it refused"


def copies_not_compared_are_said_and_checked_again() -> None:
    dest = new_dest()
    state = dest / f"{TEXT.name}.nas-pget-state"
    out = pget([url(TEXT), url(FILM)], dest, "noshell", status=1)
    said = re.findall(r"!!! NOT VERIFIED: .*/(.*): the .* failed: Permission", out)
    assert said == [TEXT.name, FILM.name], out
    assert "2 files not found equal" in out, out
    assert " done: " not in out, out
    assert_same(FILM, dest / FILM.name)
    assert state.exists()

    out = pget([url(TEXT), url(FILM)], dest)
    assert " 0 MiB to fetch" in out, out
    assert out.count(" as on the NAS") == 2, out  # noqa: PLR2004
    assert not state.exists()


def dead_connections_are_made_again() -> None:
    dest = new_dest()
    out = pget(EP_01, dest, "cut:300000")
    assert out.count("ssh ended; again in") == 4, out  # noqa: PLR2004
    assert_same(EP_01, dest / EP_01.name)


def silent_connections_do_not_hold_the_file_back() -> None:
    dest = new_dest()
    began = time.monotonic()
    pget(EP_02, dest, "silent:1000000")
    took = time.monotonic() - began
    assert took < 15, f"{took:.0f} s, as if it waited for them"  # noqa: PLR2004
    assert_same(EP_02, dest / EP_02.name)


def stopped_it_keeps_what_came_end_first_and_carries_on() -> None:
    dest = new_dest()
    copy, state = dest / EP_02.name, dest / f"{EP_02.name}.nas-pget-state"
    size = EP_02.stat().st_size
    have: list[list[int]] = []

    def is_past_the_tail() -> bool:
        if state.exists():
            have[:] = json.loads(state.read_text(encoding="utf-8"))["have"]
        return bool(have) and have[0][0] < size - TAIL

    # 20 MiB in all: the tail and some of the start.
    end = start(EP_02, dest, "stuck:1310720")
    until(is_past_the_tail)
    out = end(130, signal.SIGINT)
    assert "run the same command again" in out, out
    assert is_past_the_tail(), out
    # Its last 16 MiB, then the rest from the start: what is missing before the
    # last to come is what the connections had in flight, 16 x 8 chunks.
    queued = [*range(size - TAIL, size, CHUNK), *range(0, size - TAIL, CHUNK)]
    came = [any(start <= at < end for start, end in have) for at in queued]
    last = max(i for i, is_here in enumerate(came) if is_here)
    assert came[:last].count(False) <= 16 * 8, have
    assert copy.stat().st_size == size

    # What came is not fetched again: a mark put in it survives, and is found.
    at = have[0][0]
    with copy.open("r+b") as f:
        f.seek(at)
        f.write(b"MARK")
    out = pget(EP_02, dest, status=1)
    assert "DIFFERS from the NAS" in out, out
    assert state.exists()
    source = EP_02.read_bytes()
    assert copy.read_bytes() == source[:at] + b"MARK" + source[at + 4 :]


def two_runs_on_one_file_are_refused() -> None:
    dest = new_dest()
    end_first = start(EP_02, dest, "stuck:100000")
    until((dest / f"{EP_02.name}.nas-pget-state").exists)
    out = pget(EP_02, dest, status=1)
    end_first(130, signal.SIGTERM)
    assert "another nas_pget.py is downloading" in out, out


def refusals_fetch_nothing() -> None:
    folder = NAS / "refused"
    folder.mkdir()
    film = folder / "film.mkv"
    film.write_bytes(os.urandom(1000))

    def refused(remote: Path, says: str, *there: tuple[str, str]) -> None:
        dest = new_dest()
        for name, text in there:
            (dest / name).write_text(text, encoding="utf-8")
        out = pget(remote, dest, status=1)
        assert says in out, out
        assert {f.name for f in dest.iterdir()} == {name for name, _ in there}, out

    old = json.dumps({"size": 1, "mtime": 1, "have": []})
    state = f"{film.name}.nas-pget-state"
    refused(NAS / "absent", "could not find")
    refused(film, "move it away", (film.name, "another film"))
    refused(film, "has changed on the NAS", (film.name, "x"), (state, old))
    refused(film, "old nas_pget.sh", (f"{film.name}.nas-pget-next", "1 tail"))
    film.chmod(0)
    out = pget(film, new_dest(), status=1)
    assert "will not read" in out, out
    (folder / "link.mkv").symlink_to(film)
    refused(folder, "not a file or folder")


def no_connection_says_what_ssh_said() -> None:
    out = pget(SHOW, new_dest(), "refuse:0", status=1)
    assert "no SFTP connection to the NAS" in out, out
    assert "subsystem request failed" in out, out


CHECKS = (
    folder_comes_whole_with_a_notice_for_each_film,
    several_come_in_the_order_given_small_ones_first,
    several_that_cannot_go_together_are_refused,
    copies_not_compared_are_said_and_checked_again,
    dead_connections_are_made_again,
    silent_connections_do_not_hold_the_file_back,
    stopped_it_keeps_what_came_end_first_and_carries_on,
    two_runs_on_one_file_are_refused,
    refusals_fetch_nothing,
    no_connection_says_what_ssh_said,
)


def run(check: Callable[[], None]) -> None:
    started = time.monotonic()
    check()
    log(f"PASS {check.__name__} ({time.monotonic() - started:.1f} s)")


set_up()
log(f"files in {WORK}, kept if a check fails")
with ThreadPoolExecutor() as pool:
    for result in [pool.submit(run, check) for check in CHECKS]:
        result.result()
shutil.rmtree(WORK)
log("all passed")
