#!/usr/bin/env python3
"""Cut the hi-res Canva slab sheet into pixel-clean nine-patch sprites.

Source: assets/raw/ui/slabs_canva_hires.jpg, a full-resolution Canva export
(5824x4352) on a flat navy ground: row 1 red / gold / navy buttons, row 2 a wide
and a square felt plaque with a gold frame, row 3 two gold and two red chips.
The AI pixel art sits on a loose grid of about PITCH source px per art px.

Per piece the script:
  1. classifies every source px into a semantic colour by its nearest sampled
     source centroid, and downsamples by majority vote per art cell (pitch and
     grid phase picked to maximise agreement);
  2. keys out the ground by flood fill from the edges (the navy button face is
     the same colour as the ground, so colour alone cannot key it);
  3. regularises it into a compact nine-patch: the middle column and row are
     replaced by their per-cell majority over the piece's central half, the
     corners keep the art, and the stretch band is 2 art px wide/high;
  4. applies two design rules thin lines can lose (ink between felt and gold
     frame; a closed 1 px ink outline), records each button's two lip rows
     (tools/build_theme.gd drops them for the pressed state), and
  5. maps classes to the exact Pixel Classic palette (so tools/build_theme.gd
     can recolour by exact colour for hover / pressed / disabled).

Run from queens-gameplay/:  python3 tools/cut_canva_slabs.py [--preview out.png]
Writes assets/ui/slabs/<name>.png at 1 art px per px (the theme scales by 2)
and assets/ui/slabs/slabs.json with each sprite's nine-patch margins in art px.
"""
import json
import sys
import numpy as np
from PIL import Image

SRC = "assets/raw/ui/slabs_canva_hires.jpg"
OUT = "assets/ui/slabs/"
PITCHES = range(32, 41)

# Pixel Classic palette (keep in step with tools/build_theme.gd / scripts/ui/ui.gd)
INK = (10, 8, 14)
CREAM = (243, 234, 211)
GOLD = (217, 164, 65)
GOLD_DARK = (140, 94, 26)
RED = (181, 35, 31)
RED_LIGHT = (224, 72, 58)
RED_DARK = (110, 18, 16)
FELT = (31, 75, 53)
NAVY = (28, 42, 90)
NAVY_LIGHT = (58, 77, 143)
NAVY_DARK = (17, 26, 58)

GROUND = 1
# (sampled source centroid, palette colour). Class 1 is the sheet's navy: it is
# ground outside the outline and the navy button's face inside it.
CLASSES = [
    ((1, 1, 1), INK),
    ((10, 26, 59), NAVY),
    ((244, 232, 199), CREAM),
    ((218, 156, 39), GOLD),
    ((138, 96, 22), GOLD_DARK),
    ((166, 26, 17), RED),
    ((185, 60, 40), RED_LIGHT),
    ((106, 19, 12), RED_DARK),
    ((15, 54, 35), FELT),
    ((25, 51, 90), NAVY_LIGHT),
    ((12, 20, 42), NAVY_DARK),
]

# name: crop box in source px (piece bbox from the sheet, padded below)
PIECES = {
    "button_red": (226, 485, 1866, 1306),
    "button_gold": (2060, 485, 3697, 1306),
    "button_navy": (3890, 485, 5521, 1306),
    "plaque_wide": (259, 1743, 3685, 3111),
    "plaque_square": (3934, 1743, 5462, 3110),
    "chip_gold": (540, 3533, 1438, 3909),
    "chip_red": (2840, 3533, 3738, 3909),
}
PAD = 40


def classify(rgb):
    cents = np.array([c for c, _ in CLASSES], np.float32)
    out = np.empty(rgb.shape[:2], np.int8)
    for y0 in range(0, rgb.shape[0], 128):
        band = rgb[y0:y0 + 128]
        d = ((band[:, :, None, :] - cents[None, None]) ** 2).sum(-1)
        out[y0:y0 + 128] = d.argmin(-1)
    return out


