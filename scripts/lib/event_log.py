"""The event log of a Python program that runs on its own (a daemon, a job).

    log = EventLog.start("tmux_server_arrangement")
    log.note("restored api: 3 windows")
    -> ~/.dotfiles/.logs/20261109_174200_tmux_server_arrangement/events.log
       2026-11-09T17:42:00Z restored api: 3 windows

One directory per run, named by its UTC start; a second run starting in the
same second gets "_2" after the name, and so on. What runs many times a day
shares one directory per UTC day (EventLog.daily). The first log started on a
UTC day also prunes the old ones (scripts/prune_logs.sh). Each line goes to
the file and, unless the caller passes echo=None, to stdout, flushed as written.
"""

# ruff: noqa: INP001, CPY001

import subprocess
import sys
from datetime import UTC, datetime
from pathlib import Path
from typing import Self, TextIO

ROOT = Path.home() / ".dotfiles/.logs"
PRUNE = Path(__file__).resolve().parent.parent / "prune_logs.sh"


class EventLog:
    """UTC-stamped lines, appended to one run's events.log and echoed to stdout."""

    def __init__(self, file: TextIO, echo: TextIO | None) -> None:
        """Log to an open line-buffered file, echoing each line to `echo`, if any."""
        self.file = file
        self.echo = echo
        self.path = Path(file.name)

    @classmethod
    def start(
        cls,
        name: str,
        echo: TextIO | None = sys.stdout,
        *,
        prune: bool = True,
    ) -> Self:
        """Make this run's directory in ~/.dotfiles/.logs, and open its events.log.

        The old logs are pruned once a UTC day, and a prune that fails
        raises: a log directory that cannot be kept in bounds is a finding.
        """
        now = datetime.now(UTC)
        base = ROOT / f"{now:%Y%m%d_%H%M%S}_{name}"
        base.parent.mkdir(parents=True, exist_ok=True)
        directory, n = base, 1
        while True:
            try:
                directory.mkdir()
                break
            except FileExistsError:
                n += 1
                directory = base.with_name(f"{base.name}_{n}")
        if prune and _pruned_on(ROOT) != f"{now:%Y%m%d}":
            subprocess.run([str(PRUNE)], check=True, stdout=subprocess.DEVNULL)  # noqa: S603
        return cls(_append(directory), echo)

    @classmethod
    def daily(cls, name: str) -> Self:
        """Open today's events.log of `name`: one directory per UTC day.

        It is named by the day's first event, as event_log_daily's is
        (event_log.sh). No echo, and no prune: the day's first would run on
        a key press.
        """
        today = f"{datetime.now(UTC):%Y%m%d}"
        pattern = f"{today}_[0-9][0-9][0-9][0-9][0-9][0-9]_{name}"
        directory = min(ROOT.glob(pattern), default=None)
        if directory is None:
            return cls.start(name, echo=None, prune=False)
        return cls(_append(directory), None)

    def note(self, message: str) -> None:
        """Append one UTC-stamped line, and echo it."""
        line = f"{datetime.now(UTC):%Y-%m-%dT%H:%M:%SZ} {message}\n"
        self.file.write(line)
        if self.echo is not None:
            self.echo.write(line)
            self.echo.flush()


def _append(directory: Path) -> TextIO:
    return (directory / "events.log").open("a", buffering=1, encoding="utf-8")


def _pruned_on(root: Path) -> str:
    marker = root / ".pruned"
    return marker.read_text(encoding="utf-8").strip() if marker.exists() else ""
