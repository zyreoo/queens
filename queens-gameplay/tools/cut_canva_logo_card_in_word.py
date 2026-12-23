#!/usr/bin/env python3
"""Cut the "card in the word" logo into a card and six letters (Pixel Classic).

Source: assets/raw/ui/logo_card_in_word_canva.png, a Canva export on flat navy:
the word QUEENS in cream block letters with a navy inline, and a tilted Queen of
Hearts wedged between the two Es.

The navy around the art is keyed out (the inline inside the letters stays), the
art goes to an ART_W px wide grid by majority vote and every class gets its
palette colour. The card is a tilted rectangle, cut by its measured corners.
Letters touch through their shared cream outline: each px goes to the letter
whose face is nearest. The two Es continue a few px under the card, so no gap
opens when the card and the letters bob apart. Everything gets a 1 px ink
outline so the cream holds on the marble background.

Run from queens-gameplay/:  python3 tools/cut_canva_logo_card_in_word.py [--preview out.png]
Writes assets/ui/logo_card_in_word.png (the parts side by side, 2 px per art px)
and prints LOGO_SIZE and LOGO_PARTS for scripts/screens/menu_screen.gd.
"""
import sys
import numpy as np
from PIL import Image, ImageDraw
from scipy import ndimage

SRC = "assets/raw/ui/logo_card_in_word_canva.png"
OUT = "assets/ui/logo_card_in_word.png"
ART_W = 296         # art px across the word
SCALE = 2
UNDER_CARD = 4      # art px the Es continue under the card
INLINE = 16         # source px: just over half the navy inline's width
# Card corners in the source, clockwise from top left (measured on its edges).
CARD = [(1112, 459), (1508, 393), (1601, 951), (1205, 1017)]

# (source colour, output colour); 0 is the navy, 1 the cream
CLASSES = [
    ((16, 38, 90), (28, 42, 110)),       # navy inline, card line art
    ((248, 241, 221), (252, 246, 230)),  # cream
    ((189, 20, 51), (196, 38, 34)),      # red
    ((193, 160, 49), (242, 201, 107)),   # gold
    ((125, 110, 58), (140, 94, 26)),     # gold shade
    ((9, 50, 140), (58, 98, 190)),       # blue
]
NAVY, CREAM = 0, 1
INK_RGB = (10, 8, 14)
CLEAR, INK = -1, len(CLASSES)
CROSS = ndimage.generate_binary_structure(2, 1)


def to_grid(rgb):
    """Class of every art px (CLEAR around the art) and the card mask."""
    rgb = rgb.astype(int)
    cents = np.array([c for c, _ in CLASSES])
    cls = np.stack([((rgb - c) ** 2).sum(-1) for c in cents], -1).argmin(-1)
    card_img = Image.new("L", (rgb.shape[1], rgb.shape[0]))
    ImageDraw.Draw(card_img).polygon(CARD, fill=1)
    in_card = np.asarray(card_img) > 0
    # Only the card has colours: the letters are cream or navy, by brightness.
    letters = ~ndimage.binary_erosion(in_card, iterations=5)
    cls[letters] = np.where(rgb.sum(-1) > 420, CREAM, NAVY)[letters]
    # The navy inline opens onto the background beside the card, so it cannot
    # be told apart by flood fill: the art is the cream closed over gaps as
    # wide as the inline, holes filled.
    yy, xx = np.ogrid[-INLINE:INLINE + 1, -INLINE:INLINE + 1]
    disk = xx * xx + yy * yy <= INLINE * INLINE
    paint = np.pad((cls != NAVY) | in_card, INLINE)
    solid = ndimage.binary_fill_holes(ndimage.binary_closing(paint, disk))[INLINE:-INLINE, INLINE:-INLINE]
    ys, xs = np.where(solid)
    x0, x1, y0, y1 = xs.min(), xs.max() + 1, ys.min(), ys.max() + 1
    pitch = (x1 - x0) / ART_W
    gh = int(round((y1 - y0) / pitch))
    layers = [(cls == k) & solid for k in range(len(CLASSES))] + [~solid, in_card]
    cy = np.minimum(((np.arange(y0, y1) - y0) / pitch).astype(int), gh - 1)
    cx = np.minimum(((np.arange(x0, x1) - x0) / pitch).astype(int), ART_W - 1)
    votes = []
    for layer in layers:
        acc = np.zeros((gh, ART_W))
        np.add.at(acc, (cy[:, None], cx[None, :]), layer[y0:y1, x0:x1])
        votes.append(acc)
    grid = np.stack(votes[:-1], -1).argmax(-1)
    grid[grid == len(CLASSES)] = CLEAR
    card = (votes[-1] > pitch * pitch / 2) & (grid != CLEAR)
    return np.pad(grid, 1, constant_values=CLEAR), np.pad(card, 1)


