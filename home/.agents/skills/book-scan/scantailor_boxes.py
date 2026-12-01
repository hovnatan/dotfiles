#!/usr/bin/env -S uv run --managed-python --script
# /// script
# requires-python = ">=3.11"
# dependencies = ["numpy>=2", "pillow>=11", "scipy>=1.13"]
# ///
# --managed-python: under Nix's python3 on Linux the numpy wheel fails to
# load (libstdc++.so.6 is on no path its loader searches).
r"""Revise the content boxes of a ScanTailor Advanced project, a model judging.

    scantailor_boxes.py <book>.ScanTailor [--pages N ...] [--run-dir <dir>]
                        [--out <file>]

For a project saved after Select Content. ScanTailor's automatic box often
takes in a scan shadow, a scanner line or a reader's handwriting, or leaves
out a page number. Here the box is rebuilt from the page's ink:

    <book>.ScanTailor, and the page images it names
      |  every region of ink on each page, deskewed as ScanTailor has it,
      v  boxed and numbered on a preview        regions.jsonl, previews/
    one `claude -p` call a page: which numbers are junk, which mix junk
      |  with content, which it cannot tell     verdicts.jsonl, calls/
      v
    a page with a mixed region, cut into finer regions and judged again
      |                                         *-fine.jsonl, *-fine/
      v
    box = what bounds the regions not judged junk; a page is rewritten
      |  when an edge moves more than TOLERANCE_MM          report.tsv
      v
    <book>_revised.ScanTailor (or --out), every page's box set to manual,
    and sheets to check by eye: compare/ (old box red, new green), junk/

The revised project's last two steps are set to change nothing but
geometry, so that running Margins and then Output there gives each page
deskewed, blank outside its box, its pixels otherwise as scanned:

    Margins   0 mm on every side; "Match size with other pages" on, both
              modes Original: every page comes out the size of the
              largest, its content where it stood on the scanned page
    Output    Color / Grayscale (nothing binarised, so nothing despeckled
              or smoothed), at the scan's own dpi; "Fill margins" on, so
              what lies outside the box takes the page's background
              colour; no equalised illumination, dewarping or split output

The model names regions, never coordinates: every edge comes from pixels.

The run's folder is <book's folder>/.logs/<UTC time>_content_boxes/, or
--run-dir to carry one on: a page prepared or judged is not done again, so
a run that stopped, or a pilot (--pages, which stops after the first
judging), is resumed by naming its folder. To correct a verdict, write
overrides.jsonl in the run's folder and run again with --run-dir:

    {"page": 19, "pass": "first", "junk": [11]}

"pass" says whose region numbers these are: "first" (previews/) or "fine"
(previews-fine/). An override wins over both passes.

A page ScanTailor cut at Split Pages is taken whole again: its automatic
cuts slice content often enough, and what the cut meant to drop is junk the
model drops anyway. Not handled, and refused by name: a two-page spread, an
image turned at Fix Orientation, a scan under 100 dpi.

Its parts are beside it: scantailor_project.py (the project file),
scantailor_ink.py (regions and previews), scantailor_judge.py (the model's
calls) and scantailor_run.py (the run folder's log and files).

About $0.033 a page at list price (Sonnet 5.5, medium effort; 275 pages
took 2.5 minutes at 8 calls at a time). Needs claude and uv on PATH.
"""

# A script invoked by path, no license header.
# ruff: noqa: CPY001

import argparse
import csv
import json
import sys
import xml.etree.ElementTree as ET
from datetime import UTC, datetime
from pathlib import Path

from PIL import Image, ImageDraw, ImageFont
from scantailor_ink import deskewed_gray, prepare, shrunk
from scantailor_judge import EFFORT, MODEL, PASSES, Judging, judge, verdicts_in_force
from scantailor_project import (
    MM_PER_INCH,
    Page,
    child,
    geometry_only,
    load_pages,
    stored_box,
    uncut,
    write_box,
    write_project,
)
from scantailor_run import BoxError, Log, read_jsonl

# A box edge has to move by more than this for the page to be rewritten:
# ScanTailor finds its box on a 150 dpi grid, this script on a 100 dpi one.
TOLERANCE_MM = 1.0
# junk/ shows a junk region only when it is this far from every scan edge.
EDGE_MM = 5


