"""Check real Mac integration-test exports and compare photo region against its input."""
from hashlib import sha256
from pathlib import Path
import sys

from PIL import Image, ImageChops, ImageStat

root = Path(sys.argv[1])
out = root / "exports"
p = root / "lake-exif.jpg"
expected_hash = sha256(Path("test_fixtures/lake-exif.jpg").read_bytes()).hexdigest()
assert sha256(p.read_bytes()).hexdigest() == expected_hash

def check(path, fmt, size=None):
    with Image.open(path) as im:
        im.load()
        assert im.format == fmt, (path, im.format)
        if size:
            assert im.size == size, (path, im.size, size)
        assert not im.getexif().get_ifd(34853), path
        assert b"GPSLatitude" not in path.read_bytes(), path
        return dict(im.getexif()), im.copy()

with Image.open(p) as source:
    assert source.getexif().get_ifd(34853)
    attrs, _ = check(out / "lake-exif-framed.jpg", "JPEG", (720, 480))
    assert attrs.get(272) == "D5500", attrs
    attrs, _ = check(out / "lake-exif-framed-2.jpg", "JPEG", (720, 480))
    assert not attrs.get(272), attrs
    # 01: 16px side/top, 68px bottom; 09: 68px side, 66px top, 90px bottom.
    for tid, bounds, dims in [
      ("01", (16, 16, 736, 496), (752, 564)),
      ("09", (68, 66, 788, 546), (856, 636)),
    ]:
        _, framed = check(out / tid / "lake-exif-framed.png", "PNG", dims)
        delta = ImageChops.difference(source.convert("RGB"), framed.crop(bounds).convert("RGB"))
        error = ImageStat.Stat(delta).mean
        assert max(error) < 2.5, error
        print(f"{tid}: {dims}; original region unchanged at 720×480; mean RGB delta {error}")

for name, count in [("batch", 30), ("batch-error", 2), ("cancel", 1), ("24mp-results", 2)]:
    paths = sorted((out / name).glob("*.jpg"))
    assert len(paths) == count, (name, len(paths))
    for path in paths:
        check(path, "JPEG")
    print(f"{name}: {count} valid JPEG file(s); no GPS or partial files")
assert not list(out.rglob("*.part"))
print(f"Original SHA256 unchanged: {expected_hash}")
