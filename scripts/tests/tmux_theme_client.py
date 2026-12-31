r"""A terminal whose theme changes, for appearance_test.sh's tmux checks.

usage: tmux_theme_client.py <tmux> <socket> <home>

Attaches to session t in a pty and reports light, dark and light again as a
terminal does (CSI ? 997 ; 2 n = light, ; 1 n = dark). After each report the
links in the home, the styles tmux holds and the bar it draws have 5 s to
follow. Then both styles are unset and C-b R typed, the test's binding that
reloads the theme lines, which has 5 s to set them again.

Prints a line for each, "<light|dark|reload> ok" or what is wrong.
"""

# ruff: noqa: INP001, T201

import os
import pty
import select
import subprocess
import sys
import time
from collections.abc import Callable
from pathlib import Path

LINKS = {
    ".claude/themes/current.json": "variants/gruvbox-{}.json",
    ".config/zathura/theme": "gruvbox-{}",
}
STYLES = {
    "light": {
        "window-style": "bg=#ebdbb2",
        "status-style": "fg=#3c3836,bg=#d5c4a1",
    },
    "dark": {
        "window-style": "bg=#1d2021",
        "status-style": "fg=#ebdbb2,bg=#504945",
    },
}
# status-style's bg, as the pty is sent it.
BAR_SGR = {"light": b"48;2;213;196;161", "dark": b"48;2;80;73;69"}
REPORTS = {"light": b"\x1b[?997;2n", "dark": b"\x1b[?997;1n"}


class Client:
    """A tmux client in a pty, and what its server and home hold."""

    def __init__(self, tmux: str, socket: str, home: str) -> None:
        """Attach to session t."""
        self.tmux = [tmux, "-S", socket]
        self.home = Path(home)
        self.env = {"HOME": home, "PATH": "/usr/bin:/bin"}
        self.drawn = b""
        pid, self.tty = pty.fork()
        if pid == 0:
            env = self.env | {"TERM": "xterm-256color"}
            os.execve(tmux, [*self.tmux, "attach", "-t", "=t"], env)  # noqa: S606

    def run(self, *arguments: str) -> str:
        """Run a tmux command on the server; return what it prints."""
        return subprocess.run(  # noqa: S603
            [*self.tmux, *arguments],
            capture_output=True,
            check=True,
            text=True,
            env=self.env,
        ).stdout.strip()

    def send(self, keys: bytes) -> None:
        """Send tmux these bytes, forgetting what it drew before them."""
        self.drawn = b""
        os.write(self.tty, keys)

    def drain(self, seconds: float) -> None:
        """Take in what tmux draws for that long."""
        end = time.monotonic() + seconds
        while time.monotonic() < end:
            if select.select([self.tty], [], [], 0.1)[0]:
                self.drawn += os.read(self.tty, 65536)

    def styles(self) -> dict[str, str]:
        """Return the two styles; the first is a window option."""
        return {
            "window-style": self.run("show-options", "-gwv", "window-style"),
            "status-style": self.run("show-options", "-gv", "status-style"),
        }

    def wrong_styles(self, mode: str) -> dict[str, str]:
        """Return the styles that are not the mode's."""
        found = self.styles()
        return {k: v for k, v in found.items() if v != STYLES[mode][k]}

    def wrong(self, mode: str) -> dict[str, str]:
        """Return whatever has not followed to the mode."""
        wrong = self.wrong_styles(mode)
        for link, target in LINKS.items():
            path = self.home / link
            found = str(path.readlink()) if path.is_symlink() else "no link"
            if found != target.format(mode):
                wrong[link] = found
        if BAR_SGR[mode] not in self.drawn:
            wrong["drawn"] = f"no {BAR_SGR[mode]!r}"
        return wrong

    def settle(self, wrong: Callable[[str], dict[str, str]], mode: str) -> str:
        """Give it 5 s to have nothing wrong; return how that ended."""
        end = time.monotonic() + 5
        while (left := wrong(mode)) and time.monotonic() < end:
            self.drain(0.1)
        return f"not followed: {left}" if left else "ok"


def main() -> None:
    """Report each theme, then reload, and print how each went."""
    client = Client(*sys.argv[1:])
    client.drain(1)
    for mode in ("light", "dark", "light"):
        client.send(REPORTS[mode])
        print(mode, client.settle(client.wrong, mode), flush=True)

    client.run("set-option", "-wgu", "window-style")
    client.run("set-option", "-gu", "status-style")
    client.send(b"\x02R")
    print("reload", client.settle(client.wrong_styles, "light"), flush=True)


if __name__ == "__main__":
    main()
