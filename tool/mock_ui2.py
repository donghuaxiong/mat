"""Render three structurally different UI concepts for Mat.

Unlike the earlier restyles, these change the information architecture: a
contact sheet, a filmstrip canvas, and a step-by-step workspace.

Usage: /usr/local/bin/python3 tool/mock_ui2.py /tmp/mock2
"""
from __future__ import annotations

import os
import subprocess
import sys

CHROME = "/Applications/Google Chrome.app/Contents/MacOS/Google Chrome"
PREVIEWS = ["01", "02", "03", "04", "05", "06", "07", "08", "09", "39", "40", "234", "215", "183", "241", "246"]

BASE = """
*{box-sizing:border-box;margin:0;padding:0}
html,body{width:1440px;height:912px;overflow:hidden}
body{font-family:-apple-system,"PingFang SC","Helvetica Neue",sans-serif;-webkit-font-smoothing:antialiased}
img{display:block}
.bar{display:flex;align-items:center;gap:10px}
.sp{flex:1}
.btn{height:30px;padding:0 14px;border-radius:8px;font-size:12px;display:inline-flex;
align-items:center;gap:6px;border:1px solid var(--line);background:var(--field);color:var(--ink)}
.btn.solid{background:var(--accent);color:var(--accent-ink);border-color:transparent;font-weight:600}
.btn.ghost{background:transparent}
"""


def grid_img(tid: str, cls: str = "") -> str:
    return f'<img class="{cls}" src="img/t{tid}.webp">'


