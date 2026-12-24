#!/usr/bin/env python3
"""Build the Queens "Pixel Classic" deck from Canva art: 52 faces and the card back.

    python3 tools/gen_deck.py                               # writes good_cards/*.png + card backs
    python3 tools/gen_deck.py --sheet docs/img/deck_contact_sheet.png

The art itself (court figures, ace pips, card back) is generated with Canva
(generate-image, docs/concept/pixel-classic-table.png as the style reference)
and kept, untouched, in assets/raw/cards/.  This script only pixel-cleans and
assembles it (docs/CARD-ART-STUDY.md):

  * every card is 80x120 "art pixels", upscaled x2 nearest to 160x240;
  * raw art is area-averaged down to the art grid and every pixel is snapped
    to the deck palette (no dithering, no anti-aliasing);
  * courts: the top half of each Canva panel (above its divider) is pasted,
    then pasted again rotated 180 deg, so the figure is a true mirror;
    Queens get a gold double frame;
  * aces: the Canva pip, cropped tight; the small pips of 2..10, the corner
    pips are derived from the same ace pip (shrunk, ink mask, holes filled),
    except the spades, which are drawn by hand (SPADE_SMALL, SPADE_MED);
  * cream #F3EAD3 stock, 1 art-px ink edge, rounded alpha corners, serif rank
    index top-left and rotated bottom-right; no shadow in the sprite (the card
    scene draws the hard black shadow).

Every output is checked: alpha 0 or 255 and only palette colours.  Requires Pillow.
"""
from __future__ import annotations

import argparse
import os
import sys

from PIL import Image, ImageDraw

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.dirname(HERE)  # queens-gameplay/

BASE_W, BASE_H = 80, 120
SCALE = 2
RADIUS = 4

# ---- palette (docs/STYLE-PIXEL-CLASSIC.md) -------------------------------
CREAM = (0xF3, 0xEA, 0xD3, 255)      # card stock
CREAM_SH = (0xDF, 0xD2, 0xB0, 255)   # stock edge line
INK = (0x16, 0x13, 0x14, 255)        # outlines and the black suits
RED = (0xC4, 0x1E, 0x2A, 255)        # red suits, red costume
RED_DK = (0x8E, 0x10, 0x22, 255)     # costume folds, lips, auburn hair
GOLD = (0xD9, 0xA4, 0x41, 255)       # crowns, trims
GOLD_DK = (0x9C, 0x6B, 0x1E, 255)    # gold shading, brown hair, staffs
BLUE = (0x2E, 0x4F, 0xA3, 255)       # blue costume
NAVY = (0x1C, 0x2A, 0x5A, 255)       # card back, blue folds
SKIN = (0xF7, 0xDB, 0xBC, 255)
SKIN_SH = (0xDE, 0xB0, 0x8A, 255)
GREY = (0x9A, 0x9A, 0xA6, 255)       # white hair, steel
CLEAR = (0, 0, 0, 0)

PALETTE = {CREAM, CREAM_SH, INK, RED, RED_DK, GOLD, GOLD_DK, BLUE, NAVY, SKIN, SKIN_SH, GREY}

SUITS = {"Hearts": RED, "Diamonds": RED, "Clubs": INK, "Spades": INK}
RANK_TEXT = {1: "A", 11: "J", 12: "Q", 13: "K"}


# ---- bitmaps --------------------------------------------------------------
def rows(bitmap: str) -> list[str]:
    r = [ln for ln in bitmap.strip("\n").splitlines()]
    w = len(r[0])
    for ln in r:
        assert len(ln) == w, f"ragged bitmap row {ln!r} (want {w})"
    return r


def rot180(bitmap: str) -> str:
    return "\n".join(ln[::-1] for ln in reversed(rows(bitmap)))


def mirror_x(bitmap: str) -> str:
    return "\n".join(ln[::-1] for ln in rows(bitmap))


