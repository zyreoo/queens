#!/usr/bin/env python3
"""Draft Steam capsule and library images from the game's own art.

    python3 tools/make_capsules.py                         # the logo the menu uses now
    python3 tools/make_capsules.py --card-logo FILE.png    # the "card in the word" logo sheet
    python3 tools/make_capsules.py --out DIR

Writes one file per image Steam asks for, at the exact size (docs/store/ASSETS.md
has the list and Valve's rules). Only the title is written on them, and the library
hero has no text at all: even the card index letters are painted out there.
Requires Pillow. Nothing here is downloaded or generated: marble, cards, crown and
logo are the files the game ships.
"""
import argparse
import os
from PIL import Image, ImageDraw, ImageFilter

INK = (10, 8, 14)
CREAM = (243, 234, 211)
# Part of the logo sheet -> its place in the logo, bottom to top. Copied from
# LOGO_PARTS in scripts/screens/menu_screen.gd of the branch with that logo; the
# card (first there) is drawn last here, over the letters.
CARD_LOGO_SIZE = (596, 178)
CARD_LOGO_PARTS = [
    ((142, 0, 108, 144), (0, 30)), ((252, 0, 94, 138), (82, 26)), ((348, 0, 88, 138), (170, 22)),
    ((438, 0, 92, 134), (334, 24)), ((532, 0, 100, 140), (414, 26)), ((634, 0, 94, 144), (502, 30)),
    ((0, 0, 140, 176), (226, 0)),
]
QUEENS = ["Clubs 12", "Diamonds 12", "Spades 12", "Hearts 12"]


def load_logo(card_sheet):
    if not card_sheet:
        logo = Image.open("assets/ui/logo_queens.png").convert("RGBA")
    else:
        sheet = Image.open(card_sheet).convert("RGBA")
        logo = Image.new("RGBA", CARD_LOGO_SIZE)
        for (x, y, w, h), place in CARD_LOGO_PARTS:
            logo.alpha_composite(sheet.crop((x, y, x + w, y + h)), place)
    return logo.crop(logo.getbbox())


def fit_logo(logo, width, height):
    """Largest size inside width x height. Enlarged in whole steps first and then
    reduced, so that every art pixel keeps an even, sharp edge at any size."""
    scale = min(width / logo.width, height / logo.height)
    big = logo.resize((logo.width * 8, logo.height * 8), Image.NEAREST)
    return big.resize((round(logo.width * scale), round(logo.height * scale)), Image.LANCZOS)


