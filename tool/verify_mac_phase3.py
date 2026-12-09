"""Verify native Mac output and copy inspected samples for delivery."""
from hashlib import sha256
from pathlib import Path
from shutil import copyfile
import re
import sys

from PIL import Image, ImageChops

baseline_path, regression_path, workbench_path, delivery_path = map(Path, sys.argv[1:])
delivery_path.mkdir(parents=True, exist_ok=True)
for d in ("samples/folio", "samples/canvas", "samples/mark", "screenshots"):
    (delivery_path / d).mkdir(parents=True, exist_ok=True)


def passed(path):
    text = path.read_text()
    assert "All tests passed!" in text, path
    return text


def bmp(path, fmt="PNG"):
    with Image.open(path) as im:
        im.load()
        assert im.format == fmt, path
        assert not im.getexif().get_ifd(34853), path
        assert b"GPSLatitude" not in path.read_bytes(), path
        return im.convert("RGBA")


def same(a, b):
    return a.size == b.size and a.tobytes() == b.tobytes()


def old_run(path):
    log = passed(path)
    return Path(re.search(r"^HX_REAL_RESULT=(.+) IMPORT_MS=", log, re.M)[1])


baseline, regression = map(old_run, (baseline_path, regression_path))
for version in (baseline, regression):
    outputs = list((version / "batch").glob("*.jpg"))
    assert len(outputs) == 30, version
    for output in outputs:
        bmp(output, "JPEG")
names = ("braies.jpg", "lake-small.jpg", "seceda.jpg")
for tid in ("01", "03", "05", "07"):
    for name in names:
        output = f"{tid}/{Path(name).stem}-framed.png"
        assert same(bmp(baseline / output), bmp(regression / output)), output
print("0.2.0 → 0.3.0: exact pixel parity in 12 existing-template PNG exports (4 templates × 3 real photos); both 30-file mixed-format runs passed.")

log = passed(workbench_path)
root = Path(re.search(r"^HX_PHASE3_ROOT=(.+)$", log, re.M)[1])
read_box = lambda s: tuple(map(int, s.split(",")))
checks = dict((name, list(map(read_box, (photo, mark, folio))))
              for name, photo, mark, folio in re.findall(r"^HX_PHASE3 (\S+) (\S+) (\S+) (\S+)$", log, re.M))
assert set(checks) == set(names)
assert len(tuple((root / "batch").glob("*.png"))) == 3
assert not list(root.rglob("*.part"))
for source in names:
    name = f"{Path(source).stem}-framed.png"
    photo_box, mark_box, folio_box = checks[source]
    reference, canvas, combined, folio = [bmp(root / key / name)
                                          for key in ("reference", "plain", "batch", "folio")]
    assert canvas.width * 5 == canvas.height * 4
    assert same(canvas.crop(photo_box), reference), source
    assert same(folio.crop(folio_box), reference), source
    # RGBA getbbox uses alpha by default, so compare RGB to locate painted ink.
    differences = ImageChops.difference(canvas.convert("RGB"), combined.convert("RGB")).getbbox()
    assert differences and mark_box[0] <= differences[0] and mark_box[1] <= differences[1]
    assert mark_box[2] >= differences[2] and mark_box[3] >= differences[3]
    x0, y0, x1, y1 = folio_box
    side = reference.width < reference.height
    folio_text = folio.crop((x1, y0, folio.width, y1) if side else (x0, y1, x1, folio.height))
    assert len(folio_text.getcolors(20000)) > 6, (source, "folio caption pixels")
    for origin, folder in (("plain", "canvas"), ("batch", "mark"), ("folio", "folio")):
        copyfile(root / origin / name, delivery_path / "samples" / folder / name)
    print(f"{source}: {canvas.width}x{canvas.height} (4:5), photo {photo_box}; watermark delta {differences}; folio caption {'right' if side else 'bottom'}.")
screen = root / "screens" / "custom-mark-workbench.png"
bmp(screen)
copyfile(screen, delivery_path / "screenshots" / screen.name)
assert sha256(screen.read_bytes()).digest() == sha256((delivery_path / "screenshots" / screen.name).read_bytes()).digest()