def d_contact() -> str:
    """Contact sheet: one photo rendered through many frames side by side."""
    variants = [
        ("#fffdf8", 10, "split", "白底双列", "#2b2f36"),
        ("#1b1d21", 10, "split", "黑底双列", "#f2f2f4"),
        ("#ffffff", 6, "chips", "四格铭牌", "#2b2f36"),
        ("#f6f1e6", 20, "center", "居中极简信息栏", "#4a4235"),
        ("#ffffff", 0, "overlay", "细白框 · 图内", "#ffffff"),
        ("#ffffff", 26, "none", "画廊留白", "#2b2f36"),
        ("#ffffff", 8, "corner", "图内角标签名", "#ffffff"),
        ("#fbf8f2", 8, "stamp", "图内居中印记", "#ffffff"),
        ("#17181b", 0, "bar", "黑底细条", "#e8e8ea"),
        ("#ffffff", 12, "dual", "双列参数栏", "#2b2f36"),
        ("#ffffff", 4, "top", "顶部标题", "#2b2f36"),
        ("#f7f3ea", 16, "split", "米纸分栏", "#3a332a"),
    ]
    cells = []
    for i, (paper, pad, cap, name, ink) in enumerate(variants):
        tid = ["01", "02", "03", "04", "05", "06", "07", "08", "09", "39", "40", "234"][i]
        overlay = cap in ("overlay", "corner", "stamp")
        cap_html = ""
        if cap == "split":
            cap_html = (f'<div class="capt" style="color:{ink}"><b style="font-size:6px">MAT STUDIO</b>'
                        f'<span style="font-size:5.5px">f/2.5 · 1/250 · ISO 100</span></div>')
        elif cap == "center":
            cap_html = f'<div class="capt c" style="color:{ink}"><b style="font-size:6.5px">MAT STUDIO · HASSELBLAD</b></div>'
        elif cap == "chips":
            cap_html = (f'<div class="capt" style="color:{ink};gap:3px">'
                        + "".join(f'<i style="border:1px solid {ink};border-radius:1px;'
                                  f'padding:1px 3px;font-size:5px;font-style:normal">{t}</i>'
                                  for t in ("F 2.5", "mm 55", "S 250", "ISO 100"))
                        + "</div>")
        elif cap == "dual":
            cap_html = (f'<div class="capt" style="color:{ink}"><div style="font-size:5.5px;line-height:1.5">'
                        f'MAT STUDIO<br>HASSELBLAD X2D</div>'
                        f'<div style="font-size:5.5px;line-height:1.5;text-align:right">'
                        f'f/2.5 1/250<br>ISO 100 · 55mm</div></div>')
        elif cap == "top":
            cap_html = f'<div class="capt t" style="color:{ink}"><b style="font-size:6px">MAT STUDIO</b></div>'
        elif cap == "bar":
            cap_html = f'<div class="capt b" style="color:{ink};background:#101114"><span style="font-size:5.5px">f/2.5 · 1/250 · ISO 100</span></div>'
        elif cap == "overlay":
            cap_html = ('<div class="ovl" style="left:8px;bottom:8px;color:#fff;font-size:5.5px;'
                        'text-shadow:0 1px 3px rgba(0,0,0,.5)"><b>MAT STUDIO</b><br>f/2.5 · 1/250</div>')
        elif cap == "corner":
            cap_html = ('<div class="ovl" style="right:8px;bottom:8px;color:#fff;font-size:5.5px;'
                        'text-shadow:0 1px 3px rgba(0,0,0,.5)">MAT STUDIO</div>')
        elif cap == "stamp":
            cap_html = ('<div class="ovl" style="left:50%;top:50%;transform:translate(-50%,-50%);'
                        'color:#fff;font-size:7px;letter-spacing:.14em;'
                        'border:1px solid rgba(255,255,255,.7);padding:3px 7px">MAT</div>')
        sel = " sel" if i == 4 else ""
        apply = '<div class="apply">应用</div>' if i == 4 else ""
        cells.append(
            f'<div class="cell{sel}"><div class="shot">'
            f'<div class="frame" style="background:{paper};padding:{pad}px">'
            f'<div class="photo"><img src="img/photo.jpg">{cap_html}</div></div></div>'
            f'<div class="cap2"><span class="id">{tid}</span><span class="nm">{name}</span></div>{apply}</div>'
        )
    return f"""<!doctype html><html><head><meta charset="utf-8"><style>{BASE}
:root{{--bg:#f2f3f5;--panel:#fff;--line:#e4e6ea;--ink:#171a20;--dim:#727986;--accent:#14171d;--accent-ink:#fff;--field:#fff}}
body{{background:var(--bg);color:var(--ink);display:grid;grid-template-columns:60px 1fr}}
.rail{{background:#15171c;display:flex;flex-direction:column;align-items:center;gap:8px;padding:14px 0}}
.rail .ic{{width:36px;height:36px;border-radius:10px;display:grid;place-items:center;color:#8b93a1;font-size:13px}}
.rail .ic.on{{background:#2a2e37;color:#fff}}
.rail .sd{{width:18px;height:1px;background:#2a2e37;margin:4px 0}}
.main{{display:flex;flex-direction:column;min-height:0}}
.top{{display:flex;align-items:center;gap:14px;padding:0 22px;height:60px;border-bottom:1px solid var(--line);background:#fff}}
.title b{{font-size:15px;font-weight:600}} .title span{{font-size:12px;color:var(--dim);margin-left:8px}}
.search{{width:260px;height:30px;border-radius:9px;border:1px solid var(--line);background:#f6f7f9;display:flex;align-items:center;padding:0 12px;font-size:12px;color:var(--dim)}}
.filters{{display:flex;align-items:center;gap:8px;padding:0 22px;height:50px;border-bottom:1px solid var(--line);background:#fff}}
.chip{{height:26px;padding:0 12px;border-radius:999px;font-size:12px;display:grid;place-items:center;border:1px solid var(--line);color:var(--dim);background:#fff}}
.chip.on{{background:#14171d;color:#fff;border-color:transparent}}
.grid{{flex:1;min-height:0;overflow:hidden;padding:16px 22px;display:grid;grid-template-columns:repeat(4,1fr);grid-auto-rows:186px;gap:14px;align-content:start}}
.cell{{background:var(--panel);border:1px solid var(--line);border-radius:11px;overflow:hidden;position:relative}}
.cell.sel{{border-color:#14171d;box-shadow:0 0 0 2px rgba(20,23,29,.12)}}
.cell .shot{{height:150px;background:#eceef1;padding:8px;display:grid;place-items:center}}
.frame{{width:100%;height:100%;display:flex;flex-direction:column;overflow:hidden}}
.photo{{position:relative;flex:1;min-height:0;overflow:hidden}}
.photo img{{width:100%;height:100%;object-fit:cover}}
.capt{{display:flex;align-items:center;justify-content:space-between;padding:5px 2px 0}}
.capt.c{{justify-content:center;padding-top:6px}}
.capt.t{{padding:0 0 4px}}
.capt.b{{justify-content:center;padding:6px 0;margin-top:4px}}
.ovl{{position:absolute;line-height:1.5}}
.split-caption{{flex:none}}
.cap2{{display:flex;gap:7px;align-items:baseline;padding:6px 9px 7px;border-top:1px solid #f0f1f4}}
.cap2 .id{{font-size:10px;color:var(--dim);font-variant-numeric:tabular-nums}}
.cap2 .nm{{font-size:11px;font-weight:500}}
.apply{{position:absolute;right:9px;top:9px;height:22px;padding:0 9px;border-radius:6px;background:#14171d;color:#fff;font-size:11px;display:grid;place-items:center}}
.bottom{{height:62px;border-top:1px solid var(--line);background:#fff;display:flex;align-items:center;gap:12px;padding:0 22px}}
.thumbs{{display:flex;gap:5px}}
.thumbs img{{width:34px;height:34px;border-radius:5px;object-fit:cover;border:1px solid var(--line)}}
.meta{{font-size:11.5px;color:var(--dim)}}
</style></head><body>
<div class="rail">
  <div class="ic on">▦</div><div class="ic">◧</div><div class="ic">T</div><div class="ic">⤓</div>
  <div class="sd"></div><div class="ic">⚙</div>
</div>
<div class="main">
  <div class="top">
    <div class="title"><b>我的批次</b><span>12 张照片 · 同图比款</span></div>
    <div class="search">搜索模板、品牌或编号</div>
    <div class="sp"></div>
    <div class="btn">导入照片</div><div class="btn solid">导出 12 张</div>
  </div>
  <div class="filters">
    <div class="chip on">全部模板</div><div class="chip">我的收藏</div><div class="chip">最近使用</div>
    <div style="width:1px;height:18px;background:var(--line);margin:0 4px"></div>
    <div class="chip">品牌 ▾</div><div class="chip">分类 ▾</div><div class="chip">比例 3:2 ▾</div>
    <div class="sp"></div><div class="meta">同一张照片 · 逐款预览</div>
  </div>
  <div class="grid">{''.join(cells)}</div>
  <div class="bottom">
    <div class="thumbs"><img src="img/photo.jpg"><img src="img/photo.jpg"><img src="img/photo.jpg"></div>
    <div><div style="font-size:12px;font-weight:600">第 1 张 · 05 细白框图内</div>
    <div class="meta">已选 3 张 · 应用后自动跳到下一张</div></div>
    <div class="sp"></div>
    <div class="btn">应用到全部</div><div class="btn">收拢为单图</div>
  </div>
</div>
</body></html>"""


