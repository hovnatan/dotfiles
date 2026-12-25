#!/usr/bin/env python3
"""scripts/agentsview_config_merge.py, run as configs.sh runs it, on temp files.

python3 agentsview_config_merge_test.py <repo> <event log>
"""

# A test script, not a package: asserts are its checks.
# Each check is named for what it shows, so its name is its docstring.
# ruff: noqa: S101, CPY001, D103, S603

import os
import subprocess
import sys
import tempfile
import tomllib
from pathlib import Path

sys.path.insert(0, f"{sys.argv[1]}/scripts/lib")
from event_log import EventLog

REPO, LOG = Path(sys.argv[1]), Path(sys.argv[2])
log = EventLog(LOG.open("a", buffering=1, encoding="utf-8"), sys.stdout).note

SSH_SOURCE = '[[remote_hosts]]\nhost = "vm1"\ntransport = "ssh"\ninterval = "15m"\n'
DEFAULTS_SOURCE = "zoom_level = 120\n\n[vector]\nenabled = true\n"


def merge(
    cfg: Path,
    defaults: Path,
    *sources: Path,
    skip_hosts: tuple[str, ...] = (),
) -> subprocess.CompletedProcess[str]:
    """Run the script on `cfg`, its event log under a throwaway HOME."""
    skips = [arg for host in skip_hosts for arg in ("--skip-host", host)]
    script = REPO / "scripts/agentsview_config_merge.py"
    return subprocess.run(
        [sys.executable, script, *skips, cfg, defaults, *sources],
        env={**os.environ, "HOME": str(cfg.parent)},
        capture_output=True,
        text=True,
        check=False,
    )


def write_source(work: Path, name: str, content: str) -> Path:
    src = work / name
    src.write_text(content, encoding="utf-8")
    return src


def merged(
    cfg: Path,
    defaults: Path,
    *sources: Path,
    skip_hosts: tuple[str, ...] = (),
) -> dict[str, object]:
    r = merge(cfg, defaults, *sources, skip_hosts=skip_hosts)
    assert r.returncode == 0, r.stderr
    assert not cfg.is_symlink()
    assert oct(cfg.stat().st_mode)[-3:] == "600"
    return tomllib.loads(cfg.read_text(encoding="utf-8"))


def test_missing_file_created_then_idempotent(work: Path) -> None:
    defaults = write_source(work, "defaults.toml", DEFAULTS_SOURCE)
    src = write_source(work, "remote.toml", SSH_SOURCE)
    cfg = work / ".agentsview/config.toml"
    data = merged(cfg, defaults, src)
    assert data == {
        "zoom_level": 120,
        "vector": {"enabled": True},
        "remote_hosts": [
            {"host": "vm1", "transport": "ssh", "interval": "15m"},
        ],
    }
    assert oct(cfg.parent.stat().st_mode)[-3:] == "700"
    mtime = cfg.stat().st_mtime_ns
    r = merge(cfg, defaults, src)
    assert (r.returncode, r.stdout, cfg.stat().st_mtime_ns) == (0, "", mtime), r


def test_defaults_then_a_host_keep_the_rest(work: Path) -> None:
    defaults = write_source(work, "defaults.toml", DEFAULTS_SOURCE)
    cfg = work / "config.toml"
    cfg.write_text(
        "# keep comment\n"
        'auth_token = "local-token"\n'
        'chart_palette = "agentsview"\n'
        'cursor_secret = "local-secret"\n'
        "\n"
        "[vector]\n"
        "  enabled = false\n"
        "  other_opt = 7\n",
        encoding="utf-8",
    )
    data = merged(cfg, defaults)
    assert data == {
        "auth_token": "local-token",
        "chart_palette": "agentsview",
        "cursor_secret": "local-secret",
        "zoom_level": 120,
        "vector": {"enabled": True, "other_opt": 7},
    }

    src = write_source(work, "remote.toml", SSH_SOURCE)
    hosts = [{"host": "vm1", "transport": "ssh", "interval": "15m"}]
    assert merged(cfg, defaults, src) == data | {"remote_hosts": hosts}
    assert "# keep comment\n" in cfg.read_text(encoding="utf-8")


def test_updates_managed_values_and_keeps_hand_added_host(work: Path) -> None:
    defaults = write_source(
        work,
        "defaults.toml",
        "zoom_level = 125\n\n[vector]\nenabled = true\n",
    )
    src = write_source(
        work,
        "remote.toml",
        '[[remote_hosts]]\nhost = "vm1"\ntransport = "ssh"\ninterval = "5m"\n',
    )
    cfg = work / "config.toml"
    cfg.write_text(
        'auth_token = "tok"\n'
        "zoom_level = 110\n"
        "\n"
        "[[remote_hosts]]\n"
        '  host = "vm1"\n'
        '  transport = "ssh"\n'
        '  interval = "15m"\n'
        "\n"
        "[[remote_hosts]]\n"
        '  host = "manual-box"\n'
        '  transport = "ssh"\n'
        "\n"
        "[vector]\n"
        "  enabled = true\n",
        encoding="utf-8",
    )
    data = merged(cfg, defaults, src)
    assert data == {
        "auth_token": "tok",
        "zoom_level": 125,
        "vector": {"enabled": True},
        "remote_hosts": [
            {"host": "vm1", "transport": "ssh", "interval": "5m"},
            {"host": "manual-box", "transport": "ssh"},
        ],
    }
    mtime = cfg.stat().st_mtime_ns
    r = merge(cfg, defaults, src)
    assert (r.returncode, r.stdout, cfg.stat().st_mtime_ns) == (0, "", mtime), r


