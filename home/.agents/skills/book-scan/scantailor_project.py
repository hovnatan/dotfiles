"""A ScanTailor Advanced project, as scantailor_boxes.py reads and rewrites it.

Its pages, their deskew and outlines; and the boxes, the cuts undone and the
last two steps set to change nothing but geometry.
"""

# A module beside the script that imports it, no license header.
# ruff: noqa: INP001, CPY001

import math
import xml.etree.ElementTree as ET
from dataclasses import dataclass
from pathlib import Path

from scantailor_run import BoxError

# The page outline this script works out may differ from the one stored in
# the project by this much; more means the coordinate mapping is wrong.
OUTLINE_SLACK_PX = 1.5
MIN_DPI = 100

MM_PER_INCH = 25.4

# The steps that keep an entry a page, beside Split Pages' one an image.
STEPS = ("deskew", "select-content", "page-layout", "output")

Polygon = list[tuple[float, float]]
Box = list[float]


@dataclass
class Page:
    """One page of the project, as the first three steps left it."""

    number: int
    id: str
    image_id: str
    path: Path
    width: int
    height: int
    dpi: int
    angle: float
    was_cut: bool
    split_polygon: Polygon
    stored_outline: Polygon
    entry: dict[str, ET.Element]

    @property
    def whole(self) -> Polygon:
        """The uncut image's corners."""
        w, h = float(self.width), float(self.height)
        return [(0.0, 0.0), (w, 0.0), (w, h), (0.0, h)]


def child(element: ET.Element, path: str) -> ET.Element:
    """Return the one element at `path` below `element`, raising if absent."""
    found = element.find(path)
    if found is None:
        msg = (
            f"the project has no <{path}> under <{element.tag}>: not a project saved "
            "after Select Content?"
        )
        raise BoxError(msg)
    return found


def points(element: ET.Element) -> Polygon:
    """Return the x, y of each child of `element`."""
    return [(float(p.get("x", "nan")), float(p.get("y", "nan"))) for p in element]


def cut_polygon(pages: ET.Element, height: float) -> Polygon:
    """Return the region between a single-cut layout's two cutter lines."""
    cuts = []
    for tag in ("cutter1", "cutter2"):
        (x1, y1), (x2, y2) = points(child(pages, tag))
        slope = (x2 - x1) / (y2 - y1)
        cuts.append((x1 + slope * (0.0 - y1), x1 + slope * (height - y1)))
    (left_top, left_bottom), (right_top, right_bottom) = sorted(cuts)
    return [
        (left_top, 0.0),
        (right_top, 0.0),
        (right_bottom, height),
        (left_bottom, height),
    ]


def rotated(polygon: Polygon, angle: float) -> tuple[Polygon, tuple[float, float]]:
    """Map a page polygon into the coordinates ScanTailor stores a box in.

    Those are the image's pixels turned by the deskew angle, then moved so
    the turned polygon's bounding box starts at 0, 0. Returns the polygon
    there and the corner that was moved to 0, 0.
    """
    a = math.radians(angle)
    c, s = math.cos(a), math.sin(a)
    turned = [(x * c - y * s, x * s + y * c) for x, y in polygon]
    min_x, min_y = min(p[0] for p in turned), min(p[1] for p in turned)
    return [(x - min_x, y - min_y) for x, y in turned], (min_x, min_y)


def step_pages(root: ET.Element, step: str) -> dict[str, ET.Element]:
    """Return one step's settings for each page, by page id.

    Only the step's own <page> children: a step also keeps image settings
    under <page> elements one level down, with the same ids.
    """
    pages = child(root, f"filters/{step}").findall("page")
    return {p.get("id", ""): p for p in pages}


