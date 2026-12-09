"""Render three UI direction mockups for Mat as PNGs.

The mockups are plain HTML so the type scale, spacing and colour decisions are
exact; Chrome headless screenshots them at 2x for review.

Usage: /usr/local/bin/python3 tool/mock_ui.py /tmp/mock
"""
from __future__ import annotations

import os
import subprocess
import sys

CHROME = "/Applications/Google Chrome.app/Contents/MacOS/Google Chrome"

BASE_CSS = """
* { box-sizing: border-box; margin: 0; padding: 0; }
html, body { width: 1440px; height: 912px; overflow: hidden; }
body { font-family: -apple-system, "PingFang SC", "Helvetica Neue", sans-serif;
       background: var(--bg); color: var(--ink); -webkit-font-smoothing: antialiased; }
.app { display: grid; grid-template-columns: var(--rail-w) 1fr var(--insp-w);
       height: 100%; }
.win { position: relative; height: 100%; }
.titlebar { height: 38px; display: flex; align-items: center; gap: 10px;
            padding: 0 16px; border-bottom: 1px solid var(--line); }
.dots { display: flex; gap: 8px; }
.dot { width: 12px; height: 12px; border-radius: 50%; background: var(--dot); }
.brand { display: flex; align-items: center; gap: 8px; margin-left: 10px; }
.brand .mark { width: 20px; height: 20px; border-radius: 6px; background: var(--accent);
               display: grid; place-items: center; color: var(--accent-ink);
               font-size: 11px; font-weight: 700; }
.brand .name { font-size: 13px; font-weight: 600; letter-spacing: .01em; }
.brand .sub { font-size: 11px; color: var(--dim); }
.rail { border-right: 1px solid var(--line); background: var(--rail-bg);
        display: flex; flex-direction: column; min-width: 0; }
.rail-head { padding: 14px 14px 8px; display: flex; align-items: baseline;
             justify-content: space-between; }
.rail-head h2 { font-size: 12px; font-weight: 600; letter-spacing: .08em;
                text-transform: uppercase; color: var(--dim); }
.rail-head span { font-size: 10px; color: var(--dim); }
.search { margin: 0 12px 10px; height: 30px; border-radius: var(--r-sm);
          background: var(--field); border: 1px solid var(--line);
          display: flex; align-items: center; gap: 7px; padding: 0 10px;
          color: var(--dim); font-size: 11px; }
.segs { display: flex; gap: 4px; margin: 0 12px 10px; }
.seg { flex: 1; height: 24px; border-radius: var(--r-sm); font-size: 11px;
       display: grid; place-items: center; color: var(--dim); }
.seg.on { background: var(--sel); color: var(--ink); font-weight: 600; }
.cards { flex: 1; overflow: hidden; padding: 0 12px 12px;
         display: grid; grid-template-columns: 1fr 1fr; gap: 10px;
         align-content: start; }
.card { border-radius: var(--r-card); background: var(--tile);
        border: 1px solid var(--line); overflow: hidden; }
.card.on { border-color: var(--accent); box-shadow: var(--card-shadow-on); }
.card .shot { height: 78px; background: var(--tile-inner); margin: 6px; border-radius: 4px;
              overflow: hidden; display: grid; place-items: center; }
.card .shot img { width: 100%; height: 100%; object-fit: cover; }
.card .shot.pad img { object-fit: contain; background: #0f1115; }
.card .meta { padding: 0 8px 7px; display: flex; gap: 6px; align-items: baseline; }
.card .id { font-size: 10px; color: var(--dim); font-variant-numeric: tabular-nums; }
.card .nm { font-size: 11px; font-weight: 600; overflow: hidden;
            text-overflow: ellipsis; white-space: nowrap; }
.stage { position: relative; display: flex; flex-direction: column; min-width: 0;
         background: var(--stage); }
.stage-top { height: 44px; display: flex; align-items: center; gap: 8px;
             padding: 0 16px; border-bottom: 1px solid var(--line); }
.pill { height: 26px; padding: 0 12px; border-radius: 999px; font-size: 11px;
        display: inline-flex; align-items: center; gap: 6px;
        border: 1px solid var(--line); color: var(--dim); background: var(--field); }
.pill.solid { background: var(--accent); color: var(--accent-ink);
              border-color: transparent; font-weight: 600; }
.canvas-wrap { flex: 1; display: grid; place-items: center; padding: 28px; min-height: 0; }
.frame { background: #fff; padding: 22px 22px 0; box-shadow: var(--frame-shadow); }
.frame img { display: block; width: 560px; height: 373px; object-fit: cover; }
.caption { height: 46px; display: flex; align-items: center; justify-content: space-between;
           color: #20242c; font-size: 10px; letter-spacing: .02em;
           font-variant-numeric: tabular-nums; }
.caption .l { font-weight: 700; }
.stage-bottom { height: 34px; display: flex; align-items: center; gap: 14px;
                padding: 0 16px; border-top: 1px solid var(--line);
                font-size: 10px; color: var(--dim); font-variant-numeric: tabular-nums; }
.insp { border-left: 1px solid var(--line); background: var(--insp-bg);
        display: flex; flex-direction: column; min-width: 0; }
.insp-head { padding: 14px 16px 10px; font-size: 12px; font-weight: 600;
             letter-spacing: .08em; text-transform: uppercase; color: var(--dim); }
.sec { padding: 10px 16px 12px; border-top: 1px solid var(--line); }
.sec h3 { font-size: 11px; font-weight: 600; color: var(--ink); margin-bottom: 8px;
          letter-spacing: .02em; }
.row { display: flex; align-items: center; justify-content: space-between;
       font-size: 11px; color: var(--dim); margin-bottom: 8px; }
.row:last-child { margin-bottom: 0; }
.ctrl { height: 26px; border-radius: var(--r-sm); background: var(--field);
        border: 1px solid var(--line); display: flex; align-items: center;
        padding: 0 8px; font-size: 11px; color: var(--ink); min-width: 74px;
        justify-content: space-between; }
.chips { display: flex; gap: 6px; }
.chip { height: 24px; padding: 0 10px; border-radius: var(--r-sm); font-size: 11px;
        display: grid; place-items: center; border: 1px solid var(--line);
        color: var(--dim); background: var(--field); }
.chip.on { background: var(--accent); color: var(--accent-ink); border-color: transparent;
           font-weight: 600; }
.track { height: 4px; border-radius: 2px; background: var(--track); position: relative;
         margin: 10px 2px 4px; }
.track i { position: absolute; left: 0; top: 0; bottom: 0; border-radius: 2px;
           background: var(--accent); }
.track b { position: absolute; top: -4px; width: 12px; height: 12px; border-radius: 50%;
           background: #fff; border: 2px solid var(--accent); }
.swatch { display: flex; gap: 8px; margin-top: 2px; }
.sw { width: 22px; height: 22px; border-radius: 6px; border: 1px solid var(--line); }
.sw.on { outline: 2px solid var(--accent); outline-offset: 1px; }
"""

