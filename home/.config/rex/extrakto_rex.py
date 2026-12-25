#!/usr/bin/env python3
"""Rex floating-pane picker for words, paths, URLs, and lines via fzf.

The twin of tmux's extrakto_plugin.py (home/.config/tmux/extrakto/): its
filters, its keys and its fzf, over Rex panes. init.lua's `extrakto` action
runs it in a floating pane, on the machine of the server that owns the
session, with the ID of the pane the key was pressed in:

    extrakto_rex.py block:01a2...   REX_BLOCK is the picker's own pane
"""

# ruff: noqa: CPY001

import base64
import json
import os
import subprocess
import sys
import time
from pathlib import Path

HERE = Path(__file__).resolve().parent
sys.path[:0] = [
    str(HERE.parent / "tmux/extrakto"),
    str(HERE.parents[2] / "scripts/lib"),
]

from event_log import EventLog  # noqa: E402 - found by the path above
from extrakto import pick  # noqa: E402

HELP_PATH = HERE / "extrakto_help.md"
EXPECTED_ARGS = 2
TERMINAL = "com.superlogical.terminal"

INSERT_KEY = "enter"
COPY_KEY = "tab"
OPEN_KEY = "ctrl-o"
EDIT_KEY = "ctrl-e"
FILTER_KEY = "ctrl-f"
GRAB_KEY = "ctrl-g"
HELP_KEY = "ctrl-l"
FILTER_ORDER = ["word", "all", "line"]
GRAB_ORDER = ["tab", "session", "server"]
# Lines above a pane's screen that are taken with it, as tmux's "recent".
RECENT_HISTORY = 10
# rex processes started at once, two a pane.
BATCH = 32
COPY_TIMEOUT_S = 10

BOLD, YELLOW, OFF = "\033[1m", "\033[0;33m", "\033[0m"
KEYS = {
    INSERT_KEY: "insert",
    COPY_KEY: "copy",
    OPEN_KEY: "open",
    EDIT_KEY: "edit",
    FILTER_KEY: "filter",
    GRAB_KEY: "grab",
    HELP_KEY: "help",
}


class PickerError(Exception):
    """Rex is not in the state the picker was started for."""


def rex_all(commands: list[list[str]]) -> list[str]:
    """Run rex side by side on lists of arguments, a batch at a time, in order."""
    out: list[str] = []
    for start in range(0, len(commands), BATCH):
        procs = [
            subprocess.Popen(  # noqa: S603 - our own rex arguments
                # REX_SERVER names the server; a missing one is not started.
                ["rex", "--autostart=false", *args],  # noqa: S607 - init.lua's PATH
                stdout=subprocess.PIPE,
                encoding="utf-8",
                errors="ignore",
            )
            for args in commands[start : start + BATCH]
        ]
        for proc in procs:
            stdout, _ = proc.communicate()
            if proc.returncode:
                raise subprocess.CalledProcessError(proc.returncode, proc.args)
            out.append(stdout)
    return out


def rex(*args: str) -> str:
    """Run rex and return what it printed."""
    return rex_all([list(args)])[0]


def at(block: str) -> list[str]:
    """Name a pane to rex: its ID also stands for the session that holds it."""
    return ["-s", block, "-b", block]


def api(session: str, method: str, **request: object) -> list[str]:
    """Build rex's arguments for one API call in a session."""
    return ["api", "call", "-s", session, method, json.dumps(request)]


def cycle(order: list[str], current: str) -> str:
    """Return what follows `current` in `order`, the first after the last."""
    return order[(order.index(current) + 1) % len(order)]


def terminals(window: dict) -> list[dict]:
    """List a window's terminal panes, tiled and floating."""
    return [
        block
        for layer in window["layers"]
        for block in layer["blocks"]
        if block["creator_name"] == TERMINAL
    ]


def header(sel_filter: str, area: str) -> str:
    """Name the keys above the list, with the filter and the area now on."""
    now = {FILTER_KEY: sel_filter, GRAB_KEY: area}
    return ", ".join(
        f"{BOLD}{key.replace('ctrl-', '^')}{OFF}={name}"
        + (f" [{YELLOW}{BOLD}{now[key]}{OFF}]" if key in now else "")
        for key, name in KEYS.items()
    )