def load_pages(root: ET.Element) -> list[Page]:
    """Read every page of the project, refusing what this script cannot map."""
    dirs = {d.get("id"): d.get("path", "") for d in child(root, "directories")}
    files = {
        f.get("id"): Path(dirs[f.get("dirId")]) / f.get("name", "")
        for f in child(root, "files")
    }
    images = {i.get("id", ""): i for i in child(root, "images")}
    split = {i.get("id", ""): i for i in child(root, "filters/page-split")}
    steps = {"page-split": split, **{step: step_pages(root, step) for step in STEPS}}
    pages = []
    for number, el in enumerate(child(root, "pages"), start=1):
        page_id, image_id = el.get("id", ""), el.get("imageId", "")
        if el.get("subPage") != "single":
            msg = (
                f"page {number} is the {el.get('subPage')} half of a two-page spread, "
                "which this script does not map; split the scans into single pages "
                "first"
            )
            raise BoxError(msg)
        entry = {}
        for step, by_id in steps.items():
            found = by_id.get(image_id if step == "page-split" else page_id)
            if found is None:
                msg = (
                    f"page {number} has no entry in <{step}>: not a project "
                    "ScanTailor Advanced saved after Select Content on every page?"
                )
                raise BoxError(msg)
            entry[step] = found
        image = images[image_id]
        size = child(image, "size")
        dpi = int(child(image, "dpi").get("horizontal", "0"))
        if child(image, "dpi").get("vertical") != str(dpi):
            msg = (
                f"page {number} is {dpi} dpi across and "
                f"{child(image, 'dpi').get('vertical')} down; unequal resolutions "
                "are not handled (resample the scan to one)"
            )
            raise BoxError(msg)
        if dpi < MIN_DPI:
            msg = (
                f"page {number} is {dpi} dpi; under {MIN_DPI} is not handled (set the "
                "true dpi in ScanTailor's Fix DPI dialog)"
            )
            raise BoxError(msg)
        split_params = child(entry["page-split"], "params")
        if float(child(split_params, "dependencies/rotation").get("degrees", "0")):
            msg = (
                f"page {number} was turned at Fix Orientation, which this script does "
                "not map; turn the image files instead"
            )
            raise BoxError(msg)
        layout = child(split_params, "pages")
        kind = layout.get("type")
        width, height = int(size.get("width", "0")), int(size.get("height", "0"))
        page = Page(
            number=number,
            id=page_id,
            image_id=image_id,
            path=files[image.get("fileId")],
            width=width,
            height=height,
            dpi=dpi,
            angle=float(child(entry["deskew"], "params").get("angle", "nan")),
            was_cut=kind == "single-cut",
            split_polygon=[],
            stored_outline=points(
                child(
                    entry["select-content"],
                    "params/dependencies/rotated-page-outline",
                ),
            )[:4],
            entry=entry,
        )
        if kind == "single-cut":
            page.split_polygon = cut_polygon(layout, float(height))
        elif kind == "single-uncut":
            page.split_polygon = page.whole
        else:
            msg = (
                f"page {number} has the split layout {kind!r}, which this script does "
                "not map"
            )
            raise BoxError(msg)
        pages.append(page)
    return pages


def number_text(value: float) -> str:
    """Write a number as ScanTailor does: no decimal point on a whole one."""
    return str(int(value)) if float(value) == int(value) else repr(float(value))


def set_points(element: ET.Element, polygon: Polygon) -> None:
    """Replace the element's points by the polygon's, closed, indented alike."""
    indent = element.text if element.text and not element.text.strip() else "\n"
    for old in list(element):
        element.remove(old)
    element.text = indent
    closed = [*polygon, polygon[0]]
    for i, (x, y) in enumerate(closed):
        point = ET.SubElement(element, "point", x=number_text(x), y=number_text(y))
        point.tail = indent if i < len(closed) - 1 else indent[:-2]


