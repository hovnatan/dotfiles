#!/usr/bin/env python3
"""Set top-level string keys in ~/.codex/config.toml, leaving the rest as it is.

    codex_config_merge.py CONFIG KEY=VALUE [KEY=VALUE ...]

Codex and the ChatGPT app keep machine-local state in the file (app paths,
projects, marketplaces, notify), so it is a local file, not a link into this
repo. A key is set by rewriting its `key = ...` line, or by a new line at the
top, and the edit is kept only if tomllib reads the result as the old data
with the new values: a key written any other way (a multi-line string, a
quoted key) is refused, not guessed at. So is a CONFIG that is a symlink: the
file it points at is somebody else's.
"""

# A script invoked by path, no license header, as in scripts/.
# ruff: noqa: CPY001

import argparse
import json
import re
import sys
from pathlib import Path

try:
    import tomllib
except ImportError as exc:
    msg = "codex_config_merge.py needs Python 3.11+ (tomllib); it is in nix/flake.nix"
    raise SystemExit(msg) from exc

sys.path.insert(0, str(Path(__file__).resolve().parent / "lib"))
from event_log import EventLog
from write_atomic import write_atomic


def merge_top_level_strings(text: str, defaults: dict[str, str]) -> str:
    """Return `text` with each of `defaults` set at the top level."""
    before = tomllib.loads(text)
    merged, added = text, ""
    for key, value in defaults.items():
        if before.get(key) == value:
            continue
        line = f"{key} = {json.dumps(value, ensure_ascii=False)}"
        if key not in before:
            added += f"{line}\n"
        elif found := re.search(rf"^[ \t]*{key}[ \t]*=.*$", merged, re.MULTILINE):
            merged = merged[: found.start()] + line + merged[found.end() :]
    if added and text:
        added += "\n"
    merged = added + merged
    try:
        ok = tomllib.loads(merged) == before | defaults
    except tomllib.TOMLDecodeError:
        ok = False
    if not ok:
        msg = (
            f"cannot set {', '.join(defaults)} in place: write each as one "
            '`key = "value"` line above the first [table], then re-run'
        )
        raise ValueError(msg)
    return merged


def sync_config(path: Path, defaults: dict[str, str]) -> str | None:
    """Set `defaults` in the file at `path`; return what was done, None for nothing."""
    if path.is_symlink():
        msg = f"{path} is a symlink to {path.readlink()}; refusing to replace it"
        raise ValueError(msg)
    text = path.read_text(encoding="utf-8") if path.exists() else ""
    merged = merge_top_level_strings(text, defaults)
    if merged == text:
        return None
    path.parent.mkdir(parents=True, exist_ok=True)
    write_atomic(path, merged, mode=0o600)
    return f"codex: updated {path} ({', '.join(defaults)})"


def _assignment(item: str) -> tuple[str, str]:
    key, eq, value = item.partition("=")
    if not eq or not re.fullmatch(r"[A-Za-z0-9_-]+", key):
        msg = f"expected KEY=VALUE with a bare TOML key, got {item!r}"
        raise argparse.ArgumentTypeError(msg)
    return key, value


def main() -> None:
    """Run from the command line."""
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument("config", type=Path)
    parser.add_argument("assignments", nargs="+", type=_assignment, metavar="KEY=VALUE")
    args = parser.parse_args()
    message = sync_config(args.config, dict(args.assignments))
    if message:
        EventLog.start("codex_config_merge", echo=None).note(message)
        sys.stdout.write(f"{message}\n")


if __name__ == "__main__":
    main()
