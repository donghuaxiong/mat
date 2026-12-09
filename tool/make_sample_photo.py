"""Draw the sample photo used by the in-app template previews.

The preview tiles should show a real render of each template, so they need a
photograph-like input. Painting our own sunrise landscape keeps the asset free
of third-party imagery while still reading as a photo at thumbnail size.

Usage: /usr/local/bin/python3 tool/make_sample_photo.py <out.jpg>
"""
from __future__ import annotations

import math
import random
import sys

from PIL import Image, ImageDraw, ImageFilter

W, H = 1600, 1067
HORIZON = int(H * 0.52)


def lerp(a, b, t):
    return tuple(int(a[i] + (b[i] - a[i]) * t) for i in range(3))


def sky() -> Image.Image:
    img = Image.new("RGB", (W, HORIZON), (0, 0, 0))
    px = img.load()
    top = (18, 30, 58)
    mid = (78, 96, 140)
    warm = (236, 152, 96)
    for y in range(HORIZON):
        t = y / (HORIZON - 1)
        if t < 0.62:
            base = lerp(top, mid, t / 0.62)
        else:
            base = lerp(mid, warm, (t - 0.62) / 0.38)
        for x in range(W):
            # gentle horizontal warmth drift toward the sun side
            glow = math.exp(-(((x - W * 0.62) / (W * 0.42)) ** 2)) * 26 * t
            px[x, y] = (
                min(255, int(base[0] + glow)),
                min(255, int(base[1] + glow * 0.7)),
                min(255, int(base[2] + glow * 0.3)),
            )
    return img


def ridge(draw, base_y, amp, color, seed, step=3):
    rnd = random.Random(seed)
    phases = [rnd.uniform(0, 6.283) for _ in range(5)]
    freq = [rnd.uniform(0.6, 2.4) for _ in range(5)]
    pts = []
    for x in range(-10, W + 11, step):
        y = base_y
        for i in range(5):
            y += amp * (0.55**i) * math.sin(freq[i] * x / W * 6.283 + phases[i])
        pts.append((x, int(y)))
    pts += [(W + 10, H), (-10, H)]
    draw.polygon(pts, fill=color)


def main(out_path: str) -> None:
    canvas = Image.new("RGB", (W, H), (10, 12, 20))
    canvas.paste(sky(), (0, 0))
    draw = ImageDraw.Draw(canvas, "RGBA")

    # sun
    sun_x, sun_y, sun_r = int(W * 0.62), int(HORIZON * 0.80), 34
    for r in range(sun_r * 3, sun_r, -2):
        alpha = int(10 * (1 - (r - sun_r) / (sun_r * 2)))
        draw.ellipse(
            (sun_x - r, sun_y - r, sun_x + r, sun_y + r),
            fill=(255, 226, 176, alpha),
        )
    draw.ellipse(
        (sun_x - sun_r, sun_y - sun_r, sun_x + sun_r, sun_y + sun_r),
        fill=(255, 232, 190),
    )

    # layered ridges, far to near
    ridge(draw, HORIZON - 40, 34, (86, 96, 130), 11)
    ridge(draw, HORIZON + 10, 46, (60, 70, 100), 23)
    ridge(draw, HORIZON + 80, 58, (42, 50, 74), 37)
    ridge(draw, HORIZON + 170, 70, (30, 36, 54), 51)
    ridge(draw, HORIZON + 280, 86, (20, 24, 38), 67)

    # mist between ridges
    mist = Image.new("RGBA", (W, H), (0, 0, 0, 0))
    md = ImageDraw.Draw(mist)
    for y, a in ((HORIZON - 20, 70), (HORIZON + 60, 60), (HORIZON + 150, 44)):
        md.rectangle((0, y, W, y + 90), fill=(214, 220, 236, a))
    mist = mist.filter(ImageFilter.GaussianBlur(38))
    canvas = Image.alpha_composite(canvas.convert("RGBA"), mist).convert("RGB")

    # foreground spruces on the nearest ridge for silhouette detail
    rnd = random.Random(91)
    for i in range(26):
        x = rnd.randint(-20, W + 20)
        base = H - rnd.randint(0, 40)
        h = rnd.randint(90, 190)
        w = h * rnd.uniform(0.20, 0.30)
        d = ImageDraw.Draw(canvas)
        d.polygon(
            [
                (x, base - h),
                (x - w * 0.5, base - h * 0.55),
                (x - w * 0.22, base - h * 0.55),
                (x - w * 0.62, base - h * 0.22),
                (x - w * 0.30, base - h * 0.22),
                (x - w * 0.62, base),
                (x + w * 0.62, base),
                (x + w * 0.30, base - h * 0.22),
                (x + w * 0.62, base - h * 0.22),
                (x + w * 0.22, base - h * 0.55),
                (x + w * 0.5, base - h * 0.55),
            ],
            fill=(9, 11, 18),
        )

    # vignette
    vig = Image.new("L", (W, H), 0)
    vd = ImageDraw.Draw(vig)
    vd.ellipse((-W * 0.25, -H * 0.25, W * 1.25, H * 1.25), fill=255)
    vig = vig.filter(ImageFilter.GaussianBlur(180))
    dark = Image.new("RGB", (W, H), (0, 0, 0))
    canvas = Image.composite(canvas, Image.blend(canvas, dark, 0.35), vig)

    # subtle grain so it does not read as flat vector art
    noise = Image.effect_noise((W, H), 14).convert("L").point(lambda v: 128 + (v - 128) // 3)
    canvas = Image.blend(canvas, Image.merge("RGB", (noise, noise, noise)), 0.05)

    canvas.save(out_path, quality=92)
    print("wrote", out_path, canvas.size)


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else "/tmp/preview-photo.jpg")
