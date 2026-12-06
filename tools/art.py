#!/usr/bin/env python3
"""Trace this project's own exercise drawings into Swift, for the one place with room.

    python3 tools/art.py             # rewrite Sources/TallyKit/ExerciseArt.swift
    python3 tools/art.py --sheet     # a contact sheet of every drawing, to look at

Each drawing is a PNG in tools/art/own/, made from the words in tools/art-prompts.md: solid black
pictograms on white. They are thresholded, cropped to the ink and traced to polygons with potrace, then
simplified (Douglas-Peucker) to keep the generated source small enough to compile. No third-party art
is used.
"""

from __future__ import annotations

import math
import re
import sys
from pathlib import Path

HERE = Path(__file__).resolve().parent
ART = HERE / "art"
OUT = HERE.parent / "Sources" / "TallyKit" / "ExerciseArt.swift"

# HIS EXERCISES: each one gets a drawing in tools/art/own/, named by `slug`.
#
# Curated by hand, not fuzzy matched: "back extension" and "leg extension" are
# one edit apart and nothing about a string distance knows they are different
# muscles. Where the dataset has no honest match - plate pinch, farmer hold,
# tib raise, the captains chair - there is no entry, and the card falls back to
# the archetype glyph. A wrong drawing is worse than none.
MACHINES = [
    'EZ curl',
    'RDL',
    'adductor machine',
    'back extension',
    'barbell row',
    'bodyweight squat',
    'captains chair knee raise',
    'close grip pull ups',
    'dead hang',
    'deficit single leg squat',
    'dips',
    'face pulls',
    'farmer hold',
    'flat barbell bench',
    'flat dumbbell',
    'hammer curls',
    'hip abduction',
    'hip thrust',
    'horizontal calf',
    'incline barbell',
    'incline dumbbell',
    'lat pulldown',
    'lateral raise machine',
    'lateral raise seated DB',
    'leg extension',
    'leg press',
    'lying leg curl',
    'machine fly',
    'neck isometrics',
    'overhead dumbbell',
    'overhead ext EZ',
    'overhead press machine',
    'pushdown V bar',
    'pushups',
    'rear delt flye',
    'reverse curl EZ',
    'seated calf bent knee',
    'seated leg curl',
    'semi-sup pull ups',
    'shoulder press machine',
    'shrugs',
    'single arm DB row',
    'squat',
    'standing calf',
    'wide grip pull ups',
    'wrist curl',
    'wrist extension',
]

# How far a point may be moved when simplifying, in the source's own units. The
# art is 167 wide and drawn at 64 points, so one source unit is about a third of
# a point: half a unit is invisible and it removes most of the file.
TOLERANCE = 0.5

def simplify(points: list[tuple[float, float]], tolerance: float) -> list[tuple[float, float]]:
    """Douglas-Peucker. Keeps the shape, drops the points nobody can see."""
    if len(points) < 3:
        return points
    first, last = points[0], points[-1]
    dx, dy = last[0] - first[0], last[1] - first[1]
    length = math.hypot(dx, dy)
    worst, index = 0.0, 0
    for i in range(1, len(points) - 1):
        px, py = points[i]
        if length == 0:
            d = math.hypot(px - first[0], py - first[1])
        else:
            d = abs(dy * px - dx * py + last[0] * first[1] - last[1] * first[0]) / length
        if d > worst:
            worst, index = d, i
    if worst <= tolerance:
        return [first, last]
    return (simplify(points[:index + 1], tolerance)[:-1]
            + simplify(points[index:], tolerance))


# Own art: one PNG per exercise in `tools/art/own/`, named by `slug`.
#
# They are solid black pictograms on white, so there is no ink to pick out:
# threshold, crop to the ink, and let potrace turn the mask into polygons. Its
# GeoJSON backend hands them back already flattened.
OWN = ART / "own"

# The traced art is scaled so its long side is this many units. The tolerance
# below is set for a size of 175, and TOLERANCE is in those units, so the tolerance scales with it.
OWN_SIZE = 512


def slug(machine: str) -> str:
    return re.sub(r"[^a-z0-9]+", "-", machine.lower()).strip("-")


def trace(path: Path) -> tuple[float, float, list[list[tuple[float, float]]]]:
    import json
    import subprocess
    import tempfile
    from PIL import Image

    image = Image.open(path)
    if image.mode in ("RGBA", "LA", "P"):
        image = image.convert("RGBA")
        page = Image.new("RGBA", image.size, "white")
        image = Image.alpha_composite(page, image)
    grey = image.convert("L")
    ink = grey.point(lambda v: 255 if v < 128 else 0)
    box = ink.getbbox()
    if not box:
        raise SystemExit(f"{path.name}: no ink")
    grey = grey.crop(box)
    scale = OWN_SIZE / max(grey.size)
    grey = grey.resize((max(1, round(grey.width * scale)), max(1, round(grey.height * scale))),
                       Image.LANCZOS)
    # 200, not 128: shrinking a thin hand-inked line to 512 greys it out, and
    # at half-way it came back as a dashed line with the muscles gone.
    mask = grey.point(lambda v: 0 if v < 200 else 255).convert("1")
    width, height = mask.size
    with tempfile.TemporaryDirectory() as tmp:
        bitmap = Path(tmp) / "in.pbm"
        mask.save(bitmap)
        # -t: specks smaller than this many pixels are dropped, which is what
        # cleans up the odd grey fleck ChatGPT leaves in the white.
        out = subprocess.run(["potrace", "-b", "geojson", "-t", "8", "-o", "-", str(bitmap)],
                             check=True, capture_output=True).stdout
    shapes: list[list[tuple[float, float]]] = []
    for feature in json.loads(out)["features"]:
        for ring in feature["geometry"]["coordinates"]:
            # GeoJSON is y-up; the app draws y-down.
            points = [(x, height - y) for x, y in ring]
            reduced = simplify(points, TOLERANCE * OWN_SIZE / 175.0)
            if len(reduced) > 2:
                shapes.append(reduced)
    return float(width), float(height), shapes


