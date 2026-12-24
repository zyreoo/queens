# Card art: the Pixel Classic deck

The deck follows the owner's chosen style, **Pixel Classic**
(`docs/STYLE-PIXEL-CLASSIC.md`, reference `docs/concept/pixel-classic-table.png`):
a classic playing-card deck drawn as crisp pixel art. Motion and feel still
come from `docs/BALATRO-BRIEF.md`; this file only covers how the cards look and
how they are made.

![deck](img/deck_contact_sheet.png)

## How it is made

The art comes from **Canva** (generate-image, with
`docs/concept/pixel-classic-table.png` as the style reference). The raw
generations are kept untouched in `assets/raw/cards/` (ignored by Godot):

| File | What | Canva media |
|---|---|---|
| `courts_hearts.png`, `courts_diamonds.png`, `courts_clubs.png`, `courts_spades.png` | J, Q, K panels of one suit, side by side | MAHeV2jX6TM, MAHeVzxSEPc, MAHeV_J33AM, MAHeVwOh2pY |
| `aces.png` | 2x2 grid: hearts, diamonds / clubs, spades | MAHeWK3yHlg |
| `back.png` | the card back (**not generated yet**, see below) | |

These are the 200 px generate-image results, not full-size exports. The
create-design/export route was blocked by credits, and the art grid is only
80x120, so 200 px is enough source. `tools/gen_deck.py` only cleans up and
assembles; it draws no art of its own:

```bash
python3 tools/gen_deck.py --sheet docs/img/deck_contact_sheet.png
```

1. **Cut:** each sheet is split into panels at the gutters, which are columns
   that match the sheet's corner colour; Canva made both black and cream sheets.
2. **Courts:** the script keeps the top half of each panel, above its divider,
   and trims the panel's own frame. It snaps the panel paper (cream or peach)
   to the stock colour. It area-averages that half to 52x53 art px and snaps
   it to the palette. The half is then pasted again rotated 180 deg below a
   1 px divider, so every figure is a true mirror. The AI's own lower halves
   were not.
3. **Aces:** the script crops each Canva pip tight around its ink, shrinks it
   to about 40x46 and snaps it to the palette. It keeps the inner ornament
   (the spade's tree) and makes the tile around the pip transparent.
4. **Pips:** the 11 px pips of 2..10 and the 7 px corner pips come from the
   same ace pip. The script builds the ink mask with holes filled, shrinks it
   by coverage, averages it with its mirror image and thresholds it. The two
   spades are the exception: shrinking rounds off the point and leaves a club,
   so `SPADE_SMALL` and `SPADE_MED` are drawn by hand at the same sizes.
5. **Card body and index** come from code: cream stock, ink edge, rounded
   corners, and the serif rank glyphs (`GLYPHS`, typography) over the derived
   corner pip.

It writes `good_cards/<Suit> <rank>.png` (the names `scripts/card.gd` loads)
and, when `assets/raw/cards/back.png` exists, `assets/card_back-export.png` /
`assets/card_back.png`. Run `Godot --headless --path . --import` afterwards.

**Open item:** the Canva tools were disabled by the team admin before the
back could be generated, so the back sprite is still the earlier procedural
one. To finish it, generate the back with Canva, save it as
`assets/raw/cards/back.png` and run the script again.

## Rules

| Rule | Value |
|---|---|
| Grid | 80x120 art px per card, upscaled x2 nearest to **160x240** |
| Anti-aliasing | none. The script fails if any pixel has partial alpha or a colour outside the palette |
| Quantising | area average (BOX) to the grid, then nearest palette colour by weighted RGB distance, no dithering |
| Stock | cream `#F3EAD3`, 1 art-px ink edge, 4 px rounded alpha corners, 1 px `#DFD2B0` inner bottom/right line |
| Shadow | not in the sprite: `card.gd` draws a hard black shadow down-right, 4 px at rest, up to 12 px when lifted |
| Index | serif glyphs 11 art px tall over the corner pip, top-left; rotated 180 deg bottom-right |
| 2 to 10 | traditional layouts (`LAYOUTS`), lower pips upside down |
| Courts | ink frame (13,5)-(66,113); Queens get an extra gold line inside it (a gold double frame) |

Palette: cream `#F3EAD3`, stock shade `#DFD2B0`, ink `#161314`, red `#C41E2A`,
dark red `#8E1022`, gold `#D9A441`, dark gold `#9C6B1E`, blue `#2E4FA3`,
navy `#1C2A5A`, skin `#F7DBBC`, skin shade `#DEB08A`, grey `#9A9AA6`.

## In the card scene

- `card_tilt.gdshader` (tilt, specular, edge glow) is unchanged and reads well
  on cream.
- Foil on J/Q/K is set to intensity **0.1** (was 0.2): at 0.2 the rainbow
  bands washed the red/gold/blue costumes on the cream stock.
- The court edge-glow accents use the deck palette: J blue, Q gold, K crimson
  (were cyan / magenta / neon red).

Before (flat Balatro-style deck) and after, in `card_lab.tscn` at 1920x1080, and on the table background (`table_lab.tscn`):

![before](img/card_lab_deck_before.png)
![after](img/card_lab_deck.png)
![table](img/table_lab_deck.png)

## Changing the art

- Regenerate a sheet in Canva with the same layout (panels on a plain
  background), replace the file in `assets/raw/cards/`, and run the script.
- New colours must be added to `PALETTE`, or the check fails.
