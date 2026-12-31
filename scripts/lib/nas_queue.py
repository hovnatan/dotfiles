"""What nas_pget.py has still to fetch, and the files it lands in.

    queue = ChunkQueue([Download(remote, local_path, size, mtime), ...])
    chunk = queue.take(held)       # the next piece to ask the NAS for
    queue.store(chunk, data)       # it came: written and counted
    queue.give_back(chunks)        # their connection died

A file is a row of 32 KiB chunks. The queue holds, for each file in turn, its
last 16 MiB (an mp4's moov atom, an mkv's cues: what a player wants before it
plays or seeks) and then the rest from the start. A connection holds a few
chunks at a time, so a slow one holds back little of what is being watched.

On disk a download is <name>, full size from the start with holes where
chunks are due, and <name>.nas-pget-state, the byte ranges that came, kept
until the whole file is found equal to the NAS's:

  {"size": 929371979, "mtime": 1700000000, "have": [[0, 325058560], ...]}
"""

# ruff: noqa: INP001

import fcntl
import hashlib
import json
import os
import re
import threading
import time
from collections import OrderedDict, deque
from collections.abc import Collection, Iterable, Iterator
from dataclasses import dataclass
from itertools import chain
from pathlib import Path

from write_atomic import write_atomic

MIB = 1 << 20
TAIL = 16 * MIB
CHUNK = 1 << 15
TAIL_CHUNKS = TAIL // CHUNK
# A chunk usually takes 2-3 s on the long-haul path. One that takes this long
# is asked for again on another connection.
LATE = 10.0
LATE_AT_THE_END = 3.0


class DownloadError(Exception):
    """What stops a download, in words that say how to go on."""


@dataclass(frozen=True, slots=True)
class Chunk:
    """A piece of a file: what is asked for, counted and recorded."""

    file: "Download"
    index: int

    @property
    def offset(self) -> int:
        """Where it starts in the file."""
        return self.index * CHUNK

    @property
    def length(self) -> int:
        """Its size, less than CHUNK at the file's end."""
        return min(CHUNK, self.file.size - self.offset)

    @property
    def has_come(self) -> bool:
        """Whether it is in the local file."""
        return self.file.came[self.index] == 1


