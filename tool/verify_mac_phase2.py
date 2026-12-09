"""Validate both real-photo runs, then copy 24 verified comparison exports."""
from pathlib import Path
from shutil import copyfile
import re
import sys

from PIL import Image, ImageChops


def read_run(log):
    content = log.read_text()
    assert "All tests passed!" in content, log
    root, timing = re.search(
        r"^HX_REAL_RESULT=(.+) (IMPORT_MS=\d+ EXPORT_MS=\d+)$", content, re.M
    ).groups()
    root = Path(root)
    records = {}
    for tid, source, w, h, x, y, pw, ph in re.findall(
        r"^FRAME (\d\d) (\S+) (\d+)x(\d+) region=(\d+),(\d+),(\d+),(\d+)$",
        content,
        re.M,
    ):
        path = root / tid / f"{Path(source).stem}-framed.png"
        records[tid, source] = path, (int(w), int(h)), (*map(int, (x, y, pw, ph)),)
    assert len(records) == 12
    batch = list((root / "batch").glob("*.jpg"))
    assert len(batch) == 30 and not list(root.rglob("*.part")), root
    for path in batch:
        load(path, "JPEG")
    return records, timing


def load(path, kind, dims=None):
    with Image.open(path) as photo:
        photo.load()
        assert photo.format == kind and (not dims or photo.size == dims), path
        assert not photo.getexif().get_ifd(34853), path
        assert b"GPSLatitude" not in path.read_bytes(), path
        return photo.convert("RGB")


before, before_time = read_run(Path(sys.argv[1]))
after, after_time = read_run(Path(sys.argv[2]))
target = Path(sys.argv[3])
assert before.keys() == after.keys()
for key in sorted(after):
    tid, source = key
    path_a, size_a, region_a = before[key]
    path_b, size_b, region_b = after[key]
    assert size_a == size_b and region_a == region_b, key
    x, y, w, h = region_a
    a = load(path_a, "PNG", size_a)
    b = load(path_b, "PNG", size_b)
    assert ImageChops.difference(a, b).getbbox(), (key, "expected style refinement")
    photo_delta = ImageChops.difference(
        a.crop((x, y, x + w, y + h)), b.crop((x, y, x + w, y + h))
    ).getbbox()
    if tid in ("01", "03"):
        assert photo_delta is None, (key, photo_delta)
        assert ImageChops.difference(
            a.crop((0, 0, size_a[0], y + h)), b.crop((0, 0, size_b[0], y + h))
        ).getbbox() is None, (key, "artwork outside caption")
    else:
        assert photo_delta and photo_delta[1] >= h - round(min(w, h) * 0.27), (
            key,
            photo_delta,
        )
        if tid == "07":
            assert size_b == (w, h)
    for version, path in (("0.1.0", path_a), ("0.2.0", path_b)):
        dest = target / tid / f"{version}-{Path(source).stem}.png"
        dest.parent.mkdir(parents=True, exist_ok=True)
        copyfile(path, dest)
    print(f"{tid} {source} {size_b[0]}x{size_b[1]} photo delta: {photo_delta}")
print(f"Actual Mac bridge: baseline {before_time}; phase 2 {after_time}")
print("30/30 valid GPS-free JPEG outputs in each run; 24 PNG exports verified.")
