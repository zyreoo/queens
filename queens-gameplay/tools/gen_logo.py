#!/usr/bin/env python3
"""Procedural Queens logo (Pixel Classic) -- FALLBACK.

The shipped logo comes from Canva art cleaned by tools/clean_canva_logo.py
(assets/ui/logo_queens.png). This hand-authored version is kept as a fallback
and writes to assets/ui/logo_queens_procedural.png only.

Writes, from hand-authored pixel grids (no fonts, no anti-aliasing):
  assets/logo_queens.png   wordmark "QUEENS": crown, serif card-index letters,
                           gold rule with a red heart pip. 1 art px = 2 screen px.
  assets/logo_mark.png     the crown alone, 64x64 (32x32 art px at 2x).

Run from queens-gameplay/:  python3 tools/gen_logo.py [--preview out.png]

The wordmark is laid out on fixed cells so the menu can cut it into one
AtlasTexture per part and animate them (pop-in, bob). The cell rects (in PNG
pixels) are printed and must match LOGO_CELLS in scripts/screens/menu_screen.gd.
"""
import sys
from PIL import Image

SCALE = 2

INK = (10, 8, 14, 255)
CREAM = (243, 234, 211, 255)       # #F3EAD3
CREAM_SHADE = (214, 199, 165, 255)
GOLD = (217, 164, 65, 255)         # #D9A441
GOLD_LIGHT = (246, 205, 112, 255)
GOLD_DARK = (150, 99, 28, 255)
RED = (181, 35, 31, 255)           # #B5231F
RED_LIGHT = (232, 84, 70, 255)
NAVY = (28, 42, 90, 255)           # #1C2A5A

# --- glyphs (cap height 17, "#" = stroke) ---------------------------------------

Q = [
    "....#####....",
    "..#########..",
    ".####...####.",
    ".###.....###.",
    "###.......###",
    "###.......###",
    "###.......###",
    "###.......###",
    "###.......###",
    "###.......###",
    "###...##..###",
    "###...###.###",
    ".###...#####.",
    ".####...####.",
    "..##########.",
    "....######...",
    ".......####..",
    ".........####",
]

U = [
    "#####...#####",
    ".###.....###.",
    ".###.....###.",
    ".###.....###.",
    ".###.....###.",
    ".###.....###.",
    ".###.....###.",
    ".###.....###.",
    ".###.....###.",
    ".###.....###.",
    ".###.....###.",
    ".###.....###.",
    ".###.....###.",
    ".####...####.",
    "..#########..",
    "....#####....",
]

E = [
    "###########",
    ".###....###",
    ".###.....##",
    ".###......#",
    ".###...#...",
    ".###...#...",
    ".########..",
    ".########..",
    ".###...#...",
    ".###...#...",
    ".###.......",
    ".###......#",
    ".###.....##",
    ".###....###",
    "###########",
    "###########",
]

S = [
    "...######.#",
    ".#########.",
    "###.....###",
    "###......##",
    "####.......",
    ".######....",
    "..#######..",
    "....#######",
    "......#####",
    "........###",
    "#........##",
    "##.......##",
    "###.....###",
    "##########.",
    "#.######...",
    "...........",
]


def n_glyph():
    w, h = 13, 16
    g = [["."] * w for _ in range(h)]
    for r in range(1, h - 1):
        for c in (1, 2, 3):
            g[r][c] = "#"          # left stem
        for c in (9, 10, 11):
            g[r][c] = "#"          # right stem
    for r in range(0, h - 1):      # diagonal, 3 wide, top-left -> bottom-right
        c0 = 1 + round(r * 9 / (h - 2))
        for c in range(c0, min(c0 + 3, w - 1)):
            g[r][c] = "#"
    for c in range(0, 4):
        g[0][c] = "#"              # top-left serif
    for c in range(8, 13):
        g[0][c] = "#"              # top-right serif
    for c in range(0, 5):
        g[h - 1][c] = "#"          # bottom-left serif
    for r in range(h - 1, h):
        for c in range(9, 12):
            g[r][c] = "#"
    return ["".join(row) for row in g]


N = n_glyph()

CROWN = [
    ".......#.......",
    "......#o#......",
    ".#.....#.....#.",
    "#o#...###...#o#",
    ".#...#####...#.",
    ".##.#######.##.",
    ".#############.",
    ".ddddddddddddd.",
    ".##r###g###r##.",
    ".ddddddddddddd.",
    "..###########..",
]

HEART = [
    ".##.##.",
    "#######",
    "#######",
    ".#####.",
    "..###..",
    "...#...",
]


def grid_size(rows):
    return max(len(r) for r in rows), len(rows)


def blank(w, h):
    return Image.new("RGBA", (w, h), (0, 0, 0, 0))


def stamp(img, rows, ox, oy, color_map):
    for y, row in enumerate(rows):
        for x, ch in enumerate(row):
            if ch in color_map:
                img.putpixel((ox + x, oy + y), color_map[ch])


def mask_of(rows, chars="#orgd"):
    return {(x, y) for y, row in enumerate(rows) for x, ch in enumerate(row) if ch in chars}


def outline(img, pts, ox, oy, color):
    """1 px ink ring (8-neighbour) around the point set."""
    ring = set()
    for (x, y) in pts:
        for dx in (-1, 0, 1):
            for dy in (-1, 0, 1):
                q = (x + dx, y + dy)
                if q not in pts:
                    ring.add(q)
    for (x, y) in ring:
        img.putpixel((ox + x, oy + y), color)


