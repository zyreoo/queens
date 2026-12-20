#!/usr/bin/env python3
"""Generate the Queens pixel-art deck, card back and logo mark.

    python3 tools/gen_deck.py            # writes good_cards/*.png, assets/card_back-export.png,
                                         # assets/card_back.png, assets/logo_mark.png
    python3 tools/gen_deck.py --sheet /tmp/deck_sheet.png   # also a contact sheet

Everything is drawn at a BASE resolution of 80x120 "art pixels" (a hair wider
than Balatro's ~71x95 card, in the game's 2:3 card ratio) and then upscaled
by an integer SCALE with nearest-neighbour, so every art pixel is a crisp
SCALExSCALE block.  The default SCALE=2 gives 160x240 px, which is exactly the
size the hand cards are drawn at in-game (card_lab / table), so they render 1:1.

Style rules (docs/BALATRO-BRIEF.md is canonical; see docs/CARD-ART-STUDY.md):
  * 2-px ink outline, 5-px rounded corners (alpha outside the corner).
  * paper fill, 1-px lighter highlight on the inner top/left edge, 1-px shade
    on the inner bottom/right edge (the "stiff card stock" bevel).
  * big rank glyph (m6x11 at integer scale) stacked over a small pip in the
    top-left; the same block rotated 180 deg in the bottom-right.
  * one large centre pip for A..10; a stylised bust for J/Q/K inside a framed
    panel (cap / tiara / crown), gold accents on all courts, magenta accents
    on Queens only.
  * exactly one red and one near-black (slate) ink per suit colour, from the
    brief's semantic palette; every glyph and pip carries a hard 1-art-px
    drop shadow in a darker shade of the paper (no blur, no gradients).
  * courts sit on a flat coloured "slab" (blue J, purple Q, green K) with a
    darker base offset 2 art px down, like the UI panels.
Requires Pillow.
"""
from __future__ import annotations

import argparse
import os
import sys

from PIL import Image, ImageDraw, ImageFont

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.dirname(HERE)  # queens-gameplay/
FONT_PATH = os.path.join(ROOT, "assets", "font", "m6x11.ttf")
FONT_NATIVE_PT = 16  # m6x11 is pixel-exact at 16 pt (6x11 glyph cells)

BASE_W, BASE_H = 80, 120
SCALE = 2
RADIUS = 5
OUTLINE = 2

# ---- palette (docs/BALATRO-BRIEF.md 1.3 + docs/ART-DIRECTION.md) -----------
PAPER = (0xF3, 0xEF, 0xE4, 255)
PAPER_HI = (0xFF, 0xFF, 0xFF, 255)  # the one allowed pure white: specular edge
PAPER_LO = (0xD9, 0xD2, 0xC0, 255)
PAPER_SHADOW = (0xCF, 0xC7, 0xB3, 255)  # hard drop shadow of glyphs/pips on paper
INK = (0x06, 0x10, 0x0F, 255)
RED = (0xFE, 0x5F, 0x55, 255)       # brief: red
BLACK = (0x1E, 0x2B, 0x2D, 255)     # brief: deep slate panel tone, never #000
BLUE = (0x00, 0x9D, 0xFF, 255)      # brief: base value / primary
GOLD = (0xF3, 0xB9, 0x58, 255)      # brief: gold / reward
GREEN = (0x4B, 0xC2, 0x92, 255)     # brief: positive
PURPLE = (0x88, 0x67, 0xA5, 255)    # brief: rare / special -> the Queen
PINK = (0xFF, 0x2E, 0x97, 255)      # ART-DIRECTION extension: Queen gems/lips
FELT = (0x0F, 0x3A, 0x2E, 255)
FELT_LO = (0x0B, 0x2E, 0x24, 255)
FELT_HI = (0x17, 0x48, 0x3A, 255)
SKIN_SHADE = (0xC9, 0xC2, 0xAE, 255)
COURT_SLAB = {"J": BLUE, "Q": PURPLE, "K": GREEN}
CLEAR = (0, 0, 0, 0)

SUITS = {
    "Hearts": RED,
    "Diamonds": RED,
    "Clubs": BLACK,
    "Spades": BLACK,
}
RANK_TEXT = {1: "A", 11: "J", 12: "Q", 13: "K"}

