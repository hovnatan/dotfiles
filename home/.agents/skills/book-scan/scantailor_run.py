"""The run folder of scantailor_boxes.py: its log and JSONL files.

And BoxError, the state the script stops on.
"""

# A module beside the script that imports it, no license header.
# ruff: noqa: INP001, CPY001

import json
import sys
import threading
from datetime import UTC, datetime
from pathlib import Path


class BoxError(Exception):
    """A state this script refuses to work past; the message says the fix."""


class Log:
    """UTC-stamped lines, to the run's events.log and to stdout, as written."""

    def __init__(self, run: Path) -> None:
        """Append to `run`/events.log."""
        self.file = (run / "events.log").open("a", buffering=1, encoding="utf-8")
        self.lock = threading.Lock()

    def note(self, message: str) -> None:
        """Write one line to the file and to stdout, whole whichever thread notes."""
        line = f"{datetime.now(UTC):%Y-%m-%dT%H:%M:%SZ} {message}\n"
        with self.lock:
            self.file.write(line)
            sys.stdout.write(line)
            sys.stdout.flush()


def read_jsonl(path: Path) -> list[dict]:
    """Return the file's records, none if it is not there yet."""
    if not path.exists():
        return []
    lines = path.read_text(encoding="utf-8").splitlines()
    return [json.loads(line) for line in lines if line.strip()]
