#!/usr/bin/env python3
"""Cut the "letters on cards" logo into one sprite per card (Pixel Classic).

Source: assets/raw/ui/logo_cards_canva.jpg, a Canva export on flat green: six
tilted playing cards that spell QUEENS, with a gold crown on the first.

The green is keyed out, the art goes to a PITCH px grid by majority vote and
every class gets its palette colour. The cards are tilted and touch, so
rectangles would carry slices of the neighbours: each art px belongs to the card
whose paper is nearest, and cards share the ink between them.

Run from queens-gameplay/:  python3 tools/cut_canva_logo_cards.py [--preview out.png]
Writes assets/ui/logo_cards.png (the parts side by side, 2 px per art px) and
prints LOGO_SIZE and LOGO_PARTS for scripts/screens/menu_screen.gd.
"""
import sys
import numpy as np
from PIL import Image
from scipy import ndimage

SRC = "assets/raw/ui/logo_cards_canva.jpg"
OUT = "assets/ui/logo_cards.png"
PITCH = 10
SCALE = 2
SHARED_INK = 2      # art px of outline that both neighbours keep

# (source colour, output colour); the first is ink
CLASSES = [
    ((6, 16, 48), (10, 8, 14)),
    ((0, 36, 96), (28, 42, 110)),        # navy letters
    ((10, 92, 175), (58, 98, 190)),      # their light edge
    ((205, 12, 28), (196, 38, 34)),      # red letters
    ((250, 45, 38), (232, 84, 66)),
    ((150, 18, 30), (140, 22, 26)),
    ((250, 250, 240), (252, 246, 230)),  # card border
    ((243, 237, 206), (243, 234, 211)),  # card face
    ((225, 190, 150), (214, 199, 165)),  # face shade
    ((250, 205, 60), (242, 201, 107)),   # crown
    ((235, 150, 25), (217, 164, 65)),
    ((165, 95, 20), (140, 94, 26)),
]
INK, PAPER, GOLD, CLEAR = 0, (6, 7, 8), (9, 10, 11), -1


def to_grid(rgb):
    """Class of every art px, CLEAR where the source is green."""
    h, w = (n // PITCH * PITCH for n in rgb.shape[:2])
    rgb = rgb[:h, :w].astype(int)
    r, g, b = rgb[..., 0], rgb[..., 1], rgb[..., 2]
    green = (g - r > 45) & (g - b > 15)
    cents = np.array([c for c, _ in CLASSES])
    cls = np.stack([((rgb - c) ** 2).sum(-1) for c in cents], -1).argmin(-1)
    cls[green] = len(CLASSES)
    cells = cls.reshape(h // PITCH, PITCH, w // PITCH, PITCH).transpose(0, 2, 1, 3).reshape(h // PITCH, w // PITCH, -1)
    grid = np.stack([(cells == k).sum(-1) for k in range(len(CLASSES) + 1)], -1).argmax(-1)
    grid[grid == len(CLASSES)] = CLEAR
    lab, n = ndimage.label(grid != CLEAR, np.ones((3, 3)))
    sizes = ndimage.sum(grid != CLEAR, lab, range(1, n + 1))
    grid[lab != 1 + int(np.argmax(sizes))] = CLEAR      # specks off the art
    return despeckle(grid)


def despeckle(g):
    """A lone px takes the colour most of its neighbours have."""
    out = g.copy()
    for y in range(1, g.shape[0] - 1):
        for x in range(1, g.shape[1] - 1):
            nb = np.delete(g[y - 1:y + 2, x - 1:x + 2].ravel(), 4).tolist()
            if g[y, x] not in (INK, CLEAR) and g[y, x] not in nb:
                out[y, x] = max(set(nb), key=nb.count)
    return out


def split(grid):
    """Masks of the crown and the six cards, left to right. Cleans the faces."""
    lab, n = ndimage.label(np.isin(grid, PAPER))
    sizes = ndimage.sum(lab > 0, lab, range(1, n + 1))
    faces = sorted((1 + int(i) for i in np.argsort(-sizes)[:6]),
                   key=lambda i: np.where(lab == i)[1].mean())
    gold, m = ndimage.label(np.isin(grid, GOLD), np.ones((3, 3)))
    face_top = min(np.where(lab == i)[0].min() for i in faces)
    crown = np.zeros(grid.shape, bool)
    for i in range(1, m + 1):
        if np.where(gold == i)[0].min() < face_top and (gold == i).sum() > 8:
            crown |= gold == i
    for i in range(1, n + 1):       # its cream highlights
        if (lab == i).sum() < 40 and (ndimage.binary_dilation(lab == i) & crown).sum() > 3:
            crown |= lab == i
    # Cards first: every px to the nearest face, the crown px and its ink apart.
    d = np.stack([ndimage.distance_transform_edt(lab != i) for i in faces])
    owner = d.argmin(0)
    # The white border is one piece per card: all of it goes with its card.
    for i in range(1, n + 1):
        if i not in faces:
            owner[lab == i] = np.bincount(owner[lab == i]).argmax()
    # JPEG noise on the faces.
    for i in faces:
        grid[(lab == i) & (grid == PAPER[0])] = PAPER[1]
    near_crown = ndimage.distance_transform_edt(~crown)
    solid = grid != CLEAR
    ink = grid == INK
    parts = [crown | (ink & (near_crown <= 2.3))]
    for i in range(6):
        mine = solid & (owner == i) & ~crown
        colour = mine & ~ink
        shared = ink & (ndimage.distance_transform_edt(~colour) <= SHARED_INK)
        piece, _ = ndimage.label((mine | shared) & ~crown)
        parts.append(piece == np.bincount(piece[lab == faces[i]]).argmax())
    # Ink that only outlines the crown must not stay behind on the card.
    card = ndimage.binary_dilation(parts[1] & ~ink, iterations=2)
    parts[1] &= ~(ink & (near_crown <= 2.3) & ~card)
    return parts


def render(grid, mask):
    out = np.zeros(grid.shape + (4,), np.uint8)
    for k, (_, rgb) in enumerate(CLASSES):
        out[mask & (grid == k)] = rgb + (255,)
    return Image.fromarray(out)


def main():
    grid = to_grid(np.asarray(Image.open(SRC).convert("RGB")))
    ys, xs = np.where(grid != CLEAR)
    grid = grid[ys.min():ys.max() + 1, xs.min():xs.max() + 1]
    images, x = [], 0
    for mask in split(grid):
        img = render(grid, mask)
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
    print("const LOGO_PARTS := [  # crown, Q, U, E, E, N, S\n%s\n]" % "\n".join(rows))
    if "--preview" in sys.argv:
        bg = Image.new("RGBA", (grid.shape[1] + 60, grid.shape[0] * 2 + 40), (40, 60, 120, 255))
        for i, (img, box, _) in enumerate(images[1:] + images[:1]):
            bg.alpha_composite(img, (box[0] + 5, box[1] + 5))
            bg.alpha_composite(img, (box[0] + 5 + (i % 6) * 8, box[1] + grid.shape[0] + 25))
        bg.resize((bg.width * 4, bg.height * 4), Image.NEAREST).save(sys.argv[sys.argv.index("--preview") + 1])


if __name__ == "__main__":
    main()