class Download:
    """One file: where it is on the NAS, where it lands, which chunks came."""

    def __init__(self, remote: str, path: Path, size: int, mtime: int) -> None:
        """Look at what is on disk already; raise if it is not ours to go on with."""
        self.remote = remote
        self.path = path
        self.size = size
        self.mtime = mtime
        self.state = path.with_name(f"{path.name}.nas-pget-state")
        self.came = bytearray(-(-size // CHUNK))
        self.missing = size
        self.all_came = threading.Event()
        self.fd = -1
        self.is_dirty = False
        self.is_finished = False
        for old in (".nas-pget-next", ".lftp-pget-status"):
            leftover = path.with_name(path.name + old)
            if leftover.exists():
                msg = (
                    f"{path} is an unfinished download of the old nas_pget.sh: "
                    f"delete it and {leftover} to start again"
                )
                raise DownloadError(msg)
        if self.state.exists() and path.exists():
            self._resume()
        # An empty file is what a kill in begin() leaves before the state.
        elif path.exists() and (path.stat().st_size or not size):
            if path.stat().st_size != size:
                msg = (
                    f"{path} has {path.stat().st_size} bytes and the NAS file "
                    f"{size}: move it away to download"
                )
                raise DownloadError(msg)
            self.missing = 0
            self.is_finished = True
        if not self.missing:
            self.all_came.set()

    def _resume(self) -> None:
        state = json.loads(self.state.read_text(encoding="utf-8"))
        if (state["size"], state["mtime"]) != (self.size, self.mtime):
            msg = (
                f"{self.remote} has changed on the NAS since this download began: "
                f"delete {self.path} and {self.state} to start again"
            )
            raise DownloadError(msg)
        # The state is written before the file gets its size.
        size = self.size if self.path.stat().st_size == self.size else 0
        for start, end in state["have"]:
            if start % CHUNK or not start < end <= size or (end % CHUNK and end < size):
                msg = f"{self.state} does not fit {self.path}: delete both to start"
                raise DownloadError(msg)
            chunks = slice(start // CHUNK, -(-end // CHUNK))
            self.came[chunks] = b"\1" * len(self.came[chunks])
            self.missing -= end - start

    @property
    def playable(self) -> int:
        """How many bytes from the start have come, once the file's end has."""
        if 0 in self.came[-TAIL_CHUNKS:]:
            return 0
        gap = self.came.find(0)
        return self.size if gap < 0 else gap * CHUNK

    def begin(self) -> None:
        """Open the local file, at its full size, for this process alone."""
        fd = os.open(self.path, os.O_RDWR | os.O_CREAT, 0o666)
        try:
            fcntl.flock(fd, fcntl.LOCK_EX | fcntl.LOCK_NB)
        except BlockingIOError:
            os.close(fd)
            msg = f"another nas_pget.py is downloading {self.path}"
            raise DownloadError(msg) from None
        self.fd = fd
        # First, or a kill here would leave a file of zeros that looks complete.
        self._write_state(self.came)
        os.ftruncate(fd, self.size)

    def write(self, chunk: Chunk, data: bytes) -> None:
        """Put a chunk that came in its place."""
        if os.pwrite(self.fd, data, chunk.offset) != len(data):
            msg = f"short write to {self.path}: is the disk full?"
            raise DownloadError(msg)
        self.came[chunk.index] = 1
        self.missing -= len(data)
        self.is_dirty = True
        if not self.missing:
            # From here on the main thread may close the file.
            self.all_came.set()

    def save(self) -> None:
        """Record the chunks that came, their data on disk before the record."""
        if not self.is_dirty:
            return
        self.is_dirty = False
        came = bytes(self.came)
        os.fsync(self.fd)
        self._write_state(came)

    def close(self) -> None:
        """Close a file whose every chunk came, before this run or in it."""
        if self.fd < 0:
            self.begin()
        self.save()
        os.close(self.fd)
        os.utime(self.path, (self.mtime, self.mtime))

    def finish(self, md5: str) -> None:
        """Drop the state of a closed file, or raise if its md5 is not the NAS's."""
        with self.path.open("rb") as f:
            if hashlib.file_digest(f, "md5").hexdigest() != md5:
                msg = (
                    "it DIFFERS from the NAS's: "
                    f"delete it and {self.state} to start again"
                )
                raise DownloadError(msg)
        self.state.unlink()
        self.is_finished = True

    def _write_state(self, came: bytes) -> None:
        have = [
            [run.start() * CHUNK, min(run.end() * CHUNK, self.size)]
            for run in re.finditer(rb"\x01+", came)
        ]
        state = {"size": self.size, "mtime": self.mtime, "have": have}
        write_atomic(self.state, json.dumps(state) + "\n")


def _chunks(files: Iterable[Download]) -> Iterator[Chunk]:
    for file in files:
        file.begin()
        chunks = range(len(file.came))
        for index in chain(chunks[-TAIL_CHUNKS:], chunks[:-TAIL_CHUNKS]):
            chunk = Chunk(file, index)
            if not chunk.has_come:
                yield chunk


class ChunkQueue:
    """The chunks due, shared by the connections' threads."""

    def __init__(self, files: list[Download]) -> None:
        """Queue what the files miss, in their order."""
        self.lock = threading.Lock()
        self.fresh = _chunks(files)
        self.returned: deque[Chunk] = deque()
        # Asked for and not here, the longest waiting first, with the time asked.
        self.asked: OrderedDict[Chunk, float] = OrderedDict()
        self.last_arrival = time.monotonic()
        self.asked_twice = 0

    def take(self, held: Collection[Chunk]) -> Chunk | None:
        """Give the next chunk to ask for, or None when there is none for now.

        `held` is what the asking connection waits for already.
        """
        with self.lock:
            chunk = (
                self._late(held, LATE)
                or self._next()
                or self._late(held, LATE_AT_THE_END)
            )
            if chunk:
                self.asked[chunk] = time.monotonic()
                self.asked.move_to_end(chunk)
            return chunk

    def _next(self) -> Chunk | None:
        while self.returned:
            chunk = self.returned.popleft()
            if not chunk.has_come:
                return chunk
        return next(self.fresh, None)

    def _late(self, held: Collection[Chunk], limit: float) -> Chunk | None:
        before = time.monotonic() - limit
        for chunk, asked in self.asked.items():
            if asked > before:
                return None
            if chunk not in held:
                self.asked_twice += chunk.length
                return chunk
        return None

    def give_back(self, chunks: Iterable[Chunk]) -> None:
        """Put the chunks of a dead connection at the front again."""
        with self.lock:
            for chunk in chunks:
                self.asked.pop(chunk, None)
                self.returned.appendleft(chunk)

    def store(self, chunk: Chunk, data: bytes) -> None:
        """Write a chunk that came, unless another connection brought it."""
        # Under the lock: a second copy must not be written to a closed file.
        with self.lock:
            if chunk.has_come:
                return
            chunk.file.write(chunk, data)
            self.asked.pop(chunk, None)
            self.last_arrival = time.monotonic()