def letter(rows, depth=2):
    """Cream face, gold extrusion `depth` px below, ink outline round both."""
    w, h = grid_size(rows)
    pts = mask_of(rows)
    img = blank(w + 2, h + depth + 2)
    ext = set()
    for d in range(depth + 1):
        ext |= {(x, y + d) for (x, y) in pts}
    outline(img, ext, 1, 1, INK)
    for (x, y) in ext:
        img.putpixel((1 + x, 1 + y), GOLD_DARK if (x, y - 1) in ext and (x, y) not in pts else GOLD)
    for (x, y) in ext - pts:       # extrusion: gold, darker on its last row
        below = (x, y + 1) in ext
        img.putpixel((1 + x, 1 + y), GOLD if below else GOLD_DARK)
    for (x, y) in pts:
        # face: cream, a shade row where the stroke ends at the bottom
        c = CREAM if (x, y + 1) in pts else CREAM_SHADE
        img.putpixel((1 + x, 1 + y), c)
    return img


def crown(depth=1):
    w, h = grid_size(CROWN)
    pts = mask_of(CROWN)
    img = blank(w + 2, h + depth + 2)
    ext = set()
    for d in range(depth + 1):
        ext |= {(x, y + d) for (x, y) in pts}
    outline(img, ext, 1, 1, INK)
    for (x, y) in ext - pts:
        img.putpixel((1 + x, 1 + y), GOLD_DARK)
    for y, row in enumerate(CROWN):
        for x, ch in enumerate(row):
            if ch == "#":
                top = (x, y - 1) not in pts
                img.putpixel((1 + x, 1 + y), GOLD_LIGHT if top else GOLD)
            elif ch == "o":
                img.putpixel((1 + x, 1 + y), CREAM)
            elif ch == "r":
                img.putpixel((1 + x, 1 + y), RED)
            elif ch == "g":
                img.putpixel((1 + x, 1 + y), CREAM)
            elif ch == "d":
                img.putpixel((1 + x, 1 + y), GOLD_DARK)
    return img


def heart_rule(width):
    """Gold rule with a red heart pip in the middle: ──♥──."""
    hw, hh = grid_size(HEART)
    img = blank(width, hh + 3)
    cx = (width - hw) // 2
    pts = mask_of(HEART)
    rule_y = 2
    rule = {(x, rule_y) for x in range(2, width - 2) if not (cx - 3 <= x < cx + hw + 3)}
    rule |= {(x, rule_y + 1) for (x, _) in list(rule)}
    outline(img, rule, 0, 0, INK)
    for (x, y) in rule:
        img.putpixel((x, y), GOLD if y == rule_y else GOLD_DARK)
    outline(img, {(x + cx, y + 1) for (x, y) in pts}, 0, 0, INK)
    for (x, y) in pts:
        hi = (x in (1, 2) and y == 1)
        img.putpixel((cx + x, 1 + y), RED_LIGHT if hi else RED)
    return img


def wordmark():
    """Returns (image at 1x, cells as (x, y, w, h) at 1x)."""
    gap = 1
    parts = [letter(g) for g in (Q, U, E, E, N, S)]
    word_w = sum(p.width for p in parts) + gap * (len(parts) - 1)
    cr = crown()
    rule = heart_rule(word_w)
    top_pad = cr.height                   # crown sits on the letters, no overlap
    word_y = top_pad
    word_h = max(p.height for p in parts)
    rule_y = word_y + 17 + 2 + 3          # under the extrusion
    h = rule_y + rule.height
    w = word_w
    img = blank(w, h)
    cells = []
    # crown centred above the word
    cx = (w - cr.width) // 2
    cells.append((cx, 0, cr.width, cr.height))
    x = 0
    for p in parts:
        cells.append((x, word_y, p.width, p.height))
        x += p.width + gap
    cells.append((0, rule_y, rule.width, rule.height))
    # paint: rule, letters, crown on top
    img.alpha_composite(rule, (0, rule_y))
    x = 0
    for p in parts:
        img.alpha_composite(p, (x, word_y))
        x += p.width + gap
    img.alpha_composite(cr, (cx, 0))
    return img, cells


def logo_mark():
    """Crown alone on a 32x32 art canvas (64x64 at 2x)."""
    cr = crown(depth=2)
    big = cr.resize((cr.width * 2, cr.height * 2), Image.NEAREST)
    canvas = blank(32, 32)
    canvas.alpha_composite(big, ((32 - big.width) // 2, (32 - big.height) // 2))
    return canvas


def up(img, k=SCALE):
    return img.resize((img.width * k, img.height * k), Image.NEAREST)


def main():
    img, cells = wordmark()
    out = up(img)
    out.save("assets/ui/logo_queens_procedural.png")
    mark = up(logo_mark())
    print("logo_queens.png %dx%d" % out.size)
    print("LOGO_CELLS (crown, Q, U, E, E, N, S, rule):")
    print("[" + ", ".join("Rect2(%d, %d, %d, %d)" % tuple(v * SCALE for v in c) for c in cells) + "]")
    if "--preview" in sys.argv:
        p = sys.argv[sys.argv.index("--preview") + 1]
        bg = Image.new("RGBA", (out.width * 2 + 160, out.height * 2 + 260), (60, 14, 26, 255))
        bg.alpha_composite(up(out, 2), (80, 40))
        bg.alpha_composite(up(mark, 2), (80, out.height * 2 + 80))
        bg.save(p)


if __name__ == "__main__":
    main()