def sheet(drawings: dict, sources: dict) -> Path:
    """Every drawing as the app will draw it, white on black, for an audit by eye.

    Rendered from the same shapes that go into the Swift, so what is looked at
    is what ships rather than the PNG it came from.
    """
    from PIL import Image, ImageChops, ImageDraw

    cell, pad, label = 220, 18, 34
    columns = 6
    names = sorted(drawings, key=str.lower)
    rows = (len(names) + columns - 1) // columns
    out = Image.new("RGB", (columns * cell, rows * (cell + label)), "black")
    pen = ImageDraw.Draw(out)
    for i, machine in enumerate(names):
        width, height, shapes = drawings[machine]
        x0, y0 = (i % columns) * cell, (i // columns) * (cell + label)
        scale = (cell - 2 * pad) / max(width, height)
        dx = (cell - width * scale) / 2
        dy = (cell - height * scale) / 2
        # Even-odd, as `ArtView` fills: each ring XORed onto the cell's mask.
        mask = Image.new("1", (cell, cell), 0)
        for shape in shapes:
            ring = Image.new("1", (cell, cell), 0)
            ImageDraw.Draw(ring).polygon([(dx + x * scale, dy + y * scale) for x, y in shape], fill=1)
            mask = ImageChops.logical_xor(mask, ring)
        out.paste((255, 255, 255), (x0, y0), mask=mask)
        tag = ""
        pen.text((x0 + 8, y0 + cell + 4), f"{i + 1}. {machine}{tag}", fill=(200, 200, 200))
    path = HERE.parent / ".build" / "art-sheet.png"
    path.parent.mkdir(exist_ok=True)
    out.save(path)
    return path


def main() -> None:
    drawings, sources = {}, {}
    for machine in MACHINES:
        own = OWN / f"{slug(machine)}.png"
        if own.exists():
            drawings[machine], sources[machine] = trace(own), "own"

    if "--sheet" in sys.argv:
        print(f"wrote {sheet(drawings, sources)}")
        return

    own = sorted(m for m, s in sources.items() if s == "own")
    lines = ["// GENERATED BY tools/art.py - DO NOT EDIT BY HAND.", "//"]
    if own:
        lines += [
            f"// {len(own)} drawings are this project's own: generated from words in",
            "// tools/art-prompts.md and traced with potrace. No licence attaches.",
            "//",
        ]
    lines += [
        "// The page each drawing was made for is dropped and the ink is left to",
        "// take the foreground colour, which is what puts a drawing made for white",
        "// paper on a black screen.",
        "//",
        "// THE SHAPES ARE STRINGS, not arrays of CGPoint. Seventeen thousand point",
        "// literals is a switch statement the type checker spends minutes on; the",
        "// same numbers as text parse in microseconds at first use and cost the",
        "// compiler nothing. Format: `width height|x,y x,y;x,y x,y` - one shape per",
        "// semicolon, one point per space.",
        "",
        "import CoreGraphics",
        "",
        "/// A drawing of one exercise being done, machine included.",
        "///",
        "/// Every exercise the app offers, drawn. Anything it does not know -",
        "/// one he adds himself, without picking a drawing - falls back to an SF",
        "/// Symbol, which is a category rather than a machine. See `Icons`.",
        "@MainActor",
        "public enum ExerciseArt {",
        "    public struct Drawing: Sendable {",
        "        public let width: CGFloat",
        "        public let height: CGFloat",
        "        public let shapes: [[CGPoint]]",
        "    }",
        "",
        "    /// The drawing for a machine, or nil where the dataset had no honest",
        "    /// match. A wrong drawing is worse than none.",
        "    public static func drawing(for machine: String) -> Drawing? {",
        "        let key = machine.lowercased()",
        "        if let already = parsed[key] { return already }",
        "        guard let raw = encoded[key] else { return nil }",
        "        let halves = raw.split(separator: \"|\")",
        "        let box = halves[0].split(separator: \" \").map { CGFloat(Double($0) ?? 0) }",
        "        let shapes = halves[1].split(separator: \";\").map { shape in",
        "            shape.split(separator: \" \").map { point -> CGPoint in",
        "                let pair = point.split(separator: \",\")",
        "                return CGPoint(x: Double(pair[0]) ?? 0, y: Double(pair[1]) ?? 0)",
        "            }",
        "        }",
        "        let drawing = Drawing(width: box[0], height: box[1], shapes: shapes)",
        "        parsed[key] = drawing",
        "        return drawing",
        "    }",
        "",
        "    /// Parsed once, kept. A drawing is looked at between sets, which is",
        "    /// exactly when nothing should be doing work.",
        "    private static var parsed: [String: Drawing] = [:]",
        "",
        "    public static var machines: [String] { Array(encoded.keys) }",
        "",
        "    private static let encoded: [String: String] = [",
    ]
    points = 0
    for machine, (width, height, shapes) in sorted(drawings.items()):
        points += sum(len(s) for s in shapes)
        body = ";".join(
            " ".join(f"{x:.1f},{y:.1f}" for x, y in shape) for shape in shapes)
        lines.append(f'        "{machine.lower()}": "{width:g} {height:g}|{body}",')
    lines += [
        "    ]",
        "}",
        "",
    ]
    OUT.write_text("\n".join(lines))
    print(f"wrote {OUT.relative_to(HERE.parent)}: {len(drawings)} drawings, "
          f"{points} points, {OUT.stat().st_size // 1024}KB")


if __name__ == "__main__":
    main()