def revise(pages: list[Page], verdicts: dict[int, dict]) -> list[dict]:
    """Set every page's box in the project tree; return a report row a page."""
    rows = []
    for page in pages:
        verdict = verdicts[page.number]
        record = verdict["record"]
        if record["id"] != page.id:
            msg = (
                f"page {page.number} is id {page.id} in the project but "
                f"{record['id']} in the run's folder: the run belongs to another "
                "project"
            )
            raise BoxError(msg)
        old = stored_box(page)
        junk = set(verdict["junk"])
        kept = [r["box"] for r in record["regions"] if r["id"] not in junk]
        new = (
            [
                min(b[0] for b in kept),
                min(b[1] for b in kept),
                max(b[2] for b in kept),
                max(b[3] for b in kept),
            ]
            if kept
            else None
        )
        mm = MM_PER_INCH / page.dpi
        moves = [None, None, None, None]
        if old and new:
            moves = [(n - o) * mm for n, o in zip(new, old, strict=True)]
            changed = max(abs(m) for m in moves) > TOLERANCE_MM
        else:
            changed = (old is None) != (new is None)
        if page.was_cut:
            uncut(page)
        if changed or page.was_cut:
            write_box(page, new if changed else old)
        params = child(page.entry["select-content"], "params")
        params.set("contentDetectionMode", "manual")
        child(params, "dependencies/params").set("contentDetectionMode", "manual")
        geometry_only(page)
        rows.append(
            {
                "page": page.number,
                "file": page.path.name,
                "action": ("uncut+" if page.was_cut else "")
                + ("revised" if changed else "kept"),
                "left_mm": moves[0],
                "top_mm": moves[1],
                "right_mm": moves[2],
                "bottom_mm": moves[3],
                "scantailor_box": old,
                "revised_box": new,
                "regions": len(record["regions"]),
                "junk": sorted(junk),
                "mixed": verdict["mixed"],
                "unsure": verdict["unsure"],
                "note": verdict["note"],
                "source": verdict["source"],
            },
        )
    return rows


def write_report(rows: list[dict], run: Path) -> None:
    """Write the rows as report.tsv."""
    with (run / "report.tsv").open("w", newline="", encoding="utf-8") as f:
        writer = csv.DictWriter(f, fieldnames=list(rows[0]), delimiter="\t")
        writer.writeheader()
        for row in rows:
            text = dict(row)
            for key in ("left_mm", "top_mm", "right_mm", "bottom_mm"):
                text[key] = "" if row[key] is None else f"{row[key]:+.1f}"
            for key in ("scantailor_box", "revised_box"):
                box = row[key]
                text[key] = "" if box is None else " ".join(str(round(v)) for v in box)
            for key in ("junk", "mixed", "unsure"):
                text[key] = " ".join(map(str, row[key]))
            writer.writerow(text)


