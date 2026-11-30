"""Export standalone mouse glyphs and a vector proof sheet from the shared drawings."""

from copy import deepcopy
from pathlib import Path
import xml.etree.ElementTree as ET


ROOT = Path(__file__).resolve().parent
SVG = "http://www.w3.org/2000/svg"
ET.register_namespace("", SVG)

# Review numbers are permanent so feedback survives later additions and rearrangements.
# Each entry gives its review number, filename stem, label, drawing, and target.
CATALOG = [
    ("Common controls", [
        (1, "left-button", "Left button", "top", "left-button"),
        (2, "right-button", "Right button", "top", "right-button"),
        (3, "top-center", "Top center button", "top", "top-center"),
        (4, "wheel-press", "Wheel press", "top", "wheel"),
        (5, "wheel-up", "Scroll up", "top", "wheel"),
        (6, "wheel-down", "Scroll down", "top", "wheel"),
        (7, "thumb-front", "Front thumb button", "side", "thumb-front"),
        (8, "thumb-rear", "Rear thumb button", "side", "thumb-rear"),
        (9, "thumb-trigger", "Thumb trigger", "side", "thumb-trigger"),
        (10, "wheel-left", "Scroll left", "top", "wheel"),
        (11, "wheel-right", "Scroll right", "top", "wheel"),
    ]),
    ("Additional body controls", [
        (12, "center-front", "Center · front", "top", "center-front"),
        (13, "center-rear", "Center · rear", "top", "center-rear"),
        (14, "index-front", "Index · front", "top", "index-front"),
        (15, "index-rear", "Index · rear", "top", "index-rear"),
        (16, "base-button", "Underside button", "underside", "base-button"),
        (17, "pinky", "Pinky button", "top", "pinky"),
        (18, "side-leading", "Side trio · front", "side", "side-leading"),
        (19, "side-middle", "Side trio · middle", "side", "side-middle"),
        (20, "side-trailing", "Side trio · rear", "side", "side-trailing"),
        (21, "thumb-paddle", "Thumb paddle", "side", "thumb-paddle"),
        (22, "right-side-front", "Right side · front", "right-side", "thumb-front"),
        (23, "right-side-rear", "Right side · rear", "right-side", "thumb-rear"),
    ]),
]
for plate_size, first_number in ((6, 24), (12, 30)):
    entries = []
    for key in range(1, plate_size + 1):
        stem = f"plate-{plate_size}-key-{key}"
        entries.append((first_number + key - 1, stem, f"{plate_size}-key plate · {key}",
                        f"plate-{plate_size}", f"key-{key}"))
    CATALOG.append((f"{plate_size}-button thumb plate", entries))
CATALOG.append(("Device list", [(42, "mouse", "Mouse", "top", None)]))


def build_icon(name, label, view, target):
    drawing = ET.parse(ROOT / "sources" / f"{view}.svg").getroot()
    hits = 0
    for shape in list(drawing):
        only = shape.attrib.pop("data-only", None)
        region = shape.attrib.pop("data-target", None)
        if only not in (None, name) or region not in (None, target):
            drawing.remove(shape)
        elif region is not None and region == target:
            shape.set("fill", "currentColor")
            hits += 1
    if target is not None and hits != 1:
        raise ValueError(f"{name} needs exactly one target region named {target}")
    title = ET.Element("title")
    title.text = label
    drawing.insert(0, title)
    drawing.set("width", "32")
    drawing.set("height", "32")
    return drawing


def save_svg(path, drawing):
    ET.indent(drawing, space="  ")
    path.write_text(ET.tostring(drawing, encoding="unicode") + "\n", encoding="utf-8")


def place_icon(sheet, icon, x, y, size, ink):
    copy = deepcopy(icon)
    copy.attrib.update(x=str(x), y=str(y), width=str(size), height=str(size), color=ink)
    sheet.append(copy)


def caption(sheet, x, y, label, size, ink, anchor="start", weight="normal"):
    text = ET.SubElement(sheet, "text", {
        "x": str(x), "y": str(y), "fill": ink, "text-anchor": anchor,
        "font-size": str(size), "font-weight": weight,
        "font-family": "Helvetica Neue, Helvetica, Arial, sans-serif",
    })
    text.text = label


def build_preview(sections):
    columns = 6
    cell_width = 144
    cell_height = 88
    margin = 20
    width = 2 * margin + columns * cell_width
    ink, paper, muted = "#1e2d30", "#fafaf6", "#4c6061"
    sheet = ET.Element(f"{{{SVG}}}svg", width=str(width))
    ET.SubElement(sheet, "title").text = "OpenSnek numbered mouse binding icons"
    background = ET.SubElement(sheet, "rect", width=str(width), fill=paper)
    caption(sheet, margin, 39, "Mouse bindings", 27, ink, weight="bold")
    caption(sheet, width - margin, 37, "Dark samples at 24 px", 14, muted, anchor="end")

    y = 61
    for heading, icons in sections:
        ET.SubElement(sheet, "path", d=f"M{margin} {y} H{width - margin}", stroke="#a5b3ac")
        caption(sheet, margin, y + 22, heading, 16, ink, weight="bold")
        y += 32
        for index, (number, icon, label) in enumerate(icons):
            row, col = divmod(index, columns)
            x = margin + col * cell_width
            top = y + row * cell_height
            caption(sheet, x, top + 20, f"#{number:02}", 13, muted, weight="bold")
            place_icon(sheet, icon, x + 34, top + 1, 50, ink)
            ET.SubElement(sheet, "rect", x=str(x + 91), y=str(top + 12),
                          width="28", height="28", rx="3", fill=ink)
            place_icon(sheet, icon, x + 93, top + 14, 24, paper)
            caption(sheet, x, top + 70, label, 14, ink)
        rows = (len(icons) + columns - 1) // columns
        y += rows * cell_height + 4

    height = y + 8
    sheet.attrib.update(height=str(height), viewBox=f"0 0 {width} {height}")
    background.set("height", str(height))
    return sheet


def main():
    exports = ROOT.parents[2] / "OpenSnek/Sources/OpenSnek/Resources/MouseBindings"
    exports.mkdir(exist_ok=True)
    sections = []
    for heading, entries in CATALOG:
        icons = []
        for number, name, label, view, target in entries:
            icon = build_icon(name, label, view, target)
            save_svg(exports / f"{name}.svg", icon)
            icons.append((number, icon, label))
        sections.append((heading, icons))
    save_svg(ROOT / "preview.svg", build_preview(sections))


if __name__ == "__main__":
    main()
