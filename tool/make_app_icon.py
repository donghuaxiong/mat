"""Build the macOS AppIcon set from the supplied square artwork.

The source is a JPEG with a white surround; macOS icons need transparency
outside the rounded plate, so the outer white is flood-filled away (the white
photo frame inside the plate is enclosed by blue and stays opaque).

Usage: /usr/local/bin/python3 tool/make_app_icon.py <source.jpg> <appiconset-dir>
"""
from __future__ import annotations

import sys
from pathlib import Path

from PIL import Image, ImageDraw, ImageFilter

SIZES = {
    "app_icon_16.png": 16,
    "app_icon_32.png": 32,
    "app_icon_64.png": 64,
    "app_icon_128.png": 128,
    "app_icon_256.png": 256,
    "app_icon_512.png": 512,
    "app_icon_1024.png": 1024,
}
# Area of the 1024 canvas the plate covers; Apple's grid keeps a margin so the
# icon optically matches neighbours in the Dock.
CONTENT_RATIO = 0.88


def main(src_path: str, iconset: str) -> None:
    src = Image.open(src_path).convert("RGB")
    px = src.load()
    w, h = src.size

    # Bounding box of the saturated blue plate.
    minx, miny, maxx, maxy = w, h, 0, 0
    for y in range(h):
        for x in range(w):
            r, g, b = px[x, y]
            if b > 140 and b - r > 50:
                if x < minx:
                    minx = x
                if y < miny:
                    miny = y
                if x > maxx:
                    maxx = x
                if y > maxy:
                    maxy = y
    if maxx <= minx:
        raise SystemExit("no blue plate found")
    side = max(maxx - minx, maxy - miny)
    cx, cy = (minx + maxx) // 2, (miny + maxy) // 2
    box = (cx - side // 2, cy - side // 2, cx + side // 2, cy + side // 2)
    plate = src.crop(box).resize((1024, 1024), Image.LANCZOS).convert("RGBA")

    # Alpha: drop white regions that touch the canvas edge.
    white = Image.new("L", plate.size, 255)
    p = plate.load()
    wl = white.load()
    for y in range(1024):
        for x in range(1024):
            r, g, b, _ = p[x, y]
            wl[x, y] = 255 if (r > 200 and g > 200 and b > 200) else 0
    for seed in ((0, 0), (1023, 0), (0, 1023), (1023, 1023)):
        ImageDraw.floodfill(white, seed, 128, thresh=8)
    alpha = white.point(lambda v: 0 if v == 128 else 255)
    # Trim the anti-aliased white fringe left on the plate's rounded edge.
    alpha = alpha.filter(ImageFilter.MinFilter(3))
    plate.putalpha(alpha)

    content = int(1024 * CONTENT_RATIO)
    art = plate.resize((content, content), Image.LANCZOS)
    canvas = Image.new("RGBA", (1024, 1024), (0, 0, 0, 0))
    offset = (1024 - content) // 2
    canvas.paste(art, (offset, offset), art)

    out = Path(iconset)
    for name, size in SIZES.items():
        canvas.resize((size, size), Image.LANCZOS).save(out / name)
    print(f"wrote {len(SIZES)} icons to {out} (plate {side}px, content {content}px)")


if __name__ == "__main__":
    main(sys.argv[1], sys.argv[2])
