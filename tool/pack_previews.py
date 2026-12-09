"""Pack the baked template renders into small WebP assets.

Pipeline:
  1. flutter test --no-pub test/preview_bake_test.dart   -> build/preview-raw/*.png
  2. /usr/local/bin/python3 tool/pack_previews.py        -> assets/previews/*.webp
  3. flutter build (tool/build_macos.sh)                 -> bundle the assets

Usage: /usr/local/bin/python3 tool/pack_previews.py [width]
"""
from __future__ import annotations

import glob
import os
import sys

from PIL import Image

WIDTH = int(sys.argv[1]) if len(sys.argv) > 1 else 340


def main() -> None:
    os.makedirs("assets/previews", exist_ok=True)
    files = sorted(glob.glob("build/preview-raw/*.png"))
    total = 0
    for path in files:
        image = Image.open(path).convert("RGB")
        height = round(image.height * WIDTH / image.width)
        image = image.resize((WIDTH, height), Image.LANCZOS)
        out = f"assets/previews/{os.path.splitext(os.path.basename(path))[0]}.webp"
        image.save(out, "WEBP", quality=86, method=6)
        total += os.path.getsize(out)
    print(f"{len(files)} previews, {total / 1024 / 1024:.1f} MB")


if __name__ == "__main__":
    main()