THEMES = {
    "a": dict(
        name="A · 暗房工作台",
        css="""
:root {
  --bg:#0e0f11; --stage:#0a0b0d; --rail-bg:#141619; --insp-bg:#141619;
  --tile:#191c21; --tile-inner:#0d0f12; --field:#1c2026; --sel:#262b33;
  --line:#24282f; --ink:#e9ebef; --dim:#8b929d; --dot:#31363d;
  --accent:#f0b67f; --accent-ink:#241a10; --track:#2b3038;
  --r-sm:7px; --r-card:9px; --rail-w:224px; --insp-w:286px;
  --frame-shadow: 0 26px 60px rgba(0,0,0,.55);
  --card-shadow-on: 0 0 0 3px rgba(240,182,127,.18);
}
.titlebar { background:#111316; }
.cards { grid-template-columns: 1fr 1fr; }
.insp .sec h3 { text-transform: uppercase; letter-spacing:.09em; color: var(--dim); }
""",
    ),
    "b": dict(
        name="B · 纸样册",
        css="""
:root {
  --bg:#f2eee5; --stage:#e9e4d8; --rail-bg:#faf7f0; --insp-bg:#f7f3ea;
  --tile:#fffdf8; --tile-inner:#efece3; --field:#fffdf8; --sel:#eee7d7;
  --line:#ded6c6; --ink:#2b2620; --dim:#8a8172; --dot:#cabfa9;
  --accent:#a33b2a; --accent-ink:#fff7f2; --track:#ded6c6;
  --r-sm:3px; --r-card:4px; --rail-w:250px; --insp-w:280px;
  --frame-shadow: 0 18px 44px rgba(74,62,42,.18);
  --card-shadow-on: 0 0 0 2px rgba(163,59,42,.25);
}
.titlebar { background:#faf7f0; }
.brand .name { font-family: Georgia, "Songti SC", serif; font-size: 15px; letter-spacing:.01em; }
.brand .mark { background: var(--accent); border-radius: 50%; }
.rail-head h2, .insp-head { font-family: Georgia, "Songti SC", serif; text-transform: none;
  font-size: 13px; letter-spacing: .04em; color: var(--ink); }
.cards { grid-template-columns: 1fr 1fr; gap: 12px; }
.card .shot { height: 74px; }
.sec h3 { font-family: Georgia, "Songti SC", serif; font-weight: 400; font-size: 12px; }
.sec { border-top: 1px solid var(--line); }
.caption { color:#2b2620; }
.stage-top { background: transparent; }
.pill { border-radius: 2px; }
.pill.solid { border-radius: 2px; }
""",
    ),
    "c": dict(
        name="C · 玻璃工作台",
        css="""
:root {
  --bg:#eceef2; --stage:#e6e9ef; --rail-bg:#ffffff; --insp-bg:#ffffff;
  --tile:#f7f8fa; --tile-inner:#eceef3; --field:#f2f4f8; --sel:#e6ecfd;
  --line:#e2e5eb; --ink:#1c2331; --dim:#6d7688; --dot:#cfd4dc;
  --accent:#3b6ef6; --accent-ink:#ffffff; --track:#dfe4ee;
  --r-sm:8px; --r-card:14px; --rail-w:232px; --insp-w:292px;
  --frame-shadow: 0 20px 50px rgba(28,35,49,.16);
  --card-shadow-on: 0 0 0 3px rgba(59,110,246,.16);
}
.titlebar { background:#fff; border-bottom:1px solid var(--line); }
.rail { border-right: none; box-shadow: 1px 0 0 var(--line); }
.insp { border-left: none; box-shadow: -1px 0 0 var(--line); }
.card { border: none; box-shadow: 0 1px 2px rgba(28,35,49,.06); }
.card.on { box-shadow: 0 0 0 2px var(--accent), 0 6px 16px rgba(59,110,246,.18); }
.cards { gap: 12px; }
""",
    ),
}

