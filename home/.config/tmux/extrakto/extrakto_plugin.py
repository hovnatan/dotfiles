#!/usr/bin/env python3
"""Tmux popup picker for words, paths, URLs, and lines via fzf."""

# MIT LICENSE sits beside this file; os.path/open kept over pathlib (~15 ms import).
# ruff: noqa: CPY001, PTH118, PTH120, PTH123

import os
import re
import subprocess
import sys

from extrakto import Extrakto, get_lines

SCRIPT_DIR = os.path.dirname(os.path.realpath(__file__))
HELP_PATH = os.path.join(SCRIPT_DIR, "HELP.md")
EXPECTED_ARGS = 2
PANE_META_FIELDS = 3

COLORS = {
    "RED": "\033[0;31m",
    "GREEN": "\033[0;32m",
    "BLUE": "\033[0;34m",
    "PURPLE": "\033[0;35m",
    "CYAN": "\033[0;36m",
    "WHITE": "\033[0;37m",
    "YELLOW": "\033[0;33m",
    "OFF": "\033[0m",
    "BOLD": "\033[1m",
}

DEFAULT_OPTIONS = {
    "@extrakto_clip_tool": "auto",
    "@extrakto_clip_mode": "bg",
    "@extrakto_clip_mode_order": "bg buffer",
    "@extrakto_clip_mode_key": "ctrl-t",
    "@extrakto_copy_key": "enter",
    "@extrakto_edit_key": "ctrl-e",
    "@extrakto_filter_key": "ctrl-f",
    "@extrakto_filter_order": "word all line",
    "@extrakto_fzf_header": "i c o e f g h",
    "@extrakto_fzf_layout": "default",
    "@extrakto_fzf_tool": "fzf",
    "@extrakto_fzf_unset_default_opts": "true",
    "@extrakto_grab_area": "window recent",
    "@extrakto_grab_area_order": "window recent,session recent,server recent",
    "@extrakto_grab_key": "ctrl-g",
    "@extrakto_help_key": "ctrl-l",
    "@extrakto_history_limit": "2000",
    "@extrakto_insert_key": "tab",
    "@extrakto_open_key": "ctrl-o",
    "@extrakto_open_tool": "auto",
    "@extrakto_alt": "all",
    "@extrakto_prefix_name": "all",
}


# One tmux call for every option: ~5 ms a call, and two dozen of them
# otherwise before fzf opens.
OPTIONS = [
    *DEFAULT_OPTIONS,
    "@extrakto_editor",
    "@extrakto_clip_tool_run",
]
option_values: dict[str, str] = {}


def _tmux_out(*args: str) -> str:
    return subprocess.check_output(  # noqa: S603 - our own tmux arguments
        ["tmux", *args],  # noqa: S607 - tmux from PATH
        universal_newlines=True,
        encoding="utf-8",
    )


def _tmux_run(*args: str) -> None:
    subprocess.run(  # noqa: S603 - our own tmux arguments
        ["tmux", *args],  # noqa: S607 - tmux from PATH
        check=True,
    )


def get_option_only(option: str) -> str:
    """Return a tmux option value (empty if unset), fetching all options once."""
    if not option_values:
        sep = "\x1f"
        values = (
            _tmux_out(
                "display-message",
                "-p",
                sep.join(f"#{{{name}}}" for name in OPTIONS),
            )
            .rstrip("\n")
            .split(sep)
        )
        if len(values) != len(OPTIONS):
            msg = (
                f"tmux gave {len(values)} option values for {len(OPTIONS)} options:"
                f" one holds the separator {sep!r}"
            )
            raise RuntimeError(msg)
        option_values.update(
            zip(OPTIONS, (value.strip() for value in values), strict=True),
        )
    return option_values[option]


def get_option(option: str) -> str:
    """Return a tmux option value, falling back to DEFAULT_OPTIONS."""
    option_value = get_option_only(option)
    if option_value:
        return option_value
    return DEFAULT_OPTIONS.get(option, "")


def fzf_sel(command: list[str], data: str) -> list[str]:
    """Run fzf on newline-delimited data and return its output lines."""
    proc = subprocess.Popen(  # noqa: S603 - configured fzf_tool with our flags
        command,
        stdin=subprocess.PIPE,
        stdout=subprocess.PIPE,
        stderr=None,
    )
    stdout, _ = proc.communicate(data.encode("utf-8") + b"\n")
    res = stdout.decode("utf-8").split("\n")
    return res[:-1]


