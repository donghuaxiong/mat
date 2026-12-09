#!/usr/bin/env python3
"""Compare two exported images locally; geometry is verified only with supplied photo rectangles."""
import argparse
import hashlib
import json
from pathlib import Path

from PIL import Image, ImageChops, ImageOps, ImageStat


def region(text):
    try:
        x, y, w, h = map(int, text.split(","))
    except ValueError as e:
        raise argparse.ArgumentTypeError("expected four integers: x,y,width,height") from e
    if min(x, y) < 0 or min(w, h) < 1:
        raise argparse.ArgumentTypeError("x/y must be nonnegative; width and height positive")
    return x, y, w, h


def read_image(path):
    with Image.open(path) as source:
        return ImageOps.exif_transpose(source).convert("RGBA"), source.format


def describe(path, img, fmt, rect):
    result = {
        "path": str(path),
        "sha256": hashlib.sha256(path.read_bytes()).hexdigest(),
        "format": fmt,
        "width": img.width,
        "height": img.height,
    }
    if rect is not None:
        x, y, w, h = rect
        right, bottom = img.width - x - w, img.height - y - h
        if min(right, bottom) < 0:
            raise ValueError(f"photo region is outside the decoded image: {path}")
        result["photo_xywh"] = [x, y, w, h]
        result["margins_ltrb"] = [x, y, right, bottom]
    return result


def compare(a, b):
    if a.size != b.size:
        return None
    delta = ImageChops.difference(a, b)
    return {
        "mean_absolute_rgba": ImageStat.Stat(delta).mean,
        "different_bounds_ltrb": delta.getbbox(alpha_only=False),
    }


def main():
    p = argparse.ArgumentParser(description=__doc__)
    p.add_argument("photoby", type=Path)
    p.add_argument("mat", type=Path)
    p.add_argument("--photoby-photo", type=region, metavar="X,Y,W,H")
    p.add_argument("--mat-photo", type=region, metavar="X,Y,W,H")
    args = p.parse_args()
    a, af = read_image(args.photoby)
    b, bf = read_image(args.mat)
    da = describe(args.photoby.resolve(), a, af, args.photoby_photo)
    db = describe(args.mat.resolve(), b, bf, args.mat_photo)
    result = {
        "reference": da,
        "mat": db,
        "canvas_delta_mat_minus_reference": [b.width - a.width, b.height - a.height],
        "full_pixel_comparison_if_same_canvas": compare(a, b),
        "same_original_and_settings_are_operator_assertions": True,
        "note": "No resampling. JPEG encoder, color profile, font and settings can affect pixel differences; raw error is not a template equivalence verdict.",
    }
    if args.photoby_photo and args.mat_photo:
        def crop(img, xywh):
            x, y, w, h = xywh
            return img.crop((x, y, x + w, y + h))
        result["margins_delta_mat_minus_reference"] = [
            bb - aa for aa, bb in zip(da["margins_ltrb"], db["margins_ltrb"])
        ]
        result["photo_pixels_if_same_size"] = compare(crop(a, args.photoby_photo), crop(b, args.mat_photo))
    print(json.dumps(result, ensure_ascii=False, indent=2))


if __name__ == "__main__":
    main()