def e_filmstrip() -> str:
    strip = "".join(
        f'<div class="fc{" on" if tid == "03" else ""}">{grid_img(tid)}</div>'
        for tid in ["01", "02", "03", "04", "05", "06", "07", "08", "09", "39", "40", "234"]
    )
    return f"""<!doctype html><html><head><meta charset="utf-8"><style>{BASE}
:root{{--bg:#0a0a0b;--panel:#141416;--field:#1c1c1f;--line:#26262a;--ink:#f2f2f4;
--dim:#8a8a91;--accent:#e7b06a;--accent-ink:#231a0f}}
body{{background:var(--bg);color:var(--ink);position:relative}}
.canvas{{position:absolute;inset:0;display:grid;place-items:center}}
.frame{{background:#fff;padding:26px 26px 0;box-shadow:0 40px 90px rgba(0,0,0,.65)}}
.frame img{{width:640px;height:427px;object-fit:cover}}
.cap{{height:52px;display:flex;align-items:center;justify-content:space-between;color:#22262e;font-size:10.5px}}
.cap b{{font-size:11px;letter-spacing:.04em}}
.topbar{{position:absolute;top:0;left:0;right:0;height:56px;display:flex;align-items:center;gap:12px;padding:0 18px;
background:linear-gradient(rgba(10,10,11,.92),rgba(10,10,11,0));}}
.badge{{height:26px;padding:0 12px;border-radius:999px;background:rgba(255,255,255,.08);color:#cfd2d8;font-size:11px;display:grid;place-items:center}}
.fs{{position:absolute;left:0;right:300px;bottom:0;height:132px;display:flex;align-items:flex-end;gap:10px;padding:0 18px 18px;
background:linear-gradient(rgba(10,10,11,0),rgba(10,10,11,.94) 45%)}}
.strip{{display:flex;gap:10px;overflow:hidden;padding:6px;border-radius:16px;background:rgba(22,22,25,.72);border:1px solid #26262a}}
.fc{{width:78px;height:60px;border-radius:8px;overflow:hidden;background:#0f0f11;display:grid;place-items:center;border:1px solid #2b2b30}}
.fc img{{max-width:100%;max-height:100%;object-fit:contain}}
.fc.on{{border-color:#e7b06a;box-shadow:0 0 0 2px rgba(231,176,106,.35)}}
.panel{{position:absolute;right:18px;bottom:18px;width:264px;background:rgba(20,20,22,.94);border:1px solid #26262a;
border-radius:16px;padding:14px;backdrop-filter:blur(10px)}}
.panel h4{{font-size:11px;letter-spacing:.09em;text-transform:uppercase;color:#8a8a91;margin-bottom:10px;font-weight:500}}
.prow{{display:flex;align-items:center;justify-content:space-between;font-size:11.5px;color:#b8bac1;margin:9px 0}}
.pval{{color:#f2f2f4;font-variant-numeric:tabular-nums}}
.track{{height:4px;border-radius:2px;background:#2c2c31;position:relative;margin:6px 0 2px}}
.track i{{position:absolute;left:0;top:0;bottom:0;border-radius:2px;background:#e7b06a}}
.track b{{position:absolute;top:-4px;width:12px;height:12px;border-radius:50%;background:#fff;border:2px solid #e7b06a}}
.side{{position:absolute;left:18px;top:50%;transform:translateY(-50%);display:flex;flex-direction:column;gap:8px}}
.sbtn{{width:38px;height:38px;border-radius:11px;background:rgba(255,255,255,.07);color:#cfd2d8;display:grid;place-items:center;font-size:14px}}
.sbtn.on{{background:#e7b06a;color:#231a0f}}
</style></head><body>
<div class="canvas"><div class="frame"><img src="img/photo.jpg">
<div class="cap"><div><b>MAT STUDIO</b><div style="color:#7c828c">Hasselblad X2D · 55mm</div></div>
<div style="text-align:right"><div>f/2.5 · 1/250 · ISO 100</div><div style="color:#7c828c">2026.12.08 09:41</div></div></div>
</div></div>
<div class="topbar">
  <div class="badge">我的批次 · 12 张</div><div class="badge">03 四格铭牌</div>
  <div class="sp"></div><div class="badge">输出 1728 × 1152</div>
  <div class="btn solid" style="height:30px">导出全部</div>
</div>
<div class="side"><div class="sbtn">◧</div><div class="sbtn on">◐</div><div class="sbtn">T</div><div class="sbtn">⤢</div></div>
<div class="fs">
  <div class="strip">{strip}</div>
  <div class="sp"></div>
  <div class="meta" style="color:#8a8a91;font-size:11px">← 横向滑动 · 缩略图已套当前照片</div>
</div>
<div class="panel">
  <h4>边距与纸张</h4>
  <div class="prow"><span>左右</span><span class="pval">6%</span></div>
  <div class="track"><i style="width:52%"></i><b style="left:52%"></b></div>
  <div class="prow"><span>上下</span><span class="pval">8%</span></div>
  <div class="track"><i style="width:60%"></i><b style="left:60%"></b></div>
  <div class="prow"><span>纸张</span><span class="pval">#FFFDF8</span></div>
  <div class="prow"><span>圆角</span><span class="pval">2.5%</span></div>
</div>
</body></html>"""