# ---- pip bitmaps ('B' = filled) ------------------------------------------
PIP_BIG = {
    "Hearts": """
...............
..BBBB...BBBB..
.BBBBBB.BBBBBB.
BBBBBBBBBBBBBBB
BBBBBBBBBBBBBBB
BBBBBBBBBBBBBBB
BBBBBBBBBBBBBBB
.BBBBBBBBBBBBB.
..BBBBBBBBBBB..
...BBBBBBBBB...
....BBBBBBB....
.....BBBBB.....
......BBB......
.......B.......
...............
""",
    "Diamonds": """
.......B.......
......BBB......
.....BBBBB.....
....BBBBBBB....
...BBBBBBBBB...
..BBBBBBBBBBB..
.BBBBBBBBBBBBB.
BBBBBBBBBBBBBBB
.BBBBBBBBBBBBB.
..BBBBBBBBBBB..
...BBBBBBBBB...
....BBBBBBB....
.....BBBBB.....
......BBB......
.......B.......
""",
    "Spades": """
.......B.......
......BBB......
.....BBBBB.....
....BBBBBBB....
...BBBBBBBBB...
..BBBBBBBBBBB..
.BBBBBBBBBBBBB.
BBBBBBBBBBBBBBB
BBBBBBBBBBBBBBB
BBBBBBBBBBBBBBB
.BBBBBB.BBBBBB.
..BBBB.B.BBBB..
......BBB......
.....BBBBB.....
....BBBBBBB....
""",
    "Clubs": """
.....BBBBB.....
....BBBBBBB....
....BBBBBBB....
....BBBBBBB....
.....BBBBB.....
.BBBB.BBB.BBBB.
BBBBBBBBBBBBBBB
BBBBBBBBBBBBBBB
BBBBBBBBBBBBBBB
.BBBBBBBBBBBBB.
..BBB.BBB.BBB..
......BBB......
.....BBBBB.....
....BBBBBBB....
...............
""",
}

PIP_SMALL = {
    "Hearts": """
.BB.BB.
BBBBBBB
BBBBBBB
.BBBBB.
..BBB..
...B...
.......
""",
    "Diamonds": """
...B...
..BBB..
.BBBBB.
BBBBBBB
.BBBBB.
..BBB..
...B...
""",
    "Spades": """
...B...
..BBB..
.BBBBB.
BBBBBBB
BBBBBBB
.B.B.B.
..BBB..
""",
    "Clubs": """
..BBB..
..BBB..
B.BBB.B
BBBBBBB
BBBBBBB
B..B..B
..BBB..
""",
}

CROWN = """
.......B.......
.B....BBB....B.
.BB...BBB...BB.
.BBB..BBB..BBB.
.BBBBBBBBBBBBB.
.BBBBBBBBBBBBB.
.BBBBBBBBBBBBB.
.BBBBBBBBBBBBB.
.B.BBB.B.BBB.B.
.BBBBBBBBBBBBB.
.BBBBBBBBBBBBB.
"""