# Serif rank glyphs, 11 art px tall, 2 px stems.
GLYPHS = {
    "A": """
...BBB...
...BBB...
..BB.BB..
..BB.BB..
..BB.BB..
.BB...BB.
.BBBBBBB.
.BB...BB.
BB.....BB
BB.....BB
BBB...BBB
""",
    "2": """
.BBBBB.
BB...BB
BB...BB
.....BB
....BB.
...BB..
..BB...
.BB....
BB.....
BB...BB
BBBBBBB
""",
    "3": """
BBBBBBB
B....BB
....BB.
...BB..
..BBBB.
.....BB
.....BB
.....BB
BB...BB
BB...BB
.BBBBB.
""",
    "4": """
....BB.
...BBB.
...BBB.
..B.BB.
..B.BB.
.B..BB.
B...BB.
BBBBBBB
....BB.
....BB.
...BBBB
""",
    "5": """
BBBBBBB
BB.....
BB.....
BBBBBB.
.....BB
.....BB
.....BB
.....BB
BB...BB
BB...BB
.BBBBB.
""",
    "6": """
..BBBB.
.BB....
BB.....
BB.....
BBBBBB.
BB...BB
BB...BB
BB...BB
BB...BB
BB...BB
.BBBBB.
""",
    "7": """
BBBBBBB
B....BB
.....BB
....BB.
....BB.
...BB..
...BB..
..BB...
..BB...
..BB...
..BB...
""",
    "8": """
.BBBBB.
BB...BB
BB...BB
BB...BB
.BBBBB.
BB...BB
BB...BB
BB...BB
BB...BB
BB...BB
.BBBBB.
""",
    "10": """
.BB..BBBB.
BBB.BB..BB
.BB.BB..BB
.BB.BB..BB
.BB.BB..BB
.BB.BB..BB
.BB.BB..BB
.BB.BB..BB
.BB.BB..BB
.BB.BB..BB
BBBB.BBBB.
""",
    "J": """
..BBBBB
....BB.
....BB.
....BB.
....BB.
....BB.
....BB.
....BB.
BB..BB.
BB..BB.
.BBBB..
""",
    "Q": """
.BBBBB.
BB...BB
BB...BB
BB...BB
BB...BB
BB...BB
BB...BB
BB.B.BB
BB..BBB
.BBBBB.
....BBB
""",
    "K": """
BBBB.BBB
.BB..BB.
.BB.BB..
.BBBB...
.BBB....
.BBBB...
.BB.BB..
.BB.BB..
.BB..BB.
.BB..BB.
BBBB.BBB
""",
}
GLYPHS["9"] = rot180(GLYPHS["6"])

# The spade's point is thinner than one art pixel at these sizes, so shrinking
# the ace pip rounds it off and leaves a club (at 7x7 the very same bitmap).
# These keep the size of the shrunk pips: 7x7 in the corners, 11x12 on 2..10.
SPADE_SMALL = """
...B...
..BBB..
.BBBBB.
BBBBBBB
BBBBBBB
...B...
..BBB..
"""
SPADE_MED = """
.....B.....
....BBB....
...BBBBB...
..BBBBBBB..
.BBBBBBBBB.
BBBBBBBBBBB
BBBBBBBBBBB
BBBBBBBBBBB
.BBB.B.BBB.
.....B.....
....BBB....
...BBBBB...
"""

def size_of(bitmap: str) -> tuple[int, int]:
    r = rows(bitmap)
    return len(r[0]), len(r)


def blit(px, bitmap: str, x: int, y: int, colour) -> None:
    for cy, ln in enumerate(rows(bitmap)):
        for cx, ch in enumerate(ln):
            if ch == "B":
                px[x + cx, y + cy] = colour


# ---- raw Canva art -> pixel art -------------------------------------------
# Source images live in assets/raw/cards/ (generated with Canva generate-image,
# the concept image as style reference; see docs/CARD-ART-STUDY.md):
#   courts_<suit>.png  three framed panels J | Q | K on a black background
#   aces.png           2x2 grid: Hearts Diamonds / Clubs Spades, one big pip each
#   back.png           the card back, portrait
RAW = os.path.join(ROOT, "assets", "raw", "cards")
QUANT = sorted(c[:3] for c in PALETTE)


def _lum_dist(p, q) -> float:
    return (p[0] - q[0]) ** 2 * 0.3 + (p[1] - q[1]) ** 2 * 0.59 + (p[2] - q[2]) ** 2 * 0.11


