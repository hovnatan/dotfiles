#!/usr/bin/env python3
"""Pull files and folders from the home NAS, to be watched while they arrive.

  ~/.dotfiles/scripts/nas_pget.py 'sftp://user@host:port/share/path'... [dest_dir]

Several URLs, all on one server, are fetched in the order given. A file lands
as <dest_dir>/<name>, a folder as <dest_dir>/<folder> with its subfolders.
Quote each URL, spaces and all, and do not percent-encode it. Run the same
command again to carry on after an interruption.

  listing --> queue of 32 KiB chunks -> 16 threads, an ssh each --> files
              |                                                      |
              |  files up to 16 MiB (subtitles), then the rest       |
              |  as given, folders in path order; of each its last   |
              '- 16 MiB, then the rest from the start                |
                    main thread, each second: records what came,  <--'
                    says when a file can be watched

Why 16 connections (measured 2026-09-04, Armenia -> US east coast, 150 ms):
the path drops ~0.5% of packets, which caps one TCP flow at ~0.4 MB/s, so
throughput comes from the count of flows. They also die every 10-30 minutes:
a dead one's chunks go back to the front of the queue and it connects again,
and a chunk 10 s late is asked for on a second connection.

A file that is all here is compared with the NAS's by md5sum, run there in a
shell, while the next ones come. One that differs or cannot be compared is
said at once, marked "!!!", makes the exit status 1, and is compared again by
the same command.

A terminal notice (and bell) says when the first 200 MiB of a file are here,
or all of a smaller one; not for files up to 16 MiB. Until a file is
complete its missing parts read as zeros, so a player must not read far
ahead: home/.config/mpv/mpv.conf caps mpv at 10 s.

DSM refuses the connection ("subsystem request failed") unless "Enable SFTP
service" is ticked under Control Panel > File Services > FTP.

The URL is an argument, not written here: this repo is public.
"""

# ruff: noqa: CPY001

import argparse
import os
import re
import shutil
import signal
import sys
import threading
import time
from pathlib import Path, PurePosixPath
from shlex import quote

sys.path.insert(0, str(Path(__file__).resolve().parent / "lib"))
from event_log import EventLog
from nas_queue import MIB, TAIL, Chunk, ChunkQueue, Download, DownloadError
from sftp import Attrs, ConnectionLostError, RefusedError, Sftp, shell

CONNECTIONS = 16
# In flight per connection: several times what a flow of 0.4 MB/s holds in a
# 150 ms round trip, so it never waits for the next request.
WINDOW = 8
SILENCE = 30.0
RETRY_FIRST, RETRY_MOST = 1.0, 30.0
GIVE_UP = 600.0
NOTICE = 200 * MIB
PROGRESS = 10.0
# DSM has the shares SFTP shows at / under /volume1 and so on.
MD5SUM = (
    'for f in {0} /volume*{0}; do [ -f "$f" ] && exec md5sum <"$f"; done; '
    'echo "its shell finds no such file" >&2; exit 1'
)
AGAIN = "run the same command again to carry on"
URL = re.compile(r"sftp://([^/@:]+@[^/@:]+)(?::(\d+))?(/.*[^/])/*")


class Connection(threading.Thread):
    """One flow: an ssh connection kept full of requests, and remade if it dies."""

    def __init__(self, number: int, owner: "Run") -> None:
        """Prepare connection `number` of the run."""
        super().__init__(name=f"connection {number}", daemon=True)
        self.owner = owner
        self.queue = owner.queue
        self.sftp: Sftp | None = None
        self.held: set[Chunk] = set()
        self.retry = RETRY_FIRST

    def run(self) -> None:
        """Fetch until the run stops; what is not a lost connection ends the run."""
        stop = self.owner.stop
        while not stop.is_set():
            try:
                self._fetch()
            except ConnectionLostError as e:
                self.queue.give_back(self.held)
                self.held.clear()
                if stop.is_set():
                    return
                self.owner.note(f"{self.name}: {e}; again in {self.retry:.0f} s")
                stop.wait(self.retry)
                self.retry = min(self.retry * 2, RETRY_MOST)
            except Exception as e:  # noqa: BLE001 -- raised again by the main thread
                self.owner.fail(e)
                return

    def _fetch(self) -> None:
        sftp = self.sftp = Sftp(*self.owner.server)
        stop = self.owner.stop
        if stop.is_set():
            sftp.kill()
            return
        sftp.handshake()
        while not stop.is_set():
            while len(self.held) < WINDOW and (chunk := self.queue.take(self.held)):
                self.held.add(chunk)
                sftp.request(chunk.file.remote, chunk.offset, chunk.length, chunk)
            if not self.held:
                stop.wait(0.2)
                continue
            chunk, data = sftp.receive(SILENCE)
            self.queue.store(chunk, data)
            self.held.remove(chunk)
            self.retry = RETRY_FIRST

    def end(self) -> None:
        """Cut the connection and wait for the thread, once the run's stop is set."""
        if self.sftp:
            self.sftp.kill()
        if self.ident:
            self.join()


