# Queens art style: "Pixel Classic" (chosen by the owner, 21 Dec 2026)

Canonical reference: `docs/concept/pixel-classic-table.png` (2720x1530, a generated concept of the
table screen). Everything new must look like it belongs in that picture. The two `alt-*.png` files
are the rejected alternatives, kept only for contrast.

## What defines the style
- **Classic playing cards in pixel art.** Cream (#F3EAD3) card stock, crisp pixels, no anti-aliasing,
  hard black drop shadow. Traditional court figures (mirrored half-body Jack / Queen / King) in
  red, gold, blue and black, like a real deck, but pixelated. Large single pip for aces, clean pips
  for numbers, index corners top-left and rotated bottom-right.
- **Ornate card back.** Deep navy (#1C2A5A) with cream filigree scrollwork, an eight-point star
  medallion in the centre, a border of tiny spade/heart shapes, a thin cream frame.
- **Liquid-paint background.** Dark marbled swirl of crimson (#8E1022) and navy (#152040) with
  near-black veins, slowly moving. It is a shader (already in `shaders/table_background.gdshader`,
  lava-lamp style), re-tuned to this palette, not a static image.
- **Felt-green plaques with gold border.** Score / name plaques are dark green (#1F4B35) slabs
  with a 2 px gold (#D9A441) border and a hard shadow; pixel font (m6x11), cream text.
- **Chunky pixel buttons.** Red (#B5231F) and gold (#D9A441) slabs with darker lip and cream
  bevel highlight; text in m6x11, uppercase.
- **Mood.** Rich, slightly dark, casino-at-midnight; not neon, not pastel. Subtle CRT scanlines are
  fine (the CRT layer exists in `scripts/effects.gd`).

## Rules
- Pixel grid: cards are authored at 160x240 (2x of 80x120) and displayed with nearest filtering;
  UI slabs at native resolution, pixel-aligned.
- No gradients inside shapes except the background shader; no blurred shadows; no emoji.
- Keep the owner's brief `docs/BALATRO-BRIEF.md` for motion and feel; this file only decides the look.
- Do not copy Balatro's assets; the reference is our own generated concept.

## UI kit (theme/queens_theme.tres, built by tools/build_theme.gd)
- Slabs are painted pixel by pixel in `build_theme.gd` and used as 9-slice `StyleBoxTexture`s at
  2 screen px per art px: notched corners, 1 px ink outline, hard ink shadow down-right.
- **Buttons** (`theme_type_variation`): `ButtonGold` (ink text, primary), `ButtonRed`, `ButtonBlue`
  (court blue, secondary; `ButtonCyan` is a kept alias), `ButtonGreen` (done/ready), `ButtonGhost`
  (navy with gold ring). Face on a darker 2 px lip, 1 px cream bevel top/left; pressed drops the face
  onto the base. `UI.button(text, cb, size, "gold"|"red"|"blue"|"green"|"ghost")`.
- **Plaques**: `PanelContainer` default = felt #1F4B35 with a 2 art px gold #D9A441 frame. Variations
  `PanelPlaque`, `PanelGlow` (cream frame: ready/highlight), `PanelAlert` (red frame), `PanelNavy`,
  `PanelNavyHot` (list rows, hovered). `UI.panel(variant)`. Plaques whose frame animates at runtime
  use `UI.panel_style()` (StyleBoxFlat, 45-degree pixel corners, 4 px frame).
- **Fields**: LineEdit / OptionButton / CheckBox are dark navy insets with a gold focus ring
  (`*Dark` variations are kept as aliases).
- **Chips**: `UI.chip(text, color)` small pixel pills, ink text on light fills, cream on dark;
  recolour with `UI.set_chip_color()`.
- **Labels**: cream m6x11 with a 3 px ink shadow; `HeadingLabel` gold, `MutedLabel` muted 22 px.
- Colours: `COLOR_*` in `scripts/ui/ui.gd` (cream, gold, red, felt, navy, blue, green, ink + light/dark
  steps; semantic `COLOR_TEXT`, `COLOR_INFO`, `COLOR_ERROR`, `COLOR_OK`). No purple/teal/lime/pink.
- **Logo**: generated with Canva (generate-image, concept PNG as reference); the raw result is
  `assets/raw/ui/canva_logo_sheet_preview.png` (only the 200x200 preview was available: no export
  credits). `tools/clean_canva_logo.py` palette-snaps it, keys out the ground, despeckles, re-outlines
  and scales by 2 into `assets/ui/logo_queens.png` (wordmark) and `assets/ui/crown.png`, and writes the
  64x64 `assets/logo_mark.png` (the wordmark's crown). It prints `LOGO_CELLS`, which the menu uses to
  cut the wordmark so each part pops in and bobs; regenerate both together. `tools/gen_logo.py` is the
  hand-authored fallback (`assets/ui/logo_queens_procedural.png`).
- Slabs, chips and icons are still painted procedurally in `build_theme.gd`: the Canva slab sheet
  could not be generated (credit cooldown). `assets/raw/` has a `.gdignore`, so raw art is never imported.