def test_multiple_sources_merged_and_duplicates_rejected(work: Path) -> None:
    defaults = write_source(work, "defaults.toml", DEFAULTS_SOURCE)
    src1 = write_source(work, "personal.toml", SSH_SOURCE)
    src2 = write_source(
        work,
        "work.toml",
        (
            "[[remote_hosts]]\n"
            'host = "vm2"\n'
            'transport = "http"\n'
            'url = "http://vm2.example:8080"\n'
            'token = "secret"\n'
        ),
    )
    cfg = work / "config.toml"
    data = merged(cfg, defaults, src1, src2)
    assert [h["host"] for h in data["remote_hosts"]] == ["vm1", "vm2"]

    dup = write_source(work, "dup.toml", SSH_SOURCE)
    r = merge(cfg, defaults, src1, dup)
    assert r.returncode != 0
    assert "duplicate" in r.stderr


def test_skip_host_avoids_self_sync(work: Path) -> None:
    defaults = write_source(work, "defaults.toml", DEFAULTS_SOURCE)
    src = write_source(work, "remote.toml", SSH_SOURCE)
    cfg = work / "config.toml"
    assert "remote_hosts" not in merged(cfg, defaults, src, skip_hosts=("vm1",))


def test_symlink_is_refused(work: Path) -> None:
    defaults = write_source(work, "defaults.toml", DEFAULTS_SOURCE)
    other, cfg = work / "other.toml", work / "config.toml"
    other.write_text('auth_token = "tok"\n', encoding="utf-8")
    cfg.symlink_to(other)
    r = merge(cfg, defaults)
    assert r.returncode != 0
    assert "symlink" in r.stderr
    assert cfg.is_symlink()
    assert other.read_text(encoding="utf-8") == 'auth_token = "tok"\n'

    other.unlink()
    assert merge(cfg, defaults).returncode != 0, "dangling"
    assert cfg.is_symlink()


def test_inline_or_lookalike_syntax_is_refused(work: Path) -> None:
    defaults = write_source(work, "defaults.toml", DEFAULTS_SOURCE)
    src = write_source(work, "remote.toml", SSH_SOURCE)
    for text in (
        'remote_hosts = [{ host = "vm1", transport = "ssh" }]\n',
        'note = """\n[[remote_hosts]]\n"""\n',
        "vector = { enabled = false }\n",
    ):
        cfg = work / "config.toml"
        cfg.write_text(text, encoding="utf-8")
        r = merge(cfg, defaults, src)
        assert r.returncode != 0, text
        assert cfg.read_text(encoding="utf-8") == text


def test_invalid_defaults_and_sources_are_refused(work: Path) -> None:
    cfg = work / "config.toml"
    bad_defaults = (
        'auth_token = "never"\n',
        'cursor_secret = "never"\n',
        '[[remote_hosts]]\nhost = "vm1"\ntransport = "ssh"\n',
        "zoom_level = 115\n",
        "zoom_level = true\n",
    )
    for idx, content in enumerate(bad_defaults):
        d = write_source(work, f"bad_def_{idx}.toml", content)
        assert merge(cfg, d).returncode != 0, content

    defaults = write_source(work, "defaults.toml", DEFAULTS_SOURCE)
    bad_sources = (
        'extra_key = 1\n[[remote_hosts]]\nhost = "vm1"\ntransport = "ssh"\n',
        '[[remote_hosts]]\nhost = "vm1"\ntransport = "ssh"\nunknown = "x"\n',
        '[[remote_hosts]]\nhost = "vm1"\ntransport = "ssh"\nurl = "http://x"\n',
        '[[remote_hosts]]\nhost = "vm1"\ntransport = "ssh"\ndestination = "-bad"\n',
        '[[remote_hosts]]\nhost = "vm1"\ntransport = "http"\nurl = "http://x"\n',
        '[[remote_hosts]]\nhost = "vm1"\ntransport = "ftp"\n',
    )
    for idx, content in enumerate(bad_sources):
        src = write_source(work, f"bad_{idx}.toml", content)
        assert merge(cfg, defaults, src).returncode != 0, content


passes = failures = 0
with tempfile.TemporaryDirectory() as tmp:
    for name, fn in list(globals().items()):
        if not name.startswith("test_"):
            continue
        work = Path(tmp, name)
        work.mkdir()
        try:
            fn(work)
        except Exception as e:  # noqa: BLE001 - every failure is reported, then counted
            failures += 1
            log(f"FAIL {name}: {type(e).__name__}: {e}")
        else:
            passes += 1
            log(f"PASS {name}")
log(f"{passes} passed, {failures} failed")
sys.exit(1 if failures else 0)
