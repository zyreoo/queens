# Card art: the Pixel Classic deck

The deck follows the owner's chosen style, **Pixel Classic**
(`docs/STYLE-PIXEL-CLASSIC.md`, reference `docs/concept/pixel-classic-table.png`):
a classic playing-card deck drawn as crisp pixel art. Motion and feel still
come from `docs/BALATRO-BRIEF.md`; this file only covers how the cards look and
how they are made.

![deck](img/deck_contact_sheet.png)

## How it is made

Everything comes from one script, with no hand-edited PNGs:

```bash
python3 tools/gen_deck.py --sheet docs/img/deck_contact_sheet.png
```

It writes `good_cards/<Suit> <rank>.png` (52 faces, the names `scripts/card.gd`
loads) and `assets/card_back-export.png` / `assets/card_back.png` (the back).
After regenerating, run `Godot --headless --path . --import` or the game shows
the old imports. The script no longer writes `assets/logo_mark.png`; the UI kit
owns the logo now.

## Rules

| Rule | Value |
|---|---|
| Grid | 80x120 art px per card, upscaled x2 nearest to **160x240**; one art px = 2x2 screen px |
| Anti-aliasing | none. The script checks every sprite and fails if any pixel has partial alpha or a colour outside the palette |
| Stock | cream `#F3EAD3`, 1 art-px ink edge `#161314`, 4 px rounded alpha corners, 1 px `#DFD2B0` line on the inner bottom/right (stiff stock) |
| Shadow | **not in the sprite**. `card.gd` draws a hard black (90%) copy of the card offset down-right, 4 px at rest, growing to 12 px when lifted |
| Suit inks | red `#C41E2A` (hearts, diamonds), near-black `#161314` (clubs, spades) |
| Index | hand-authored serif glyphs, 11 art px tall with 2 px stems (`GLYPHS`), over a 7x7 pip, top-left; the same block rotated 180 deg bottom-right |
| Aces | one big pip (31 to 39 art px), shaped from a formula sampled at pixel centres, with an engraved cream inline 2 px inside the edge; the ace of spades carries a cream "tree" ornament, the others a small cream jewel |
| 2 to 10 | traditional layouts (`LAYOUTS`): columns at x 26 / 40 / 54, rows from y 26 to 94; 11 px hand-authored pips; pips below the middle are upside down |
| Courts | thin ink frame (13,10)-(66,108). The **top half is drawn once and pasted rotated 180 deg** below a 1 px divider (mirrored half-body figure) |
| Court colours | costume primary/secondary per suit: hearts red/blue, diamonds gold/red, clubs blue/red, spades black/gold; gold trims, ermine collars on K and Q |
| Court faces | built from parts in `FACES`: hair colour, gaze direction, beard or hair style and a held item, all different per suit (e.g. K hearts moustache + sword, K clubs white full beard + orb, K spades long black beard + sword, K diamonds forked beard + axe) |
| Queens | the cards the game is named after: a **gold double frame**, a jewelled crown with pearls and red/blue gems (only Queens have it), rouge and lashes, and small gold crowns in the two free corners |
| Back | cream stock, navy `#1C2A5A` panel, thin cream frame, cream filigree in the four corners (one bitmap mirrored), a border of tiny spades and hearts, an eight-point star medallion |

Palette (all of it): cream `#F3EAD3`, stock shade `#DFD2B0`, ink `#161314`,
red `#C41E2A`, dark red `#8E1022`, gold `#D9A441`, dark gold `#9C6B1E`,
blue `#2E4FA3`, navy `#1C2A5A`, skin `#F7DBBC`, skin shade `#DEB08A`,
grey `#9A9AA6`.

## In the card scene

- `card_tilt.gdshader` (tilt, specular, edge glow) is unchanged and reads well
  on cream.
- Foil on J/Q/K is set to intensity **0.1** (was 0.2): at 0.2 the rainbow
  bands washed the red/gold/blue costumes on the cream stock.
- The court edge-glow accents use the deck palette: J blue, Q gold, K crimson
  (were cyan / magenta / neon red).

Before (flat Balatro-style deck) and after, in `card_lab.tscn` at 1920x1080:

![before](img/card_lab_deck_before.png)
![after](img/card_lab_deck.png)

## Changing the art

- Glyphs, small pips, the ace-of-spades tree and the back filigree are ASCII
  bitmaps at the top of `gen_deck.py` (`B` = filled).
- A court is `court_half()`: `draw_robe`, `draw_head`, `draw_headwear` and
  `draw_item` draw with Pillow's `ImageDraw`, which does not anti-alias. Add a
  new face by adding a `FACES` entry and, if needed, a new `item` branch.
- Keep to the palette. A new colour has to be added to `PALETTE`, or the check
  fails.
