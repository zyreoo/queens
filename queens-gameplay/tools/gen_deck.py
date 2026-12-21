#!/usr/bin/env python3
"""Generate the Queens "Pixel Classic" deck: 52 faces and the card back.

    python3 tools/gen_deck.py                               # writes good_cards/*.png + card backs
    python3 tools/gen_deck.py --sheet docs/img/deck_contact_sheet.png

Style: docs/STYLE-PIXEL-CLASSIC.md (look) and docs/CARD-ART-STUDY.md (rules).
A classic playing card drawn as true pixel art:

  * every card is authored at 80x120 "art pixels" and upscaled x2 with
    nearest-neighbour to 160x240, so one art pixel is a crisp 2x2 block;
  * cream #F3EAD3 stock, 1 art-px ink edge, 4 px rounded alpha corners and a
    1 px darker stock line on the inner bottom/right; NO drop shadow in the
    sprite (the card scene draws the hard black shadow);
  * hand-authored serif rank glyphs over a small pip in the top-left corner,
    the same block rotated 180 deg in the bottom-right;
  * one big ornamented pip on aces, the traditional pip layouts on 2..10
    (lower-half pips upside down, like a real deck);
  * mirrored half-body court figures (top half drawn, bottom half = top half
    rotated 180 deg) in red, gold, blue and black, built from parts (face,
    hair, beard, headwear, costume, held item) with a different face per suit;
    Queens get a gold double frame, a jewelled crown and gold corner crowns;
  * the back: navy #1C2A5A, thin cream frame, a border of tiny spades and
    hearts, cream filigree corners and an eight-point star medallion.

Shapes are rasterised by sampling art-pixel centres (or with Pillow's
non-anti-aliased ImageDraw), and every output is checked against the palette:
alpha is 0 or 255 and every opaque colour is a palette entry.  Requires Pillow.
"""
from __future__ import annotations

import argparse
import math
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

