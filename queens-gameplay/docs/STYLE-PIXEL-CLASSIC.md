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
