#!/usr/bin/env python3
"""Turn the raw Canva marble exports into seamless background tiles.

assets/raw/backgrounds/marble_<preset>_canva.png (2048x2048, Canva generate-image
with docs/concept/pixel-classic-table.png as reference, exported via a design)
-> assets/backgrounds/marble_<preset>.png (1024x1024, wraps seamlessly).

Seamless: blend the image with a copy rolled by half its size; the blend weight
is 1 in the middle and falls to 0 at the borders (smoothstep), so every border
pixel comes from the rolled copy's interior, which is continuous across the wrap.
Usage: python3 tools/make_bg_tiles.py   (from queens-gameplay/)
"""
import glob
import os

import numpy as np
from PIL import Image

RAW = "assets/raw/backgrounds"
OUT = "assets/backgrounds"
SIZE = 1024
BORDER = 0.28  # share of the half-size over which the blend falls off


def seamless(a: np.ndarray) -> np.ndarray:
    h, w, _ = a.shape
    rolled = np.roll(a, (h // 2, w // 2), axis=(0, 1))

    def ramp(n: int) -> np.ndarray:
        x = np.arange(n) + 0.5
        d = np.minimum(x, n - x) / (n / 2)          # 0 at edge, 1 at centre
        t = np.clip(d / BORDER, 0.0, 1.0)
        return t * t * (3 - 2 * t)

    wgt = np.outer(ramp(h), ramp(w))[..., None]
    return a * wgt + rolled * (1 - wgt)


def seam_error(a: np.ndarray) -> float:
    return float(np.abs(a[:, 0] - a[:, -1]).mean() + np.abs(a[0] - a[-1]).mean()) / 2


def main() -> None:
    os.makedirs(OUT, exist_ok=True)
    for path in sorted(glob.glob(f"{RAW}/marble_*_canva.png")):
        name = os.path.basename(path).replace("_canva", "")
        a = np.asarray(Image.open(path).convert("RGB").resize((SIZE, SIZE), Image.LANCZOS), dtype=np.float32)
        b = seamless(a)
        Image.fromarray(np.clip(b + 0.5, 0, 255).astype(np.uint8)).save(f"{OUT}/{name}", optimize=True)
        print(f"{name}: seam {seam_error(a):.1f} -> {seam_error(b):.1f}")


if __name__ == "__main__":
    main()
