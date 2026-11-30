#!/usr/bin/env python3
"""Extract words, paths, URLs, and lines from terminal plaintext."""

# MIT LICENSE sits beside this file; os.path is kept over pathlib (~15 ms import).
# ruff: noqa: CPY001, PTH111, PTH118, PTH120

import os
import re
import sys
from configparser import ConfigParser, SectionProxy

SCRIPT_DIR = os.path.dirname(os.path.realpath(__file__))

MIN_LENGTH_DEFAULT = 5


class ExtraktoError(Exception):
    """Raised when extrakto configuration or filter lookup is invalid."""


class Extrakto:
    """Loaded regex filter definitions from extrakto.conf."""

    def __init__(
        self,
        *,
        min_length: int | None = None,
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

        self.min_length = min_length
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
        self.min_length = (
            extrakto.min_length
            if extrakto.min_length is not None
            else sect.getint("min_length", MIN_LENGTH_DEFAULT)
        )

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


def get_lines(
    text: str,
    *,
    min_length: int = MIN_LENGTH_DEFAULT,
    prefix_name: bool = False,
) -> list[str]:
    """Return stripped non-short lines from text."""
    lines: list[str] = []
    for raw_line in text.splitlines():
        line = raw_line.strip()
        if len(line) >= min_length:
            lines.append("line: " + line if prefix_name else line)
    return lines


def _parse_args() -> object:
    from argparse import ArgumentParser  # noqa: PLC0415 - CLI only

    parser = ArgumentParser(description="Extracts tokens from plaintext.")
    parser.add_argument(
        "--name",
        action="store_true",
        help="prefix filter name in the output",
    )
    parser.add_argument(
        "-w",
        "--words",
        action="store_true",
        help='extract "word" tokens',
    )
    parser.add_argument("-l", "--lines", action="store_true", help="extract lines")
    parser.add_argument(
        "--all",
        action="store_true",
        help="extract using all filters defined in extrakto.conf",
    )
    parser.add_argument(
        "-a",
        "--add",
        action="append",
        default=[],
        help="add custom filter",
    )
    parser.add_argument(
        "-p",
        "--paths",
        action="store_true",
        help="short for -a=path",
    )
    parser.add_argument(
        "-u",
        "--urls",
        action="store_true",
        help="short for -a=url",
    )
    parser.add_argument(
        "--alt",
        action="store_true",
        help=(
            "return alternate variants for each match "
            "(e.g. https://example.com and example.com)"
        ),
    )
    parser.add_argument("-r", "--reverse", action="store_true", help="reverse output")
    parser.add_argument("-m", "--min-length", help="minimum token length", type=int)
    parser.add_argument(
        "--warn-empty",
        action="store_true",
        help="warn if result is empty",
    )
    return parser.parse_args()


def main() -> None:
    """Run extrakto as a CLI reading stdin and printing matches."""
    args = _parse_args()
    run_list = [
        *(["word"] if args.words else []),
        *(["path"] if args.paths else []),
        *(["url"] if args.urls else []),
        *args.add,
    ]

    res: list[str] = []
    # Terminal output can contain invalid UTF-8 bytes.
    text = sys.stdin.buffer.read().decode("utf-8", "ignore")

    extrakto = Extrakto(
        min_length=args.min_length,
        alt=args.alt,
        prefix_name=args.name,
    )
    if args.all:
        run_list = extrakto.all()

    if args.lines:
        res += get_lines(text, min_length=args.min_length, prefix_name=args.name)

    for name in run_list:
        res += extrakto[name].filter(text)

    if res:
        if args.reverse:
            res.reverse()
        for item in dict.fromkeys(res):
            print(item)  # noqa: T201
    elif args.warn_empty:
        print("NO MATCH - use a different filter")  # noqa: T201


if __name__ == "__main__":
    try:
        main()
    except ExtraktoError as exc:
        print(exc, file=sys.stderr)  # noqa: T201
        sys.exit(1)
