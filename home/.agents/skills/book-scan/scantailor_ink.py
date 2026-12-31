"""The ink on a page, for scantailor_boxes.py.

The page deskewed as ScanTailor has it, its regions of ink, and the numbered
previews the model judges.
"""

# ruff: noqa: INP001

import json
import math
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path
from typing import NamedTuple

import numpy as np
from PIL import Image, ImageDraw, ImageFont
from scantailor_project import OUTLINE_SLACK_PX, Page, rotated
from scantailor_run import BoxError, Log, read_jsonl
from scipy import ndimage

Image.MAX_IMAGE_PIXELS = None


class JoinReach(NamedTuple):
    """How far each cell of ink reaches to join others, in cells of the 100 dpi grid."""

    x_cells: int
    y_cells: int


INK_BELOW = 128
# A JPEG's white is not clean, so its is higher.
INK_BELOW_JPEG = 160
JOIN = JoinReach(x_cells=10, y_cells=7)
JOIN_FINE = JoinReach(x_cells=3, y_cells=2)
SPECK_MAX_INK_PX = 60
SPECK_MAX_CELLS = 6
PREVIEW_LONG_SIDE = 1500
COLOURS = ["#d00000", "#0057d9", "#008a2e", "#b000b0", "#c26a00", "#008b8b"]


def deskewed_gray(page: Page) -> Image.Image:
    """Return the whole page in the coordinates its content box is stored in.

    Before that, the mapping is proved on this page: the page outline worked
    out here has to match the one ScanTailor stored.
    """
    mine, _ = rotated(page.split_polygon, page.angle)
    error = max(
        min(max(abs(px - qx), abs(py - qy)) for qx, qy in page.stored_outline)
        for px, py in mine
    )
    if error > OUTLINE_SLACK_PX:
        msg = (
            f"page {page.number}: the page outline worked out here is {error:.1f} px "
            "from the one stored in the project, so the coordinate mapping is wrong "
            "for this page"
        )
        raise BoxError(msg)
    gray = Image.open(page.path).convert("L")
    if gray.size != (page.width, page.height):
        msg = (
            f"{page.path} is {gray.size}, the project says "
            f"{(page.width, page.height)}: the image changed since the project was "
            "saved"
        )
        raise BoxError(msg)
    outline, (min_x, min_y) = rotated(page.whole, page.angle)
    size = (
        math.ceil(max(p[0] for p in outline)),
        math.ceil(max(p[1] for p in outline)),
    )
    if page.angle == 0:
        return gray
    a = math.radians(page.angle)
    c, s = math.cos(a), math.sin(a)
    # PIL wants output -> input: the turn undone after the move is.
    inverse = (c, s, c * min_x + s * min_y, -s, c, -s * min_x + c * min_y)
    return gray.transform(
        size,
        Image.Transform.AFFINE,
        inverse,
        resample=Image.Resampling.BICUBIC,
        fillcolor=255,
    )