def split(grid, card):
    """(mask, grid) per part: the card, then Q U E E N S. Adds the ink outline."""
    letters = (grid != CLEAR) & ~card
    lab, n = ndimage.label(letters & (grid == CREAM), CROSS)
    outside = ndimage.binary_dilation(grid == CLEAR, np.ones((3, 3)))
    inner = [i for i in range(1, n + 1) if not (outside & (lab == i)).any()]
    faces = sorted(sorted(inner, key=lambda i: -(lab == i).sum())[:6],
                   key=lambda i: np.where(lab == i)[1].mean())
    owner = np.stack([ndimage.distance_transform_edt(lab != i) for i in faces]).argmin(0)
    parts = []
    card_grid = grid.copy()
    card_grid[ndimage.binary_dilation(card, CROSS) & ~card] = INK
    parts.append((ndimage.binary_dilation(card, CROSS), card_grid))
    masks = []
    for i in range(6):          # crumbs the closing left beside the card go
        piece, _ = ndimage.label(letters & (owner == i), np.ones((3, 3)))
        masks.append(piece == np.bincount(piece[lab == faces[i]]).argmax())
    letters = np.any(masks, 0)
    for i, mask in enumerate(masks):
        g = grid.copy()
        if i in (2, 3):         # the Es run on under the card
            step = 1 if i == 2 else -1
            for _ in range(UNDER_CARD):
                grow = np.roll(mask, step, 1) & card & ~mask
                g[grow] = np.roll(g, step, 1)[grow]
                mask |= grow
        ring = ndimage.binary_dilation(letters, CROSS) & ~letters & ~card & (owner == i)
        g[ring] = INK
        parts.append((mask | ring, g))
    return parts


def render(grid, mask):
    out = np.zeros(grid.shape + (4,), np.uint8)
    for k, rgb in enumerate([c for _, c in CLASSES] + [INK_RGB]):
        out[mask & (grid == k)] = rgb + (255,)
    return Image.fromarray(out)


def main():
    grid, card = to_grid(np.asarray(Image.open(SRC).convert("RGB")))
    images, x = [], 0
    for mask, g in split(grid, card):
        img = render(g, mask)
        box = img.getbbox()
        images.append((img.crop(box), box, x))
        x += box[2] - box[0] + 1
    sheet = Image.new("RGBA", (x - 1, max(i.height for i, _, _ in images)))
    rows = []
    for img, box, at in images:
        sheet.paste(img, (at, 0))
        rows.append("\t[Rect2(%d, 0, %d, %d), Vector2(%d, %d)]," % (
            at * SCALE, img.width * SCALE, img.height * SCALE, box[0] * SCALE, box[1] * SCALE))
    sheet.resize((sheet.width * SCALE, sheet.height * SCALE), Image.NEAREST).save(OUT)
    print("const LOGO_SIZE := Vector2(%d, %d)" % (grid.shape[1] * SCALE, grid.shape[0] * SCALE))
    print("const LOGO_PARTS := [  # card, Q, U, E, E, N, S\n%s\n]" % "\n".join(rows))
    if "--preview" in sys.argv:
        bg = Image.new("RGBA", (grid.shape[1] + 70, grid.shape[0] * 2 + 30), (120, 40, 50, 255))
        for i, (img, box, _) in enumerate(images[1:] + images[:1]):
            bg.alpha_composite(img, (box[0] + 5, box[1] + 5))
            bg.alpha_composite(img, (box[0] + 5 + i * 9, box[1] + grid.shape[0] + 20))
        bg.resize((bg.width * 4, bg.height * 4), Image.NEAREST).save(sys.argv[sys.argv.index("--preview") + 1])


if __name__ == "__main__":
    main()
