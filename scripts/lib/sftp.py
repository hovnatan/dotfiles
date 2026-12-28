"""A read-only SFTP client over the system's ssh: list folders, read files.

    nas = Sftp("user@host", "22")
    nas.handshake()
    nas.lstat("/video/film.mkv").size
    nas.entries("/video")                              # [(name, Attrs), ...]
    nas.request("/video/film.mkv", 0, 32768, "first")  # only sends
    tag, data = nas.receive(30.0)                      # "first", its 32768 bytes

lstat and entries wait for their answer, so they come before any request. Of
requests any number can be in flight, for several files; receive() gives them
back whole, in the order the server answers. shell() is for what SFTP cannot
do: it runs a command there, over an ssh of its own.

ssh does the login, so keys, known_hosts and ~/.ssh/config apply. The
protocol is version 3 (draft-ietf-secsh-filexfer-02), what OpenSSH and
Synology's DSM speak.
"""

# ruff: noqa: INP001, CPY001

import os
import select
import stat
import struct
import subprocess
import tempfile
from dataclasses import dataclass, field
from typing import NamedTuple

INIT, VERSION, OPEN, CLOSE, READ = 1, 2, 3, 4, 5
LSTAT, OPENDIR, READDIR = 7, 11, 12
STATUS, HANDLE, DATA, NAME, ATTRS = 101, 102, 103, 104, 105
STATUS_EOF = 1
PROTOCOL = 3
OPEN_FOR_READING = 1
HAS_SIZE, HAS_OWNER, HAS_MODE, HAS_TIMES, HAS_EXTENDED = 1, 2, 4, 8, 1 << 31

ANSWER_TIMEOUT = 60.0
SSH = (
    # One shared connection would carry every flow on a single TCP connection.
    *("ssh", "-a", "-x", "-o", "ControlMaster=no", "-o", "ControlPath=none"),
    # A missing key fails at once instead of waiting at a password prompt.
    *("-o", "BatchMode=yes", "-o", "ConnectTimeout=30"),
    *("-o", "ServerAliveInterval=15", "-o", "ServerAliveCountMax=4"),
)


class ConnectionLostError(Exception):
    """The connection failed or went silent; a new one may work."""


class RefusedError(Exception):
    """The server will not do what was asked; the message says what."""


class Attrs(NamedTuple):
    """What the server says of a file."""

    size: int
    mode: int
    mtime: int

    @property
    def is_dir(self) -> bool:
        """Whether it is a folder."""
        return stat.S_ISDIR(self.mode)

    @property
    def is_file(self) -> bool:
        """Whether it is a regular file."""
        return stat.S_ISREG(self.mode)


class Fields:
    """The fields of a packet, read off its front."""

    def __init__(self, data: bytes) -> None:
        """Start at the first byte."""
        self.data = data
        self.at = 0

    def _unpack(self, form: str) -> int:
        (value,) = struct.unpack_from(form, self.data, self.at)
        self.at += struct.calcsize(form)
        return value

    def u32(self) -> int:
        """Read a 32-bit number."""
        return self._unpack(">I")

    def u64(self) -> int:
        """Read a 64-bit number."""
        return self._unpack(">Q")

    def string(self) -> bytes:
        """Read a length and that many bytes."""
        length = self.u32()
        value = self.data[self.at : self.at + length]
        self.at += length
        return value

    def text(self) -> str:
        """Read a string for a person."""
        return self.string().decode(errors="replace")

    def attrs(self) -> Attrs:
        """Read a file's attributes; size, mode and times must be there."""
        flags = self.u32()
        needed = HAS_SIZE | HAS_MODE | HAS_TIMES
        if flags & needed != needed:
            msg = f"the server leaves out size, mode or times (flags {flags:#x})"
            raise RefusedError(msg)
        size = self.u64()
        if flags & HAS_OWNER:
            self.at += 8
        mode, _, mtime = self.u32(), self.u32(), self.u32()
        if flags & HAS_EXTENDED:
            for _ in range(self.u32()):
                self.string()
                self.string()
        return Attrs(size, mode, mtime)


