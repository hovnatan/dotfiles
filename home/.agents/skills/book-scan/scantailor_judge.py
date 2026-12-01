"""The model's part in scantailor_boxes.py: one `claude -p` call a page.

Each names the page's junk regions; the verdicts are kept, and those in force
are the passes' with overrides.jsonl over them.
"""

# A module beside the script that imports it, no license header.
# ruff: noqa: INP001, CPY001

import json
import subprocess
import time
from concurrent.futures import ThreadPoolExecutor, as_completed
from dataclasses import dataclass
from pathlib import Path

from scantailor_project import MM_PER_INCH
from scantailor_run import BoxError, Log, read_jsonl

MODEL = "claude-sonnet-5-5"
EFFORT = "medium"
ATTEMPTS = 3
COST_PER_PAGE_USD = 0.033

# The two judging passes, and what the name of each one's files ends in.
PASSES = {"first": "", "fine": "-fine"}

SCHEMA = {
    "type": "object",
    "properties": {
        "junk": {"type": "array", "items": {"type": "integer"}},
        "mixed": {"type": "array", "items": {"type": "integer"}},
        "unsure": {"type": "array", "items": {"type": "integer"}},
        "note": {"type": "string"},
    },
    "required": ["junk", "mixed", "unsure", "note"],
    "additionalProperties": False,
}
SYSTEM = (
    "You judge scanned book pages. Look at the image you are pointed to and "
    "answer in the required structure."
)
PROMPT = """\
Read the image `{image}` (relative to the current directory) with the Read
tool, then judge it.

It is a scan of one page of a printed book. A script found every region of
ink and drew a coloured box around it, with a number tag at the box's
top-left corner (below the box when there is no room above). Say which
numbered regions are not part of the printed page.

Content, to keep: anything the publisher printed. Body text, headings, page
numbers (often one or two small digits alone near a top or bottom corner),
running heads, footnotes, captions, photographs, illustrations, diagrams
and charts with their labels, and rules or frame lines that belong to a
figure or separate sections.

Junk, to report:

- Scan shadows: dark wedges, smears or gradients, usually at a page edge or
  corner.
- Scanner lines: thin straight lines running along a page edge, often
  broken into several regions one above the other.
- Marks at the very edge of the image: dashes, slivers, fragments of the
  facing page.
- Specks, dust, punch holes, binding marks.
- Handwriting, pen marks or stamps added by a reader.

Mixed: a region whose own ink holds both content and junk joined together
(a shadow running into a diagram, a pen note touching a text line). A
region is not mixed merely because another region's box overlaps it.

Unsure: you cannot tell. Do not guess.

These are all the regions on this page. Use only these numbers; a tag can
be hidden behind another box, so find such a region by its position.
Positions and sizes are in millimetres from the image's top-left corner;
the image is {page_w} mm wide and {page_h} mm high.

{regions}

Answer with the lists `junk`, `mixed` and `unsure` (region numbers; a
region in none of them counts as content) and a `note` of one short phrase
naming what the junk is, or an empty string when there is none.
"""


def region_table(record: dict) -> str:
    """Return the page's regions as the table the prompt carries."""
    mm = MM_PER_INCH / record["dpi"]
    rows = [
        "| region | left | top | width | height | touches scan edge |",
        "| --- | --- | --- | --- | --- | --- |",
    ]
    for region in record["regions"]:
        x0, y0, x1, y1 = region["box"]
        edge = "yes" if region["touches_edge"] else "no"
        rows.append(
            f"| {region['id']} | {x0 * mm:.0f} | {y0 * mm:.0f} "
            f"| {(x1 - x0) * mm:.0f} | {(y1 - y0) * mm:.0f} | {edge} |",
        )
    return "\n".join(rows)


def verdict_problems(verdict: dict, record: dict) -> str:
    """Say what is wrong with a verdict for this page's regions, "" if nothing."""
    ids = {r["id"] for r in record["regions"]}
    problems = []
    for key in ("junk", "mixed", "unsure"):
        unknown = sorted(set(verdict[key]) - ids)
        if unknown:
            problems.append(f"{key} names regions {unknown} that do not exist")
    if set(verdict["junk"]) & (set(verdict["mixed"]) | set(verdict["unsure"])):
        problems.append("a region is listed as junk and as mixed or unsure")
    return "; ".join(problems)


@dataclass
class Judging:
    """What one pass of judging runs with."""

    run: Path
    log: Log
    suffix: str
    model: str
    effort: str


