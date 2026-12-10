"""Build the iOS AppIcon set from the macOS 1024pt master.

The macOS artwork is a rounded plate floating on a transparent margin with a
drop shadow. iOS instead paints its own mask over a full-bleed square, so the
plate is cropped to its opaque bounds, centred into a square, and laid on a
blurred fill sampled from the plate itself — corners match the plate colour, so
the rounded silhouette disappears into the background.

Usage: python3 tool/make_ios_icons.py [<master.png>] [<appiconset-dir>]
"""
from __future__ import annotations

import re
import sys
from collections import Counter
from pathlib import Path

from PIL import Image

DEFAULT_MASTER = "macos/Runner/Assets.xcassets/AppIcon.appiconset/app_icon_1024.png"
DEFAULT_SET = "ios/Runner/Assets.xcassets/AppIcon.appiconset"

# "Icon-App-20x20@2x.png" -> 20 * 2
NAME = re.compile(r"Icon-App-([\d.]+)x([\d.]+)@(\d)x\.png")


def square_master(path: Path) -> Image.Image:
    src = Image.open(path).convert("RGBA")
    alpha = src.split()[-1]
    # Ignore the soft shadow: only count pixels the plate actually covers.
    bounds = alpha.point(lambda v: 255 if v > 200 else 0).getbbox()
    if bounds is None:
        raise SystemExit("master has no opaque pixels")
    plate = src.crop(bounds)
    w, h = plate.size
    side = min(w, h)
    left, top = (w - side) // 2, (h - side) // 2
    plate = plate.crop((left, top, left + side, top + side))

    fg = plate.resize((1024, 1024), Image.LANCZOS)

    # Flat fill drawn from the plate's own dominant tone, then blurred so the
    # corners continue the plate's gradient instead of showing a seam.
    opaque = [
        fg.getpixel((x, y))[:3]
        for y in range(0, 1024, 16)
        for x in range(0, 1024, 16)
        if fg.getpixel((x, y))[3] > 250
    ]
    dominant = Counter(opaque).most_common(1)[0][0]
    # Fill from the plate's own outer ring so the rounded silhouette continues
    # seamlessly into the corners once iOS applies its mask.
    ring = [
        fg.getpixel((x, y))[:3]
        for y in range(0, 1024, 2)
        for x in range(0, 1024, 2)
        if fg.getpixel((x, y))[3] > 250 and (x < 24 or x > 999 or y < 24 or y > 999)
    ]
    fill_colour = tuple(
        sorted(channel)[len(channel) // 2] for channel in zip(*ring)
    ) if ring else Counter(opaque).most_common(1)[0][0]
    canvas = Image.new("RGB", fg.size, fill_colour)
    canvas.paste(fg, (0, 0), fg)
    return canvas


def main() -> None:
    master = Path(sys.argv[1] if len(sys.argv) > 1 else DEFAULT_MASTER)
    target = Path(sys.argv[2] if len(sys.argv) > 2 else DEFAULT_SET)
    art = square_master(master)
    written = 0
    for png in sorted(target.glob("Icon-App-*.png")):
        match = NAME.search(png.name)
        if not match:
            continue
        width = round(float(match.group(1)) * int(match.group(3)))
        art.resize((width, width), Image.LANCZOS).save(png, optimize=True)
        written += 1
        print(f"{png.name}: {width}x{width}")
    if not written:
        raise SystemExit(f"no Icon-App-*.png found in {target}")
    art.save(target / "Icon-App-1024x1024@1x.png", optimize=True)
    print(f"master flattened to 1024x1024 ({written} sizes updated)")


if __name__ == "__main__":
    main()
