#!/usr/bin/env python3
"""Merge public defaults and [[remote_hosts]] into ~/.agentsview/config.toml.

    agentsview_config_merge.py [--skip-host HOST ...] CONFIG DEFAULTS [SOURCE ...]

AgentsView writes machine-local secrets (auth_token, cursor_secret) and UI
settings into ~/.agentsview/config.toml (mode 0600, serialized with
config.toml.lock), so it stays a local file rather than a symlink into any
dotfiles repo. Public defaults live in agentsview/config.toml here and
declarative [[remote_hosts]] fragments live in the private repos, merged on
install.

Managed keys, tables and [[remote_hosts]] entries are updated in place while
preserving untouched keys, tables, comments and hand-added remote hosts. The
write is kept only if tomllib reads the result as the old data with the merged
changes, and a CONFIG that is a symlink is refused.
"""

# A script invoked by path, no license header, as in scripts/.
# ruff: noqa: CPY001

import argparse
import fcntl
import json
import os
import re
import sys
from collections.abc import Iterator
from pathlib import Path

try:
    import tomllib
except ImportError as exc:
    msg = (
        "agentsview_config_merge.py needs Python 3.11+ (tomllib); "
        "it is in nix/flake.nix"
    )
    raise SystemExit(msg) from exc

sys.path.insert(0, str(Path(__file__).resolve().parent / "lib"))
from event_log import EventLog
from write_atomic import write_atomic

ALLOWED_HOST_KEYS = frozenset(
    {"host", "transport", "destination", "url", "token", "interval"},
)
FORBIDDEN_DEFAULT_KEYS = frozenset(
    {
        "auth_token",
        "cursor_admin_api_key",
        "cursor_secret",
        "github_token",
        "remote_hosts",
    },
)
VALID_ZOOM_LEVELS = frozenset({67, 75, 80, 90, 100, 110, 120, 125, 130, 150, 175, 200})
REMOTE_HOSTS_HEADER = re.compile(
    r"^[ \t]*\[\[[ \t]*remote_hosts[ \t]*\]\][ \t]*(?:#.*)?$",
)
ANY_TABLE_HEADER = re.compile(r"^[ \t]*\[", re.MULTILINE)


def _validate_host(raw: object, source: Path, index: int) -> dict[str, str]:
    """Validate one [[remote_hosts]] table from `source`."""
    where = f"{source}: remote_hosts[{index}]"
    if not isinstance(raw, dict):
        msg = f"{where}: expected a table"
        raise TypeError(msg)
    unknown = sorted(set(raw) - ALLOWED_HOST_KEYS)
    if unknown:
        msg = f"{where}: unknown key(s): {', '.join(unknown)}"
        raise ValueError(msg)
    for key, value in raw.items():
        if not isinstance(value, str):
            msg = f"{where}: {key!r} must be a string"
            raise TypeError(msg)
    host = raw.get("host", "")
    if not host:
        msg = f"{where}: 'host' is required and must be non-empty"
        raise ValueError(msg)
    _validate_transport(raw, where, host)
    return raw


def _validate_transport(raw: dict[str, str], where: str, host: str) -> None:
    """Enforce AgentsView's per-transport field rules on one host entry."""
    transport = raw.get("transport", "http")
    if transport == "ssh":
        for forbidden in ("url", "token"):
            if forbidden in raw:
                msg = f"{where}: ssh transport cannot set {forbidden!r}"
                raise ValueError(msg)
        destination = raw.get("destination") or host
        if destination.startswith("-"):
            msg = f"{where}: ssh destination {destination!r} must not start with '-'"
            raise ValueError(msg)
        return
    if transport == "http":
        if "destination" in raw:
            msg = f"{where}: http transport cannot set 'destination'"
            raise ValueError(msg)
        for required in ("url", "token"):
            if not raw.get(required):
                msg = f"{where}: http transport requires {required!r}"
                raise ValueError(msg)
        return
    msg = f"{where}: transport must be 'http' or 'ssh', got {transport!r}"
    raise ValueError(msg)


def load_defaults(source: Path) -> dict[str, object]:
    """Load and validate a public defaults TOML file."""
    data = tomllib.loads(source.read_text(encoding="utf-8"))
    forbidden = sorted(set(data) & FORBIDDEN_DEFAULT_KEYS)
    if forbidden:
        msg = f"{source}: key(s) not allowed in defaults: {', '.join(forbidden)}"
        raise ValueError(msg)
    if "zoom_level" in data:
        zoom = data["zoom_level"]
        if isinstance(zoom, bool) or not isinstance(zoom, int):
            msg = f"{source}: 'zoom_level' must be an integer"
            raise TypeError(msg)
        if zoom not in VALID_ZOOM_LEVELS:
            msg = f"{source}: invalid 'zoom_level' {zoom}"
            raise ValueError(msg)
    return data