HTML = """<!doctype html><html><head><meta charset="utf-8">
<style>{base}{theme}</style></head><body>
<div class="app">
  <aside class="rail">
    <div class="titlebar">
      <div class="dots"><div class="dot"></div><div class="dot"></div><div class="dot"></div></div>
      <div class="brand"><div class="mark">M</div>
        <div><div class="name">{name}</div><div class="sub">248 款模板</div></div></div>
    </div>
    <div class="rail-head"><h2>模板库</h2><span>248 款</span></div>
    <div class="search">搜索品牌、机型、名称或编号</div>
    <div class="segs"><div class="seg on">全部</div><div class="seg">收藏</div><div class="seg">最近</div></div>
    <div class="cards">
      {cards}
    </div>
  </aside>

  <main class="stage">
    <div class="stage-top">
      <div class="pill solid">导入照片</div>
      <div class="pill">批量应用</div>
      <div class="pill">存为模板</div>
      <div style="flex:1"></div>
      <div class="pill">3 张 · 1 已选</div>
      <div class="pill solid">导出</div>
    </div>
    <div class="canvas-wrap">
      <div class="frame">
        <img src="img/s1.jpg">
        <div class="caption">
          <div><div class="l">MAT STUDIO</div><div style="color:#7a808b">Hasselblad X2D · 55mm</div></div>
          <div style="text-align:right"><div>f/2.5 · 1/250 · ISO 100</div>
          <div style="color:#7a808b">2026.12.08 09:41</div></div>
        </div>
      </div>
    </div>
    <div class="stage-bottom">
      <span>输出 1728 × 1152</span><span>比例 3:2</span><span>边距 6%</span>
      <div style="flex:1"></div><span>当前模板 01 白底双列</span>
    </div>
  </main>

  <aside class="insp">
    <div class="insp-head">检查器</div>
    <div class="sec">
      <h3>模式</h3>
      <div class="chips"><div class="chip on">单图</div><div class="chip">批量</div></div>
    </div>
    <div class="sec">
      <h3>主题</h3>
      <div class="chips"><div class="chip on">浅色</div><div class="chip">深色</div><div class="chip">跟随系统</div></div>
    </div>
    <div class="sec">
      <h3>纸张</h3>
      <div class="row"><span>底色</span><div class="ctrl">暖白 #FFFDF8</div></div>
      <div class="swatch">
        <div class="sw on" style="background:#fffdf8"></div>
        <div class="sw" style="background:#f4f1ea"></div>
        <div class="sw" style="background:#e7e2d6"></div>
        <div class="sw" style="background:#1b1d21"></div>
      </div>
    </div>
    <div class="sec">
      <h3>边距</h3>
      <div class="row"><span>左右 / 上下</span><span style="color:var(--ink)">6% / 8%</span></div>
      <div class="track"><i style="width:52%"></i><b style="left:52%"></b></div>
    </div>
    <div class="sec">
      <h3>水印</h3>
      <div class="row"><span>显示机型行</span><div class="chip on" style="min-width:44px">开</div></div>
      <div class="row"><span>署名</span><div class="ctrl">MAT STUDIO</div></div>
      <div class="row"><span>透明度</span><span style="color:var(--ink)">100%</span></div>
    </div>
    <div class="sec">
      <h3>圆角与阴影</h3>
      <div class="row"><span>圆角</span><div class="ctrl">2.5%</div></div>
      <div class="track"><i style="width:18%"></i><b style="left:18%"></b></div>
      <div class="row" style="margin-top:10px"><span>投影</span><div class="chip on" style="min-width:44px">开</div></div>
    </div>
    <div class="sec" style="margin-top:auto">
      <h3>导出</h3>
      <div class="row"><span>画质</span><div class="ctrl">95% · JPEG</div></div>
    </div>
  </aside>
</div></body></html>"""

CARD_NAMES = [
    "白底双列",
    "黑底双列",
    "四格铭牌",
    "居中极简信息栏",
    "细白框 · 图内",
    "画廊留白",
    "图内角标签名",
    "图内居中印记",
]


def cards(active: int = 0) -> str:
    out = []
    for i, name in enumerate(CARD_NAMES):
        on = " on" if i == active else ""
        pad = " pad" if i in (3, 6) else ""
        out.append(
            f'<div class="card{on}"><div class="shot{pad}">'
            f'<img src="img/s{(i % 8) + 2}.jpg"></div>'
            f'<div class="meta"><span class="id">{i + 1:02d}</span>'
            f'<span class="nm">{name}</span></div></div>'
        )
    return "".join(out)


def build(root: str) -> None:
    os.makedirs(root, exist_ok=True)
    for key, theme in THEMES.items():
        html = HTML.format(base=BASE_CSS, theme=theme["css"], name=theme["name"], cards=cards())
        path = os.path.join(root, f"{key}.html")
        with open(path, "w") as f:
            f.write(html)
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
    build(sys.argv[1] if len(sys.argv) > 1 else "/tmp/mock")