class _Reply:
    """An answer: the request it is for, its type, and its fields."""

    def __init__(self, packet: bytes) -> None:
        self.body = Fields(packet[1:])
        self.kind = packet[0]
        self.request = self.body.u32()
        self.status = self.body.u32() if self.kind == STATUS else None

    @property
    def is_end(self) -> bool:
        return self.status == STATUS_EOF

    def fields(self, kind: int, failed: str) -> Fields:
        """Return the fields of an answer of this type; `failed` begins the error."""
        if self.status is not None:
            msg = f"{failed}: {self.body.text() or f'SFTP status {self.status}'}"
            raise RefusedError(msg)
        if self.kind != kind:
            msg = f"SFTP packet type {self.kind} where {kind} was due"
            raise ConnectionLostError(msg)
        return self.body


@dataclass(slots=True)
class _Piece:
    """A piece of a file on its way."""

    path: str
    offset: int
    length: int
    tag: object
    data: bytearray = field(default_factory=bytearray)


def _string(value: bytes) -> bytes:
    return struct.pack(">I", len(value)) + value


def _ssh(port: str | None) -> list[str]:
    return [*SSH, "-p", port] if port else [*SSH]


def shell(login: str, port: str | None, command: str) -> str:
    """Run a command in the server's shell and return what it prints."""
    done = subprocess.run(  # noqa: S603
        [*_ssh(port), "--", login, command],
        stdin=subprocess.DEVNULL,
        capture_output=True,
        text=True,
        check=False,
    )
    if done.returncode:
        msg = f"the server's shell failed: {done.stderr.strip()}"
        raise RefusedError(msg)
    return done.stdout