def uncut(page: Page) -> None:
    """Make a page ScanTailor cut at Split Pages a whole page in every step."""
    image = page.entry["page-split"]
    image.set("layoutType", "single-uncut")
    params = child(image, "params")
    params.set("mode", "manual")
    layout = child(params, "pages")
    layout.set("type", "single-uncut")
    for tag in ("cutter1", "cutter2"):
        layout.remove(child(layout, tag))
    child(layout, "outline").tail = (layout.text or "\n")[:-2]
    child(params, "dependencies/layoutType").text = "single-uncut"

    deskew = child(page.entry["deskew"], "params")
    deskew.set("mode", "manual")
    set_points(child(deskew, "dependencies/page-outline"), page.whole)

    outline, _ = rotated(page.whole, page.angle)
    select = child(page.entry["select-content"], "params")
    set_points(child(select, "dependencies/rotated-page-outline"), outline)
    rect = child(select, "page-rect")
    rect.set("x", "0")
    rect.set("y", "0")
    rect.set("width", number_text(max(p[0] for p in outline)))
    rect.set("height", number_text(max(p[1] for p in outline)))


def stored_box(page: Page) -> Box | None:
    """Return ScanTailor's own box as x0, y0, x1, y1 on the whole page, if any."""
    rect = child(page.entry["select-content"], "params/content-rect")
    x, y, w, h = (float(rect.get(k, "nan")) for k in ("x", "y", "width", "height"))
    if w <= 0 or h <= 0:
        return None
    # A cut page's box is stored relative to the cut; move it to the whole page.
    _, cut_corner = rotated(page.split_polygon, page.angle)
    _, whole_corner = rotated(page.whole, page.angle)
    dx, dy = cut_corner[0] - whole_corner[0], cut_corner[1] - whole_corner[1]
    return [x + dx, y + dy, x + w + dx, y + h + dy]


def write_box(page: Page, box: Box | None) -> None:
    """Store the box (None: no content) as the page's content box."""
    params = child(page.entry["select-content"], "params")
    x0, y0, x1, y1 = box or [0.0, 0.0, 0.0, 0.0]
    rect = child(params, "content-rect")
    for key, value in (("x", x0), ("y", y0), ("width", x1 - x0), ("height", y1 - y0)):
        rect.set(key, number_text(value))
    size = params.find("content-size-mm")
    if box is None:
        if size is not None:
            params.remove(size)
        return
    if size is None:
        page_rect = child(params, "page-rect")
        size = ET.Element("content-size-mm")
        size.tail = page_rect.tail
        params.insert(list(params).index(page_rect) + 1, size)
    mm = MM_PER_INCH / page.dpi
    size.set("width", number_text((x1 - x0) * mm))
    size.set("height", number_text((y1 - y0) * mm))


def geometry_only(page: Page) -> None:
    """Set the page's Margins and Output steps to change nothing but geometry."""
    layout = child(page.entry["page-layout"], "params")
    layout.set("autoMargins", "0")
    for side in ("top", "right", "bottom", "left"):
        child(layout, "hardMarginsMM").set(side, "0")
    alignment = child(layout, "alignment")
    alignment.set("null", "0")
    alignment.set("hor", "original")
    alignment.set("vert", "original")
    output = child(page.entry["output"], "params")
    output.set("despeckleLevel", "0")
    child(output, "dewarping-options").set("mode", "off")
    for axis in ("horizontal", "vertical"):
        child(output, "dpi").set(axis, str(page.dpi))
    child(output, "splitting").set("splitOutput", "0")
    colours = child(output, "color-params")
    colours.set("colorMode", "colorOrGray")
    as_scanned = child(colours, "color-or-grayscale")
    # Off, the junk outside the box would show in the room size matching adds.
    as_scanned.set("fillMargins", "1")
    as_scanned.set("normalizeIlluminationColor", "0")
    child(as_scanned, "posterization-options").set("enabled", "0")


def write_project(tree: "ET.ElementTree[ET.Element]", target: Path) -> None:
    """Write the project, whole or not at all, and prove it parses."""
    partial = target.with_name(target.name + ".partial")
    tree.write(partial, encoding="utf-8", xml_declaration=False)
    with partial.open("a", encoding="utf-8") as f:
        f.write("\n")
    ET.parse(partial)  # noqa: S314 - the file this script just wrote
    partial.rename(target)
