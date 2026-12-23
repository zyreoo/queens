#!/usr/bin/env python3
"""Pixel-clean the hi-res Canva logo into game sprites (Pixel Classic).

Source: assets/raw/ui/logo_canva_hires.jpg, a full-resolution Canva export
(7104x3584): cream QUEENS wordmark with a gold bevel, a gold crown on top and a
red heart below, on a flat navy ground. The AI pixel art sits on a loose grid
of roughly PITCH source px per art px, so the script:

  1. classifies every source px into a semantic colour (ink, ground, cream,
     gold, ...) by its nearest sampled source centroid,
  2. downsamples to the art grid by majority vote per PITCH x PITCH cell
     (grid phase picked to maximise agreement),
  3. maps each class to its Pixel Classic palette colour and keys out the navy,
  4. removes lone stray pixels (and red specks off the heart), redraws a closed 1 px ink outline,
  5. trims and scales by 2 with nearest filtering.

Run from queens-gameplay/:  python3 tools/clean_canva_logo.py [--preview out.png]
Writes assets/ui/logo_queens.png (wordmark, 2x), assets/ui/crown.png (the crown,
2x) and the 64x64 assets/logo_mark.png (crown at 1x), and prints LOGO_CELLS for
scripts/screens/menu_screen.gd.
"""
import sys
import numpy as np
from PIL import Image

SRC = "assets/raw/ui/logo_canva_hires.jpg"
PITCH = 32          # source px per art px (the export's loose pixel grid)
SCALE = 2           # art px -> PNG px

CLEAR = (0, 0, 0, 0)
INK = (10, 8, 14)
# (sampled source centroid, Pixel Classic output colour or None = keyed out)
CLASSES = [
    ((1, 4, 6), INK),                    # ink outline
    ((3, 28, 57), None),                 # navy ground
    ((242, 232, 212), (243, 234, 211)),  # cream letters
    ((226, 204, 162), (214, 199, 165)),  # cream shade
    ((213, 156, 43), (217, 164, 65)),    # gold
    ((240, 196, 100), (242, 201, 107)),  # gold light
    ((168, 118, 36), (140, 94, 26)),     # gold dark / bevel shade
    ((158, 27, 26), (181, 35, 31)),      # red
    ((215, 70, 55), (224, 72, 58)),      # red light
    ((80, 18, 20), (110, 18, 16)),       # red dark
]
INK_I = 0
GROUND_I = 1
GOLD_DARK_I = 6
RED_I = (7, 8, 9)


def classify(rgb):
    cents = np.array([c for c, _ in CLASSES], float)
    out = np.empty(rgb.shape[:2], np.int8)
    for y0 in range(0, rgb.shape[0], 256):          # in bands: keeps memory low
        band = rgb[y0:y0 + 256]
        d = ((band[:, :, None, :] - cents[None, None]) ** 2).sum(-1)
        out[y0:y0 + 256] = d.argmin(-1)
    return out