class Run:
    """The files of one command, fetched over all the connections."""

    def __init__(
        self,
        server: tuple[str, str | None],
        files: list[Download],
        log: EventLog,
    ) -> None:
        """Queue what the files still miss."""
        self.server = server
        self.note = log.note
        self.files = [f for f in files if not f.is_finished]
        self.unnoticed = [f for f in self.files if f.size > TAIL and not _is_ready(f)]
        self.unverified = 0
        self.queue = ChunkQueue([f for f in self.files if f.missing])
        self.stop = threading.Event()
        self.error: Exception | None = None

    @property
    def missing(self) -> int:
        """How many bytes have not come, of all the files."""
        return sum(f.missing for f in self.files)

    def fail(self, error: Exception) -> None:
        """End the run with an error met on a connection's thread."""
        self.error = self.error or error
        self.stop.set()

    def fetch(self) -> None:
        """Fetch everything, or raise; what came is recorded either way."""
        count = CONNECTIONS if self.missing else 0
        connections = [Connection(i + 1, self) for i in range(count)]
        try:
            for c in connections:
                c.start()
            self._watch()
        finally:
            self.stop.set()
            for c in connections:
                c.end()
            for file in self.files:
                file.save()
        self.note(f"all here: {self.queue.asked_twice // MIB} MiB asked for twice")
        if self.unverified:
            msg = f"{self.unverified} files not found equal to the NAS's, see !!!"
            raise DownloadError(msg)

    def _watch(self) -> None:
        said, missing = time.monotonic(), self.missing
        while True:
            if self.error:
                raise self.error
            self._record()
            if not self.files:
                return
            now = time.monotonic()
            if now - said >= PROGRESS:
                self._progress((missing - self.missing) / (now - said))
                said, missing = now, self.missing
            if now - self.queue.last_arrival > GIVE_UP:
                msg = f"nothing came for {GIVE_UP / 60:.0f} minutes: {AGAIN}"
                raise DownloadError(msg)
            self.stop.wait(1.0)

    def _record(self) -> None:
        for file in list(self.files):
            # Read before the notice: a file that completes after it is left
            # for the next round, or it would be done without one.
            is_whole = not file.missing
            if file in self.unnoticed and _is_ready(file):
                self.unnoticed.remove(file)
                self._notice(file)
            if is_whole:
                file.close()
                self.files.remove(file)
                self._verify(file)
            else:
                file.save()

    def _verify(self, file: Download) -> None:
        # Here on the main thread, a 900 MB file takes 10 s; the others still come.
        try:
            md5 = shell(*self.server, MD5SUM.format(quote(file.remote))).split()[0]
            file.finish(md5)
        except (RefusedError, DownloadError) as e:
            self.unverified += 1
            self.note(f"!!! NOT VERIFIED: {file.path}: {e}")
        else:
            self.note(f"done: {file.path}, {file.size} bytes, md5 {md5} as on the NAS")

    def _notice(self, file: Download) -> None:
        here = "all" if file.size <= NOTICE else "the first"
        size = min(file.size, NOTICE) // MIB
        if sys.stdout.isatty():
            sys.stdout.write("\a")
        self.note(f">>> READY TO WATCH, {here} {size} MiB: {file.path}")

    def _progress(self, rate: float) -> None:
        file = self.files[0]
        self.note(
            f"{file.path.name}: {(file.size - file.missing) // MIB} of "
            f"{file.size // MIB} MiB, playable to {file.playable // MIB}; "
            f"{rate / MIB:.2f} MiB/s, {self.missing // MIB} MiB to go in all",
        )