def find_regions(
    gray: Image.Image,
    page: Page,
    join: JoinReach,
) -> tuple[list[dict], int]:
    """Return the page's regions of ink, numbered in reading order, and the specks.

    Ink is counted on a 100 dpi grid; cells within `join` of each other make
    one region. A speck (a few pixels in a few cells) is dropped and counted.
    """
    jpeg = page.path.suffix.lower() in {".jpg", ".jpeg"}
    ink = np.asarray(gray) < (INK_BELOW_JPEG if jpeg else INK_BELOW)
    f = page.dpi // 100
    rows, cols = (ink.shape[0] + f - 1) // f, (ink.shape[1] + f - 1) // f
    padded = np.zeros((rows * f, cols * f), dtype=bool)
    padded[: ink.shape[0], : ink.shape[1]] = ink
    counts = padded.reshape(rows, f, cols, f).sum(axis=(1, 3))
    cells = counts > 0
    reach = np.ones((2 * join.y_cells + 1, 2 * join.x_cells + 1), dtype=bool)
    labels, n = ndimage.label(ndimage.binary_dilation(cells, structure=reach))
    labels = np.where(cells, labels, 0)
    regions, specks = [], 0
    for label, where in enumerate(ndimage.find_objects(labels, max_label=n), 1):
        if where is None:
            continue
        ink_px = int(counts[where][labels[where] == label].sum())
        y0, y1, x0, x1 = where[0].start, where[0].stop, where[1].start, where[1].stop
        if ink_px <= SPECK_MAX_INK_PX and max(y1 - y0, x1 - x0) <= SPECK_MAX_CELLS:
            specks += 1
            continue
        regions.append(
            {
                "box": [
                    x0 * f,
                    y0 * f,
                    min(x1 * f, ink.shape[1]),
                    min(y1 * f, ink.shape[0]),
                ],
                "ink_px": ink_px,
                "touches_edge": bool(x0 == 0 or y0 == 0 or x1 == cols or y1 == rows),
            },
        )
    band = page.dpi // 2
    regions.sort(key=lambda r: (r["box"][1] // band, r["box"][0]))
    for number, region in enumerate(regions, start=1):
        region["id"] = number
    return regions, specks


def shrunk(gray: Image.Image, scale: float) -> Image.Image:
    """Return the page scaled down, a hairline kept dark enough to see."""
    size = (round(gray.width * scale), round(gray.height * scale))
    small = gray.resize(size, Image.Resampling.BOX)
    faded = 250
    return small.point(lambda v: 255 if v > faded else int(v * 0.6)).convert("RGB")


def draw_preview(gray: Image.Image, regions: list[dict], target: Path) -> None:
    """Write the page with a numbered box around each region."""
    scale = PREVIEW_LONG_SIDE / max(gray.size)
    image = shrunk(gray, scale)
    draw = ImageDraw.Draw(image)
    font = ImageFont.load_default(size=20)
    for region in regions:
        colour = COLOURS[(region["id"] - 1) % len(COLOURS)]
        x0, y0, x1, y1 = (v * scale for v in region["box"])
        draw.rectangle([x0 - 3, y0 - 3, x1 + 3, y1 + 3], outline=colour, width=2)
        text = str(region["id"])
        text_w, text_h = draw.textbbox((0, 0), text, font=font)[2:]
        tag_x = min(max(x0 - 3, 0), image.width - text_w - 6)
        tag_y = y0 - text_h - 9 if y0 - text_h - 9 >= 0 else y1 + 4
        draw.rectangle(
            [tag_x, tag_y, tag_x + text_w + 6, tag_y + text_h + 6],
            fill=colour,
        )
        draw.text((tag_x + 3, tag_y + 1), text, fill="white", font=font)
    partial = target.with_suffix(".partial.png")
    image.save(partial)
    partial.rename(target)


def prepared(page: Page, previews: Path, join: JoinReach) -> tuple[dict, int]:
    """Find one page's regions and draw them; return its record and speck count."""
    gray = deskewed_gray(page)
    regions, specks = find_regions(gray, page, join)
    draw_preview(gray, regions, previews / f"page-{page.number:03d}.png")
    record = {
        "page": page.number,
        "id": page.id,
        "file": page.path.name,
        "dpi": page.dpi,
        "size": list(gray.size),
        "regions": regions,
    }
    return record, specks


def prepare(
    pages: list[Page],
    run: Path,
    log: Log,
    *,
    suffix: str,
    wanted: set[int],
) -> None:
    """Find and draw the regions of each wanted page not yet prepared."""
    previews = run / f"previews{suffix}"
    previews.mkdir(exist_ok=True)
    target = run / f"regions{suffix}.jsonl"
    done = {r["page"] for r in read_jsonl(target)}
    todo = [p for p in pages if p.number in wanted and p.number not in done]
    join = JOIN_FINE if suffix else JOIN
    with (
        target.open("a", buffering=1, encoding="utf-8") as f,
        ThreadPoolExecutor() as pool,
    ):
        results = pool.map(lambda page: prepared(page, previews, join), todo)
        for page, (record, specks) in zip(todo, results, strict=True):
            f.write(json.dumps(record) + "\n")
            log.note(
                f"prepare{suffix} page {page.number:03d} {page.path.name} "
                f"regions={len(record['regions'])} specks={specks} "
                f"angle={page.angle} was_cut={page.was_cut}",
            )
