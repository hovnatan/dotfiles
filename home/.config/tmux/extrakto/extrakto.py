"""Extract words, paths, URLs, and lines from terminal plaintext."""

# MIT LICENSE sits beside this file; os.path is kept over pathlib (~15 ms import).
# ruff: noqa: INP001, CPY001, PTH111, PTH118, PTH120

import os
import re
import subprocess
from configparser import ConfigParser, SectionProxy

SCRIPT_DIR = os.path.dirname(os.path.realpath(__file__))

MIN_LENGTH_DEFAULT = 5


class ExtraktoError(Exception):
    """Raised for an invalid configuration or filter, or a failed fzf run."""


class Extrakto:
    """Loaded regex filter definitions from extrakto.conf."""

    def __init__(
        self,
        *,
        alt: bool = False,
        prefix_name: bool = False,
    ) -> None:
        """Load built-in and optional user filter definitions."""
        conf = ConfigParser(interpolation=None)
        default_conf = os.path.join(SCRIPT_DIR, "extrakto.conf")
        user_conf = os.path.join(
            os.path.expanduser("~/.config"),
            "extrakto/extrakto.conf",
        )

        conf.read([default_conf, user_conf], encoding="utf-8")
        sections = conf.sections()

        if "path" not in sections or "url" not in sections:
            msg = "extrakto.conf incomplete, path and url must exist"
            raise ExtraktoError(msg)

        self.alt = alt
        self.prefix_name = prefix_name

        self.in_all: list[str] = []
        self.fdict: dict[str, FilterDef] = {}

        for name in sections:
            sect = conf[name]
            if sect.getboolean("in_all", fallback=True):
                self.in_all.append(name)
            if sect.getboolean("enabled", fallback=True):
                self.fdict[name] = FilterDef(self, name, sect)

    def __getitem__(self, key: str) -> "FilterDef":
        """Return the named filter or raise ExtraktoError."""
        if key not in self.fdict:
            msg = f"Unknown filter {key}"
            raise ExtraktoError(msg)
        return self.fdict[key]

    def all(self) -> list[str]:
        """Return the names of filters included in the 'all' mode."""
        return self.in_all

    def keys(self) -> list[str]:
        """Return all enabled filter names."""
        return list(self.fdict.keys())


class FilterDef:
    """One regex-based token filter from extrakto.conf."""

    def __init__(
        self,
        extrakto: Extrakto,
        name: str,
        sect: SectionProxy,
    ) -> None:
        """Initialize filter settings from a config section."""
        self.extrakto = extrakto
        self.name = name
        self.regex = sect.get("regex") or ""
        self.exclude = sect.get("exclude", "")
        self.lstrip = sect.get("lstrip", "")
        self.rstrip = sect.get("rstrip", "")
        self.alt = [sect[f"alt{i}"] for i in range(2, 10) if f"alt{i}" in sect]
        self.min_length = sect.getint("min_length", MIN_LENGTH_DEFAULT)

    def _append(self, res: list[str], name: str, value: str) -> None:
        if self.extrakto.prefix_name:
            res.append(f"{name}: {value}")
        else:
            res.append(value)

    def filter(self, text: str) -> list[str]:
        """Extract all matching tokens from text."""
        res: list[str] = []
        for m in re.finditer(self.regex, "\n" + text, flags=re.IGNORECASE):
            item = "".join(filter(None, m.groups()))
            if self.lstrip:
                item = item.lstrip(self.lstrip)
            if self.rstrip:
                item = item.rstrip(self.rstrip)

            if len(item) < self.min_length:
                continue
            if self.exclude and re.search(self.exclude, item, re.IGNORECASE):
                continue

            if self.extrakto.alt:
                for i, altre in enumerate(self.alt):
                    alt_match = re.search(altre, item)
                    if alt_match:
                        self._append(res, f"{self.name}{i + 2}", alt_match[1])
            self._append(res, self.name, item)
        return res


def get_lines(text: str) -> list[str]:
    """Return stripped non-short lines from text."""
    lines = (line.strip() for line in text.splitlines())
    return [line for line in lines if len(line) >= MIN_LENGTH_DEFAULT]


def _candidates(sel_filter: str, data: str, *, alt: str, prefix_name: str) -> str:
    """Extract deduplicated candidate strings for the filter, newest first."""
    if sel_filter == "line":
        res = get_lines(data)
    elif sel_filter == "all":
        extrakto = Extrakto(alt=alt != "none", prefix_name=prefix_name != "none")
        res = [item for name in extrakto.all() for item in extrakto[name].filter(data)]
    else:
        extrakto = Extrakto(alt=alt == "any", prefix_name=prefix_name == "any")
        res = extrakto[sel_filter].filter(data)
    res = res or ["NO MATCH - use a different filter"]
    return "\n".join(dict.fromkeys(reversed(res)))


def _format_selection(sel_filter: str, selection: list[str], prefix_name: str) -> str:
    """Join the picked candidates into one text, without the filter names."""
    if (prefix_name == "all" and sel_filter == "all") or prefix_name == "any":
        selection = [item.split(": ", 1)[-1] for item in selection]
    return ("\n" if sel_filter in ("all", "line") else " ").join(selection)


def pick(  # noqa: PLR0913 - one fzf run
    fzf: str,
    sel_filter: str,
    data: str,
    *,
    query: str,
    header: str,
    keys: str,
    alt: str = "all",
    prefix_name: str = "all",
    layout: str = "default",
) -> tuple[str, str, str]:
    """Run fzf once over what the filter finds in the data.

    Shared by extrakto_plugin.py (tmux) and home/.config/rex/extrakto_rex.py
    (Rex). Returns the query as fzf left it, the key that ended it and the
    picked text. alt and prefix_name are @extrakto_alt and
    @extrakto_prefix_name: "all", "any" or "none".
    """
    command = [
        fzf,
        "--multi",
        "--print-query",
        f"--query={query}",
        f"--header={header}",
        "--expect=ctrl-c,ctrl-g,esc",
        f"--expect={keys}",
        "--tiebreak=index",
        f"--layout={layout}",
        "--no-info",
    ]
    candidates = _candidates(sel_filter, data, alt=alt, prefix_name=prefix_name)
    proc = subprocess.run(  # noqa: S603 - the configured fzf with our flags
        command,
        input=candidates.encode("utf-8") + b"\n",
        stdout=subprocess.PIPE,
        check=False,
    )
    try:
        query, key, *selection = proc.stdout.decode("utf-8").split("\n")[:-1]
    except ValueError as exc:
        msg = f"{command} printed no query and key: exit {proc.returncode}"
        raise ExtraktoError(msg) from exc
    return query, key, _format_selection(sel_filter, selection, prefix_name)
