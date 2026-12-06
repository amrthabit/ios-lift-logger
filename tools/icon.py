#!/usr/bin/env python3
"""Draw Icon.png: a tally.

One 1024x1024 PNG. xtool derives every other size from it, and there is no
asset catalog here on purpose - `actool` is a macOS binary, so an
Assets.xcassets would need the one machine this project exists to avoid.

The mark is the obvious one: four uprights and a diagonal through them, which
is the whole idea of the app in the oldest possible notation. Same palette as
the app - pure black ground, pure white mark, square corners, no gradient, no
shadow, no rounding. iOS applies its own mask, so the corners here stay square.

    python3 tools/icon.py
"""
from PIL import Image, ImageDraw

SIZE = 1024
BG = (0, 0, 0)
FG = (255, 255, 255)

# Four uprights across the middle two thirds, and a diagonal struck through
# them. Stroke width is a fraction of the canvas so the mark reads at 40px on a
# home screen as well as it does at 1024.
STROKE = SIZE // 16
MARGIN_X = SIZE // 4
TOP = SIZE // 3
BOTTOM = SIZE - SIZE // 3


def main() -> None:
    image = Image.new("RGB", (SIZE, SIZE), BG)
    draw = ImageDraw.Draw(image)

    span = SIZE - 2 * MARGIN_X
    # Four uprights, evenly spaced across the span.
    gap = span / 3
    for i in range(4):
        x = MARGIN_X + gap * i
        draw.line([(x, TOP), (x, BOTTOM)], fill=FG, width=STROKE)

    # The fifth mark: struck through the other four, low left to high right.
    # Extended a little past both ends so it reads as crossing them rather than
    # meeting them.
    over = STROKE
    draw.line(
        [(MARGIN_X - over, BOTTOM - STROKE), (MARGIN_X + span + over, TOP + STROKE)],
        fill=FG,
        width=STROKE,
    )

    image.save("Icon.png")
    print(f"wrote Icon.png {SIZE}x{SIZE}")


if __name__ == "__main__":
    main()