# ---- court portraits (20x31 art px, drawn at SCALE) ----------------------
# K ink, P skin (paper), D skin shade / beard, S suit colour, G gold, M magenta
PORTRAITS = {
    "K": """
....................
...K.....K.....K....
..KGK...KGK...KGK...
..KGGK.KGGGK.KGGK...
..KGGGKGGGGGKGGGK...
..KGGGGGGGGGGGGGK...
..KGGSGGGSGGGSGGK...
..KKKKKKKKKKKKKKK...
...KPPPPPPPPPPPK....
...KPPPPPPPPPPPK....
...KPPKPPPPPKPPK....
...KPPPPPPPPPPPK....
...KPPPPPKPPPPPK....
...KDDPPPPPPPDDK....
...KDDDDDDDDDDDK....
..KDDDDDKKKDDDDDK...
..KDDDDDDDDDDDDDK...
...KDDDDDDDDDDDK....
....KDDDDDDDDDK.....
.....KKDDDDDKK......
...KKKKKDDDKKKKK....
.KSSSSKGGGGGKSSSSK..
KSSSSSKGGGGGKSSSSSK.
KSSSSSSKGGGKSSSSSSK.
KSSSSSSSKGKSSSSSSSK.
KSSSSSSSSKSSSSSSSSK.
KSSSSSSSSSSSSSSSSSK.
KSSSSSSSSSSSSSSSSSK.
KSSSSSSSSSSSSSSSSSK.
KSSSSSSSSSSSSSSSSSK.
KSSSSSSSSSSSSSSSSSK.
""",
    "Q": """
....................
.........K..........
........KMK.........
....KKKKKMKKKKK.....
...KGGGGKMKGGGGK....
...KGGGGGGGGGGGK....
..KKKKKKKKKKKKKKK...
..KKKPPPPPPPPPKKK...
..KKKPPPPPPPPPKKK...
..KKPPPPPPPPPPPKK...
..KKPPKPPPPPKPPKK...
..KKPPPPPPPPPPPKK...
..KKPPPPPKPPPPPKK...
..KKPPPPPPPPPPPKK...
..KKPPPMMMMMPPPKK...
..KKKPPPPPPPPPKKK...
..KKKKPPPPPPPKKKK...
..KKKKKPPPPPKKKKK...
..KKKKKKPPPKKKKKK...
..KKKKKGMGMGKKKKK...
.KKKKKKGGGGGKKKKKK..
.KSSKKKKGGGKKKKSSK..
KSSSSKKKKGKKKKSSSSK.
KSSSSSKKKKKKKSSSSSK.
KSSSSSSKKKKKSSSSSSK.
KSSSSSSSKKKSSSSSSSK.
KSSSSSSSSSSSSSSSSSK.
KSSSSSSSSSSSSSSSSSK.
KSSSSSSSSSSSSSSSSSK.
KSSSSSSSSSSSSSSSSSK.
KSSSSSSSSSSSSSSSSSK.
""",
    "J": """
....................
..............GG....
.............GG.....
....KKKKKKKKKG......
...KSSSSSSSSSKG.....
..KSSSSSSSSSSSK.....
..KSSSSSSSSSSSSK....
.KKKKKKKKKKKKKKKK...
...KPPPPPPPPPPPK....
...KPPPPPPPPPPPK....
...KPPKPPPPPKPPK....
...KPPPPPPPPPPPK....
...KPPPPPKPPPPPK....
...KPPPPPPPPPPPK....
...KPPPPKKKPPPPK....
....KPPPPPPPPPK.....
.....KKPPPPPKK......
.......KPPPK........
....KKKKPPPKKKK.....
.KSSSSKGGGGGKSSSSK..
KSSSSSKGGGGGGKSSSSSK
KSSSSSSKGGGGKSSSSSSK
KSSSSSSSKGGKSSSSSSSK
KSSSSSSSSKKSSSSSSSSK
KSSSSSSSSSSSSSSSSSSK
KSSSSSSSSSSSSSSSSSSK
KSSSSSSSSSSSSSSSSSSK
KSSSSSSSSSSSSSSSSSSK
KSSSSSSSSSSSSSSSSSSK
KSSSSSSSSSSSSSSSSSSK
KSSSSSSSSSSSSSSSSSSK
""",
}


# ---- helpers --------------------------------------------------------------
def rows(bitmap: str) -> list[str]:
    r = [ln for ln in bitmap.strip("\n").splitlines()]
    w = len(r[0])
    for ln in r:
        assert len(ln) == w, f"ragged bitmap row {ln!r} (want {w})"
    return r


def blit_mask(img: Image.Image, bitmap: str, x: int, y: int, colour, outline=None, scale: int = 1):
    """Paint 'B' cells of bitmap at (x, y) in art px.  outline: colour painted
    on every empty cell 8-adjacent to a filled cell (1 art px halo)."""
    r = rows(bitmap)
    h, w = len(r), len(r[0])
    px = img.load()

    def put(cx, cy, c):
        for dy in range(scale):
            for dx in range(scale):
                px[x + cx * scale + dx, y + cy * scale + dy] = c

    if outline is not None:
        for cy in range(-1, h + 1):
            for cx in range(-1, w + 1):
                if 0 <= cy < h and 0 <= cx < w and r[cy][cx] == "B":
                    continue
                near = any(
                    0 <= cy + oy < h and 0 <= cx + ox < w and r[cy + oy][cx + ox] == "B"
                    for oy in (-1, 0, 1) for ox in (-1, 0, 1))
                if near:
                    put(cx, cy, outline)
    for cy in range(h):
        for cx in range(w):
            if r[cy][cx] == "B":
                put(cx, cy, colour)


def bitmap_size(bitmap: str) -> tuple[int, int]:
    r = rows(bitmap)
    return len(r[0]), len(r)


def blit_portrait(img: Image.Image, bitmap: str, x: int, y: int, suit_colour, scale: int):
    key = {"K": INK, "P": PAPER, "D": SKIN_SHADE, "S": suit_colour, "G": GOLD, "M": PINK}
    r = rows(bitmap)
    px = img.load()
    for cy, ln in enumerate(r):
        for cx, ch in enumerate(ln):
            if ch == ".":
                continue
            c = key[ch]
            for dy in range(scale):
                for dx in range(scale):
                    px[x + cx * scale + dx, y + cy * scale + dy] = c


_font_cache = {}


