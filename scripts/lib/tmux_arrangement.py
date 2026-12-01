"""What a tmux server arrangement is, and how it is saved.

The text file, the names of saved and snapshot arrangements, which
snapshots are kept, and reading or snapshotting a server.
tmux_server_arrangement.py's verbs stand on this; its docstring has the
whole picture.
"""

# A module beside the scripts that import it, no license header, as in scripts/lib.
# ruff: noqa: INP001, CPY001

import os
import re
import subprocess
from dataclasses import dataclass
from datetime import UTC, datetime
from pathlib import Path

from event_log import EventLog

STATE = Path.home() / ".local/state/tmux_server_arrangements"
TMUX_TIMEOUT = 10  # s for one tmux command; each takes milliseconds
# Fields of a tmux format line: the unit separator, which no session name or
# directory holds in practice; one that does is an error (read_server).
SEP = "\x1f"
NAME = re.compile(r"[A-Za-z0-9_.@+-]+")  # an arrangement name: a file name, no quoting
# What tmux prints when no server listens on the socket.
NO_SERVER = re.compile(r"no server running|error connecting to")
SNAPSHOT_PREFIX = "auto-"  # snapshot "auto-20261019_143000", a UTC time
# The newest 2016 snapshots are kept: two weeks of them (14 x 144) were one
# written every EVERY seconds, and more days than that in practice, as a
# snapshot the same as the one before is not written.
SNAPSHOT_KEEP = 14 * 144

# A saved arrangement: session -> its windows' directories, in window order.
# Sessions keep the order they were saved in (dicts keep insertion order).
Arrangement = dict[str, list[str]]


class ArrangementError(Exception):
    """A save or restore that would leave the wrong thing; the message says what."""


class ServerGone(Exception):  # noqa: N818 - an end, not an error
    """No tmux server listens on the socket."""


@dataclass(frozen=True)
class Server:
    """One tmux server, by its socket path."""

    socket: Path

    @property
    def state(self) -> Path:
        """Return where its arrangements live: one folder per socket name."""
        return STATE / self.socket.name

    def tmux(self, *args: str, check: bool = True) -> subprocess.CompletedProcess[str]:
        """Run one tmux command on this server.

        "no server running" raises ServerGone; any other failure, with
        check, ArrangementError naming the command and what tmux said.
        """
        r = subprocess.run(  # noqa: S603 - tmux, with arguments of our own
            ["tmux", "-S", str(self.socket), *args],  # noqa: S607 - tmux from PATH, as everywhere here
            capture_output=True,
            text=True,
            timeout=TMUX_TIMEOUT,
            check=False,
        )
        if r.returncode != 0 and NO_SERVER.search(r.stderr):
            msg = f"no tmux server on {self.socket}"
            raise ServerGone(msg)
        if check and r.returncode != 0:
            msg = f"tmux {' '.join(args)} on {self.socket} failed: {r.stderr.strip()}"
            raise ArrangementError(msg)
        return r


# --- the file ----------------------------------------------------------------------


def render(arr: Arrangement, header: str) -> str:
    """Return the text of an arrangement, a "# <header>" line first."""
    lines = [f"# {header}"]
    for session, windows in arr.items():
        lines.append(f"session {session}")
        lines.extend(f"  window {d}" for d in windows)
    return "\n".join(lines) + "\n"


def parse(text: str, where: str) -> Arrangement:
    """Read an arrangement; raise ArrangementError naming `where` and the line.

    Comments and blank lines are skipped. Everything else is "session <name>"
    or "window <directory>" (leading spaces allowed), the value being the rest
    of the line as it stands: a directory may end in a space.
    """
    arr: Arrangement = {}
    session = None
    for n, raw in enumerate(text.splitlines(), 1):
        line = raw.lstrip(" ")
        if not line or line.startswith("#"):
            continue
        keyword, _, value = line.partition(" ")
        if keyword == "session" and value:
            if value in arr:
                msg = f"{where}:{n}: session {value!r} a second time"
                raise ArrangementError(msg)
            session = value
            arr[session] = []
        elif keyword == "window" and value.startswith("/"):
            if session is None:
                msg = f"{where}:{n}: a window before any session"
                raise ArrangementError(msg)
            arr[session].append(value)
        else:
            msg = (
                f"{where}:{n}: {raw!r} is neither 'session <name>' nor"
                " 'window <absolute directory>'"
            )
            raise ArrangementError(msg)
    empty = [s for s, windows in arr.items() if not windows]
    if empty:
        msg = f"{where}: session(s) with no window: {', '.join(empty)}"
        raise ArrangementError(msg)
    return arr


def body(text: str) -> str:
    """Return an arrangement's text without its comment lines: what it holds."""
    return "\n".join(x for x in text.splitlines() if not x.startswith("#"))


def write(path: Path, text: str) -> None:
    """Write `text` to `path` whole or not at all: a temp file renamed into place."""
    path.parent.mkdir(parents=True, exist_ok=True)
    tmp = path.with_name(f".{path.name}.{os.getpid()}.tmp")
    tmp.write_text(text, encoding="utf-8")
    tmp.replace(path)


def names(directory: Path) -> list[str]:
    """Return the arrangements saved in `directory`, by name."""
    return sorted(p.stem for p in directory.glob("*.txt")) if directory.is_dir() else []


def check_name(name: str) -> str:
    """Return `name` if it can name a file here; else raise ArrangementError."""
    if not NAME.fullmatch(name):
        msg = f"arrangement name {name!r}: use letters, digits and _.@+- only"
        raise ArrangementError(msg)
    return name


