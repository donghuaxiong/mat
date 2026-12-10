"""Generate the Android and Windows launcher icons from the macOS master.

Android gets both layers the platform expects:
  * mipmap-anydpi-v26 adaptive icon — solid brand background colour plus a
    foreground plate scaled into the 72/108dp safe zone
  * legacy ic_launcher.png for anything that still reads the plain bitmap

Windows gets a multi-resolution .ico, flattened full-bleed because the shell
does not apply a mask of its own.

Usage: python3 tool/make_platform_icons.py [<master.png>]
"""
from __future__ import annotations

import sys
from pathlib import Path

import numpy as np
from PIL import Image

DEFAULT_MASTER = "macos/Runner/Assets.xcassets/AppIcon.appiconset/app_icon_1024.png"
ANDROID_RES = Path("android/app/src/main/res")
WINDOWS_ICO = Path("windows/runner/resources/app_icon.ico")

# density -> (legacy px, adaptive foreground px)
DENSITIES = {
    "mdpi": (48, 108),
    "hdpi": (72, 162),
    "xhdpi": (96, 216),
    "xxhdpi": (144, 324),
    "xxxhdpi": (192, 432),
}
ICO_SIZES = [(16, 16), (24, 24), (32, 32), (48, 48), (64, 64), (128, 128), (256, 256)]
# Adaptive foreground artwork occupies 70% of the 108dp canvas, close to the
# 72dp safe zone while keeping the frame optically large.
FOREGROUND_SCALE = 0.70


def plate(master: Path) -> Image.Image:
    """The artwork cropped to its opaque bounds and centred in a square."""
    src = Image.open(master).convert("RGBA")
    bounds = src.split()[-1].point(lambda v: 255 if v > 200 else 0).getbbox()
    if bounds is None:
        raise SystemExit("master has no opaque pixels")
    art = src.crop(bounds)
    w, h = art.size
    side = min(w, h)
    return art.crop(((w - side) // 2, (h - side) // 2, (w - side) // 2 + side, (h - side) // 2 + side))


def corner_colour(square: Image.Image) -> tuple[int, int, int]:
    """Median of the outermost opaque ring, so the fill continues the plate."""
    ring = [
        square.getpixel((x, y))[:3]
        for y in range(0, square.size[1], 2)
        for x in range(0, square.size[0], 2)
        if square.getpixel((x, y))[3] > 250
        and (
            x < 24
            or x > square.size[0] - 25
            or y < 24
            or y > square.size[1] - 25
        )
    ]
    if not ring:
        return (24, 90, 240)
    return tuple(sorted(c)[len(c) // 2] for c in zip(*ring))


def _box_blur(image: np.ndarray, radius: int) -> np.ndarray:
    padded = np.pad(image, ((radius, radius), (radius, radius), (0, 0)), mode="edge")
    sums = padded.cumsum(axis=0).cumsum(axis=1)
    sums = np.pad(sums, ((1, 0), (1, 0), (0, 0)), mode="constant")
    h, w = image.shape[:2]
    k = radius * 2 + 1
    return (
        sums[k : k + h, k : k + w]
        - sums[0:h, k : k + w]
        - sums[k : k + h, 0:w]
        + sums[0:h, 0:w]
    ) / (k * k)


def extend_edges(art: Image.Image, pad_ratio: float = 0.08) -> Image.Image:
    """Replicate the outer edge outwards so the square has no transparent gaps.

    Corner triangles are the only transparent part of an inset plate; copying
    the border row/column into them keeps each side's own tone (lighter along
    the top, deeper at the bottom) instead of averaging everything into one
    flat colour.
    """
    side = art.size[0]
    pad = round(side * pad_ratio)
    data = np.asarray(art)
    padded = np.pad(data, ((pad, pad), (pad, pad), (0, 0)), mode="edge")
    return Image.fromarray(padded, "RGBA").resize((side, side), Image.LANCZOS)


def flat_square(art: Image.Image, size: int, background: tuple[int, int, int]) -> Image.Image:
    canvas = Image.new("RGB", (size, size), background)
    scaled = art.resize((size, size), Image.LANCZOS)
    canvas.paste(scaled, (0, 0), scaled)
    return canvas


def main() -> None:
    master = Path(sys.argv[1] if len(sys.argv) > 1 else DEFAULT_MASTER)
    art = plate(master)
    # The plate carries its own specular rim. Crop just inside it for the
    # adaptive foreground, otherwise the rim shows as a second rounded edge
    # floating on the background colour.
    side = art.size[0]
    inset = round(side * 0.035)
    inner = art.crop((inset, inset, side - inset, side - inset))
    background = corner_colour(inner)
    hex_colour = "#%02X%02X%02X" % background
    print(f"background {hex_colour}")

    anydpi = ANDROID_RES / "mipmap-anydpi-v26"
    anydpi.mkdir(parents=True, exist_ok=True)
    (anydpi / "ic_launcher.xml").write_text(
        '<?xml version="1.0" encoding="utf-8"?>\n'
        '<adaptive-icon xmlns:android="http://schemas.android.com/apk/res/android">\n'
        '    <background android:drawable="@color/ic_launcher_background" />\n'
        '    <foreground android:drawable="@mipmap/ic_launcher_foreground" />\n'
        "</adaptive-icon>\n"
    )
    (ANDROID_RES / "values" / "ic_launcher_background.xml").write_text(
        '<?xml version="1.0" encoding="utf-8"?>\n'
        "<resources>\n"
        f'    <color name="ic_launcher_background">{hex_colour}</color>\n'
        "</resources>\n"
    )

    fg_art = extend_edges(inner)

    for density, (legacy, foreground) in DENSITIES.items():
        folder = ANDROID_RES / f"mipmap-{density}"
        folder.mkdir(parents=True, exist_ok=True)
        flat_square(art, legacy, background).save(folder / "ic_launcher.png", optimize=True)

        fg_art.resize((foreground, foreground), Image.LANCZOS).convert("RGB").save(
            folder / "ic_launcher_foreground.png", optimize=True
        )
        print(f"{density}: legacy {legacy}px, foreground {foreground}px")

    art.resize((256, 256), Image.LANCZOS).save(WINDOWS_ICO, format="ICO", sizes=ICO_SIZES)
    print(f"{WINDOWS_ICO}: {len(ICO_SIZES)} sizes")


if __name__ == "__main__":
    main()