class Picker:
    """The fzf loop over the panes around one trigger pane."""

    def __init__(self, trigger: str, log: EventLog) -> None:
        """Find the trigger pane's tab."""
        self.trigger = trigger
        self.own = os.environ["REX_BLOCK"]
        self.log = log
        self.area = GRAB_ORDER[0]
        view = json.loads(rex(*api(trigger, "session.view")))
        for window in view["windows"]:
            if any(block["block_id"] == trigger for block in terminals(window)):
                self.window = window
                return
        msg = (
            f"{trigger} is not a terminal pane of session {view['session_id']}: "
            "open the picker from a terminal"
        )
        raise PickerError(msg)

    def panes(self) -> list[str]:
        """List the block IDs of the area's terminals, the trigger last."""
        if self.area == "tab":
            windows = [self.window]
        else:
            sessions = [self.trigger]
            if self.area == "server":
                listed = json.loads(rex("ls", "--json"))["sessions"]
                sessions = [session["session_id"] for session in listed]
            views = rex_all([api(session, "session.view") for session in sessions])
            windows = [
                window for view in views for window in json.loads(view)["windows"]
            ]
        blocks = [
            block["block_id"]
            for window in windows
            for block in terminals(window)
            if block["block_id"] not in (self.own, self.trigger)
        ]
        return [*blocks, self.trigger]

    def capture(self) -> str:
        """Return each pane's screen and the lines just above it, as one text."""
        started = time.monotonic()
        panes = self.panes()
        commands: list[list[str]] = []
        for block in panes:
            commands += [
                ["block", "call", *at(block), "size"],
                ["capture", *at(block), "--unwrap"],
            ]
        out = rex_all(commands)
        texts: list[str] = []
        for size, text in zip(out[0::2], out[1::2], strict=True):
            lines = text.split("\n")
            texts += lines[-(json.loads(size)["rows"] + RECENT_HISTORY + 1) :]
        self.log.note(
            f"captured {len(panes)} panes of the {self.area} "
            f"in {(time.monotonic() - started) * 1000:.0f} ms",
        )
        return "\n".join(texts)

    def insert(self, text: str) -> None:
        """Paste the text into the trigger pane, as the terminal pastes."""
        event = {"type": "paste", "payload": {"text": text}}
        rex(*api(self.trigger, "block.event", block_id=self.trigger, event=event))

    def copy(self, text: str) -> None:
        """Copy to the clipboard of the machine Rex's app is on, by OSC 52.

        Rex (1.0.1) sometimes sends no clipboard_written for a copy whose program
        exits right after it, so this returns once Rex has stored the copy.
        """
        if not text:
            return
        data = base64.b64encode(text.encode("utf-8")).decode("ascii")
        sys.stdout.write(f"\033]52;c;{data}\a")
        sys.stdout.flush()
        deadline = time.monotonic() + COPY_TIMEOUT_S
        while not self.has_copy():
            if time.monotonic() > deadline:
                msg = f"Rex did not take the copy within {COPY_TIMEOUT_S} s"
                raise PickerError(msg)
            time.sleep(0.02)

    def has_copy(self) -> bool:
        """Tell whether Rex holds a copy made in the picker's own pane."""
        args = ["block", "call", *at(self.own), "clipboard_read"]
        done = subprocess.run(  # noqa: S603 - our own rex arguments
            ["rex", "--autostart=false", *args],  # noqa: S607 - init.lua's PATH
            capture_output=True,
            encoding="utf-8",
            check=False,
        )
        if done.returncode == 0:
            return True
        if "no clipboard write is stored" in done.stderr:
            return False
        msg = f"rex clipboard_read failed: {done.stderr.strip()}"
        raise PickerError(msg)

    def edit(self, text: str) -> None:
        """Type the editor's command line at the trigger pane's prompt.

        $EDITOR is left to the shell there: this program has the server's
        environment, not the shell's.
        """
        rex("send", *at(self.trigger), "--", f"$EDITOR -- {text}")
        rex("send-key", *at(self.trigger), "enter")

    def act(self, key: str, text: str, sel_filter: str) -> str | None:
        """Do what the key asks: the filter of the next fzf run, or None to end."""
        if key == FILTER_KEY:
            return cycle(FILTER_ORDER, sel_filter)
        if key == GRAB_KEY:
            self.area = cycle(GRAB_ORDER, self.area)
            return sel_filter
        if key == HELP_KEY:
            subprocess.run(["clear"], check=True)  # noqa: S607
            subprocess.run(["less", "-+EF", HELP_PATH], check=True)  # noqa: S603, S607
            return sel_filter
        if key == INSERT_KEY:
            self.insert(text)
        elif key == COPY_KEY:
            self.copy(text)
        elif key == OPEN_KEY:
            rex("open", *text.split())
        elif key == EDIT_KEY:
            self.edit(text)
        self.log.note(f"{key or 'closed'}: {len(text)} characters, filter {sel_filter}")
        return None

    def run(self) -> None:
        """Run fzf until a key ends the picker."""
        self.log.note(f"opened for {self.trigger}")
        sel_filter: str | None = FILTER_ORDER[0]
        query = ""
        while sel_filter is not None:
            query, key, text = pick(
                "fzf",
                sel_filter,
                self.capture(),
                query=query,
                header=header(sel_filter, self.area),
                keys=",".join(KEYS),
            )
            sel_filter = self.act(key, text, sel_filter)


def main() -> None:
    """Run the picker; a failure stays on screen until Enter."""
    if len(sys.argv) != EXPECTED_ARGS:
        sys.exit("usage: extrakto_rex.py <trigger block>")
    log = EventLog.daily("extrakto_rex")
    try:
        Picker(sys.argv[1], log).run()
    except Exception:  # noqa: BLE001 - the pane closes with this program
        import traceback  # noqa: PLC0415 - error path only

        message = traceback.format_exc()
        log.note("ERROR " + message.replace("\n", " | "))
        print(message)  # noqa: T201
        input("extrakto failed (above). Enter closes this pane.")
        sys.exit(1)


if __name__ == "__main__":
    main()