def snapshot_time(name: str) -> datetime | None:
    """Return when snapshot `name` was taken, None for a name of another kind."""
    if not name.startswith(SNAPSHOT_PREFIX):
        return None
    stamp = name.removeprefix(SNAPSHOT_PREFIX)
    try:
        return datetime.strptime(stamp, "%Y%m%d_%H%M%S").replace(tzinfo=UTC)
    except ValueError as e:
        msg = (
            f"arrangement {name!r} has the snapshot prefix but no"
            " YYYYMMDD_HHMMSS time after it; rename or remove it"
        )
        raise ArrangementError(msg) from e


def snapshot_name(now: datetime) -> str:
    """Return the name of a snapshot taken at `now`: "auto-20261019_143000"."""
    return f"{SNAPSHOT_PREFIX}{now:%Y%m%d_%H%M%S}"


def stale_snapshots(names: list[str], directory: Path) -> list[str]:
    """Return the snapshots among `names` past the newest SNAPSHOT_KEEP of them.

    Kept by count, not age: days without snapshots (the machine off over a
    weekend) must not cost the last ones from before them, the very ones a
    restore wants. Ordered by the time in the name, not the file's mtime,
    which a hand edit moves. A name of no other shape under the prefix is a
    file this script did not write: an error, not something to delete or skip.
    """
    taken = []
    for name in names:
        if not name.startswith(SNAPSHOT_PREFIX):
            continue
        stamp = name.removeprefix(SNAPSHOT_PREFIX)
        try:
            when = datetime.strptime(stamp, "%Y%m%d_%H%M%S").replace(tzinfo=UTC)
        except ValueError as e:
            msg = (
                f"arrangement {name!r} has the snapshot prefix but no"
                f" YYYYMMDD_HHMMSS time after it;"
                f" rename or remove {directory / name}.txt"
            )
            raise ArrangementError(msg) from e
        taken.append((when, name))
    return [name for _, name in sorted(taken, reverse=True)[SNAPSHOT_KEEP:]]


def default_restore(saved: list[str], started: datetime | None) -> str:
    """Return the snapshot restore picks: the newest taken before `started`.

    The server's start, or None with no server running (then the newest of
    all). After a reboot the snapshots taken since are of the new server,
    so the old server's last one is the one wanted.

        auto-..._0950, auto-..._1000 | server starts 10:05 | auto-..._1015
        -> auto-..._1000
    """
    before = [
        (when, n)
        for n in saved
        if (when := snapshot_time(n)) is not None
        and (started is None or when < started)
    ]
    if not before:
        since = (
            ""
            if started is None
            else f" before this server started ({started:%Y-%m-%d %H:%M:%S}Z)"
        )
        msg = (
            f"no snapshot{since}; `list` shows what there is,"
            " `restore <name>` takes one"
        )
        raise ArrangementError(msg)
    return max(before)[1]


# --- the server --------------------------------------------------------------------


def read_server(server: Server) -> Arrangement:
    """Return what the server holds now.

    list-windows -a -> "api<US>0<US>/home/me/src/api" per window
    -> {"api": ["/home/me/src/api", ...], ...}, windows by index
    """
    fmt = SEP.join(["#{session_name}", "#{window_index}", "#{pane_current_path}"])
    out = server.tmux("list-windows", "-a", "-F", fmt).stdout
    rows = []
    for line in out.splitlines():
        fields = line.split(SEP)
        if len(fields) != 3:  # noqa: PLR2004 - the three fields of fmt
            msg = (
                f"a window of {server.socket} reads {line!r}:"
                " a name or directory holds a control character"
            )
            raise ArrangementError(msg)
        session, index, directory = fields
        rows.append((session, int(index), directory))
    arr: Arrangement = {}
    for session, _, directory in sorted(rows, key=lambda r: (r[0], r[1])):
        arr.setdefault(session, []).append(directory)
    return arr


def server_started(server: Server) -> datetime | None:
    """Return when the server started, None if none is running."""
    try:
        out = server.tmux("display-message", "-p", "#{start_time}").stdout
    except ServerGone:
        return None
    return datetime.fromtimestamp(int(out.strip()), UTC)


def take(server: Server, name: str, log: EventLog) -> Path | None:
    """Save the server as `name`; a snapshot only if it changed; return the file.

    None for a snapshot not written: the server holds nothing to save, or
    the newest snapshot holds the same.
    """
    arr = read_server(server)
    snapshot = name.startswith(SNAPSHOT_PREFIX)
    windows = sum(len(w) for w in arr.values())
    if not arr:
        if snapshot:
            log.note("snapshot: no session to save; none written")
            return None
        msg = f"{server.socket} holds no session to save"
        raise ArrangementError(msg)
    text = render(
        arr,
        f"tmux_server_arrangement.py: {server.socket},"
        f" {datetime.now(UTC):%Y-%m-%dT%H:%M:%SZ}",
    )
    saved = names(server.state)
    if snapshot:
        newest = max((n for n in saved if n.startswith(SNAPSHOT_PREFIX)), default=None)
        last = server.state / f"{newest}.txt" if newest else None
        if last and body(last.read_text(encoding="utf-8")) == body(text):
            log.note(f"snapshot: unchanged since {newest}; none written")
            return None
    path = server.state / f"{name}.txt"
    write(path, text)
    log.note(f"saved {path}: {len(arr)} sessions, {windows} windows")
    if snapshot:
        for stale in stale_snapshots([*saved, name], server.state):
            (server.state / f"{stale}.txt").unlink()
            log.note(f"removed {stale}, past the newest kept")
    return path