def get_cap(sel_filter: str, data: str) -> str:
    """Extract deduplicated candidate strings for the active filter."""
    extrakto = None
    res: list[str] = []
    run_list: list[str] = []
    alt = get_option("@extrakto_alt")
    prefix_name = get_option("@extrakto_prefix_name")

    if sel_filter == "all":
        extrakto = Extrakto(
            alt=alt != "none",
            prefix_name=prefix_name != "none",
        )
        run_list = extrakto.all()
    elif sel_filter == "line":
        res += get_lines(data)
    else:
        extrakto = Extrakto(
            alt=alt == "any",
            prefix_name=prefix_name == "any",
        )
        run_list = [sel_filter]

    if extrakto is not None:
        for name in run_list:
            res += extrakto[name].filter(data)

    if not res:
        res = ["NO MATCH - use a different filter"]

    res.reverse()
    return "\n".join(dict.fromkeys(res))


def _get_wsl_clip_executable() -> str:
    import shutil  # noqa: PLC0415 - WSL only

    if shutil.which("clip.exe") is None:
        return "/mnt/c/Windows/System32/clip.exe"
    return "clip.exe"


def _resolve_clip_tool(clip_tool: str) -> str:
    if clip_tool != "auto":
        return clip_tool
    if sys.platform.startswith("linux"):
        with open("/proc/sys/kernel/osrelease", encoding="utf-8") as osrelease:
            if re.search(r"Microsoft|microsoft", osrelease.read()):
                return _get_wsl_clip_executable()
        if os.environ.get("XDG_SESSION_TYPE") == "wayland":
            return "wl-copy"
        return "xclip -i -selection clipboard >/dev/null"
    if sys.platform == "darwin":
        return "pbcopy"
    return clip_tool


def _resolve_open_tool(open_tool: str) -> str:
    if open_tool != "auto":
        return open_tool
    if sys.platform.startswith("linux"):
        return "xdg-open >/dev/null"
    if sys.platform == "darwin":
        return "open"
    return open_tool