def load_remote_hosts(
    sources: list[Path],
    skip_hosts: set[str],
) -> list[dict[str, str]]:
    """Load and validate [[remote_hosts]] entries from every source file."""
    hosts: list[dict[str, str]] = []
    seen: dict[str, Path] = {}
    for source in sources:
        data = tomllib.loads(source.read_text(encoding="utf-8"))
        unknown = sorted(set(data) - {"remote_hosts"})
        if unknown:
            msg = f"{source}: unexpected top-level key(s): {', '.join(unknown)}"
            raise ValueError(msg)
        raw_hosts = data.get("remote_hosts", [])
        if not isinstance(raw_hosts, list):
            msg = f"{source}: 'remote_hosts' must be an array of tables"
            raise TypeError(msg)
        for index, raw in enumerate(raw_hosts):
            entry = _validate_host(raw, source, index)
            host = entry["host"]
            if host in seen:
                msg = f"duplicate remote host {host!r} in {seen[host]} and {source}"
                raise ValueError(msg)
            seen[host] = source
            if host not in skip_hosts:
                hosts.append(entry)
    return hosts


def _toml_value(value: object) -> str:
    """Format a scalar or flat scalar list as TOML."""
    if isinstance(value, bool):
        return "true" if value else "false"
    if isinstance(value, (int, float)):
        return str(value)
    if isinstance(value, str):
        return json.dumps(value, ensure_ascii=False)
    if isinstance(value, list):
        return "[" + ", ".join(_toml_value(item) for item in value) + "]"
    msg = f"unsupported TOML value type: {type(value).__name__}"
    raise TypeError(msg)


def _format_remote_hosts(hosts: list[dict[str, object]]) -> str:
    """Serialize `hosts` as [[remote_hosts]] TOML tables."""
    return "\n".join(
        "[[remote_hosts]]\n"
        + "".join(f"{key} = {_toml_value(value)}\n" for key, value in entry.items())
        for entry in hosts
    )


def _strip_remote_hosts_blocks(text: str) -> str:
    """Remove top-level [[remote_hosts]] blocks from `text`."""
    kept: list[str] = []
    in_block = False
    for line in text.splitlines(keepends=True):
        if REMOTE_HOSTS_HEADER.match(line):
            in_block = True
            continue
        if in_block and ANY_TABLE_HEADER.match(line):
            in_block = False
        if not in_block:
            kept.append(line)
    return "".join(kept)


def _merge_host_lists(
    existing: list[object],
    managed: list[dict[str, str]],
) -> list[dict[str, object]]:
    """Update managed hosts in place and append new ones; keep unmanaged hosts."""
    managed_by_host = {entry["host"]: entry for entry in managed}
    merged: list[dict[str, object]] = []
    seen: set[str] = set()
    for entry in existing:
        if not isinstance(entry, dict) or not isinstance(entry.get("host"), str):
            msg = "existing remote_hosts contains a malformed entry"
            raise TypeError(msg)
        host = entry["host"]
        if host in managed_by_host:
            if host in seen:
                msg = f"duplicate remote host {host!r} in existing config"
                raise ValueError(msg)
            merged.append(managed_by_host[host])
            seen.add(host)
        else:
            merged.append(entry)
    merged.extend(entry for entry in managed if entry["host"] not in seen)
    return merged


def _deep_merge_dicts(
    base: dict[str, object],
    overlay: dict[str, object],
) -> dict[str, object]:
    """Recursively merge `overlay` into a copy of `base`."""
    result = dict(base)
    for key, value in overlay.items():
        if isinstance(value, dict):
            current = result.get(key, {})
            if not isinstance(current, dict):
                msg = f"existing {key!r} is not a table"
                raise TypeError(msg)
            result[key] = _deep_merge_dicts(current, value)
        else:
            result[key] = value
    return result


def _changes(
    defaults: dict[str, object],
    before: dict[str, object],
    path: tuple[str, ...] = (),
) -> Iterator[tuple[tuple[str, ...], dict[str, object]]]:
    """Yield each table's path with those of its `defaults` that `before` lacks."""
    updates = {
        key: value
        for key, value in defaults.items()
        if not isinstance(value, dict) and before.get(key) != value
    }
    if updates:
        yield path, updates
    for key, value in defaults.items():
        if isinstance(value, dict):
            yield from _changes(value, before.get(key, {}), (*path, key))


