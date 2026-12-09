"""Compare Mat's headless brand renders with the installed PhotoBy covers.

The covers are rendered at different pixel sizes than Mat's own output, so every
comparison is normalized: Mat's photo rectangle is scaled by
cover_width / mat_width and then compared with the photo rectangle measured on
the cover. Aspect-ratio drift is reported separately because it means the frame
padding itself differs, not just the pixel scale.

Usage: /usr/local/bin/python3 tool/audit_cover_parity.py
"""
from __future__ import annotations

import json
from pathlib import Path

from PIL import Image, ImageChops, ImageDraw

ROOT = Path(__file__).resolve().parent.parent
AUDIT = ROOT / "output/photoby-parity/brand-coverage-audit"
NATIVE = AUDIT / "native"
COVERS = ROOT / "assets/brands/references"


def mask_excluding(size, rect):
    mask = Image.new("L", size, 255)
    ImageDraw.Draw(mask).rectangle(
        [rect[0], rect[1], rect[0] + rect[2], rect[1] + rect[3]], fill=0
    )
    return mask


def main() -> None:
    manifest = json.loads((AUDIT / "manifest.json").read_text())
    rows = []
    for record in manifest:
        template = record["template"]
        cover_id = record["cover"]
        cover_path = COVERS / f"{cover_id}.png"
        render_path = NATIVE / f"{template}-{cover_id}.png"
        if record.get("error") or not render_path.exists() or not cover_path.exists():
            rows.append(
                {
                    "template": template,
                    "cover": cover_id,
                    "layout": record.get("layout"),
                    "status": record.get("error", "missing render"),
                }
            )
            continue
        cover = Image.open(cover_path).convert("RGB")
        render = Image.open(render_path).convert("RGB")
        cw, ch = cover.size
        mw, mh = render.size
        input_id = record["input"]
        rect = record.get("input_rect") or _SOURCE_RECTS.get(input_id)
        if rect is None:
            rect = [0, 0, cw, ch]
        if input_id == "26-1" and record.get("layout") == "deviceOverlay":
            rect = [48, 0, 930, 1240]
        scale = cw / mw
        mat_photo = [v * scale for v in record["mat_photo"]]
        photo_delta = [
            mat_photo[0] - rect[0],
            mat_photo[1] - rect[1],
            mat_photo[2] - rect[2],
            mat_photo[3] - rect[3],
        ]
        aspect_delta = (mh / mw - ch / cw) / (ch / cw) * 100

        diff_score = None
        diff_box = None
        comparable = abs(aspect_delta) < 1.5
        full_bleed = rect[:2] == [0, 0] and abs(rect[2] - cw) <= 2 and abs(rect[3] - ch) <= 2
        if comparable:
            scaled = render.resize(cover.size, Image.LANCZOS)
            diff = ImageChops.difference(scaled, cover).convert("L")
            if not full_bleed:
                # Frame layouts: ignore the photo, judge the frame and footer only.
                diff = Image.composite(
                    diff, Image.new("L", cover.size, 0), mask_excluding(cover.size, rect)
                )
            hist = diff.histogram()
            total = sum(hist)
            diff_score = round(
                100.0 * sum(i * n for i, n in enumerate(hist)) / (255 * total), 3
            )
            diff_box = diff.point(lambda v: 255 if v > 40 else 0).getbbox()
            diff.save(NATIVE / f"diff-{template}-{cover_id}.png")

        rows.append(
            {
                "template": template,
                "name": record.get("name"),
                "cover": cover_id,
                "layout": record.get("layout"),
                "cover_size": [cw, ch],
                "mat_size": [mw, mh],
                "aspect_delta_pct": round(aspect_delta, 2),
                "photo_delta_scaled": [round(v, 1) for v in photo_delta],
                "outside_photo_diff": diff_score,
                "diff_box": diff_box,
                "status": "ok",
            }
        )

    rows.sort(
        key=lambda r: (
            0 if r["status"] != "ok" else 1,
            -abs(r.get("aspect_delta_pct") or 0),
            -max(abs(v) for v in r.get("photo_delta_scaled", [0])),
            -(r.get("outside_photo_diff") or 0),
        )
    )
    (AUDIT / "report.json").write_text(json.dumps(rows, indent=2, ensure_ascii=False))

    ok = [r for r in rows if r["status"] == "ok"]
    clean = [
        r
        for r in ok
        if abs(r["aspect_delta_pct"]) < 0.5
        and max(abs(v) for v in r["photo_delta_scaled"]) <= 2
        and (r["outside_photo_diff"] or 0) <= 2.0
    ]
    lines = [
        "# 品牌模板封面几何审计",
        "",
        "输入：把每张封面自己的照片区域裁出来喂给 Mat，再按封面宽度归一化比较。",
        "",
        f"- 品牌模板：{len(rows)}（可渲染 {len(ok)}，需多图的 2 个另列）",
        f"- 画布比例差 <0.5%、照片矩形差 ≤2px、照片外像素差 ≤2% 的模板：{len(clean)}",
        "",
        "| 模板 | 封面 | 布局 | Mat/封面尺寸 | 比例差 % | 照片矩形差 (l,t,w,h) | 照片外差 % |",
        "| --- | --- | --- | --- | --- | --- | --- |",
    ]
    for r in rows:
        if r["status"] != "ok":
            lines.append(
                f"| {r['template']} | {r['cover']} | {r['layout']} | — | — | — | {r['status']} |"
            )
            continue
        lines.append(
            "| {t} | {c} | {l} | {ms} / {cs} | {a} | {p} | {d} |".format(
                t=r["template"],
                c=r["cover"],
                l=r["layout"],
                ms="×".join(map(str, r["mat_size"])),
                cs="×".join(map(str, r["cover_size"])),
                a=r["aspect_delta_pct"],
                p=", ".join(map(str, r["photo_delta_scaled"])),
                d=r["outside_photo_diff"],
            )
        )
    (AUDIT / "report.md").write_text("\n".join(lines) + "\n")
    print(f"clean={len(clean)}/{len(ok)}; wrote {AUDIT/'report.md'}")