class ExtraktoPlugin:
    """Interactive fzf picker bound to a trigger tmux pane."""

    def __init__(self, trigger_pane: str) -> None:
        """Load tmux options and initialize cycling tables."""
        self.trigger_pane = trigger_pane
        self.clip_tool = _resolve_clip_tool(get_option("@extrakto_clip_tool"))
        self.clip_mode = get_option_only("@extrakto_clip_tool_run") or get_option(
            "@extrakto_clip_mode",
        )
        self.clip_mode_key = get_option("@extrakto_clip_mode_key")
        self.copy_key = get_option("@extrakto_copy_key")
        self.edit_key = get_option("@extrakto_edit_key")
        self.editor = get_option("@extrakto_editor") or os.environ.get("EDITOR", "vi")
        self.filter_key = get_option("@extrakto_filter_key")
        self.fzf_header = get_option("@extrakto_fzf_header")
        self.fzf_layout = get_option("@extrakto_fzf_layout")
        self.fzf_tool = get_option("@extrakto_fzf_tool")
        self.grab_area = get_option("@extrakto_grab_area")
        self.grab_key = get_option("@extrakto_grab_key")
        self.help_key = get_option("@extrakto_help_key")
        self.insert_key = get_option("@extrakto_insert_key")
        self.open_key = get_option("@extrakto_open_key")
        self.open_tool = _resolve_open_tool(get_option("@extrakto_open_tool"))
        self.alt = get_option("@extrakto_alt")
        self.prefix_name = get_option("@extrakto_prefix_name")
        # Split at commas, as the area names hold spaces.
        self.grab_area_order = [
            area for area in get_option("@extrakto_grab_area_order").split(",") if area
        ]
        self.next_grab_area = self.prep_cycle(self.grab_area_order)

        filter_order = get_option("@extrakto_filter_order").split(" ")
        self.next_filter = self.prep_cycle(filter_order)
        self.next_filter["initial"] = filter_order[0]

        clip_mode_order = get_option("@extrakto_clip_mode_order").split(" ")
        self.next_clip_mode = self.prep_cycle(clip_mode_order)
        if self.clip_mode not in self.next_clip_mode:
            self.next_clip_mode[self.clip_mode] = clip_mode_order[0]

        if get_option("@extrakto_fzf_unset_default_opts") == "true":
            os.environ.pop("FZF_DEFAULT_OPTS", None)
            os.environ.pop("FZF_DEFAULT_OPTS_FILE", None)

    def prep_cycle(self, keys: list[str]) -> dict[str, str]:
        """Build a cyclic mapping from each item to the next."""
        count = len(keys)
        return {keys[i]: keys[(i + 1) % count] for i in range(count)}

    def copy(self, text: str) -> None:
        """Copy text using the active clipboard mode."""
        if self.clip_mode == "fg":
            # Foreground so OSC-52 escapes reach the outer terminal.
            _tmux_run("set-buffer", "--", text)
            _tmux_run("run-shell", f"tmux show-buffer|{self.clip_tool}")
        elif self.clip_mode == "tmux_osc52":
            _tmux_run("set-buffer", "-w", "--", text)
        elif self.clip_mode == "buffer":
            _tmux_run("set-buffer", "--", text)
        else:
            # Background so xclip does not block tmux.
            _tmux_run("set-buffer", "--", text)
            _tmux_run("run-shell", "-b", f"tmux show-buffer|{self.clip_tool}")

    def open(self, path: str) -> None:
        """Open the selected path or URL with the configured open tool."""
        if self.open_tool:
            _tmux_run("run-shell", "-b", f"cd -- $PWD; {self.open_tool} {path}")

    def get_capture_pane_start(self) -> str:
        """Return the -S start argument for tmux capture-pane."""
        if self.grab_area.endswith("recent"):
            return "-10"
        if self.grab_area.endswith("full"):
            history_limit = get_option("@extrakto_history_limit")
            return f"-{history_limit}"
        if self.grab_area.startswith(("window ", "session ", "server ")):
            return f"-{self.grab_area.split(' ', 1)[1]}"
        return f"-{self.grab_area}"

    def capture_panes(self) -> str:
        """Capture text from all panes in the active grab area."""
        capture_pane_start = self.get_capture_pane_start()
        recent = self.grab_area.endswith("recent")
        scope = {"window": [], "session": ["-s"], "server": ["-a"]}.get(
            self.grab_area.split(" ")[0],
        )
        panes: list[str] = []
        meta: dict[str, tuple[str, str, str]] = {}
        if scope is not None:
            fmt = (
                "#{pane_id}\t#{pane_in_mode}\t#{scroll_position}\t#{pane_height}"
                if recent
                else "#{pane_id}"
            )
            lines = _tmux_out(
                "list-panes",
                *scope,
                "-t",
                self.trigger_pane,
                "-F",
                fmt,
            ).splitlines()
            for line in lines:
                if recent:
                    pane_id, in_mode, scroll_pos, height = line.split("\t")
                    meta[pane_id] = (in_mode, scroll_pos, height)
                else:
                    pane_id = line
                if pane_id != self.trigger_pane:
                    panes.append(pane_id)
        elif recent:
            row = (
                _tmux_out(
                    "display-message",
                    "-p",
                    "-t",
                    self.trigger_pane,
                    "#{pane_in_mode}\t#{scroll_position}\t#{pane_height}",
                )
                .rstrip("\n")
                .split("\t")
            )
            if len(row) == PANE_META_FIELDS:
                meta[self.trigger_pane] = (row[0], row[1], row[2])
        # The trigger pane last.
        panes.append(self.trigger_pane)
        procs = [
            (
                cmd,
                subprocess.Popen(  # noqa: S603 - our own tmux capture-pane args
                    cmd,
                    stdout=subprocess.PIPE,
                    universal_newlines=True,
                    encoding="utf-8",
                ),
            )
            for cmd in (
                self.capture_pane_cmd(pane, capture_pane_start, meta.get(pane))
                for pane in panes
            )
        ]
        results = [(cmd, proc.communicate()[0], proc.returncode) for cmd, proc in procs]
        for cmd, out, rc in results:
            if rc != 0:
                raise subprocess.CalledProcessError(rc, cmd, out)
        return "\n".join(out for _, out, _ in results)

    def capture_pane_cmd(
        self,
        pane: str,
        capture_pane_start: str,
        pane_meta: tuple[str, str, str] | None = None,
    ) -> list[str]:
        """Build the tmux capture-pane command for one pane."""
        if pane_meta is not None:
            in_mode, scroll_pos, height = pane_meta
            if in_mode == "1" and scroll_pos and height:
                # In copy-mode, "recent" follows the currently visible viewport.
                scroll_position = int(scroll_pos)
                pane_height = int(height)
                start = int(capture_pane_start) - scroll_position
                end = (pane_height - 1) - scroll_position
                return [
                    "tmux",
                    "capture-pane",
                    "-pJ",
                    "-S",
                    str(start),
                    "-E",
                    str(end),
                    "-t",
                    pane,
                ]
        return ["tmux", "capture-pane", "-pJ", "-S", capture_pane_start, "-t", pane]

    def _build_header_template(self) -> str:
        bold = COLORS["BOLD"]
        off = COLORS["OFF"]
        yellow = COLORS["YELLOW"]
        entries: dict[str, str | None] = {
            "i": f"{bold}{self.insert_key}{off}=insert",
            "c": f"{bold}{self.copy_key}{off}=copy",
            "o": f"{bold}{self.open_key}{off}=open" if self.open_tool else None,
            "e": f"{bold}{self.edit_key}{off}=edit",
            "f": f"{bold}{self.filter_key}{off}=filter [{yellow}{bold}:filter:{off}]",
            "g": f"{bold}{self.grab_key}{off}=grab [{yellow}{bold}:ga:{off}]",
            "m": (
                f"{bold}{self.clip_mode_key}{off}=clip [{yellow}{bold}:clip_mode:{off}]"
            ),
            "h": f"{bold}{self.help_key}{off}=help",
        }
        parts = [
            entries.get(token, "(config error)") for token in self.fzf_header.split(" ")
        ]
        return ", ".join(part for part in parts if part is not None)

    def _format_selection(self, sel_filter: str, selection: list[str]) -> str:
        if (self.prefix_name == "all" and sel_filter == "all") or (
            self.prefix_name == "any"
        ):
            selection = [next(iter(s.split(": ", 1)[1:2]), s) for s in selection]
        if sel_filter in ("all", "line"):
            return "\n".join(selection)
        return " ".join(selection)

    def _handle_key(self, key: str, text: str, sel_filter: str) -> str | None:
        next_filter: str | None = None
        if key == self.copy_key:
            self.copy(text)
        elif key == self.insert_key:
            _tmux_run("set-buffer", "--", text)
            _tmux_run("paste-buffer", "-p", "-t", self.trigger_pane)
        elif key == self.filter_key:
            next_filter = self.next_filter[sel_filter]
        elif key == self.clip_mode_key:
            self.clip_mode = self.next_clip_mode[self.clip_mode]
            next_filter = sel_filter
        elif key == self.grab_key:
            self.grab_area = self.next_grab_area.get(
                self.grab_area,
                self.grab_area_order[0],
            )
            next_filter = sel_filter
        elif key == self.open_key:
            self.open(text)
        elif key == self.edit_key:
            _tmux_run(
                "if-shell",
                "-t",
                self.trigger_pane,
                "-F",
                "#{pane_in_mode}",
                f"send-keys -t {self.trigger_pane} -X cancel",
                ";",
                "send-keys",
                "-t",
                self.trigger_pane,
                f"{self.editor} -- {text}",
                "C-m",
            )
        elif key == self.help_key:
            subprocess.run(["clear"], check=True)  # noqa: S607
            subprocess.run(["less", "-+EF", HELP_PATH], check=True)  # noqa: S603, S607
            next_filter = sel_filter
        return next_filter

    def capture(self) -> int:
        """Run the interactive fzf selection loop until an action finishes."""
        sel_filter = self.next_filter["initial"]
        header_tmpl = self._build_header_template()
        expect_keys = (
            f"{self.insert_key},{self.copy_key},{self.filter_key},"
            f"{self.edit_key},{self.open_key},{self.grab_key},"
            f"{self.help_key},{self.clip_mode_key}"
        )

        query = ""
        while True:
            header = (
                header_tmpl.replace(":ga:", self.grab_area)
                .replace(":filter:", sel_filter)
                .replace(":clip_mode:", self.clip_mode)
                .replace("ctrl-", "^")
            )
            fzf_cmd = [
                self.fzf_tool,
                "--multi",
                "--print-query",
                f"--query={query}",
                f"--header={header}",
                "--expect=ctrl-c,ctrl-g,esc",
                f"--expect={expect_keys}",
                "--tiebreak=index",
                f"--layout={self.fzf_layout}",
                "--no-info",
            ]
            try:
                query, key, *selection = fzf_sel(
                    fzf_cmd,
                    get_cap(sel_filter, self.capture_panes()),
                )
            except Exception:  # noqa: BLE001 - keep popup error visible and copyable
                import traceback  # noqa: PLC0415 - error path only

                msg = (
                    f"{fzf_cmd}\n"
                    f"{traceback.format_exc()}\n"
                    "error: unable to extract - check/report errors above\n"
                    "If fzf is not found you need to set the fzf path in options."
                )
                print(msg)  # noqa: T201
                confirm = input("Copy this message to the clipboard? [Y/n]")
                if confirm != "n":
                    self.copy(msg)
                sys.exit(0)

            text = self._format_selection(sel_filter, selection)
            next_filter = self._handle_key(key, text, sel_filter)
            if next_filter is None:
                return 0
            sel_filter = next_filter


if __name__ == "__main__":
    if len(sys.argv) != EXPECTED_ARGS:
        sys.exit("usage: extrakto_plugin.py <trigger pane>")
    ExtraktoPlugin(sys.argv[1]).capture()