def downsample(q):
    """Majority class per cell at the pitch and phase that agree best (per px)."""
    h, w = q.shape
    best = None
    for p in PITCHES:
        for oy in range(0, p, max(1, p // 6)):
            for ox in range(0, p, max(1, p // 6)):
                sub = q[oy:oy + (h - oy) // p * p, ox:ox + (w - ox) // p * p]
                sh, sw = sub.shape
                c = sub.reshape(sh // p, p, sw // p, p).transpose(0, 2, 1, 3).reshape(sh // p, sw // p, -1)
                cnt = np.stack([(c == k).sum(-1) for k in range(len(CLASSES))], -1)
                score = cnt.max(-1).sum() / c.size
                if best is None or score > best[0]:
                    best = (score, cnt.argmax(-1), p)
    return best[1], best[2]


def key_ground(g):
    """-1 for ground: class-1 cells reachable from the border without crossing others."""
    from scipy import ndimage
    lab, _ = ndimage.label(g == GROUND)
    edge = set(lab[0]) | set(lab[-1]) | set(lab[:, 0]) | set(lab[:, -1])
    edge.discard(0)
    out = g.astype(np.int16)
    out[np.isin(lab, list(edge))] = -1
    return out


def trim(g):
    ys, xs = np.where(g >= 0)
    return g[ys.min():ys.max() + 1, xs.min():xs.max() + 1]


def mode(a, axis):
    vals = np.unique(a)
    cnt = np.stack([(a == v).sum(axis) for v in vals], -1)
    return vals[cnt.argmax(-1)]


def nine(g):
    """Compact nine-patch: corners kept, 2-cell stretch band from the majority
    middle column/row, margins where the art stops matching that band."""
    h, w = g.shape
    col = mode(g[:, w // 4: w - w // 4], 1)           # canonical middle column
    match = (g == col[:, None]).mean(0)
    l = next(x for x in range(w) if match[x] >= 0.97)
    r = next(x for x in range(w - 1, -1, -1) if match[x] >= 0.97) + 1
    g = np.concatenate([g[:, :l], col[:, None], col[:, None], g[:, r:]], 1)
    h, w = g.shape
    row = mode(g[h // 4: h - h // 4, :], 0)
    match = (g == row[None, :]).mean(1)
    t = next(y for y in range(h) if match[y] >= 0.97)
    b = next(y for y in range(h - 1, -1, -1) if match[y] >= 0.97) + 1
    g = np.concatenate([g[:t], row[None], row[None], g[b:]], 0)
    h, w = g.shape
    return g, {"left": l, "top": t, "right": w - l - 2, "bottom": h - t - 2}


def cls(colour):
    return next(i for i, (_, c) in enumerate(CLASSES) if c == colour)


def ink_rules(g):
    """Design rules the downsample can lose on thin lines: an ink line always
    separates the felt from the gold frame, and every colour px has a closed
    1 px ink ring towards the outside."""
    h, w = g.shape
    ink, felt, gold = cls(INK), cls(FELT), cls(GOLD)
    out = g.copy()
    for y in range(h):
        for x in range(w):
            k = g[y, x]
            n4 = [g[yy, xx] for yy, xx in ((y - 1, x), (y + 1, x), (y, x - 1), (y, x + 1))
                  if 0 <= yy < h and 0 <= xx < w]
            if k == felt and gold in n4:
                out[y, x] = ink
            elif k < 0:
                n8 = [g[yy, xx] for yy in range(max(0, y - 1), min(h, y + 2))
                      for xx in range(max(0, x - 1), min(w, x + 2))]
                if any(v >= 0 and v != ink for v in n8):
                    out[y, x] = ink
    return out


def lip_rows(g, m):
    """Buttons: the two rows above the bottom ink run in the stretch column
    (lip highlight, lip shade). The highlight row takes the side colour across,
    as on the gold and navy slabs."""
    x = m["left"]
    ink = cls(INK)
    y = g.shape[0] - 1
    while g[y, x] < 0 or g[y, x] == ink:
        y -= 1
    top = y - 1
    side = g[(m["top"] + 1), next(i for i in range(g.shape[1]) if g[m["top"] + 1, i] >= 0) + 1]
    face = g[m["top"], x]
    row = g[top]
    row[(row == face)] = side
    return [int(top), int(y) + 1]


def to_image(g):
    h, w = g.shape
    img = Image.new("RGBA", (w, h), (0, 0, 0, 0))
    px = img.load()
    for y in range(h):
        for x in range(w):
            if g[y, x] >= 0:
                px[x, y] = CLASSES[g[y, x]][1] + (255,)
    return img


def main():
    src = np.asarray(Image.open(SRC).convert("RGB")).astype(np.float32)
    meta = {}
    sprites = {}
    for name, (x0, y0, x1, y1) in PIECES.items():
        crop = src[y0 - PAD:y1 + PAD, x0 - PAD:x1 + PAD]
        grid, p = downsample(classify(crop))
        grid = trim(key_ground(grid))
        art, m = nine(grid)
        art = ink_rules(art)
        if name.startswith("button"):
            m["lip"] = lip_rows(art, m)
        img = to_image(art)
        img.save(OUT + name + ".png")
        sprites[name] = img
        m["pitch"] = p
        m["size"] = list(img.size)
        meta[name] = m
        print("%-14s pitch %d  art %dx%d -> nine %dx%d  margins %s" % (
            name, p, grid.shape[1], grid.shape[0], img.width, img.height,
            {k: m[k] for k in ("left", "top", "right", "bottom")}))
    with open(OUT + "slabs.json", "w") as f:
        json.dump(meta, f, indent=1, sort_keys=True)
    if "--preview" in sys.argv:
        k = 6
        wmax = sum(s.width * k + 20 for s in sprites.values()) + 20
        hmax = max(s.height * k for s in sprites.values()) + 40
        bg = Image.new("RGBA", (wmax, hmax), NAVY + (255,))
        x = 20
        for s in sprites.values():
            bg.alpha_composite(s.resize((s.width * k, s.height * k), Image.NEAREST), (x, 20))
            x += s.width * k + 20
        bg.save(sys.argv[sys.argv.index("--preview") + 1])


if __name__ == "__main__":
    main()
