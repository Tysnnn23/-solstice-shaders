#!/usr/bin/env python3
"""Generate the Solstice logo (SVG + PNG) into assets/logo/.

Emblem: a low sun sitting on the horizon of calm water, broken glints of its
reflection below (the pack's two signature looks: sky and water).
Wordmark: "SOLSTICE" in Inter Display, converted to paths so the SVG needs no font.

Usage: python3 tools/logo/make_logo.py   (needs fonttools; PNGs need Node Playwright)
"""
from pathlib import Path

from fontTools.pens.svgPathPen import SVGPathPen
from fontTools.pens.transformPen import TransformPen
from fontTools.ttLib import TTFont

ROOT = Path(__file__).resolve().parents[2]
OUT = ROOT / "assets" / "logo"
FONT = "/usr/share/fonts/opentype/inter/InterDisplay-Regular.otf"

CREAM = "#f6e7cc"
INK = "#151b2e"


def wordmark(text, size, tracking, fill):
    """Return (svg group, width, cap height) for text set as paths."""
    font = TTFont(FONT)
    gs = font.getGlyphSet()
    cmap = font.getBestCmap()
    upm = font["head"].unitsPerEm
    s = size / upm
    cap = font["OS/2"].sCapHeight * s
    x = 0.0
    paths = []
    for i, ch in enumerate(text):
        g = cmap[ord(ch)]
        pen = SVGPathPen(gs)
        gs[g].draw(TransformPen(pen, (s, 0, 0, -s, x, cap)))
        paths.append(pen.getCommands())
        x += gs[g].width * s
        if i < len(text) - 1:
            x += tracking * size
    d = " ".join(paths)
    return f'<path d="{d}" fill="{fill}"/>', x, cap


def emblem(uid):
    """Emblem in a 512x512 box, ids suffixed by uid so several can share a file."""
    h = 300  # horizon
    stars = [(150, 120, 2.2), (196, 86, 1.4), (318, 96, 1.8), (362, 140, 1.3), (244, 64, 1.2),
             (122, 178, 1.1), (398, 196, 1.0), (286, 150, 0.9)]
    star_svg = "".join(f'<circle cx="{x}" cy="{y}" r="{r}" fill="#fff4dd" opacity="{0.55 + r / 6:.2f}"/>'
                       for x, y, r in stars)
    # Reflection glints: rows of short bars that widen near the horizon and break up below.
    glints = []
    rows = [(310, 140, 1.0, 0), (322, 112, 0.95, 1), (335, 136, 0.85, 2), (348, 84, 0.75, 1),
            (362, 108, 0.62, 2), (377, 62, 0.52, 1), (392, 84, 0.42, 2), (408, 44, 0.32, 1),
            (425, 58, 0.24, 2), (443, 28, 0.16, 1)]
    for y, w, a, split in rows:
        hgt = 5.5 if y < 340 else 4.5
        if split == 0:
            segs = [(-w / 2, w)]
        elif split == 1:
            segs = [(-w / 2, w * 0.62), (w * 0.2, w * 0.3)]
        else:
            segs = [(-w / 2, w * 0.28), (-w * 0.12, w * 0.5), (w * 0.44, w * 0.12)]
        for x0, sw in segs:
            glints.append(f'<rect x="{256 + x0:.1f}" y="{y - hgt / 2:.1f}" width="{sw:.1f}" height="{hgt}" '
                          f'rx="{hgt / 2}" fill="url(#glint{uid})" opacity="{a:.2f}"/>')
    return f'''
  <defs>
    <clipPath id="disc{uid}"><circle cx="256" cy="256" r="236"/></clipPath>
    <clipPath id="above{uid}"><rect x="0" y="0" width="512" height="{h}"/></clipPath>
    <linearGradient id="sky{uid}" x1="0" y1="20" x2="0" y2="{h}" gradientUnits="userSpaceOnUse">
      <stop offset="0" stop-color="#0a1230"/>
      <stop offset="0.42" stop-color="#2b2a5c"/>
      <stop offset="0.72" stop-color="#9a4a5a"/>
      <stop offset="0.9" stop-color="#e2804a"/>
      <stop offset="1" stop-color="#ffbf6e"/>
    </linearGradient>
    <linearGradient id="sea{uid}" x1="0" y1="{h}" x2="0" y2="492" gradientUnits="userSpaceOnUse">
      <stop offset="0" stop-color="#2a2a52"/>
      <stop offset="0.3" stop-color="#121a3a"/>
      <stop offset="1" stop-color="#050816"/>
    </linearGradient>
    <radialGradient id="sun{uid}" cx="256" cy="{h - 6}" r="84" gradientUnits="userSpaceOnUse">
      <stop offset="0" stop-color="#fffaf0"/>
      <stop offset="0.55" stop-color="#ffe3a6"/>
      <stop offset="1" stop-color="#ffa95a"/>
    </radialGradient>
    <radialGradient id="glow{uid}" cx="256" cy="{h}" r="210" gradientUnits="userSpaceOnUse">
      <stop offset="0" stop-color="#ffc27a" stop-opacity="0.75"/>
      <stop offset="0.3" stop-color="#ff9a5a" stop-opacity="0.34"/>
      <stop offset="0.6" stop-color="#ff8a50" stop-opacity="0.1"/>
      <stop offset="1" stop-color="#ff7a4a" stop-opacity="0"/>
    </radialGradient>
    <radialGradient id="refl{uid}" cx="256" cy="{h}" r="1" gradientUnits="userSpaceOnUse"
        gradientTransform="translate(256 {h}) scale(150 120) translate(-256 -{h})">
      <stop offset="0" stop-color="#ffb066" stop-opacity="0.45"/>
      <stop offset="0.5" stop-color="#ff9a58" stop-opacity="0.14"/>
      <stop offset="1" stop-color="#ff9050" stop-opacity="0"/>
    </radialGradient>
    <linearGradient id="glint{uid}" x1="0" y1="0" x2="1" y2="0">
      <stop offset="0" stop-color="#ffb05a" stop-opacity="0.55"/>
      <stop offset="0.5" stop-color="#fff0c8"/>
      <stop offset="1" stop-color="#ffb05a" stop-opacity="0.55"/>
    </linearGradient>
    <linearGradient id="rim{uid}" x1="0" y1="0" x2="0" y2="512" gradientUnits="userSpaceOnUse">
      <stop offset="0" stop-color="#6d74a8"/>
      <stop offset="0.58" stop-color="#ffcf8a"/>
      <stop offset="1" stop-color="#3a4270"/>
    </linearGradient>
  </defs>
  <g clip-path="url(#disc{uid})">
    <rect x="0" y="0" width="512" height="{h}" fill="url(#sky{uid})"/>
    {star_svg}
    <rect x="0" y="{h}" width="512" height="{512 - h}" fill="url(#sea{uid})"/>
    <rect x="0" y="0" width="512" height="{h}" fill="url(#glow{uid})"/>
    <ellipse cx="256" cy="{h + 6}" rx="150" ry="120" fill="url(#refl{uid})"/>
    <g clip-path="url(#above{uid})"><circle cx="256" cy="{h}" r="84" fill="url(#sun{uid})"/></g>
    <rect x="0" y="{h - 0.75}" width="512" height="1.5" fill="#ffd9a0" opacity="0.8"/>
    {"".join(glints)}
  </g>
  <circle cx="256" cy="256" r="240" fill="none" stroke="url(#rim{uid})" stroke-width="7"/>
'''