def _is_ready(file: Download) -> bool:
    return file.playable >= min(file.size, NOTICE)


def listing(nas: Sftp, remote: str, dest: Path) -> tuple[list[Path], list[Download]]:
    """List a source's folders to make and its files to fetch, in path order."""
    folders: list[Path] = []
    files: list[Download] = []

    def add(path: str, local: Path, attrs: Attrs) -> None:
        if attrs.is_dir:
            folders.append(local)
            for name, inner in nas.entries(path):
                add(f"{path}/{name}", local / name, inner)
        elif attrs.is_file:
            files.append(Download(path, local, attrs.size, attrs.mtime))
        else:
            msg = f"not a file or folder, which this script does not copy: {path}"
            raise DownloadError(msg)

    add(remote, dest / PurePosixPath(remote).name, nas.lstat(remote))
    files.sort(key=lambda f: os.fsencode(f.remote))
    return folders, files


def sources(urls: list[str]) -> tuple[tuple[str, str | None], list[str]]:
    """Split the URLs into their one server, a login and port, and the paths there."""
    servers, remotes = set(), []
    for n, url in enumerate(urls, 1):
        parts = URL.fullmatch(url)
        if parts is None:
            msg = f"argument {n} is not a URL of the form sftp://user@host[:port]/path"
            raise DownloadError(msg)
        login, port, remote = parts.groups()
        servers.add((login, port))
        remotes.append(remote)
    if len(servers) > 1:
        msg = "the URLs differ in user, host or port: run one command for each"
        raise DownloadError(msg)
    names = [PurePosixPath(r).name for r in remotes]
    for name in names:
        if names.count(name) > 1:
            msg = f"two of the URLs would land in {name}: give them different dest_dirs"
            raise DownloadError(msg)
    return servers.pop(), remotes


def pull(urls: list[str], dest: Path, log: EventLog) -> None:
    """Fetch what the URLs name into the folder `dest`."""
    server, remotes = sources(urls)
    if not dest.is_dir():
        msg = f"dest_dir does not exist: {dest}"
        raise DownloadError(msg)
    folders: list[Path] = []
    files: list[Download] = []
    nas = Sftp(*server)
    try:
        nas.handshake()
        for remote in remotes:
            its_folders, its_files = listing(nas, remote, dest.resolve())
            folders += its_folders
            files += its_files
    except ConnectionLostError as e:
        msg = f"no SFTP connection to the NAS: {e}"
        raise DownloadError(msg) from None
    finally:
        nas.kill()

    files.sort(key=lambda f: f.size > TAIL)
    due = sum(f.missing for f in files)
    free = shutil.disk_usage(dest).free
    if due > free:
        msg = f"{due // MIB} MiB to fetch and {free // MIB} MiB free in {dest}"
        raise DownloadError(msg)
    log.note(
        f"{', '.join(remotes)} -> {dest.resolve()}: {len(files)} files, "
        f"{sum(f.size for f in files) // MIB} MiB, {due // MIB} MiB to fetch",
    )
    for folder in folders:
        folder.mkdir(parents=True, exist_ok=True)
    Run(server, files, log).fetch()


def main() -> int:
    """Run the command line."""
    parser = argparse.ArgumentParser(
        description=__doc__,
        formatter_class=argparse.RawDescriptionHelpFormatter,
        usage="%(prog)s [-h] url [url ...] [dest_dir]",
    )
    parser.add_argument("url", nargs="+", help="sftp://user@host[:port]/share/path")
    urls = parser.parse_args().url
    dest = Path(urls.pop() if len(urls) > 1 and "://" not in urls[-1] else ".")
    # A plain kill stops it as ctrl-C does, the state recorded.
    signal.signal(signal.SIGTERM, signal.default_int_handler)
    log = EventLog.start("nas_pget")
    try:
        pull(urls, dest, log)
    except (DownloadError, RefusedError) as e:
        log.note(f"ERROR: {e}")
        return 1
    except KeyboardInterrupt:
        log.note(f"stopped: {AGAIN}")
        return 130
    return 0


if __name__ == "__main__":
    sys.exit(main())
