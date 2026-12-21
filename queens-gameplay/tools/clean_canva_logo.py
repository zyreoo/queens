#!/usr/bin/env python3
"""Pixel-clean the Canva logo sheet into game sprites (Pixel Classic).

Source: assets/raw/ui/canva_logo_sheet_preview.png, a Canva generate-image result
(reference: docs/concept/pixel-classic-table.png) on a flat navy ground. Only the
200x200 preview could be fetched (no export credits), so roughly one source px
is one art px; this script snaps every pixel to the Pixel Classic palette, keys
out the navy ground, removes stray single pixels, redraws a 1 px ink outline and
scales by 2 with nearest filtering.

Run from queens-gameplay/:  python3 tools/clean_canva_logo.py [--preview out.png]
Writes assets/ui/logo_queens.png (wordmark, 2x), assets/ui/crown.png (large
crown, 2x) and the 64x64 assets/logo_mark.png (the wordmark's crown at 1x), and
prints LOGO_CELLS for scripts/screens/menu_screen.gd.
"""
import sys
from PIL import Image

SRC = "assets/raw/ui/canva_logo_sheet_preview.png"
SCALE = 2

INK = (10, 8, 14)
PALETTE = [
    INK,
    (243, 234, 211),   # cream
    (214, 199, 165),   # cream shade
    (246, 205, 112),   # gold light
    (217, 164, 65),    # gold
    (150, 99, 28),     # gold dark
    (181, 35, 31),     # red
    (232, 84, 70),     # red light
]
GROUND = (28, 42, 90)  # navy background of the sheet

# Crops in source px (wordmark incl. crown and heart rule; standalone crown).
WORDMARK_BOX = (14, 26, 186, 108)
CROWN_BOX = (62, 112, 138, 178)


def dist(a, b):
    return sum((x - y) ** 2 for x, y in zip(a, b))


def snap(img):
    """Palette-snap; pixels nearer the ground than any palette colour become clear."""
    w, h = img.size
    out = Image.new("RGBA", (w, h), (0, 0, 0, 0))
    for y in range(h):
        for x in range(w):
            p = img.getpixel((x, y))[:3]
            best = min(PALETTE, key=lambda c: dist(c, p))
            # dark navy-ish pixels next to shapes are the soft outline: ink
            if dist(p, GROUND) < dist(p, best) * 0.8:
                continue
            out.putpixel((x, y), best + (255,))
    return out


def despeckle(img):
    """Drop opaque pixels with fewer than 2 opaque 4-neighbours (AI noise)."""
    w, h = img.size
    src = img.copy()
    for y in range(h):
        for x in range(w):
            if src.getpixel((x, y))[3] == 0:
                continue
            n = 0
            for dx, dy in ((1, 0), (-1, 0), (0, 1), (0, -1)):
                xx, yy = x + dx, y + dy
                if 0 <= xx < w and 0 <= yy < h and src.getpixel((xx, yy))[3]:
                    n += 1
            if n < 2:
                img.putpixel((x, y), (0, 0, 0, 0))
    return img


def outline(img):
    """1 px ink ring (8-neighbour) round all opaque pixels, on a 1 px larger canvas."""
    w, h = img.size
    out = Image.new("RGBA", (w + 2, h + 2), (0, 0, 0, 0))
    for y in range(h):
        for x in range(w):
            if img.getpixel((x, y))[3]:
                for dx in (-1, 0, 1):
                    for dy in (-1, 0, 1):
                        out.putpixel((x + 1 + dx, y + 1 + dy), INK + (255,))
    out.alpha_composite(img, (1, 1))
    return out


def trim(img):
    box = img.getbbox()
    return img.crop(box) if box else img


def process(src, box):
    part = src.crop(box)
    return trim(outline(despeckle(snap(part))))


def cells(word):
    """Cut the cleaned wordmark (PNG px) into crown, six letters and heart rule.

    The letters touch through their outlines, so they are split at the column
    with the fewest non-ink pixels inside a window around each letter seam.
    """
    w, h = word.size
    px = word.load()

    def solid(x, y):
        r, g, b, a = px[x, y]
        return a and r + g + b > 100

    # crown: everything above the letters' top edge
    letters_top = next(y for y in range(h) if sum(1 for x in range(w) if px[x, y][3]) > w * 0.6) - 6
    cx = [x for x in range(w) for y in range(letters_top) if px[x, y][3]]
    crown = (min(cx), 0, max(cx) + 1 - min(cx), letters_top)
    heart_top = min(y for y in range(h) for x in range(w)
                    if px[x, y][3] and px[x, y][0] > 150 and px[x, y][1] < 80 and y > h // 2)
    band = range(letters_top, heart_top)
    prof = [sum(1 for y in band if solid(x, y)) for x in range(w)]
    left = next(x for x in range(w) if prof[x])
    right = max(x for x in range(w) if prof[x]) + 1
    step = (right - left) / 6.0
    seams = [left]
    for i in range(1, 6):
        c = int(left + step * i)
        win = range(c - int(step * 0.3), c + int(step * 0.3))
        seams.append(min(win, key=lambda x: (prof[x], abs(x - c))))
    seams.append(right)
    seams = [s - s % 2 for s in seams]       # stay on the 2 px art grid
    out = [crown]
    for a, b in zip(seams, seams[1:]):
        out.append((a, letters_top, b - a, heart_top - letters_top))
    out.append((0, heart_top, w, h - heart_top))
    return out


def up(img, k=SCALE):
    return img.resize((img.width * k, img.height * k), Image.NEAREST)


def main():
    src = Image.open(SRC).convert("RGB")
    word = up(process(src, WORDMARK_BOX))
    crown = up(process(src, CROWN_BOX))
    word.save("assets/ui/logo_queens.png")
    crown.save("assets/ui/crown.png")
    print("assets/ui/logo_queens.png %dx%d, assets/ui/crown.png %dx%d" % (word.size + crown.size))
    cs = cells(word)
    print("LOGO_CELLS (crown, Q, U, E, E, N, S, rule):")
    print("[" + ", ".join("Rect2(%d, %d, %d, %d)" % c for c in cs) + "]")
    # The 64x64 logo mark is the wordmark's own crown, centred.
    cr = word.crop((cs[0][0], cs[0][1], cs[0][0] + cs[0][2], cs[0][1] + cs[0][3]))
    cr = cr.crop(cr.getbbox())
    cr = cr.resize((cr.width // 2, cr.height // 2), Image.NEAREST)   # exact: undo the 2x
    mark = Image.new("RGBA", (64, 64), (0, 0, 0, 0))
    mark.alpha_composite(cr, ((64 - cr.width) // 2, (64 - cr.height) // 2))
    mark.save("assets/logo_mark.png")
    if "--preview" in sys.argv:
        p = sys.argv[sys.argv.index("--preview") + 1]
        bg = Image.new("RGBA", (word.width * 3 + 40, word.height * 3 + crown.height * 3 + 60), (60, 14, 26, 255))
        bg.alpha_composite(up(word, 3), (20, 20))
        bg.alpha_composite(up(crown, 3), (20, word.height * 3 + 40))
        bg.save(p)


if __name__ == "__main__":
    main()