class Sftp:
    """One ssh connection to a server's SFTP subsystem."""

    def __init__(self, login: str, port: str | None) -> None:
        """Start ssh to `login` (user@host); handshake() waits for the server."""
        self.stderr = tempfile.TemporaryFile()  # noqa: SIM115 -- as long as ssh
        self.ssh = subprocess.Popen(  # noqa: S603
            [*_ssh(port), "-s", "--", login, "sftp"],
            stdin=subprocess.PIPE,
            stdout=subprocess.PIPE,
            stderr=self.stderr,
            bufsize=0,
            # A ctrl-C is for the program, which then ends its connections.
            start_new_session=True,
        )
        self.buffer = bytearray()
        self.last_id = 0
        self.handles: dict[str, bytes] = {}
        # The pieces that wait for each file to be opened.
        self.opening: dict[int, list[_Piece]] = {}
        self.reading: dict[int, _Piece] = {}
        self.closing: set[int] = set()

    def handshake(self) -> None:
        """Agree on the protocol's version."""
        self._write(struct.pack(">BI", INIT, PROTOCOL))
        kind = self._packet(ANSWER_TIMEOUT)[0]
        if kind != VERSION:
            msg = f"not an SFTP server: it began with packet type {kind}"
            raise ConnectionLostError(msg)

    def kill(self) -> None:
        """End the connection; a receive() under way in another thread raises."""
        self.ssh.kill()
        self.ssh.wait()

    def request(self, path: str, offset: int, length: int, tag: object) -> None:
        """Ask for a piece of a file, to be told by its tag when it comes."""
        in_use = {piece.path for piece in self.reading.values()} | {path}
        for unused in self.handles.keys() - in_use:
            self._close(self.handles.pop(unused))
        piece = _Piece(path, offset, length, tag)
        if path in self.handles:
            self._read(piece)
            return
        for waiting in self.opening.values():
            if waiting[0].path == path:
                waiting.append(piece)
                return
        body = _string(os.fsencode(path)) + struct.pack(">II", OPEN_FOR_READING, 0)
        self.opening[self._send(OPEN, body)] = [piece]

    def receive(self, timeout: float) -> tuple[object, bytes]:
        """Wait for the next whole piece, at most `timeout` s between bytes."""
        while True:
            reply = self._reply(timeout)
            if reply.request in self.opening:
                waiting = self.opening.pop(reply.request)
                path = waiting[0].path
                fields = reply.fields(HANDLE, f"the server will not read {path}")
                self.handles[path] = fields.string()
                for piece in waiting:
                    self._read(piece)
                continue
            piece = self.reading.pop(reply.request)
            if reply.is_end:
                msg = f"{piece.path} ended early on the server: has it changed?"
                raise RefusedError(msg)
            failed = f"the server will not read {piece.path}"
            piece.data += reply.fields(DATA, failed).string()
            if len(piece.data) == piece.length:
                return piece.tag, piece.data
            self._read(piece)

    def lstat(self, path: str) -> Attrs:
        """Ask about a path, a symlink itself and not its target."""
        reply = self._ask(LSTAT, _string(os.fsencode(path)))
        return reply.fields(ATTRS, f"could not find {path}").attrs()

    def entries(self, path: str) -> list[tuple[str, Attrs]]:
        """List a folder, without "." and ".."."""
        failed = f"could not list {path}"
        opened = self._ask(OPENDIR, _string(os.fsencode(path)))
        handle = opened.fields(HANDLE, failed).string()
        found = []
        while not (reply := self._ask(READDIR, _string(handle))).is_end:
            fields = reply.fields(NAME, failed)
            for _ in range(fields.u32()):
                name = os.fsdecode(fields.string())
                fields.string()
                attrs = fields.attrs()
                if "/" in name:
                    msg = f"{failed}: it has a name with a slash, {name}"
                    raise RefusedError(msg)
                if name not in {".", ".."}:
                    found.append((name, attrs))
        self._close(handle)
        return found

    def _read(self, piece: _Piece) -> None:
        # An answer may be shorter than what was asked; the rest is asked again.
        got = len(piece.data)
        place = struct.pack(">QI", piece.offset + got, piece.length - got)
        request = self._send(READ, _string(self.handles[piece.path]) + place)
        self.reading[request] = piece

    def _close(self, handle: bytes) -> None:
        self.closing.add(self._send(CLOSE, _string(handle)))

    def _ask(self, kind: int, body: bytes) -> _Reply:
        request = self._send(kind, body)
        reply = self._reply(ANSWER_TIMEOUT)
        if reply.request != request:
            msg = f"answer to request {reply.request} where {request} was due"
            raise ConnectionLostError(msg)
        return reply

    def _reply(self, timeout: float) -> _Reply:
        """Wait for the next answer that is not a close's."""
        while (reply := _Reply(self._packet(timeout))).request in self.closing:
            self.closing.remove(reply.request)
        return reply

    def _send(self, kind: int, body: bytes) -> int:
        self.last_id += 1
        self._write(struct.pack(">BI", kind, self.last_id) + body)
        return self.last_id

    def _write(self, packet: bytes) -> None:
        try:
            self.ssh.stdin.write(_string(packet))
        except BrokenPipeError:
            raise self._lost() from None

    def _packet(self, timeout: float) -> bytes:
        header = struct.calcsize(">I")
        self._fill(header, timeout)
        (length,) = struct.unpack_from(">I", self.buffer)
        self._fill(header + length, timeout)
        packet = bytes(self.buffer[header : header + length])
        del self.buffer[: header + length]
        return packet

    def _fill(self, size: int, timeout: float) -> None:
        stdout = self.ssh.stdout.fileno()
        while len(self.buffer) < size:
            if not select.select([stdout], [], [], timeout)[0]:
                raise self._lost(silent=timeout)
            data = os.read(stdout, 1 << 18)
            if not data:
                raise self._lost()
            self.buffer += data

    def _lost(self, silent: float = 0) -> ConnectionLostError:
        self.kill()
        what = f"silent for {silent:.0f} s" if silent else "ssh ended"
        self.stderr.seek(0)
        said = " ".join(self.stderr.read().decode(errors="replace").split())
        return ConnectionLostError(f"{what}: {said}" if said else what)