def glyph_bitmap(text: str) -> str:
    """Rasterise text with m6x11 at its native size, threshold, return a 'B' bitmap."""
    if text in _font_cache:
        return _font_cache[text]
    font = ImageFont.truetype(FONT_PATH, FONT_NATIVE_PT)
    im = Image.new("L", (64, 32), 0)
    ImageDraw.Draw(im).text((4, 4), text, font=font, fill=255)
    bb = im.getbbox()
    im = im.crop(bb)
    out = []
    for yy in range(im.height):
        # fake-bold: every filled cell also fills its right neighbour (2-cell stroke)
        on = [im.getpixel((xx, yy)) > 127 for xx in range(im.width)] + [False]
        out.append("".join("B" if (on[xx] or (xx > 0 and on[xx - 1])) else "." for xx in range(len(on))))
    _font_cache[text] = "\n".join(out)
    return _font_cache[text]


def card_canvas() -> Image.Image:
    return Image.new("RGBA", (BASE_W, BASE_H), CLEAR)


def draw_card_body(img: Image.Image, fill, border=INK, border_w=OUTLINE, bevel=True):
    d = ImageDraw.Draw(img)
    d.rounded_rectangle((0, 0, BASE_W - 1, BASE_H - 1), radius=RADIUS, fill=border)
    d.rounded_rectangle((border_w, border_w, BASE_W - 1 - border_w, BASE_H - 1 - border_w),
                        radius=max(RADIUS - border_w, 1), fill=fill)
    if bevel:
        # 1-px light on the inner top/left, 1-px shade on the inner bottom/right
        b = border_w
        d.line((b + 2, b, BASE_W - 1 - b - 2, b), fill=PAPER_HI)
        d.line((b, b + 2, b, BASE_H - 1 - b - 2), fill=PAPER_HI)
        d.line((b + 2, BASE_H - 1 - b, BASE_W - 1 - b - 2, BASE_H - 1 - b), fill=PAPER_LO)
        d.line((BASE_W - 1 - b, b + 2, BASE_W - 1 - b, BASE_H - 1 - b - 2), fill=PAPER_LO)


def corner_block(suit: str, rank: int) -> Image.Image:
    """Rank glyph stacked over a small pip, at 2x art scale, on a transparent layer."""
    colour = SUITS[suit]
    g = glyph_bitmap(RANK_TEXT.get(rank, str(rank)))
    gw, gh = bitmap_size(g)
    pw, ph = bitmap_size(PIP_SMALL[suit])
    s = 2
    w = max(gw, pw) * s + 1
    h = gh * s + 1 + ph * s + 1
    layer = Image.new("RGBA", (w, h), CLEAR)
    for (dx, dy, c) in ((1, 1, PAPER_SHADOW), (0, 0, colour)):
        blit_mask(layer, g, dx, dy, c, scale=s)
        blit_mask(layer, PIP_SMALL[suit], dx, gh * s + 1 + dy, c, scale=s)
    return layer


def draw_face(suit: str, rank: int) -> Image.Image:
    img = card_canvas()
    draw_card_body(img, PAPER)
    colour = SUITS[suit]
    margin = OUTLINE + 4
    cb = corner_block(suit, rank)
    img.alpha_composite(cb, (margin, margin))
    img.alpha_composite(cb.rotate(180), (BASE_W - margin - cb.width, BASE_H - margin - cb.height))

    if rank <= 10:
        s = 2
        pw, ph = bitmap_size(PIP_BIG[suit])
        x = (BASE_W - pw * s) // 2
        y = (BASE_H - ph * s) // 2
        blit_mask(img, PIP_BIG[suit], x + 1, y + 1, PAPER_SHADOW, scale=s)
        blit_mask(img, PIP_BIG[suit], x, y, colour, scale=s)
    else:
        key = RANK_TEXT[rank]
        s = 2
        pw, ph = bitmap_size(PORTRAITS[key])
        x = (BASE_W - pw * s) // 2
        y = (BASE_H - ph * s) // 2
        d = ImageDraw.Draw(img)
        slab = COURT_SLAB[key]
        base = tuple(int(c * 0.55) for c in slab[:3]) + (255,)
        x0, y0, x1, y1 = x - 3, y - 3, x + pw * s + 2, y + ph * s + 2
        # "pressable slab": darker base 2 art px below, flat coloured top face
        d.rectangle((x0, y0 + 2, x1, y1 + 2), fill=INK)
        d.rectangle((x0 + 1, y0 + 3, x1 - 1, y1 + 1), fill=base)
        d.rectangle((x0, y0, x1, y1), fill=INK)
        d.rectangle((x0 + 1, y0 + 1, x1 - 1, y1 - 1), fill=slab)
        blit_portrait(img, PORTRAITS[key], x, y, colour, s)
        # the bust is cut off by the bottom edge of the slab
        d.line((x0, y1, x1, y1), fill=INK)
    return img


