"""A text file written whole or not at all.

    write_atomic(path, text)              # as open() would make it
    write_atomic(path, text, mode=0o600)  # for the owner alone

The text goes to a file beside `path` that is then renamed over it, so a
reader, or a kill mid-write, finds the old file or the new one, never half.
"""

# ruff: noqa: INP001, CPY001

import os
from pathlib import Path


def write_atomic(path: Path, text: str, mode: int = 0o666) -> None:
    """Write `text` as the file at `path`, its mode `mode` less the umask."""
    tmp = path.with_name(f".{path.name}.{os.getpid()}.tmp")
    fd = os.open(tmp, os.O_WRONLY | os.O_CREAT | os.O_TRUNC, mode)
    with os.fdopen(fd, "w", encoding="utf-8") as f:
        f.write(text)
    tmp.replace(path)