def quantize(im: Image.Image, colours=None) -> Image.Image:
    """Snap every pixel to the nearest palette colour (no dithering)."""
    pal = colours or QUANT
    im = im.convert("RGB")
    out = Image.new("RGBA", im.size)
    src, dst = im.load(), out.load()
    cache = {}
    for y in range(im.height):
        for x in range(im.width):
            p = src[x, y]
            if p not in cache:
                cache[p] = min(pal, key=lambda q: _lum_dist(p, q)) + (255,)
            dst[x, y] = cache[p]
    return out


def shrink(im: Image.Image, size) -> Image.Image:
    """Area-average down (or up) to the art-pixel grid; quantize afterwards."""
    return im.convert("RGB").resize(size, Image.BOX)


def _runs(flags, min_len):
    out, s = [], None
    for i, f in enumerate(list(flags) + [True]):
        if not f and s is None:
            s = i
        if f and s is not None:
            if i - s >= min_len:
                out.append((s, i))
            s = None
    return out


def _dark(p) -> bool:
    return sum(p[:3]) < 200


def panels(path: str) -> list[Image.Image]:
    """Cut the framed panels out of a sheet: the panels are the runs between
    gutters, a gutter being a column (or row) that is all background colour
    (the sheet's corner pixel; Canva gave both black and cream sheets)."""
    im = Image.open(path).convert("RGB")
    w, h = im.size
    px = im.load()
    bg = px[0, 0]

    def is_bg(p):
        return sum(abs(a - b) for a, b in zip(p, bg)) < 90

    col_gutter = [sum(is_bg(px[x, y]) for y in range(h)) / h > 0.97 for x in range(w)]
    row_gutter = [sum(is_bg(px[x, y]) for x in range(w)) / w > 0.97 for y in range(h)]
    r = _runs(row_gutter, 10)
    y0, y1 = r[0][0], r[-1][1]  # a panel's own mid divider can look like a gutter
    return [im.crop((x0, y0, x1, y1)) for x0, x1 in _runs(col_gutter, 10)]