_SOURCE_RECTS = {
    "30-1": [72, 118, 540, 812],
    "32-1": [20, 20, 644, 806],
    "33-1": [20, 20, 644, 968],
    "59-1": [62, 144, 562, 209],
    "68-1": [138, 138, 4460, 3344],
    "75-1": [44, 36, 596, 872],
    "79-1": [0, 0, 684, 1008],
    "2-1": [0, 0, 684, 850],
    "6-1": [0, 0, 684, 838],
    "9-1": [0, 0, 684, 806],
    "14-1": [20, 16, 303, 202],
    "15-1": [78, 78, 873, 1020],
    "17-1": [20, 20, 303, 180],
    "18-1": [0, 0, 684, 850],
    "19-1": [22, 32, 299, 202],
    "20-1": [70, 56, 324, 436],
    "26-1": [0, 0, 1026, 1245],
    "27-1": [15, 15, 996, 1227],
    "28-1": [0, 0, 1026, 1275],
    "29-1": [15, 15, 996, 1218],
    "113-1": [40, 596, 1288, 863],
    "114-1": [684, 44, 536, 768],
    "97-1": [78, 78, 873, 1017],
    "98-1": [0, 0, 1026, 1275],
    "196-1": [14, 39, 315, 196],
    "205-1": [46, 140, 594, 764],
    "208-1": [5, 5, 332, 222],
    "209-1": [20, 15, 303, 215],
    "235-1": [48, 106, 934, 640],
    "236-1": [24, 53, 467, 320],
    "240-1": [0, 0, 342, 456],
    "241-1": [60, 48, 906, 1116],
    "242-1": [10, 12, 358, 249],
    "243-1": [0, 0, 342, 456],
    "270-1": [15, 15, 996, 666],
    "272-1": [0, 0, 1026, 1274],
    "73-1": [28, 28, 287, 382],
    "191-1": [39, 37, 288, 382],
    "193-1": [33, 41, 456, 336],
    "194-1": [31, 28, 288, 382],
    "195-1": [8, 82, 506, 374],
    "204-1": [46, 107, 249, 264],
    "104-1": [5, 5, 332, 222],
    "206-1": [0, 0, 684, 850],
    "207-1": [0, 0, 684, 850],
    "237-1": [30, 80, 966, 648],
}

if __name__ == "__main__":
    main()