def sheets(cells: list[Image.Image], folder: Path, per_row: int, rows: int) -> int:
    """Paste the cells onto sheets of per_row by rows; return how many sheets."""
    folder.mkdir(exist_ok=True)
    for old in folder.glob("sheet-*.png"):
        old.unlink()
    per_sheet = per_row * rows
    for first in range(0, len(cells), per_sheet):
        batch = cells[first : first + per_sheet]
        w = max(c.width for c in batch) + 10
        h = max(c.height for c in batch) + 10
        sheet = Image.new("RGB", (w * per_row, h * rows), "#808080")
        for i, cell in enumerate(batch):
            sheet.paste(cell, ((i % per_row) * w + 5, (i // per_row) * h + 5))
        sheet.save(folder / f"sheet-{first // per_sheet + 1:02d}.png")
    return -(-len(cells) // per_sheet)


def compare_cells(pages: list[Page], rows: list[dict]) -> list[Image.Image]:
    """Draw each page whose box changed: ScanTailor's in red, the new in green."""
    height = 700
    font = ImageFont.load_default(size=26)
    cells = []
    for page, row in zip(pages, rows, strict=True):
        if row["action"] == "kept":
            continue
        gray = deskewed_gray(page)
        scale = height / gray.height
        image = shrunk(gray, scale)
        draw = ImageDraw.Draw(image)
        for key, colour, pad in (
            ("scantailor_box", "#e00000", 0),
            ("revised_box", "#00a030", 3),
        ):
            if row[key]:
                x0, y0, x1, y1 = (v * scale for v in row[key])
                box = [x0 - pad, y0 - pad, x1 + pad, y1 + pad]
                draw.rectangle(box, outline=colour, width=2)
        draw.rectangle([0, 0, 150, 34], fill="black")
        draw.text((6, 2), f"p {page.number}", fill="white", font=font)
        cells.append(image)
    return cells


def could_cost_content(region: dict, row: dict, record: dict) -> bool:
    """Say whether a region is junk outside the kept box and off the scan edge."""
    x0, y0, x1, y1 = region["box"]
    width, height = record["size"]
    near = EDGE_MM / MM_PER_INCH * record["dpi"]
    kept = row["revised_box"]
    inside = kept and (
        x0 >= kept[0] and y0 >= kept[1] and x1 <= kept[2] and y1 <= kept[3]
    )
    at_edge = x1 < near or y1 < near or x0 > width - near or y0 > height - near
    return region["id"] in row["junk"] and not inside and not at_edge


def junk_cells(
    pages: list[Page],
    rows: list[dict],
    verdicts: dict[int, dict],
) -> list[Image.Image]:
    """Crop each junk region that could have cost content.

    That is one outside the kept box and more than EDGE_MM from every scan
    edge: where a page number or a footnote mark judged junk would be.
    """
    cell_px = 260
    font = ImageFont.load_default(size=18)
    cells = []
    for page, row in zip(pages, rows, strict=True):
        record = verdicts[page.number]["record"]
        todo = [r for r in record["regions"] if could_cost_content(r, row, record)]
        if not todo:
            continue
        gray = deskewed_gray(page)
        for region in todo:
            x0, y0, x1, y1 = region["box"]
            pad = max(60, max(x1 - x0, y1 - y0) // 3)
            crop = gray.crop((x0 - pad, y0 - pad, x1 + pad, y1 + pad))
            scale = (cell_px - 30) / max(crop.size)
            size = (
                max(1, round(crop.width * scale)),
                max(1, round(crop.height * scale)),
            )
            crop = crop.resize(size, Image.Resampling.BOX).convert("RGB")
            edge = pad * scale - 2
            ImageDraw.Draw(crop).rectangle(
                [edge, edge, crop.width - edge, crop.height - edge],
                outline="#e00000",
            )
            cell = Image.new("RGB", (cell_px, cell_px), "white")
            cell.paste(crop, (0, 26))
            draw = ImageDraw.Draw(cell)
            draw.rectangle([0, 0, cell_px, 24], fill="black")
            label = f"p{page.number} r{region['id']} {x1 - x0}x{y1 - y0}"
            draw.text((4, 2), label, fill="white", font=font)
            cells.append(cell)
    return cells


def summarise(rows: list[dict], run: Path, target: Path, log: Log) -> None:
    """Log what changed, what is left for a person, and where to look."""
    actions = [r["action"] for r in rows]
    revised = sum(a.endswith("revised") for a in actions)
    whole_again = sum(a.startswith("uncut") for a in actions)
    costs = [
        json.loads(p.read_text(encoding="utf-8"))["total_cost_usd"]
        for p in run.glob("calls*/page-*.json")
    ]
    log.note(
        f"pages {len(rows)}: box revised {revised}, kept {actions.count('kept')}, "
        f"taken whole again {whole_again}; {len(costs)} calls, ${sum(costs):.2f}",
    )
    left = {
        r["page"]: r["mixed"] + r["unsure"] for r in rows if r["mixed"] + r["unsure"]
    }
    if left:
        log.note(f"regions still mixed or unsure, kept as content: {left}")
    log.note(f"revised project, Margins and Output set to geometry only: {target}")
    log.note(f"check by eye: {run / 'compare'} and {run / 'junk'}; rows: report.tsv")


def run_dir(project: Path, given: Path | None) -> Path:
    """Return the run's folder, made beside the project unless one is given."""
    if given is not None:
        if not given.is_dir():
            msg = f"--run-dir {given} is not a folder"
            raise BoxError(msg)
        return given.resolve()
    stamp = f"{datetime.now(UTC):%Y%m%d_%H%M%S}"
    run = project.parent / ".logs" / f"{stamp}_content_boxes"
    run.mkdir(parents=True)
    return run


def arguments(argv: list[str]) -> argparse.Namespace:
    """Parse the command line."""
    p = argparse.ArgumentParser(
        prog="scantailor_boxes.py",
        description=(__doc__ or "").split("\n")[0],
    )
    p.add_argument("project", type=Path, help="saved after Select Content")
    p.add_argument("--out", type=Path, help="default: <project>_revised.ScanTailor")
    p.add_argument("--run-dir", type=Path, help="carry on the run in this folder")
    p.add_argument(
        "--pages",
        type=int,
        nargs="+",
        help="a pilot: prepare and judge only these, then stop",
    )
    p.add_argument(
        "--stop-after",
        choices=["prepare"],
        help="stop there, before any call is paid for",
    )
    p.add_argument("--jobs", type=int, default=8, help="calls at a time")
    p.add_argument("--model", default=MODEL, help="a full model id")
    p.add_argument("--effort", default=EFFORT)
    return p.parse_args(argv)


def places(args: argparse.Namespace) -> tuple[Path, Path, Path]:
    """Return the project, the file its revision goes in and the run's folder."""
    project = args.project.resolve()
    default = project.with_name(f"{project.stem}_revised.ScanTailor")
    target = (args.out or default).resolve()
    if target == project:
        msg = "--out is the project itself; the revision goes in a file of its own"
        raise BoxError(msg)
    return project, target, run_dir(project, args.run_dir)


def work(
    args: argparse.Namespace,
    project: Path,
    target: Path,
    run: Path,
    log: Log,
) -> None:
    """Run every stage not yet done, up to where the arguments say to stop."""
    tree = ET.parse(project)  # noqa: S314 - the user's own project file
    root = tree.getroot()
    pages = load_pages(root)
    numbers = [page.number for page in pages]
    wanted = set(args.pages or numbers)
    if wanted - set(numbers):
        msg = (
            f"--pages names {sorted(wanted - set(numbers))}; the project has "
            f"pages 1 to {len(pages)}"
        )
        raise BoxError(msg)
    prepare(pages, run, log, suffix=PASSES["first"], wanted=wanted)
    if args.stop_after == "prepare":
        return
    first = Judging(run, log, PASSES["first"], args.model, args.effort)
    judge(first, wanted, args.jobs)
    if args.pages:
        log.note(f"pilot done: {run / 'verdicts.jsonl'}; carry on with --run-dir")
        return
    mixed = {v["page"] for v in read_jsonl(run / "verdicts.jsonl") if v["mixed"]}
    mixed |= {r["page"] for r in read_jsonl(run / "regions-fine.jsonl")}
    if mixed:
        prepare(pages, run, log, suffix=PASSES["fine"], wanted=mixed)
        fine = Judging(run, log, PASSES["fine"], args.model, args.effort)
        judge(fine, mixed, args.jobs)
    verdicts = verdicts_in_force(run, numbers)
    rows = revise(pages, verdicts)
    write_project(tree, target)
    write_report(rows, run)
    n = sheets(compare_cells(pages, rows), run / "compare", per_row=4, rows=2)
    log.note(f"compare: {n} sheets")
    n = sheets(junk_cells(pages, rows, verdicts), run / "junk", per_row=8, rows=5)
    log.note(f"junk: {n} sheets")
    summarise(rows, run, target, log)


def main(argv: list[str]) -> int:
    """Revise the project argv names."""
    args = arguments(argv)
    try:
        project, target, run = places(args)
    except BoxError as e:
        sys.stderr.write(f"scantailor_boxes.py: {e}\n")
        return 1
    log = Log(run)
    log.note(f"run folder: {run}")
    try:
        work(args, project, target, run, log)
    except BoxError as e:
        log.note(f"FAILED: {e}")
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