def court_top_half(panel: Image.Image) -> Image.Image:
    """Top half of a court panel (above its mid divider), 1 px border trimmed."""
    w, h = panel.size
    px = panel.load()
    mid = max(range(int(h * 0.4), int(h * 0.6)), key=lambda y: sum(_dark(px[x, y]) for x in range(w)))
    # trim the panel's own frame lines (we draw ours)
    t = max(2, round(w * 0.045))
    half = panel.crop((t, t, w - t, mid)).convert("RGB")
    # the panel paper varies per sheet (cream, peach): snap it to the card stock
    hp = half.load()
    light = [hp[x, y] for y in range(half.height) for x in range(half.width) if sum(hp[x, y]) > 560]
    paper = tuple(sorted(c[i] for c in light)[len(light) // 2] for i in range(3))
    for y in range(half.height):
        for x in range(half.width):
            if sum(abs(a - b) for a, b in zip(hp[x, y], paper)) < 30:
                hp[x, y] = CREAM[:3]
    return half


def fill_holes(mask):
    """Everything not reachable from the border counts as inside."""
    h, w = len(mask), len(mask[0])
    outside = [[False] * w for _ in range(h)]
    stack = [(x, y) for x in range(w) for y in (0, h - 1)] + [(x, y) for y in range(h) for x in (0, w - 1)]
    while stack:
        x, y = stack.pop()
        if 0 <= x < w and 0 <= y < h and not outside[y][x] and not mask[y][x]:
            outside[y][x] = True
            stack += [(x + 1, y), (x - 1, y), (x, y + 1), (x, y - 1)]
    return [[not outside[y][x] for x in range(w)] for y in range(h)]


def ace_pips() -> dict:
    """The four big ace pips from aces.png, cropped tight around the ink."""
    im = Image.open(os.path.join(RAW, "aces.png")).convert("RGB")
    w, h = im.size
    cells = {"Hearts": (0, 0), "Diamonds": (1, 0), "Clubs": (0, 1), "Spades": (1, 1)}
    out = {}
    for suit, (cx, cy) in cells.items():
        cell = im.crop((cx * w // 2, cy * h // 2, (cx + 1) * w // 2, (cy + 1) * h // 2))
        cw, ch = cell.size
        # ignore the cell's outer 12% (frames, gutters, corner indices)
        inner = cell.crop((int(cw * 0.15), int(ch * 0.15), int(cw * 0.85), int(ch * 0.85)))
        q = quantize(inner)
        ink = {RED, RED_DK} if SUITS[suit] == RED else {INK, NAVY}
        qp = q.load()
        xs = [x for x in range(q.width) for y in range(q.height) if qp[x, y] in ink]
        ys = [y for x in range(q.width) for y in range(q.height) if qp[x, y] in ink]
        out[suit] = inner.crop((min(xs), min(ys), max(xs) + 1, max(ys) + 1))
    return out


def pip_bitmap(src: Image.Image, suit: str, w: int, h: int) -> str:
    """A small pip derived from the Canva ace pip: ink mask at full size (holes
    filled), area-averaged to w x h, made left/right symmetric, thresholded."""
    q = quantize(src)
    ink = {RED, RED_DK} if SUITS[suit] == RED else {INK, NAVY, GREY, BLUE}
    qp = q.load()
    mask = fill_holes([[qp[x, y] in ink for x in range(q.width)] for y in range(q.height)])
    m = Image.new("L", q.size, 0)
    mp = m.load()
    for y in range(q.height):
        for x in range(q.width):
            if mask[y][x]:
                mp[x, y] = 255
    cov = m.resize((w, h), Image.BOX).load()
    out = []
    for y in range(h):
        out.append("".join("B" if (cov[x, y] + cov[w - 1 - x, y]) / 2 >= 128 else "." for x in range(w)))
    return "\n".join(out)


def _fit(w0, h0, box_w, box_h):
    s = min(box_w / w0, box_h / h0)
    w, h = max(1, round(w0 * s)), max(1, round(h0 * s))
    if w % 2 == 0:  # odd widths keep a centre column (pip tips, stems)
        w += 1
    return w, h


ACES: dict = {}
PIP_SMALL: dict = {}
PIP_MED: dict = {}
PIP_COURT: dict = {}
COURTS: dict = {}


def load_raw() -> None:
    for suit, src in ace_pips().items():
        ACES[suit] = src
        PIP_SMALL[suit] = pip_bitmap(src, suit, *_fit(*src.size, 7, 7))
        PIP_MED[suit] = pip_bitmap(src, suit, *_fit(*src.size, 11, 12))
    for pips, spade in ((PIP_SMALL, SPADE_SMALL), (PIP_MED, SPADE_MED)):
        assert size_of(spade) == size_of(pips["Spades"]), "a hand-drawn spade must keep the pip size"
        pips["Spades"] = spade
    for suit in SUITS:
        for key, panel in zip("JQK", panels(os.path.join(RAW, f"courts_{suit.lower()}.png"))):
            COURTS[(key, suit)] = court_top_half(panel)


# ---- card body -----------------------------------------------------------
def card_canvas() -> Image.Image:
    return Image.new("RGBA", (BASE_W, BASE_H), CLEAR)


def draw_card_body(img: Image.Image, fill=CREAM) -> None:
    d = ImageDraw.Draw(img)
    d.rounded_rectangle((0, 0, BASE_W - 1, BASE_H - 1), radius=RADIUS, fill=INK)
    d.rounded_rectangle((1, 1, BASE_W - 2, BASE_H - 2), radius=RADIUS - 1, fill=fill)
    # stiff stock: 1 px darker line on the inner bottom/right
    d.line((3, BASE_H - 2, BASE_W - 4, BASE_H - 2), fill=CREAM_SH)
    d.line((BASE_W - 2, 3, BASE_W - 2, BASE_H - 4), fill=CREAM_SH)


def corner_block(suit: str, rank: int) -> Image.Image:
    """Rank glyph over a small pip (art px) on a transparent 11x21 layer."""
    colour = SUITS[suit]
    g = GLYPHS[RANK_TEXT.get(rank, str(rank))]
    gw, gh = size_of(g)
    layer = Image.new("RGBA", (11, 21), CLEAR)
    px = layer.load()
    blit(px, g, (11 - gw) // 2, 0, colour)
    blit(px, PIP_SMALL[suit], 2, gh + 3, colour)
    return layer


def draw_corners(img: Image.Image, suit: str, rank: int) -> None:
    cb = corner_block(suit, rank)
    img.alpha_composite(cb, (2, 4))
    img.alpha_composite(cb.rotate(180), (BASE_W - 2 - cb.width, BASE_H - 4 - cb.height))


# ---- number cards --------------------------------------------------------
COL_L, COL_C, COL_R = 26, 40, 54
ROW_TOP, ROW_MID, ROW_BOT = 26, 60, 94
_R4 = [26, 49, 71, 94]  # four rows (9, 10)

LAYOUTS = {
    2: [(COL_C, ROW_TOP), (COL_C, ROW_BOT)],
    3: [(COL_C, ROW_TOP), (COL_C, ROW_MID), (COL_C, ROW_BOT)],
    4: [(c, r) for r in (ROW_TOP, ROW_BOT) for c in (COL_L, COL_R)],
    5: [(c, r) for r in (ROW_TOP, ROW_BOT) for c in (COL_L, COL_R)] + [(COL_C, ROW_MID)],
    6: [(c, r) for r in (ROW_TOP, ROW_MID, ROW_BOT) for c in (COL_L, COL_R)],
    7: [(c, r) for r in (ROW_TOP, ROW_MID, ROW_BOT) for c in (COL_L, COL_R)] + [(COL_C, 43)],
    8: [(c, r) for r in (ROW_TOP, ROW_MID, ROW_BOT) for c in (COL_L, COL_R)] + [(COL_C, 43), (COL_C, 77)],
    9: [(c, r) for r in _R4 for c in (COL_L, COL_R)] + [(COL_C, ROW_MID)],
    10: [(c, r) for r in _R4 for c in (COL_L, COL_R)] + [(COL_C, 37), (COL_C, 83)],
}


def draw_pips(img: Image.Image, suit: str, rank: int) -> None:
    px = img.load()
    up = PIP_MED[suit]
    down = rot180(up)
    w, h = size_of(up)
    for (cx, cy) in LAYOUTS[rank]:
        blit(px, down if cy > ROW_MID else up, cx - w // 2, cy - h // 2, SUITS[suit])


def draw_ace(img: Image.Image, suit: str) -> None:
    src = ACES[suit]
    w, h = _fit(*src.size, 40, 46)
    pip = quantize(shrink(src, (w, h)))
    # keep the pip and its inner ornament; the Canva tile around it is dropped
    ink = {RED, RED_DK} if SUITS[suit] == RED else {INK, NAVY, GREY, BLUE}
    pp = pip.load()
    inside = fill_holes([[pp[x, y] in ink for x in range(w)] for y in range(h)])
    for y in range(h):
        for x in range(w):
            if not inside[y][x]:
                pp[x, y] = CLEAR
            elif pp[x, y] in (SKIN, SKIN_SH, CREAM_SH):
                pp[x, y] = CREAM
    img.alpha_composite(pip, ((BASE_W - w) // 2, (BASE_H - h) // 2))


# ---- court cards ---------------------------------------------------------
FRAME = (13, 5, 66, 113)    # outer frame rect (inclusive), art px
HALF_W, HALF_H = 52, 53     # top half inside the frame; bottom = top rotated 180


def draw_court(img: Image.Image, suit: str, rank: int) -> None:
    key = RANK_TEXT[rank]
    d = ImageDraw.Draw(img)
    x0, y0, x1, y1 = FRAME
    queen = key == "Q"
    top = quantize(shrink(COURTS[(key, suit)], (HALF_W, HALF_H)))
    ix, iy = x0 + 1, y0 + 1
    img.alpha_composite(top, (ix, iy))
    img.alpha_composite(top.rotate(180), (ix, iy + HALF_H + 1))
    d.line((ix, iy + HALF_H, x1 - 1, iy + HALF_H), fill=INK)
    d.rectangle((x0, y0, x1, y1), outline=INK)
    if queen:  # gold double frame: Queens are the cards the game is named after
        d.rectangle((x0 + 1, y0 + 1, x1 - 1, y1 - 1), outline=GOLD)
        d.rectangle((x0 + 2, y0 + 2, x1 - 2, y1 - 2), outline=INK)


def draw_face(suit: str, rank: int) -> Image.Image:
    img = card_canvas()
    draw_card_body(img)
    if rank == 1:
        draw_ace(img, suit)
    elif rank <= 10:
        draw_pips(img, suit, rank)
    else:
        draw_court(img, suit, rank)
    draw_corners(img, suit, rank)
    return img


# ---- card back -----------------------------------------------------------
def draw_back() -> Image.Image:
    """Canva back art, cut to its card, shrunk to 80x120 and snapped to the palette."""
    im = Image.open(os.path.join(RAW, "back.png")).convert("RGB")
    # the card is the big non-dark region; trim any dark/table margin
    px = im.load()
    w, h = im.size
    cols = [x for x in range(w) if sum(not _dark(px[x, y]) for y in range(h)) > h * 0.5]
    rws = [y for y in range(h) if sum(not _dark(px[x, y]) for x in range(w)) > w * 0.5]
    if cols and rws:
        im = im.crop((cols[0], rws[0], cols[-1] + 1, rws[-1] + 1))
    art = quantize(shrink(im, (BASE_W - 2, BASE_H - 2)), [c[:3] for c in (CREAM, NAVY, INK, GOLD, RED_DK, BLUE)])
    img = card_canvas()
    draw_card_body(img)
    mask = img.split()[3]
    inner = Image.new("L", img.size, 0)
    ImageDraw.Draw(inner).rounded_rectangle((1, 1, BASE_W - 2, BASE_H - 2), radius=RADIUS - 1, fill=255)
    layer = Image.new("RGBA", img.size, CLEAR)
    layer.paste(art, (1, 1))
    img.paste(layer, (0, 0), inner)
    img.putalpha(mask)
    return img


# ---- output --------------------------------------------------------------
def upscale(img: Image.Image) -> Image.Image:
    return img.resize((img.width * SCALE, img.height * SCALE), Image.NEAREST)


def check_palette(img: Image.Image, name: str) -> None:
    """No anti-aliasing: alpha is 0 or 255, opaque colours are palette entries."""
    bad = set()
    for c in img.getdata():
        if c[3] == 0:
            continue
        if c[3] != 255 or c not in PALETTE:
            bad.add(c)
    if bad:
        raise SystemExit(f"{name}: {len(bad)} off-palette colours, e.g. {sorted(bad)[:4]}")


def save(img: Image.Image, path: str) -> None:
    os.makedirs(os.path.dirname(path), exist_ok=True)
    img.save(path, optimize=True)


def main(argv=None) -> int:
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--out", default=ROOT, help="project root to write into (default: queens-gameplay/)")
    ap.add_argument("--sheet", help="also write a contact sheet PNG of the whole deck here")
    args = ap.parse_args(argv)

    load_raw()
    faces = {}
    for suit in SUITS:
        for rank in range(1, 14):
            art = draw_face(suit, rank)
            check_palette(art, f"{suit} {rank}")
            im = upscale(art)
            check_palette(im, f"{suit} {rank} @2x")
            faces[(suit, rank)] = im
            save(im, os.path.join(args.out, "good_cards", f"{suit} {rank}.png"))
    if os.path.exists(os.path.join(RAW, "back.png")):
        art = draw_back()
        check_palette(art, "back")
        back = upscale(art)
        save(back, os.path.join(args.out, "assets", "card_back-export.png"))
        save(back, os.path.join(args.out, "assets", "card_back.png"))
    else:  # no Canva back yet: keep the committed back sprite untouched
        print("assets/raw/cards/back.png missing: card back left as it is")
        back = Image.open(os.path.join(ROOT, "assets", "card_back-export.png")).convert("RGBA")
    print(f"wrote 52 faces + card back ({back.width}x{back.height}), palette check ok -> {args.out}")

    if args.sheet:
        w, h = back.size
        gap = 16
        cols, nrows = 13, 5
        sheet = Image.new("RGBA", (cols * (w + gap) + gap, nrows * (h + gap) + gap), (0x15, 0x20, 0x40, 255))

        def place(im, x, y):
            # preview the hard black shadow the card scene adds
            sh = Image.new("RGBA", im.size, (0, 0, 0, 0))
            sh.paste((0, 0, 0, 255), mask=im.split()[3])
            sheet.alpha_composite(sh, (x + 4, y + 4))
            sheet.alpha_composite(im, (x, y))

        for si, suit in enumerate(SUITS):
            for ri in range(13):
                place(faces[(suit, ri + 1)], gap + ri * (w + gap), gap + si * (h + gap))
        place(back, gap, gap + 4 * (h + gap))
        save(sheet, args.sheet)
        print(f"contact sheet -> {args.sheet}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