def ask(judging: Judging, record: dict) -> tuple[dict | None, float, str]:
    """Judge one page: its verdict (None if no attempt held), cost, last failure."""
    number = record["page"]
    mm = MM_PER_INCH / record["dpi"]
    prompt = PROMPT.format(
        image=f"previews{judging.suffix}/page-{number:03d}.png",
        page_w=round(record["size"][0] * mm),
        page_h=round(record["size"][1] * mm),
        regions=region_table(record),
    )
    # Only the Read tool, and none of the user's own hooks, skills or MCP
    # servers: the call judges one image and nothing else.
    command = [
        "claude", "-p", prompt,
        "--model", judging.model, "--effort", judging.effort,
        "--output-format", "json", "--json-schema", json.dumps(SCHEMA),
        "--tools", "Read", "--allowedTools", "Read",
        "--no-session-persistence", "--strict-mcp-config",
        "--disable-slash-commands", "--setting-sources", "project",
        "--system-prompt", SYSTEM,
    ]  # fmt: skip
    name = f"judge{judging.suffix} page {number:03d}"
    cost, why = 0.0, ""
    for attempt in range(1, ATTEMPTS + 1):
        start = time.monotonic()
        r = subprocess.run(  # noqa: S603 - our own arguments
            command,
            cwd=judging.run,
            capture_output=True,
            text=True,
            stdin=subprocess.DEVNULL,
            check=False,
        )
        try:
            reply = json.loads(r.stdout)
        except json.JSONDecodeError:
            why = f"exit {r.returncode}, not JSON: {(r.stdout or r.stderr)[:200]!r}"
            judging.log.note(f"{name} attempt {attempt} FAILED {why}")
            continue
        cost += reply.get("total_cost_usd") or 0.0
        verdict = reply.get("structured_output")
        answered_by = sorted(reply.get("modelUsage") or {})
        if r.returncode != 0 or reply.get("is_error") or not isinstance(verdict, dict):
            said = str(reply.get("result"))[:200]
            why = f"exit {r.returncode}, {reply.get('subtype')}: {said!r}"
        elif judging.model not in answered_by:
            why = f"answered by {answered_by}, not {judging.model}"
        else:
            why = verdict_problems(verdict, record)
        if why:
            judging.log.note(f"{name} attempt {attempt} FAILED {why}")
            continue
        calls = judging.run / f"calls{judging.suffix}"
        partial = calls / f"page-{number:03d}.json.partial"
        partial.write_text(json.dumps(reply), encoding="utf-8")
        partial.rename(calls / f"page-{number:03d}.json")
        judging.log.note(
            f"{name} ok {time.monotonic() - start:.0f}s ${cost:.4f} "
            f"attempts={attempt} junk={len(verdict['junk'])} "
            f"mixed={len(verdict['mixed'])} unsure={len(verdict['unsure'])}",
        )
        return {"page": number, **verdict}, cost, ""
    return None, cost, why


def judge(judging: Judging, wanted: set[int], jobs: int) -> None:
    """Judge each wanted page not yet judged, `jobs` calls at a time."""
    suffix = judging.suffix
    records = read_jsonl(judging.run / f"regions{suffix}.jsonl")
    (judging.run / f"calls{suffix}").mkdir(exist_ok=True)
    target = judging.run / f"verdicts{suffix}.jsonl"
    done = {v["page"] for v in read_jsonl(target)}
    todo = [r for r in records if r["page"] in wanted and r["page"] not in done]
    name = f"judge{suffix}"
    judging.log.note(
        f"{name} start: {len(todo)} pages to do, {len(done)} already done, "
        f"{jobs} at a time, {judging.model} effort {judging.effort}, "
        f"about ${len(todo) * COST_PER_PAGE_USD:.2f}",
    )
    total, failed, start = 0.0, {}, time.monotonic()
    with (
        target.open("a", buffering=1, encoding="utf-8") as f,
        ThreadPoolExecutor(jobs) as pool,
    ):
        futures = {}
        for record in todo:
            if record["regions"]:
                futures[pool.submit(ask, judging, record)] = record["page"]
                continue
            blank = {"junk": [], "mixed": [], "unsure": [], "note": "blank, no call"}
            f.write(json.dumps({"page": record["page"], **blank}) + "\n")
            judging.log.note(f"{name} page {record['page']:03d} blank, no call")
        for count, future in enumerate(as_completed(futures), start=1):
            verdict, cost, why = future.result()
            total += cost
            if verdict is None:
                failed[futures[future]] = why
            else:
                f.write(json.dumps(verdict) + "\n")
            if count % 25 == 0:
                judging.log.note(
                    f"{name} progress {count}/{len(futures)} ${total:.2f} "
                    f"{time.monotonic() - start:.0f}s",
                )
    judging.log.note(
        f"{name} end: {len(futures) - len(failed)} judged, {len(failed)} failed, "
        f"${total:.2f}, {time.monotonic() - start:.0f}s",
    )
    if failed:
        msg = (
            f"no valid verdict after {ATTEMPTS} attempts for pages {failed}; fix the "
            f"cause and run again with --run-dir {judging.run} (finished pages are "
            "kept)"
        )
        raise BoxError(msg)


def verdicts_in_force(run: Path, numbers: list[int]) -> dict[int, dict]:
    """Return each page's verdict with the regions it speaks of.

    An override wins, then the fine pass, then the first. Every page needs
    one, and an override is checked as a model's verdict is.
    """
    regions = {
        name: {r["page"]: r for r in read_jsonl(run / f"regions{suffix}.jsonl")}
        for name, suffix in PASSES.items()
    }
    chosen: dict[int, dict] = {}
    for name, suffix in PASSES.items():
        for verdict in read_jsonl(run / f"verdicts{suffix}.jsonl"):
            record = regions[name][verdict["page"]]
            chosen[verdict["page"]] = {**verdict, "source": name, "record": record}
    for line, override in enumerate(read_jsonl(run / "overrides.jsonl"), start=1):
        where = f"{run / 'overrides.jsonl'} record {line}"
        if override.get("pass") not in regions or "junk" not in override:
            msg = f'{where}: needs "page", "pass" ("first" or "fine") and "junk"'
            raise BoxError(msg)
        record = regions[override["pass"]].get(override["page"])
        if record is None:
            msg = f"{where}: page {override['page']} has no {override['pass']} pass"
            raise BoxError(msg)
        verdict = {
            "page": override["page"],
            "junk": override["junk"],
            "mixed": [],
            "unsure": [],
            "note": override.get("note", "by hand"),
        }
        problem = verdict_problems(verdict, record)
        if problem:
            msg = f"{where}: {problem}"
            raise BoxError(msg)
        source = f"override ({override['pass']})"
        chosen[override["page"]] = {**verdict, "source": source, "record": record}
    missing = sorted(set(numbers) - set(chosen))
    if missing:
        msg = (
            f"no verdict for pages {missing}; run again with --run-dir {run} and no "
            "--pages"
        )
        raise BoxError(msg)
    return chosen