def draw_back() -> Image.Image:
    img = card_canvas()
    draw_card_body(img, GOLD, bevel=False)
    d = ImageDraw.Draw(img)
    inner = OUTLINE + 2  # 2 art px of gold = 4 px at SCALE 2
    d.rounded_rectangle((inner, inner, BASE_W - 1 - inner, BASE_H - 1 - inner), radius=2, fill=FELT)
    px = img.load()
    # diagonal lattice: light lines one way, dark the other, dots at crossings
    for y in range(inner + 1, BASE_H - 1 - inner):
        for x in range(inner + 1, BASE_W - 1 - inner):
            a = (x + y) % 12 == 0
            b = (x - y) % 12 == 0
            if a and b:
                px[x, y] = GOLD
            elif a:
                px[x, y] = FELT_HI
            elif b:
                px[x, y] = FELT_LO
    # centre roundel + crown
    cw, ch = bitmap_size(CROWN)
    s = 2
    rx0 = (BASE_W - cw * s) // 2 - 8
    ry0 = (BASE_H - ch * s) // 2 - 10
    rx1 = BASE_W - rx0 - 1
    ry1 = BASE_H - ry0 - 1
    d.rounded_rectangle((rx0, ry0 + 2, rx1, ry1 + 2), radius=4, fill=INK)
    d.rounded_rectangle((rx0 + 1, ry0 + 3, rx1 - 1, ry1 + 1), radius=3, fill=(0x8A, 0x69, 0x30, 255))
    d.rounded_rectangle((rx0, ry0, rx1, ry1), radius=4, fill=INK)
    d.rounded_rectangle((rx0 + 1, ry0 + 1, rx1 - 1, ry1 - 1), radius=3, fill=GOLD)
    d.rounded_rectangle((rx0 + 2, ry0 + 2, rx1 - 2, ry1 - 2), radius=2, fill=PURPLE)
    cx, cy = (BASE_W - cw * s) // 2, (BASE_H - ch * s) // 2
    blit_mask(img, CROWN, cx + 1, cy + 1, (0x5A, 0x44, 0x6E, 255), scale=s)
    blit_mask(img, CROWN, cx, cy, GOLD, outline=INK, scale=s)
    return img


def draw_logo(size: int = 64) -> Image.Image:
    cw, ch = bitmap_size(CROWN)
    s = 3
    img = Image.new("RGBA", (size, size), CLEAR)
    blit_mask(img, CROWN, (size - cw * s) // 2, (size - ch * s) // 2, GOLD, outline=INK, scale=s)
    return img


def upscale(img: Image.Image) -> Image.Image:
    return img.resize((img.width * SCALE, img.height * SCALE), Image.NEAREST)


def save(img: Image.Image, path: str):
    os.makedirs(os.path.dirname(path), exist_ok=True)
    img.save(path, optimize=True)


def main(argv=None) -> int:
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--out", default=ROOT, help="project root to write into (default: queens-gameplay/)")
    ap.add_argument("--sheet", help="also write a contact sheet PNG of the whole deck here")
    args = ap.parse_args(argv)

    faces = {}
    for suit in SUITS:
        for rank in range(1, 14):
            im = upscale(draw_face(suit, rank))
            faces[(suit, rank)] = im
            save(im, os.path.join(args.out, "good_cards", f"{suit} {rank}.png"))
    back = upscale(draw_back())
    save(back, os.path.join(args.out, "assets", "card_back-export.png"))
    save(back, os.path.join(args.out, "assets", "card_back.png"))
    save(draw_logo(), os.path.join(args.out, "assets", "logo_mark.png"))
    print(f"wrote 52 faces ({back.width}x{back.height}), card back, logo mark -> {args.out}")

    if args.sheet:
        w, h = back.size
        gap = 12
        cols, rowsn = 13, 5
        sheet = Image.new("RGBA", (cols * (w + gap) + gap, rowsn * (h + gap) + gap), (0x0B, 0x1A, 0x20, 255))
        for si, suit in enumerate(SUITS):
            for ri in range(13):
                sheet.alpha_composite(faces[(suit, ri + 1)], (gap + ri * (w + gap), gap + si * (h + gap)))
        sheet.alpha_composite(back, (gap, gap + 4 * (h + gap)))
        logo = draw_logo()
        sheet.alpha_composite(logo, (gap + (w + gap), gap + 4 * (h + gap) + (h - logo.height) // 2))
        save(sheet, args.sheet)
        print(f"contact sheet -> {args.sheet}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