def svg(w, h, body, bg=None):
    rect = f'<rect width="{w}" height="{h}" fill="{bg}"/>' if bg else ""
    return (f'<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 {w} {h}" width="{w}" height="{h}">'
            f'{rect}{body}</svg>\n')


def main():
    OUT.mkdir(parents=True, exist_ok=True)
    files = {}
    files["solstice-icon.svg"] = svg(512, 512, emblem("i"))

    for name, fill in (("", CREAM), ("-dark-text", INK)):
        wm, ww, cap = wordmark("SOLSTICE", 150, 0.2, fill)
        # Horizontal: emblem (height 300) + wordmark centred on it.
        e = 300
        gap = 70
        W, H = int(e + gap + ww + 40), e + 40
        body = (f'<g transform="translate(20 20) scale({e / 512})">{emblem("h")}</g>'
                f'<g transform="translate({20 + e + gap} {20 + e / 2 - cap / 2})">{wm}</g>')
        files[f"solstice-logo{name}.svg"] = svg(W, H, body)
        # Stacked: emblem above, wordmark below.
        wm2, ww2, cap2 = wordmark("SOLSTICE", 110, 0.24, fill)
        W2 = int(max(ww2, 512) + 80)
        H2 = int(512 + 70 + cap2 + 80)
        body2 = (f'<g transform="translate({(W2 - 512) / 2} 40)">{emblem("s")}</g>'
                 f'<g transform="translate({(W2 - ww2) / 2} {40 + 512 + 70})">{wm2}</g>')
        files[f"solstice-logo-stacked{name}.svg"] = svg(W2, H2, body2)

    for f, text in files.items():
        (OUT / f).write_text(text, encoding="utf-8")

    # PNGs through headless Chromium (Node Playwright).
    import json
    import re
    import subprocess
    jobs = []
    for f in files:
        w, h = map(float, re.search(r'viewBox="0 0 (\S+) (\S+)"', files[f]).groups())
        scale = 1024 / max(w, h) if f == "solstice-icon.svg" else 2
        jobs.append({"svg": str(OUT / f), "png": str(OUT / f.replace(".svg", ".png")),
                     "w": w, "h": h, "scale": scale})
    js = """
const { chromium } = require('playwright');
const fs = require('fs');
(async () => {
  const jobs = JSON.parse(process.argv[1]);
  const b = await chromium.launch();
  for (const j of jobs) {
    const pg = await b.newPage({ viewport: { width: Math.ceil(j.w), height: Math.ceil(j.h) }, deviceScaleFactor: j.scale });
    await pg.setContent('<html><body style="margin:0;background:transparent">' + fs.readFileSync(j.svg, 'utf8') + '</body></html>');
    await pg.screenshot({ path: j.png, omitBackground: true, clip: { x: 0, y: 0, width: j.w, height: j.h } });
    await pg.close();
  }
  await b.close();
})();
"""
    r = subprocess.run(["node", "-e", js, json.dumps(jobs)], capture_output=True, text=True)
    if r.returncode != 0:
        print("PNG export failed (SVG written):", r.stderr.strip()[-400:])
    print("OK:", ", ".join(sorted(files)))


if __name__ == "__main__":
    main()