# Corner pips, 7x7, hand-authored.
PIP_SMALL = {
    "Hearts": """
.BB.BB.
BBBBBBB
BBBBBBB
BBBBBBB
.BBBBB.
..BBB..
...B...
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

# Tiny 5x5 suit marks for the card back border.
TINY = {
    "Spades": """
..B..
.BBB.
BBBBB
BBBBB
..B..
""",
    "Hearts": """
BB.BB
BBBBB
BBBBB
.BBB.
..B..
""",
}

# Inner "tree of life" ornament of the ace of spades (cream on black).
ACE_TREE = """
....B....
...BBB...
.B..B..B.
BBB.B.BBB
.B.BBB.B.
..B.B.B..
.BBBBBBB.
B...B...B
.B..B..B.
..BBBBB..
....B....
....B....
...BBB...
"""

# Back corner filigree (one quarter, top-left), mirrored four ways.
FILIGREE = """
BBBBBBBBBBBBB.....
B.....B.......BB..
B.BBB.B......B..B.
B.B.B.B..BB...BB..
B.BBB.B.B..B......
B.....BB....B.....
BBBBBBB..BBB......
......B.B.........
.BB...B.B..B......
B..B..BB..B.B.....
.BB....B...B......
........B.........
.........B........
......B...B.......
.....B.B...B......
......B.....B.....
.............B....
..............B...
"""


def size_of(bitmap: str) -> tuple[int, int]:
    r = rows(bitmap)
    return len(r[0]), len(r)


def blit(px, bitmap: str, x: int, y: int, colour) -> None:
    for cy, ln in enumerate(rows(bitmap)):
        for cx, ch in enumerate(ln):
            if ch == "B":
                px[x + cx, y + cy] = colour


# ---- procedural suit shapes ----------------------------------------------
def _in_suit(suit: str, u: float, v: float) -> bool:
    """u, v in [-1, 1], v down.  True if (u, v) is inside the suit shape."""
    if suit == "Diamonds":
        return abs(u) / 0.78 + abs(v) <= 1.0
    if suit == "Hearts":
        x, y = u * 1.28, -v * 1.28 + 0.12
        return (x * x + y * y - 1) ** 3 - x * x * y ** 3 <= 0
    stem = v > 0.35 and abs(u) <= 0.06 + (v - 0.35) * 0.62 and v <= 1.0
    if suit == "Spades":
        x, y = u * 1.3, (v + 0.12) * 1.36 - 0.02
        return stem or (x * x + y * y - 1) ** 3 - x * x * y ** 3 <= 0
    # Clubs
    r = 0.37
    for (cu, cv) in ((0.0, -0.58), (-0.55, 0.05), (0.55, 0.05)):
        if (u - cu) ** 2 + (v - cv) ** 2 <= r * r:
            return True
    if abs(u) <= 0.3 and -0.5 <= v <= 0.25:
        return True
    return v > 0.2 and abs(u) <= 0.1 + (v - 0.2) * 0.6 and v <= 1.0


def suit_mask(suit: str, w: int, h: int) -> list[list[bool]]:
    return [[_in_suit(suit, (x + 0.5) / w * 2 - 1, (y + 0.5) / h * 2 - 1) for x in range(w)] for y in range(h)]


def mask_bitmap(mask) -> str:
    return "\n".join("".join("B" if c else "." for c in row) for row in mask)


def erode(mask, n: int):
    h, w = len(mask), len(mask[0])
    m = mask
    for _ in range(n):
        m = [[m[y][x] and all(0 <= y + dy < h and 0 <= x + dx < w and m[y + dy][x + dx]
                              for dy, dx in ((-1, 0), (1, 0), (0, -1), (0, 1)))
              for x in range(w)] for y in range(h)]
    return m


# Number-card pips (11 px) and court-frame pips (9 px): hand-authored, since
# the procedural shapes lose the spade stem and heart lobes at this size.
PIP_MED = {
    "Hearts": """
.BBB...BBB.
BBBBB.BBBBB
BBBBBBBBBBB
BBBBBBBBBBB
BBBBBBBBBBB
.BBBBBBBBB.
..BBBBBBB..
...BBBBB...
....BBB....
.....B.....
""",
    "Spades": """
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
...BBBBB...
""",
    "Clubs": """
....BBB....
...BBBBB...
...BBBBB...
...BBBBB...
.BB.BBB.BB.
BBBBBBBBBBB
BBBBBBBBBBB
BBBBBBBBBBB
.BB..B..BB.
.....B.....
...BBBBB...
""",
    "Diamonds": mask_bitmap(suit_mask("Diamonds", 11, 13)),
}
PIP_COURT = {
    "Hearts": """
.BB...BB.
BBBB.BBBB
BBBBBBBBB
BBBBBBBBB
.BBBBBBB.
..BBBBB..
...BBB...
....B....
""",
    "Spades": """
....B....
...BBB...
..BBBBB..
.BBBBBBB.
BBBBBBBBB
BBBBBBBBB
.BB.B.BB.
....B....
..BBBBB..
""",
    "Clubs": """
...BBB...
..BBBBB..
..BBBBB..
.B.BBB.B.
BBBBBBBBB
BBBBBBBBB
.B..B..B.
....B....
..BBBBB..
""",
    "Diamonds": mask_bitmap(suit_mask("Diamonds", 9, 11)),
}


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
    px = img.load()
    colour = SUITS[suit]
    w, h = {"Spades": (39, 41), "Hearts": (35, 33), "Diamonds": (31, 41), "Clubs": (37, 39)}[suit]
    mask = suit_mask(suit, w, h)
    x0, y0 = (BASE_W - w) // 2, (BASE_H - h) // 2
    blit(px, mask_bitmap(mask), x0, y0, colour)
    # engraved look: a 1 px cream line two pixels inside the outline
    inner = erode(mask, 2)
    core = erode(inner, 1)
    for y in range(h):
        for x in range(w):
            if inner[y][x] and not core[y][x]:
                px[x0 + x, y0 + y] = CREAM
    if suit == "Spades":
        tw, _ = size_of(ACE_TREE)
        blit(px, ACE_TREE, x0 + (w - tw) // 2, y0 + 11, CREAM)
    else:
        # small cream jewel in the heart of the pip
        cx = x0 + w // 2
        cy = y0 + h // 2 + {"Hearts": -2, "Diamonds": 0, "Clubs": -3}[suit]
        for dx, dy in ((0, -2), (-1, -1), (0, -1), (1, -1), (-2, 0), (-1, 0), (1, 0), (2, 0),
                       (-1, 1), (0, 1), (1, 1), (0, 2)):
            px[cx + dx, cy + dy] = CREAM


# ---- court cards ---------------------------------------------------------
FRAME = (13, 10, 66, 108)   # outer frame rect (inclusive), art px
HALF_W, HALF_H = 52, 48     # top half canvas inside the frame

# Per suit costume colours (primary, secondary).
COSTUME = {
    "Hearts": (RED, BLUE),
    "Diamonds": (GOLD, RED),
    "Clubs": (BLUE, RED),
    "Spades": (INK, GOLD),
}
# The face of each court: hair colour, gaze (-1 left, 0 front, 1 right),
# facial hair / hair style and the item held.
FACES = {
    ("K", "Hearts"): dict(hair=RED_DK, look=-1, beard="moustache", item="sword"),
    ("K", "Diamonds"): dict(hair=GOLD_DK, look=1, beard="forked", item="axe"),
    ("K", "Clubs"): dict(hair=GREY, look=0, beard="full", item="orb"),
    ("K", "Spades"): dict(hair=INK, look=1, beard="long", item="sword"),
    ("Q", "Hearts"): dict(hair=RED_DK, look=1, style="long", item="rose"),
    ("Q", "Diamonds"): dict(hair=GOLD, look=-1, style="bun", item="fan"),
    ("Q", "Clubs"): dict(hair=GREY, look=0, style="veil", item="rose"),
    ("Q", "Spades"): dict(hair=INK, look=-1, style="long", item="sceptre"),
    ("J", "Hearts"): dict(hair=RED_DK, look=1, beard="none", item="torch"),
    ("J", "Diamonds"): dict(hair=GOLD, look=-1, beard="moustache", item="halberd"),
    ("J", "Clubs"): dict(hair=GOLD_DK, look=1, beard="goatee", item="arrow"),
    ("J", "Spades"): dict(hair=INK, look=-1, beard="moustache", item="halberd"),
}


class Half:
    """Top half of a court figure, 52x48 art px, drawn with ImageDraw (no AA)."""

    def __init__(self):
        self.img = Image.new("RGBA", (HALF_W, HALF_H), CLEAR)
        self.d = ImageDraw.Draw(self.img)
        self.px = self.img.load()

    def put(self, x, y, c):
        if 0 <= x < HALF_W and 0 <= y < HALF_H:
            self.px[x, y] = c

    def rect(self, x0, y0, x1, y1, fill, outline=None):
        self.d.rectangle((x0, y0, x1, y1), fill=fill, outline=outline)

    def poly(self, pts, fill, outline=INK):
        self.d.polygon(pts, fill=fill, outline=outline)

    def line(self, pts, c):
        self.d.line(pts, fill=c)


def _fold(c):
    return {RED: RED_DK, BLUE: NAVY, GOLD: GOLD_DK, INK: GREY}[c]


def draw_robe(h: Half, rank: str, prim, sec, cx: int) -> None:
    # shoulders and body, cut by the divider at the bottom
    h.poly([(cx - 21, 48), (cx - 20, 33), (cx - 15, 28), (cx - 8, 26), (cx + 7, 26),
            (cx + 14, 28), (cx + 19, 33), (cx + 20, 48)], prim)
    for x in (cx - 16, cx + 15):
        h.line([(x, 33), (x, 39)], _fold(prim))
        h.line([(x, 43), (x, 47)], _fold(prim))
    # centre placket in the secondary colour with gold trims
    h.rect(cx - 5, 28, cx + 4, 47, sec, INK)
    trim = GOLD if sec != GOLD and prim != GOLD else RED
    h.line([(cx - 6, 29), (cx - 6, 47)], trim)
    h.line([(cx + 5, 29), (cx + 5, 47)], trim)
    # pattern on the placket: lozenges (K, Q) or chevrons (J)
    c = GOLD if sec != GOLD else RED
    for y in range(32, 47, 5):
        if rank == "J":
            h.line([(cx - 3, y - 1), (cx - 1, y + 1)], c)
            h.line([(cx, y + 1), (cx + 2, y - 1)], c)
        else:
            for dx, dy in ((0, -1), (-1, 0), (0, 0), (1, 0), (0, 1)):
                h.put(cx - 1 + dx if dx else cx - 1, y + dy, c)
            h.put(cx, y, c)
    # sash band across the sleeves
    band = sec
    h.rect(cx - 20, 40, cx - 7, 42, band, INK)
    h.rect(cx + 6, 40, cx + 19, 42, band, INK)
    dot = GOLD if band != GOLD else RED_DK
    for x in range(cx - 18, cx - 7, 3):
        h.put(x, 41, dot)
    for x in range(cx + 8, cx + 19, 3):
        h.put(x, 41, dot)
    # collar
    if rank == "J":
        h.poly([(cx - 10, 25), (cx + 9, 25), (cx + 6, 29), (cx - 7, 29)], GOLD)
        for x in range(cx - 7, cx + 7, 2):
            h.put(x, 27, GOLD_DK)
    else:  # ermine
        h.poly([(cx - 13, 25), (cx + 12, 25), (cx + 10, 29), (cx - 11, 29)], CREAM)
        for x in range(cx - 10, cx + 10, 4):
            h.put(x, 27, INK)
            h.put(x + 2, 26, INK)


def draw_head(h: Half, rank: str, f: dict, cx: int) -> None:
    hair = f["hair"]
    look = f["look"]
    if rank == "Q":
        style = f.get("style")
        if style == "veil":
            h.poly([(cx - 11, 8), (cx + 10, 8), (cx + 13, 30), (cx - 14, 30)], BLUE)
            h.line([(cx - 12, 20), (cx - 13, 29)], NAVY)
            h.line([(cx + 11, 20), (cx + 12, 29)], NAVY)
            h.poly([(cx - 9, 11), (cx + 8, 11), (cx + 9, 24), (cx - 10, 24)], hair)
        elif style == "bun":
            h.poly([(cx - 9, 9), (cx + 8, 9), (cx + 9, 22), (cx - 10, 22)], hair)
            h.d.ellipse((cx - 13, 16, cx - 8, 22), fill=hair, outline=INK)
            h.d.ellipse((cx + 7, 16, cx + 12, 22), fill=hair, outline=INK)
        else:
            h.poly([(cx - 10, 9), (cx + 9, 9), (cx + 12, 31), (cx - 13, 31)], hair)
            curl = GOLD if hair != GOLD else GOLD_DK
            for y in (18, 24):
                h.put(cx - 10, y, curl); h.put(cx + 9, y + 2, curl)
    else:
        h.poly([(cx - 9, 10), (cx + 8, 10), (cx + 8, 21), (cx - 9, 21)], hair)
    # face
    h.poly([(cx - 6, 10), (cx + 5, 10), (cx + 6, 12), (cx + 6, 20), (cx + 3, 24),
            (cx - 4, 24), (cx - 7, 20), (cx - 7, 12)], SKIN)
    # fringe
    if rank == "J":
        h.rect(cx - 7, 10, cx + 6, 12, hair)
        h.put(cx - 7, 13, hair); h.put(cx + 6, 13, hair)
        h.put(cx - 2, 13, hair); h.put(cx + 2, 13, hair)
    elif rank == "K":
        h.rect(cx - 7, 10, cx + 6, 11, hair)
    else:
        h.line([(cx - 6, 11), (cx - 1, 11)], hair)
        h.line([(cx + 1, 11), (cx + 5, 11)], hair)
        h.put(cx - 7, 12, hair); h.put(cx + 6, 12, hair)
        h.put(cx - 6, 12, hair); h.put(cx + 5, 12, hair)
    # cheek shade on the side away from the gaze
    sx = cx + 5 if look <= 0 else cx - 6
    h.line([(sx, 13), (sx, 19)], SKIN_SH)
    # eyes: brow, white, pupil
    brow = INK if hair in (GOLD, GOLD_DK, GREY) else hair
    for ex in (cx - 4, cx + 2):
        h.line([(ex - 1, 14), (ex + 1, 14)], brow)
        for dx in (-1, 0, 1):
            h.put(ex + dx, 16, CREAM)
        h.put(ex + look, 16, INK)
        if rank == "Q":  # lashes
            h.put(ex - 1 if look >= 0 else ex + 1, 15, INK)
    # nose
    nx = cx - 1 + look
    h.line([(nx, 17), (nx, 19)], SKIN_SH)
    h.put(nx + (1 if look >= 0 else -1), 19, SKIN_SH)
    # mouth
    if rank == "Q":
        h.line([(cx - 2, 21), (cx + 1, 21)], RED)
        h.put(cx - 1, 22, RED_DK); h.put(cx, 22, RED_DK)
        h.put(cx - 5, 19, RED); h.put(cx + 4, 19, RED)  # rouge
    else:
        h.line([(cx - 2, 21), (cx + 1, 21)], RED_DK)
    # facial hair
    beard = f.get("beard", "none")
    bc = hair
    if beard in ("moustache", "forked", "full", "long", "goatee"):
        h.line([(cx - 4, 20), (cx - 1, 20)], bc)
        h.line([(cx, 20), (cx + 3, 20)], bc)
        h.put(cx - 5, 21, bc); h.put(cx + 4, 21, bc)
    jaw = INK
    if beard == "full":
        h.poly([(cx - 7, 17), (cx - 4, 22), (cx + 3, 22), (cx + 6, 17), (cx + 6, 23),
                (cx + 3, 28), (cx - 4, 28), (cx - 7, 23)], bc, outline=bc)
        h.line([(cx - 2, 22), (cx + 1, 22)], RED_DK)
        h.line([(cx - 3, 24), (cx - 2, 27)], CREAM)
        h.line([(cx + 2, 24), (cx + 1, 27)], CREAM)
        jaw = None
    elif beard == "long":
        h.poly([(cx - 7, 18), (cx - 4, 22), (cx + 3, 22), (cx + 6, 18), (cx + 5, 26),
                (cx + 1, 32), (cx - 2, 32), (cx - 6, 26)], bc, outline=bc)
        h.line([(cx - 2, 22), (cx + 1, 22)], RED_DK)
        h.line([(cx - 2, 25), (cx - 1, 30)], GREY)
        h.line([(cx + 1, 24), (cx + 1, 29)], GREY)
        jaw = None
    elif beard == "forked":
        h.poly([(cx - 6, 20), (cx - 3, 23), (cx + 2, 23), (cx + 5, 20), (cx + 4, 25),
                (cx + 2, 30), (cx, 26), (cx - 1, 26), (cx - 3, 30), (cx - 5, 25)], bc, outline=bc)
        h.line([(cx - 2, 22), (cx + 1, 22)], RED_DK)
        jaw = None
    elif beard == "goatee":
        h.rect(cx - 1, 23, cx, 26, bc)
    if jaw:
        h.line([(cx - 7, 20), (cx - 4, 24), (cx + 3, 24), (cx + 6, 20)], jaw)


def draw_headwear(h: Half, rank: str, f: dict, cx: int, sec) -> None:
    if rank == "K":
        # tall crown: five points, red and blue jewels
        pts = [(cx - 9, 9), (cx - 9, 0), (cx - 6, 4), (cx - 4, 0), (cx - 1, 3), (cx, 0),
               (cx + 1, 3), (cx + 3, 0), (cx + 5, 4), (cx + 8, 0), (cx + 8, 9)]
        h.poly(pts, GOLD)
        h.line([(cx - 8, 6), (cx + 7, 6)], GOLD_DK)
        h.line([(cx - 9, 9), (cx + 8, 9)], INK)
        for i, x in enumerate(range(cx - 7, cx + 8, 3)):
            h.put(x, 7, RED if i % 2 == 0 else BLUE)
        h.put(cx, 1, RED)
    elif rank == "Q":
        # the Queen's jewelled crown: pearls on every point, red and blue gems
        h.poly([(cx - 8, 9), (cx - 8, 3), (cx - 5, 5), (cx - 3, 2), (cx - 1, 4), (cx, 0),
                (cx + 1, 4), (cx + 3, 2), (cx + 5, 5), (cx + 7, 3), (cx + 7, 9)], GOLD)
        h.line([(cx - 8, 9), (cx + 7, 9)], INK)
        h.line([(cx - 7, 8), (cx + 6, 8)], GOLD_DK)
        for (x, y) in ((cx - 8, 2), (cx - 3, 1), (cx, 0), (cx + 3, 1), (cx + 7, 2)):
            h.put(x, y, CREAM)
        h.put(cx - 4, 6, BLUE); h.put(cx, 6, RED); h.put(cx + 3, 6, BLUE)
        h.put(cx, 3, RED)
    else:
        # jack: flat cap with a gold band and a feather
        cap = sec if sec not in (INK, GOLD) else (BLUE if sec == INK else RED)
        h.poly([(cx - 10, 10), (cx - 8, 5), (cx - 3, 3), (cx + 4, 3), (cx + 8, 5), (cx + 10, 10)], cap)
        h.line([(cx - 9, 9), (cx + 9, 9)], GOLD)
        h.line([(cx - 10, 10), (cx + 10, 10)], INK)
        d = 1 if f["look"] >= 0 else -1
        fx = cx + 5 * d
        for i in range(7):
            h.put(fx + d * (i // 2), 6 - i, GOLD if i % 2 == 0 else CREAM)


def draw_item(h: Half, f: dict, cx: int) -> int:
    """Draw the held item; returns the side it is on (+1 right, -1 left)."""
    item = f["item"]
    side = 1 if f["look"] <= 0 else -1  # hold it on the side the figure looks away from
    if f["look"] == 0:
        side = 1
    hx = cx + 15 * side
    if item == "sword":
        h.rect(hx - 1, 3, hx + 1, 34, CREAM, INK)
        h.line([(hx, 4), (hx, 33)], GREY)
        h.put(hx, 2, INK)
        h.rect(hx - 4, 34, hx + 4, 35, GOLD, INK)
    elif item == "axe":
        h.line([(hx, 5), (hx, 40)], GOLD_DK)
        h.poly([(hx, 6), (hx + 5 * side, 3), (hx + 6 * side, 9), (hx + 5 * side, 15), (hx, 12)], CREAM)
        h.line([(hx + 3 * side, 6), (hx + 3 * side, 12)], GREY)
    elif item == "orb":
        h.d.ellipse((hx - 4, 27, hx + 4, 35), fill=GOLD, outline=INK)
        h.line([(hx - 3, 31), (hx + 3, 31)], GOLD_DK)
        h.line([(hx, 23), (hx, 27)], GOLD)
        h.line([(hx - 1, 24), (hx + 1, 24)], GOLD)
    elif item == "sceptre":
        h.line([(hx, 8), (hx, 40)], GOLD)
        h.d.ellipse((hx - 2, 4, hx + 2, 8), fill=RED, outline=GOLD_DK)
        h.put(hx, 3, GOLD)
    elif item == "rose":
        h.line([(hx, 14), (hx, 37)], GOLD_DK)
        h.put(hx + side, 21, GOLD_DK); h.put(hx + 2 * side, 20, GOLD_DK)
        h.d.ellipse((hx - 3, 8, hx + 3, 14), fill=RED, outline=INK)
        h.put(hx, 10, RED_DK); h.put(hx - 1, 11, RED_DK); h.put(hx + 1, 12, RED_DK)
    elif item == "fan":
        h.poly([(hx, 34), (hx - 6, 22), (hx - 2, 19), (hx + 2, 19), (hx + 6, 22)], GOLD)
        for dx in (-3, 0, 3):
            h.line([(hx, 33), (hx + dx, 21)], GOLD_DK)
        h.put(hx, 20, RED)
    elif item == "halberd":
        h.line([(hx, 2), (hx, 40)], GOLD_DK)
        h.poly([(hx, 4), (hx + 4 * side, 6), (hx + 4 * side, 11), (hx, 9)], CREAM)
        h.poly([(hx, 0), (hx - 1, 4), (hx + 1, 4)], CREAM)
    elif item == "torch":
        h.line([(hx, 18), (hx, 40)], GOLD_DK)
        h.poly([(hx - 3, 16), (hx + 3, 16), (hx + 2, 19), (hx - 2, 19)], GOLD)
        h.poly([(hx - 3, 15), (hx, 5), (hx + 3, 15)], RED, outline=RED_DK)
        h.line([(hx, 10), (hx, 14)], GOLD)
    elif item == "arrow":
        h.line([(hx, 5), (hx, 40)], GOLD_DK)
        h.poly([(hx, 1), (hx - 2, 5), (hx + 2, 5)], CREAM)
        h.line([(hx - 2, 39), (hx, 37)], RED)
        h.line([(hx + 2, 39), (hx, 37)], RED)
    # the hand holding it
    hy = 30 if item == "orb" else 36
    h.rect(hx - 1, hy, hx + 1, hy + 2, SKIN)
    h.line([(hx - 1, hy + 2), (hx + 1, hy + 2)], SKIN_SH)
    return side


def court_half(rank: str, suit: str) -> Image.Image:
    f = FACES[(rank, suit)]
    prim, sec = COSTUME[suit]
    side = 1 if f["look"] <= 0 else -1
    cx = 25 if side > 0 else 27
    h = Half()
    draw_robe(h, rank, prim, sec, cx)
    draw_head(h, rank, f, cx)
    draw_headwear(h, rank, f, cx, sec)
    draw_item(h, f, cx)
    # suit pip in the free upper corner of the frame (opposite the held item)
    pw, _ = size_of(PIP_COURT[suit])
    pxl = 2 if side > 0 else HALF_W - 2 - pw
    blit(h.px, PIP_COURT[suit], pxl, 2, SUITS[suit])
    return h.img


QUEEN_CROWN = """
B.B.B
BBBBB
BBBBB
"""


def draw_court(img: Image.Image, suit: str, rank: int) -> None:
    key = RANK_TEXT[rank]
    d = ImageDraw.Draw(img)
    x0, y0, x1, y1 = FRAME
    queen = key == "Q"
    if queen:  # gold double frame: Queens are the cards the game is named after
        d.rectangle((x0 - 2, y0 - 2, x1 + 2, y1 + 2), outline=GOLD)
    d.rectangle((x0, y0, x1, y1), outline=INK)
    top = court_half(key, suit)
    ix, iy = x0 + 1, y0 + 1
    img.alpha_composite(top, (ix, iy))
    img.alpha_composite(top.rotate(180), (ix, iy + HALF_H + 1))
    d.line((ix, iy + HALF_H, x1 - 1, iy + HALF_H), fill=INK)
    if queen:  # little gold crowns in the two free corners
        px = img.load()
        blit(px, QUEEN_CROWN, BASE_W - 9, 3, GOLD)
        blit(px, rot180(QUEEN_CROWN), 4, BASE_H - 6, GOLD)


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
def star_points(cx, cy, r_out, r_in, n=8, rot=-math.pi / 2):
    pts = []
    for i in range(n * 2):
        r = r_out if i % 2 == 0 else r_in
        a = rot + i * math.pi / n
        pts.append((round(cx + r * math.cos(a)), round(cy + r * math.sin(a))))
    return pts


def draw_back() -> Image.Image:
    img = card_canvas()
    draw_card_body(img)
    d = ImageDraw.Draw(img)
    px = img.load()
    # navy panel with a thin cream frame inside it
    d.rounded_rectangle((3, 3, BASE_W - 4, BASE_H - 4), radius=2, fill=NAVY)
    d.rectangle((5, 5, BASE_W - 6, BASE_H - 6), outline=CREAM)
    # filigree corners
    fw, fh = size_of(FILIGREE)
    for bm, x, y in (
        (FILIGREE, 7, 7),
        (mirror_x(FILIGREE), BASE_W - 7 - fw, 7),
        (rot180(mirror_x(FILIGREE)), 7, BASE_H - 7 - fh),
        (rot180(FILIGREE), BASE_W - 7 - fw, BASE_H - 7 - fh),
    ):
        blit(px, bm, x, y, CREAM)
    # border of tiny spades and hearts between the corners
    tw, th = size_of(TINY["Spades"])
    for i, x in enumerate(range(28, BASE_W - 28 - tw + 1, 9)):
        s = "Spades" if i % 2 == 0 else "Hearts"
        blit(px, TINY[s], x, 8, CREAM)
        blit(px, rot180(TINY[s]), x, BASE_H - 8 - th, CREAM)
    for i, y in enumerate(range(30, BASE_H - 30 - th + 1, 9)):
        s = "Spades" if i % 2 == 0 else "Hearts"
        blit(px, TINY[s], 8, y, CREAM)
        blit(px, TINY[s], BASE_W - 8 - tw, y, CREAM)
    # eight-point star medallion
    cx, cy = BASE_W // 2 - 1, BASE_H // 2 - 1
    d.polygon(star_points(cx, cy, 22, 10), outline=CREAM)
    d.polygon(star_points(cx, cy, 13, 5), fill=CREAM)
    d.polygon(star_points(cx, cy, 6, 2), fill=NAVY)
    px[cx, cy] = CREAM
    for (dx, dy) in ((0, -25), (0, 25), (-17, 0), (17, 0)):
        for (ox, oy) in ((0, 0), (1, 0), (-1, 0), (0, 1), (0, -1)):
            px[cx + dx + ox, cy + dy + oy] = CREAM
        px[cx + dx, cy + dy] = NAVY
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

    faces = {}
    for suit in SUITS:
        for rank in range(1, 14):
            art = draw_face(suit, rank)
            check_palette(art, f"{suit} {rank}")
            im = upscale(art)
            check_palette(im, f"{suit} {rank} @2x")
            faces[(suit, rank)] = im
            save(im, os.path.join(args.out, "good_cards", f"{suit} {rank}.png"))
    art = draw_back()
    check_palette(art, "back")
    back = upscale(art)
    save(back, os.path.join(args.out, "assets", "card_back-export.png"))
    save(back, os.path.join(args.out, "assets", "card_back.png"))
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