def downsample(q, p):
    """Majority class per p x p cell, at the grid phase that agrees best."""
    h, w = q.shape
    best = None
    for oy in range(0, p, p // 4):
        for ox in range(0, p, p // 4):
            sub = q[oy:oy + (h - oy) // p * p, ox:ox + (w - ox) // p * p]
            sh, sw = sub.shape
            c = sub.reshape(sh // p, p, sw // p, p).transpose(0, 2, 1, 3).reshape(sh // p, sw // p, -1)
            cnt = np.stack([(c == k).sum(-1) for k in range(len(CLASSES))], -1)
            score = cnt.max(-1).sum()
            if best is None or score > best[0]:
                best = (score, cnt.argmax(-1))
    return best[1]


def despeckle(g):
    """A non-ink art px with no same-class 8-neighbour takes its neighbours' majority."""
    h, w = g.shape
    out = g.copy()
    for y in range(h):
        for x in range(w):
            k = g[y, x]
            if k == INK_I:
                continue
            nb = [int(g[yy, xx]) for yy in range(max(0, y - 1), min(h, y + 2))
                  for xx in range(max(0, x - 1), min(w, x + 2)) if (yy, xx) != (y, x)]
            if k not in nb:
                out[y, x] = max(set(nb), key=nb.count)
    return out


def drop_red_specks(g, min_cells=6):
    """Red only belongs to the heart: small red blobs elsewhere are JPEG fringe
    between ink and gold, so they become gold dark."""
    from scipy import ndimage
    red = np.isin(g, RED_I)
    lab, n = ndimage.label(red, structure=np.ones((3, 3)))
    sizes = ndimage.sum(red, lab, range(1, n + 1))
    for i, sz in enumerate(sizes, 1):
        if sz < min_cells:
            g[lab == i] = GOLD_DARK_I
    return g


def fill_specks(g, max_cells=4):
    """Tiny enclosed ground holes (JPEG noise in the letter counters) become ink;
    real openings (Q, U, the E arms) are far larger."""
    from scipy import ndimage
    lab, n = ndimage.label(g == GROUND_I)
    edge = set(lab[0]) | set(lab[-1]) | set(lab[:, 0]) | set(lab[:, -1])
    sizes = ndimage.sum(g == GROUND_I, lab, range(1, n + 1))
    for i, sz in enumerate(sizes, 1):
        if i not in edge and sz <= max_cells:
            g[lab == i] = INK_I
    return g


def grow(mask, r):
    out = np.zeros_like(mask)
    for dy in range(-r, r + 1):
        for dx in range(-r, r + 1):
            out |= np.roll(np.roll(mask, dy, 0), dx, 1)
    return out


def to_image(g):
    """Class grid -> RGBA: ground keyed out, a closed 1 px ink ring round every
    colour px, and source ink kept where it hugs the art (outlines run ~1.5 px)."""
    g = np.pad(g, 3, constant_values=GROUND_I)
    h, w = g.shape
    g = fill_specks(g)
    colour = (g != GROUND_I) & (g != INK_I)
    ink = grow(colour, 1) | ((g == INK_I) & grow(colour, 2))
    img = Image.new("RGBA", (w, h), CLEAR)
    px = img.load()
    for y in range(h):
        for x in range(w):
            if colour[y, x]:
                px[x, y] = CLASSES[g[y, x]][1] + (255,)
            elif ink[y, x]:
                px[x, y] = INK + (255,)
    return img


def trim(img):
    box = img.getbbox()
    return img.crop(box) if box else img


def up(img, k=SCALE):
    return img.resize((img.width * k, img.height * k), Image.NEAREST)


def cells(word):
    """Cut the cleaned wordmark (PNG px) into crown, six letters and heart.

    The crown ends 2 px above the first cream (letter) row under it; the heart
    is the colour blob at the bottom of the art. Letters are split at the columns with the fewest
    colour pixels near each sixth of the letter band. Q and S stand taller than
    the crown's base and the heart's top, so their cells run the full height;
    U E E N run between crown and heart, and the crown and heart cells span
    U..N. All edges stay on the 2 px art grid.
    """
    from scipy import ndimage
    w, h = word.size
    a = np.asarray(word)
    solid = (a[:, :, 3] > 0) & (a[:, :, :3].astype(int).sum(-1) > 100)
    lab, _ = ndimage.label(solid, structure=np.ones((3, 3)))
    cream = solid & (a[:, :, 0] > 200) & (a[:, :, 2] > 150)        # letter faces only
    top_lab = lab[np.where(solid.any(1))[0][0]].max()
    cx = np.where((lab == top_lab).any(0))[0]
    first_cream = int(np.where(cream[:, cx.min():cx.max() + 1].any(1))[0].min())
    # Crown colour: the top blob plus its jewelled band (an ink line splits
    # them), i.e. every non-cream colour px above the letters in its columns.
    crown_px = solid[:first_cream, cx.min():cx.max() + 1] & ~cream[:first_cream, cx.min():cx.max() + 1]
    crown_bot = int(np.where(crown_px.any(1))[0].max()) + 1 + 2     # + its ink row
    bottom_row = np.where(solid.any(1))[0][-1]
    heart_lab = lab[bottom_row].max()
    heart_top = int(np.where((lab == heart_lab).any(1))[0].min()) - 2
    crown_bot += crown_bot % 2
    heart_top -= heart_top % 2
    pad = np.array([-4, 4])                  # ink outline: up to 2 art px
    crown_cols = np.array([cx.min(), cx.max()]) + pad
    hx = np.where((lab == heart_lab).any(0))[0]
    heart_cols = np.array([hx.min(), hx.max()]) + pad

    prof = solid[crown_bot:heart_top].sum(0)
    nz = np.where(prof > 0)[0]
    left, right = int(nz.min()), int(nz.max()) + 1
    step = (right - left) / 6.0
    seams = [0]
    for i in range(1, 6):
        c = int(left + step * i)
        win = range(c - int(step * 0.3), c + int(step * 0.3))
        s = min(win, key=lambda x: (prof[x], abs(x - c)))
        seams.append(s - s % 2)
    seams.append(w)
    def bracket(xs):
        """Letter columns [i0, i1) whose seams enclose the columns xs."""
        i0 = max(i for i in range(6) if seams[i] <= xs.min())
        i1 = min(i for i in range(1, 7) if seams[i] > xs.max())
        return i0, i1

    c0, c1 = bracket(crown_cols)
    h0, h1 = bracket(heart_cols)
    out = [(seams[c0], 0, seams[c1] - seams[c0], crown_bot)]
    for i, (a0, b0) in enumerate(zip(seams, seams[1:])):
        y0 = crown_bot if c0 <= i < c1 else 0
        y1 = heart_top if h0 <= i < h1 else h
        out.append((a0, y0, b0 - a0, y1 - y0))
    out.append((seams[h0], heart_top, seams[h1] - seams[h0], h - heart_top))
    return out


def crown_from_source(src, grid_crown_width, max_w=60):
    """The crown alone, downsampled from the source so it fits max_w art px."""
    q = classify(src)
    h, w = q.shape
    mid = q[:, w // 3: 2 * w // 3]
    cream_rows = np.where((mid == 2).sum(1) > PITCH * 2)[0]
    top = q[:int(cream_rows.min()) - PITCH // 2]
    p = int(np.ceil(PITCH * grid_crown_width / float(max_w - 2)))
    g = drop_red_specks(despeckle(downsample(top, p)))
    return trim(to_image(g))


def main():
    src = np.asarray(Image.open(SRC).convert("RGB")).astype(np.float32)
    grid = drop_red_specks(despeckle(downsample(classify(src), PITCH)))
    word = up(trim(to_image(grid)))
    word.save("assets/ui/logo_queens.png")
    cs = cells(word)
    c0 = cs[0]
    crown = word.crop((c0[0], c0[1], c0[0] + c0[2], c0[1] + c0[3]))
    crown = crown.crop(crown.getbbox())
    crown.save("assets/ui/crown.png")
    print("assets/ui/logo_queens.png %dx%d, assets/ui/crown.png %dx%d" % (word.size + crown.size))
    print("LOGO_CELLS (crown, Q, U, E, E, N, S, heart):")
    print("[" + ", ".join("Rect2(%d, %d, %d, %d)" % c for c in cs) + "]")
    # 64x64 logo mark: the crown resampled from the source at a coarser pitch so
    # it is at most 60 art px wide (halving the 2x art would drop its details).
    mark_art = crown_from_source(src, grid_crown_width=crown.width // 2)
    mark = Image.new("RGBA", (64, 64), CLEAR)
    mark.alpha_composite(mark_art, ((64 - mark_art.width) // 2, (64 - mark_art.height) // 2))
    mark.save("assets/logo_mark.png")
    if "--preview" in sys.argv:
        p = sys.argv[sys.argv.index("--preview") + 1]
        bg = Image.new("RGBA", (word.width * 2 + 40, word.height * 2 + 40), (28, 42, 90, 255))
        bg.alpha_composite(up(word, 2), (20, 20))
        bg.save(p)


if __name__ == "__main__":
    main()