def _append_block(text: str, block: str) -> str:
    """Return `text` with `block` at its end, a blank line between them."""
    kept = text.rstrip("\n")
    return f"{kept}\n\n{block}" if kept else block


def _set_keys(text: str, path: tuple[str, ...], updates: dict[str, object]) -> str:
    """Set `updates` in the table at `path` (() is the top level), adding it if new."""
    start = 0
    if path:
        dotted = ".".join(path)
        header = re.compile(
            rf"^[ \t]*\[[ \t]*{re.escape(dotted)}[ \t]*\][ \t]*(?:#.*)?$",
            re.MULTILINE,
        )
        if found := header.search(text):
            start = found.end()
        else:
            text = _append_block(text, f"[{dotted}]")
            start = len(text)
    following = ANY_TABLE_HEADER.search(text, start)
    end = following.start() if following else len(text)
    body, added = text[start:end], ""
    for key, value in updates.items():
        line = f"{key} = {_toml_value(value)}"
        assignment = rf"^([ \t]*){re.escape(key)}[ \t]*=.*$"
        if found := re.search(assignment, body, re.MULTILINE):
            body = body[: found.end(1)] + line + body[found.end() :]
        else:
            added += f"{line}\n"
    if added:
        body = body.rstrip()
        body = (f"{body}\n" if body or path else "") + added
        if following:
            body += "\n"
    return text[:start] + body + text[end:]


def merge_config(
    text: str,
    defaults: dict[str, object],
    managed_hosts: list[dict[str, str]],
) -> str:
    """Return `text` with `defaults` and `managed_hosts` merged in."""
    before = tomllib.loads(text)
    expected = _deep_merge_dicts(before, defaults)
    existing_hosts = before.get("remote_hosts", [])
    if not isinstance(existing_hosts, list):
        msg = "existing 'remote_hosts' is not an array of tables"
        raise TypeError(msg)
    hosts = _merge_host_lists(existing_hosts, managed_hosts)

    merged = text
    for path, updates in _changes(defaults, before):
        merged = _set_keys(merged, path, updates)
    if hosts != existing_hosts:
        expected["remote_hosts"] = hosts
        merged = _append_block(
            _strip_remote_hosts_blocks(merged),
            _format_remote_hosts(hosts),
        )

    try:
        ok = tomllib.loads(merged) == expected
    except tomllib.TOMLDecodeError:
        ok = False
    if not ok:
        msg = (
            "cannot update config in place: write managed keys as plain lines "
            "and hosts as [[remote_hosts]] table blocks, then re-run"
        )
        raise ValueError(msg)
    return merged


def sync_config(
    path: Path,
    defaults_file: Path,
    host_sources: list[Path],
    skip_hosts: set[str],
) -> str | None:
    """Merge defaults and remote hosts into `path`; return status or None."""
    if path.is_symlink():
        msg = f"{path} is a symlink to {path.readlink()}; refusing to replace it"
        raise ValueError(msg)
    defaults = load_defaults(defaults_file)
    managed_hosts = load_remote_hosts(host_sources, skip_hosts)
    path.parent.mkdir(mode=0o700, parents=True, exist_ok=True)
    lock_path = path.with_name(f"{path.name}.lock")
    lock_fd = os.open(lock_path, os.O_CREAT | os.O_RDWR, 0o600)
    try:
        fcntl.flock(lock_fd, fcntl.LOCK_EX)
        text = path.read_text(encoding="utf-8") if path.exists() else ""
        merged = merge_config(text, defaults, managed_hosts)
        if merged == text:
            return None
        write_atomic(path, merged, mode=0o600)
    finally:
        os.close(lock_fd)
    parts = [", ".join(defaults)]
    if managed_hosts:
        names = ", ".join(entry["host"] for entry in managed_hosts)
        parts.append(f"remote_hosts: {names}")
    return f"agentsview: updated {path} ({'; '.join(parts)})"


def main() -> None:
    """Run from the command line."""
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument("config", type=Path)
    parser.add_argument("defaults", type=Path, help="public defaults TOML file")
    parser.add_argument(
        "--skip-host",
        action="append",
        default=[],
        metavar="HOST",
        help="ignore remote_hosts entries matching HOST (repeatable)",
    )
    parser.add_argument("sources", nargs="*", type=Path, metavar="SOURCE")
    args = parser.parse_args()
    message = sync_config(
        args.config,
        args.defaults,
        args.sources,
        set(args.skip_host),
    )
    if message:
        EventLog.start("agentsview_config_merge", echo=None).note(message)
        sys.stdout.write(f"{message}\n")


if __name__ == "__main__":
    main()
