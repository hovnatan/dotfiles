#!/usr/bin/env python3
"""scripts/codex_config_merge.py, run as agents.sh runs it, on files in a temp dir.

python3 codex_config_merge_test.py <repo> <event log>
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
DEFAULTS = {"model": "gpt-6.3-astra", "model_reasoning_effort": "high"}
PAIRS = [f"{k}={v}" for k, v in DEFAULTS.items()]


def merge(cfg: Path, pairs: list[str] = PAIRS) -> subprocess.CompletedProcess[str]:
    """Run the script on `cfg`, its event log under a throwaway HOME."""
    return subprocess.run(
        [sys.executable, REPO / "scripts/codex_config_merge.py", cfg, *pairs],
        env={**os.environ, "HOME": str(cfg.parent)},
        capture_output=True,
        text=True,
        check=False,
    )


def merged(cfg: Path) -> dict[str, object]:
    r = merge(cfg)
    assert r.returncode == 0, r.stderr
    assert not cfg.is_symlink()
    assert oct(cfg.stat().st_mode)[-3:] == "600"
    return tomllib.loads(cfg.read_text())


def refused(cfg: Path, text: str) -> None:
    cfg.write_text(text)
    r = merge(cfg)
    assert r.returncode != 0, text
    assert cfg.read_text() == text


def test_missing_file_is_created_then_left_alone(work: Path) -> None:
    cfg = work / ".codex/config.toml"
    assert merged(cfg) == DEFAULTS
    mtime = cfg.stat().st_mtime_ns
    r = merge(cfg)
    assert (r.returncode, r.stdout, cfg.stat().st_mtime_ns) == (0, "", mtime), r


def test_changed_keys_updated_the_rest_verbatim(work: Path) -> None:
    rest = (
        'notify = ["/Applications/Example.app/Contents/MacOS/client", "turn-ended"]\n'
        "\n"
        '[plugins."github@openai-curated"]\n'
        "enabled = true\n"
        "\n"
        "[tui.model_availability_nux]\n"
        '"gpt-6.1-sol" = 4\n'
    )
    head = '# user comment kept\npersonality = "pragmatic"\n'
    cfg = work / "config.toml"
    cfg.write_text(
        f'{head}model = "gpt-6.2-sol"\nmodel_reasoning_effort = "xhigh"\n\n{rest}',
    )
    merged(cfg)
    assert cfg.read_text() == (
        f'{head}model = "gpt-6.3-astra"\nmodel_reasoning_effort = "high"\n\n{rest}'
    )


def test_a_key_already_set_keeps_its_line(work: Path) -> None:
    cfg = work / "config.toml"
    cfg.write_text('model = "old"\nmodel_reasoning_effort = "high"  # mine\n')
    merged(cfg)
    assert cfg.read_text() == (
        'model = "gpt-6.3-astra"\nmodel_reasoning_effort = "high"  # mine\n'
    )


def test_missing_keys_go_at_the_top(work: Path) -> None:
    cfg = work / "config.toml"
    cfg.write_text("[features]\nmemories = true\n")
    merged(cfg)
    assert cfg.read_text() == (
        'model = "gpt-6.3-astra"\nmodel_reasoning_effort = "high"\n'
        "\n[features]\nmemories = true\n"
    )


def test_lookalike_lines_left_alone(work: Path) -> None:
    cfg = work / "config.toml"
    cfg.write_text(
        '# model = "commented-out"\n'
        'note = """\n[not_a_table]\n"""\n'
        'notify = [\n  "a",\n]\n'
        'model = "old"\n'
        '[other]\nmodel = "nested"\n',
    )
    assert merged(cfg) == DEFAULTS | {
        "note": "[not_a_table]\n",
        "notify": ["a"],
        "other": {"model": "nested"},
    }
    assert '# model = "commented-out"\n' in cfg.read_text()


def test_a_key_not_on_one_plain_line_is_refused(work: Path) -> None:
    cfg = work / "config.toml"
    refused(cfg, '"model" = "old"\n')
    refused(cfg, 'model = """\nold\n"""\n')
    refused(cfg, 'note = """\nmodel = "inside"\n"""\nmodel = "old"\n')
    refused(cfg, "model = [unterminated\n")


def test_a_link_is_refused(work: Path) -> None:
    other, cfg = work / "other.toml", work / "config.toml"
    other.write_text('model = "old"\n')
    cfg.symlink_to(other)
    r = merge(cfg)
    assert r.returncode != 0
    assert "symlink" in r.stderr
    assert cfg.is_symlink()
    assert other.read_text() == 'model = "old"\n'

    other.unlink()
    assert merge(cfg).returncode != 0, "dangling"
    assert cfg.is_symlink()


def test_bad_arguments_are_refused(work: Path) -> None:
    for bad in (["no_equals"], ["bad.key=value"]):
        assert merge(work / "config.toml", bad).returncode != 0, bad
    assert merge(work).returncode != 0, "a directory"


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
