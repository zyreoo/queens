# Card art study: how Balatro draws a playing card

Observations in words only, gathered from modding docs, community
measurements and play; no Balatro asset is copied or embedded. The Queens
deck (`tools/gen_deck.py`) borrows the *approach*, in the semantic palette of the
owner's canonical `docs/BALATRO-BRIEF.md` (section 1.3).

## Resolution and sheet layout

- One card is a **71x95 px** cell at 1x (142x190 at 2x). The game ships both
  a `1x` and a `2x` texture folder and swaps them with the "pixel art
  smoothing" option; everything is scaled with nearest-neighbour afterwards.
- Inside the cell there is a 1 px transparent pad, so the visible card body
  is 69x93. The dark outline sits inside that body, not in the padding.
- The deck sheet is 13 columns x 4 rows, ranks 2..10 then J, Q, K, A, rows
  Hearts, Clubs, Diamonds, Spades. Backs, enhancements, jokers and tarots all
  use the same 71x95 cell, which is why everything on the table lines up.

## Outline, corners, paper

- A thick, dark outline (reads as 1 art pixel at 1x, 2 px at 2x) with small
  rounded corners; the corner is cut out with alpha, never anti-aliased.
- The face is **not** pure white: a slightly warm off-white, with a 1 px
  lighter line along the top/left inner edge and a 1 px darker line on the
  bottom/right, so the card reads as stiff stock with a bevel. Combined with
  the runtime tilt/skew this is what makes cards look like physical objects.

## Colour

- Suits are flat fills, one tone per suit, no gradients. The red suits are
  two warm tones (a pinkish red for Hearts and an orange-red for Diamonds in
  the default sheet; the high-contrast sheet pushes Diamonds to yellow-orange
  and Clubs to blue). "Black" suits are never pure black: they are a
  blue-tinted slate for Spades and a dark teal for Clubs.
- The default back is one saturated colour with a simple motif (the Red Deck
  has a painted "8") inside the same dark outline.

## Rank glyphs

- The pixel font **m6x11** (Daniel Linssen) is used across the whole game,
  and the rank marks on the sheet are baked pixel art at the same cell grid.
- Rank sits in the top-left corner stacked over a small pip; the same block
  is rotated 180 degrees into the bottom-right. The corner rank is
  deliberately large relative to the card (about a quarter of the card
  width), because in a fanned hand only the top-left corner is visible.

## Pips and courts

- Number cards use the traditional multi-pip layout at small pip size.
- Aces have one big centre pip. Face cards are a stylised bust in a framed
  panel with the suit pip overlaid in the suit colour; portrait sets can be
  swapped in the options menu, which is only possible because the frame,
  corners and pip are drawn separately from the portrait.
- Sheen, holographic and foil effects are shaders over the plain sprite,
  not baked into the art.

## What Queens takes from this

| Balatro | Queens (`tools/gen_deck.py`) |
|---|---|
| 71x95 cell, nearest scaling | 80x120 art px (the game's 2:3 card box), drawn at 2x = 160x240, nearest |
| 1 px pad + dark outline + rounded alpha corners | 2 px `ink` outline, 5 px rounded alpha corners |
| off-white stock with 1 px bevel | `#F3EFE4` paper, pure-white top/left highlight, `#D9D2C0` bottom/right shade |
| one flat tone per suit, tinted blacks | brief palette: one red (`#FE5F55`) and one deep slate (`#1E2B2D`); every glyph and pip has a hard 1 art-px drop shadow in a darker paper shade, no blur |
| big m6x11 rank over small pip, mirrored | same, glyph at 2x cell with a 2-cell fake-bold stroke |
| multi-pip numbers | **one large centre pip**: Queens scores by rank, so the corner rank carries the value and the big pip keeps the suit readable at 60x90 |
| framed bust courts | 20x31 art-px bust on a flat coloured slab with a darker 2 px base (blue `#009DFF` Jack, purple `#8867A5` Queen = "special", green `#4BC292` King); gold `#F3B958` crown / tiara / collar, pink gems and lips on the Queen |
| coloured back with a motif | felt `#0F3A2E`, gold border, diagonal lattice, purple-and-gold crown slab; the same crown is `assets/logo_mark.png` |