def marble(size, tile_px, dark=1.0, offset=(0, 0), grain=3):
    """The table's marble, tiled, in chunky pixels, darker toward the edges."""
    w, h = size
    tile = Image.open("assets/backgrounds/marble_table.png").convert("RGB").resize((tile_px, tile_px), Image.LANCZOS)
    img = Image.new("RGB", size)
    for x in range(-(offset[0] % tile_px), w, tile_px):
        for y in range(-(offset[1] % tile_px), h, tile_px):
            img.paste(tile, (x, y))
    img = img.resize((max(1, w // grain), max(1, h // grain)), Image.BOX).resize(size, Image.NEAREST)
    mask = Image.new("L", (64, 64), 0)
    d = ImageDraw.Draw(mask)
    d.ellipse((-6, -6, 70, 70), fill=255)
    mask = mask.filter(ImageFilter.GaussianBlur(12)).resize(size, Image.BICUBIC)
    bright = img.point(lambda v: int(v * dark))
    return Image.composite(bright, img.point(lambda v: int(v * dark * 0.35)), mask)


def card(name, height, angle, index=True):
    """A card at `height` px, turned, with the game's hard shadow under it."""
    art = Image.open("assets/card_back.png" if name == "back" else f"good_cards/{name}.png").convert("RGBA")
    if not index and name != "back":  # paint out the corner letters, left of the frame
        d = ImageDraw.Draw(art)
        paper = art.getpixel((12, 120))
        d.rectangle((4, 6, 24, 54), fill=paper)
        d.rectangle((art.width - 25, art.height - 55, art.width - 5, art.height - 7), fill=paper)
    big = art.resize((art.width * 4, art.height * 4), Image.NEAREST)
    big = big.rotate(angle, Image.BICUBIC, expand=True)
    scale = height / (art.height * 4)
    img = big.resize((max(1, round(big.width * scale)), max(1, round(big.height * scale))), Image.LANCZOS)
    drop = max(2, height // 40)
    out = Image.new("RGBA", (img.width + drop, img.height + drop))
    shadow = Image.new("RGBA", img.size, INK + (0,))
    shadow.putalpha(img.getchannel("A").point(lambda a: a * 150 // 255))
    out.alpha_composite(shadow, (drop, drop))
    out.alpha_composite(img)
    return out


def fan(canvas, names, centre, height, spread, step, index=True):
    """Cards side by side, turned around a point below them. `centre` is the middle
    card's centre."""
    n = len(names)
    for i, name in enumerate(names):
        t = i - (n - 1) / 2
        c = card(name, height, -t * spread, index)
        x = centre[0] + t * step
        y = centre[1] + abs(t) ** 1.7 * height * 0.045 * (spread / 9)
        paste(canvas, c, (round(x - c.width / 2), round(y - c.height / 2)))


def paste(canvas, img, at):
    layer = Image.new("RGBA", canvas.size)
    layer.paste(img, at)
    canvas.paste(layer, (0, 0), layer)


def with_logo(canvas, logo, centre, box):
    """The logo over a soft dark patch, so that it reads on cards and marble."""
    img = fit_logo(logo, *box)
    x, y = round(centre[0] - img.width / 2), round(centre[1] - img.height / 2)
    glow = Image.new("L", canvas.size, 0)
    glow.paste(img.getchannel("A"), (x, y))
    grow = max(3, img.height // 14) | 1
    glow = glow.filter(ImageFilter.MaxFilter(min(grow, 31))).filter(ImageFilter.GaussianBlur(grow))
    canvas.paste(Image.new("RGB", canvas.size, INK), (0, 0), glow.point(lambda v: min(255, int(v * 0.9))))
    paste(canvas, img, (x, y))


def draw_all(logo, out):
    os.makedirs(out, exist_ok=True)

    def save(img, name, **kw):
        path = os.path.join(out, name)
        img.save(path, **kw)
        print(f"{name:34} {img.width}x{img.height}  {os.path.getsize(path) // 1024} KB")

    def wide(size, tile, height, step, fan_y, logo_y, box):
        w, h = size
        img = marble(size, tile, 1.05, (140, 60))
        fan(img, QUEENS, (w / 2, h * fan_y), height, 9, step)
        with_logo(img, logo, (w / 2, h * logo_y), box)
        return img

    header = wide((920, 430), 760, 330, 160, 0.40, 0.72, (800, 225))
    save(header, "header_capsule_920x430.png")
    save(header, "library_header_920x430.png")
    save(wide((1232, 706), 1024, 520, 235, 0.40, 0.74, (1080, 350)), "main_capsule_1232x706.png")

    small = marble((462, 174), 420, 1.0, (90, 30), 2)
    with_logo(small, logo, (231, 87), (448, 162))
    save(small, "small_capsule_462x174.png")

    tall = marble((748, 896), 900, 1.05, (200, 0))
    fan(tall, QUEENS, (380, 315), 430, 8, 118)
    with_logo(tall, logo, (374, 705), (690, 330))
    save(tall, "vertical_capsule_748x896.png")

    lib = marble((600, 900), 860, 1.05, (200, 0))
    fan(lib, QUEENS, (304, 320), 350, 8, 94)
    with_logo(lib, logo, (300, 700), (560, 300))
    save(lib, "library_capsule_600x900.png")

    # No text here. Steam lays the logo over the 860x380 middle: keep it calm.
    hero = marble((3840, 1240), 2048, 0.95, (300, 500), 4)
    fan(hero, ["back", "Spades 12", "back"], (620, 700), 820, 10, 330, index=False)
    fan(hero, ["back", "Hearts 12", "back"], (3220, 700), 820, 10, 330, index=False)
    save(hero, "library_hero_3840x1240.png")

    mark = fit_logo(logo, 1280, 720)
    sheet = Image.new("RGBA", (1280, mark.height))
    sheet.alpha_composite(mark, ((1280 - mark.width) // 2, 0))
    save(sheet, f"library_logo_1280x{mark.height}.png")

    save(marble((1438, 810), 1100, 0.42, (0, 200)), "page_background_1438x810.png")

    icon = Image.open("export_icons/icon_1024.png").convert("RGBA")
    save(icon.resize((512, 512), Image.LANCZOS), "shortcut_icon_512x512.png")
    flat = Image.new("RGB", icon.size, icon.getpixel((512, 40))[:3])
    flat.paste(icon, (0, 0), icon)
    save(flat.resize((184, 184), Image.LANCZOS), "app_icon_184x184.jpg", quality=95)


if __name__ == "__main__":
    os.chdir(os.path.join(os.path.dirname(os.path.abspath(__file__)), ".."))
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--card-logo", default="", help="assets/ui/logo_card_in_word.png")
    ap.add_argument("--out", default="docs/store/capsules")
    a = ap.parse_args()
    draw_all(load_logo(a.card_logo), a.out)
