"""Draw the sample identity avatar used by the baked template previews.

Identity-free templates need something in the avatar slot or the preview shows a
blank plate; a neutral monogram keeps it honest without shipping anyone's face.

Usage: /usr/local/bin/python3 tool/make_preview_avatar.py [out.png]
"""
from __future__ import annotations

import sys

from PIL import Image, ImageDraw, ImageFont

SIZE = 256


def main(out: str) -> None:
    image = Image.new("RGBA", (SIZE, SIZE), (0, 0, 0, 0))
    draw = ImageDraw.Draw(image)
    draw.ellipse((8, 8, SIZE - 8, SIZE - 8), fill=(20, 36, 72, 255))
    draw.ellipse((40, 40, SIZE - 40, SIZE - 40), fill=(32, 58, 110, 255))
    try:
        font = ImageFont.truetype(
            "/System/Library/Fonts/Supplemental/Arial Bold.ttf", 150
        )
    except OSError:
        font = None
    draw.text(
        (SIZE / 2, SIZE / 2 - 8),
        "M",
        font=font,
        anchor="mm",
        fill=(235, 242, 255, 255),
    )
    image.save(out)
    print("wrote", out)


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else "assets/sample/preview-avatar.png")