def f_steps() -> str:
    rail = "".join(
        f'<div class="pitem{" on" if i == 0 else ""}">{grid_img(tid, "pv")}<span>{i + 1}</span></div>'
        for i, tid in enumerate(["01", "02", "03", "04", "05"])
    )
    shelf = "".join(
        f'<div class="sc{" on" if tid == "04" else ""}">{grid_img(tid)}<span>{tid}</span></div>'
        for tid in ["01", "02", "03", "04", "05", "06", "07", "08", "39", "40", "234"]
    )
    return f"""<!doctype html><html><head><meta charset="utf-8"><style>{BASE}
:root{{--bg:#fbfbfc;--panel:#fff;--field:#fff;--line:#e6e7ea;--ink:#15171c;--dim:#767c88;
--accent:#2f6b4f;--accent-ink:#fff}}
body{{background:var(--bg);color:var(--ink);display:grid;grid-template-rows:72px 1fr 196px;grid-template-columns:216px 1fr}}
.steps{{grid-column:1/3;display:flex;align-items:center;gap:0;padding:0 24px;border-bottom:1px solid var(--line);background:#fff}}
.step{{display:flex;align-items:center;gap:10px;padding-right:26px}}
.step .n{{width:22px;height:22px;border-radius:50%;display:grid;place-items:center;font-size:11px;
background:#eef0f3;color:#767c88}}
.step.on .n{{background:#2f6b4f;color:#fff}}
.step.done .n{{background:#dfeee6;color:#2f6b4f}}
.step .t b{{display:block;font-size:12.5px;font-weight:600}}
.step .t span{{font-size:11px;color:var(--dim)}}
.step .link{{width:46px;height:1px;background:var(--line);margin-right:26px}}
.photos{{border-right:1px solid var(--line);background:#fff;overflow:hidden;padding:14px 12px}}
.photos h5{{font-size:11px;letter-spacing:.08em;text-transform:uppercase;color:var(--dim);margin:0 4px 10px;font-weight:500}}
.pitem{{position:relative;border-radius:9px;overflow:hidden;margin-bottom:10px;border:1px solid var(--line)}}
.pitem.on{{border-color:#2f6b4f;box-shadow:0 0 0 2px rgba(47,107,79,.15)}}
.pitem .pv{{width:100%;height:64px;object-fit:contain;background:#f4f5f7}}
.pitem span{{position:absolute;left:6px;bottom:6px;font-size:10px;background:rgba(255,255,255,.9);
color:#2b2f36;border-radius:4px;padding:1px 5px}}
.stage{{position:relative;display:grid;place-items:center;padding:24px;background:
radial-gradient(circle at 50% 40%,#f7f8f9,#eef0f2)}}
.frame{{background:#fff;padding:22px 22px 0;box-shadow:0 18px 44px rgba(21,23,28,.14)}}
.frame img{{width:520px;height:347px;object-fit:cover}}
.cap{{height:44px;display:flex;align-items:center;justify-content:space-between;color:#22262e;font-size:10px}}
.shelf{{grid-column:1/3;border-top:1px solid var(--line);background:#fff;display:grid;grid-template-columns:1fr 260px}}
.picker{{padding:14px 18px;overflow:hidden}}
.tabs{{display:flex;gap:8px;margin-bottom:12px}}
.tab{{height:26px;padding:0 12px;border-radius:7px;font-size:12px;display:grid;place-items:center;
border:1px solid var(--line);color:var(--dim)}}
.tab.on{{background:#eaf2ee;color:#2f6b4f;border-color:#cfe4da;font-weight:600}}
.row{{display:flex;gap:10px}}
.sc{{width:104px;border:1px solid var(--line);border-radius:9px;overflow:hidden;background:#fafbfc}}
.sc.on{{border-color:#2f6b4f;box-shadow:0 0 0 2px rgba(47,107,79,.16)}}
.sc img{{width:100%;height:66px;object-fit:contain;background:#f4f5f7}}
.sc span{{display:block;font-size:10px;color:var(--dim);padding:3px 6px}}
.side{{border-left:1px solid var(--line);padding:14px 16px}}
.side h5{{font-size:11px;color:var(--dim);letter-spacing:.08em;text-transform:uppercase;margin-bottom:10px;font-weight:500}}
.prow{{display:flex;align-items:center;justify-content:space-between;font-size:11.5px;color:var(--dim);margin:8px 0}}
.prow b{{color:var(--ink);font-weight:500;font-variant-numeric:tabular-nums}}
</style></head><body>
<div class="steps">
  <div class="step done"><div class="n">1</div><div class="t"><b>照片</b><span>已导入 12 张</span></div></div>
  <div class="link"></div>
  <div class="step on"><div class="n">2</div><div class="t"><b>边框</b><span>选款式与纸张</span></div></div>
  <div class="link"></div>
  <div class="step"><div class="n">3</div><div class="t"><b>文字</b><span>署名与机型</span></div></div>
  <div class="link"></div>
  <div class="step"><div class="n">4</div><div class="t"><b>导出</b><span>尺寸与画质</span></div></div>
  <div class="sp"></div>
  <div class="btn">存为预设</div><div class="btn solid">下一步：文字</div>
</div>
<div class="photos"><h5>批次照片</h5>{rail}</div>
<div class="stage"><div class="frame"><img src="img/photo.jpg">
<div class="cap"><div><b>MAT STUDIO</b><div style="color:#7c828c">Hasselblad X2D</div></div>
<div style="text-align:right"><div>f/2.5 · 1/250 · ISO 100</div></div></div></div></div>
<div class="shelf">
  <div class="picker">
    <div class="tabs"><div class="tab on">白底</div><div class="tab">黑底</div><div class="tab">品牌</div>
    <div class="tab">相机外框</div><div class="tab">个人</div><div class="tab">最近</div></div>
    <div class="row">{shelf}</div>
  </div>
  <div class="side">
    <h5>当前款式</h5>
    <div class="prow"><span>编号</span><b>04 居中极简</b></div>
    <div class="prow"><span>左右边距</span><b>6%</b></div>
    <div class="prow"><span>上下边距</span><b>8%</b></div>
    <div class="prow"><span>纸张</span><b>#FFFDF8</b></div>
    <div class="prow"><span>圆角</span><b>2.5%</b></div>
  </div>
</div>
</body></html>"""


def build(root: str) -> None:
    os.makedirs(root, exist_ok=True)
    for key, html in (("d", d_contact()), ("e", e_filmstrip()), ("f", f_steps())):
        path = os.path.join(root, f"{key}.html")
        with open(path, "w") as fh:
            fh.write(html)
        png = os.path.join(root, f"ui-{key}.png")
        subprocess.run(
            [
                CHROME,
                "--headless=new",
                "--no-sandbox",
                "--disable-dev-shm-usage",
                "--disable-gpu",
                "--hide-scrollbars",
                "--force-device-scale-factor=2",
                f"--screenshot={png}",
                "--window-size=1440,912",
                f"file://{path}",
            ],
            check=True,
            capture_output=True,
        )
        print("wrote", png)


if __name__ == "__main__":
    build(sys.argv[1] if len(sys.argv) > 1 else "/tmp/mock2")
