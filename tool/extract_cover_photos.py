"""Pull the sample photographs out of the archived PhotoBy reference covers.

Each cover is a marketing render of one template over one photograph. Cropping
that photograph gives us a pool of real images to bake our own previews with,
so every template tile shows a different picture instead of the same drawing.

Output: assets/sample/photos/pNN.jpg (bake-time only, not bundled).

Usage: /usr/local/bin/python3 tool/extract_cover_photos.py
"""
from __future__ import annotations

import glob
import os
import sys

import numpy as np
from PIL import Image

OUT = "assets/sample/photos"

# Covers whose crop still carries the reference app's own stamp (drone brand
# logos, "SHOT ON ...", RICOH/Layusen labels) or that repeat the same scene.
# Shipping those would read as a double watermark inside our previews.
BLOCK = {
    "100-1", "159-1", "160-1", "161-1", "162-1", "163-1", "164-1", "165-1",
    "166-1", "168-1", "169-1", "170-1", "191-1", "204-1", "213-1", "240-1",
    "241-1", "26-1", "273-1", "274-1", "275-1", "5-1", "95-1", "15-1",
    "243-1",
}
MIN_SIDE = 220
MAX_W = 1100


def photo_box(image: Image.Image) -> tuple[int, int, int, int] | None:
    """Bounding box of the largest photo-like region (varied, non-paper)."""
    small = image.convert("RGB")
    w, h = small.size
    scale = 220 / max(w, h)
    tw, th = max(1, int(w * scale)), max(1, int(h * scale))
    thumb = np.asarray(small.resize((tw, th), Image.BILINEAR)).astype(np.int16)
    mx = thumb.max(axis=2)
    mn = thumb.min(axis=2)
    # Paper is bright and neutral; frames are dark and neutral. Photos are
    # either saturated or carry local contrast.
    saturated = (mx - mn) > 26
    midtone = (mx > 45) & (mx < 245)
    photo = saturated & midtone
    if photo.sum() < tw * th * 0.08:
        return None
    rows = photo.mean(axis=1)
    cols = photo.mean(axis=0)
    row_idx = np.where(rows > 0.30)[0]
    col_idx = np.where(cols > 0.30)[0]
    if len(row_idx) < 5 or len(col_idx) < 5:
        return None
    # Trim the tails so a stray text row does not stretch the box.
    def span(idx: np.ndarray) -> tuple[int, int]:
        values = rows if idx is rows else cols
        return int(idx.min()), int(idx.max())

    top, bottom = span(row_idx)
    left, right = span(col_idx)
    box = (
        int(left / tw * w),
        int(top / th * h),
        int((right + 1) / tw * w),
        int((bottom + 1) / th * h),
    )
    if box[2] - box[0] < MIN_SIDE or box[3] - box[1] < MIN_SIDE:
        return None
    return box


def dhash(image: Image.Image, size: int = 12) -> int:
    small = image.convert("L").resize((size + 1, size), Image.BILINEAR)
    a = np.asarray(small, dtype=np.int16)
    diff = a[:, 1:] > a[:, :-1]
    bits = 0
    for value in diff.flatten():
        bits = (bits << 1) | int(value)
    return bits


def main() -> None:
    os.makedirs(OUT, exist_ok=True)
    for stale in glob.glob(f"{OUT}/*.jpg"):
        os.remove(stale)
    hashes: list[int] = []
    written = 0
    for path in sorted(glob.glob("assets/brands/references/*.png")):
        name = os.path.splitext(os.path.basename(path))[0]
        if name in BLOCK:
            continue
        with Image.open(path) as cover:
            box = photo_box(cover)
            if box is None:
                print(f"skip {name}: no photo region")
                continue
            photo = cover.convert("RGB").crop(box)
        if photo.width < MIN_SIDE or photo.height < MIN_SIDE:
            print(f"skip {name}: crop too small {photo.size}")
            continue
        h = dhash(photo)
        if any(bin(h ^ other).count("1") < 12 for other in hashes):
            print(f"skip {name}: duplicate picture")
            continue
        hashes.append(h)
        # Trim the outer 6%: cover renders often stamp a small logo or model
        # name near an edge, which would read as a double watermark inside our
        # own preview.
        inset_x = int(photo.width * 0.06)
        inset_y = int(photo.height * 0.06)
        if photo.width - 2 * inset_x >= MIN_SIDE and photo.height - 2 * inset_y >= MIN_SIDE:
            photo = photo.crop(
                (
                    inset_x,
                    inset_y,
                    photo.width - inset_x,
                    photo.height - inset_y,
                )
            )
        # Trim the outer 6%: cover renders often stamp a small logo or model
        # name near an edge, which would read as a double watermark inside our
        # own preview.
        inset_x = int(photo.width * 0.06)
        inset_y = int(photo.height * 0.06)
        if photo.width - 2 * inset_x >= MIN_SIDE and photo.height - 2 * inset_y >= MIN_SIDE:
            photo = photo.crop(
                (
                    inset_x,
                    inset_y,
                    photo.width - inset_x,
                    photo.height - inset_y,
                )
            )
        if photo.width > MAX_W:
            photo = photo.resize(
                (MAX_W, round(photo.height * MAX_W / photo.width)),
                Image.LANCZOS,
            )
        written += 1
        out = f"{OUT}/p{written:02d}.jpg"
        photo.save(out, quality=90)
        print(f"{out} <- {name} {box} {photo.size}")
    print(f"EXTRACTED {written}")


if __name__ == "__main__":
    sys.exit(main())
