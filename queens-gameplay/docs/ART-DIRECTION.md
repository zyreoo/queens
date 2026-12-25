# Queens — Art Direction

**Canonical brief: `docs/BALATRO-BRIEF.md` (the owner's). Where this file and the brief differ, the brief wins.** This file maps it onto Queens.

Queens is a 2–4 player (2–16 in Custom games) memory card game (Cabo/Cambio family). The reference
feel is **Balatro**: a dark, saturated, tactile table where every card is a
physical object that sways, tilts, pops and glows, and where every state
change is over-communicated with motion. We borrow the *feel*, never the
assets: no Balatro sprites, fonts, shader code or colour hexes.

## 0. Vividness mandate (overrides anything quieter below)

The owner's brief: **colourful, alive, animated, award-level ("awwwards")
visual design.** Dark is the ground, not the mood. Every screen must look
like it is lit from inside.

- **Backgrounds are the show.** Each screen has its own full-screen animated
  background with at least three saturated hues in motion, not a flat dark
  wash: menu = electric purple → magenta → hot pink aurora with slow
  drifting blobs; lobby = teal → cyan → lime waves; table = deep green felt
  with gold/teal light rays sweeping and slow caustic ripples; result = gold
  → orange → magenta burst radiating from the centre, confetti always
  falling. Backgrounds never stand still; a noticeable change every 2 s.
- **Lightness cap raised**: background mid-tones may reach 55% lightness in
  highlights; the darkest 30% of the screen stays dark for contrast.
- **Colour everywhere, but flat**: per the brief, no soft gradients or blurred
  shadows on UI. Colour comes from the animated background, from flat
  semantic fills (slab buttons, value boxes), from hue-shifting flat outlines
  and hard drop shadows in a darker shade, from particles and from shader
  overlays on cards. Titles use a flat fill whose colour cycles slowly.
- **Always moving**: idle elements breathe, logos bob, light sweeps cross
  panels every 4–6 s, particles drift in the background layer (slow
  sparkles, 30–60 on screen), cards shimmer. Nothing on screen is static
  for more than 3 s.
- **Transitions are events**: screens slide in from below on springs with
  elements staggering in; the previous screen slides out. Never hard cuts.
- **CRT post-process** over everything (barrel 2–4%, scanlines, 1 px chromatic
  aberration, vignette, flicker), each toggleable in settings; plus a game
  speed setting (1x/2x/4x scaling all sequence delays) and a reduce-motion
  toggle that disables shake and CRT.
- **Keep the rules below** for motion timing, pixel font, readability
  (text on ink shadow), and performance (60 fps on gl_compatibility): a
  vivid screen that stutters is a failure.

Palette extension for this mandate:

| Token | Hex | Use |
|---|---|---|
| `purple` | `#7B2FFF` | menu aurora base |
| `pink` | `#FF2E97` | menu aurora highlight, hover glows |
| `teal` | `#14E0C8` | lobby waves, info glows |
| `lime` | `#B4FF3C` | lobby highlight, ready state |
| `orange` | `#FF8A1F` | result burst, positive punches |
| `aurora_dark` | `#15082E` | menu ground |

## 1. What makes Balatro look like Balatro (study, from memory)

- **Background is alive.** A slow, full-screen swirl of two or three dark hues
  (deep green, near-black blue, a warmer tint) blended with low-frequency
  noise. It never stops, never distracts: ~0.05–0.1 screen widths of movement
  per second, no hard edges. A strong vignette pulls the eye to the centre.
- **Cards are objects.** At rest each card bobs on its own sine wave with a
  different phase, so a hand breathes rather than marching. On hover the card
  lifts, grows ~8%, and tilts towards the cursor like a stiff piece of plastic
  under a light (a cheap fake-3D: the sprite is skewed and a specular streak
  sweeps across). Dragging lags behind the cursor with inertia and rotates with
  horizontal velocity. Releasing snaps back with an overshoot.
- **Specials shimmer.** Foil/holo cards have an animated rainbow sheen whose
  angle follows the tilt. Edges glow softly in the card's accent colour.
- **Everything pops.** Numbers don't change, they *punch*: scale to 1.3 with
  `TRANS_BACK`, settle in 0.25 s, with a small screen-space shake on big
  values. Labels wobble in with `TRANS_ELASTIC`. Banners slam in from above
  with overshoot and leave by sliding out with `TRANS_BACK` ease-in.
- **Chunky UI.** Buttons are flat rectangles with rounded corners (radius 8–12
  px), a 4–6 px hard drop shadow in a *darker version of the button colour*
  (not black), a 1 px lighter top edge. Hover lifts the button 2 px, press
  pushes it down into its shadow. Text is a pixel font at integer scales.
- **Colour.** Dark ground, a few screaming accents: red for danger/negative,
  yellow-gold for the thing you want, blue/cyan for information and the
  current player, white for body text. Accents are used at ~100% saturation
  on tiny areas (outlines, numbers, glows) so they read as light sources.
- **Sound syncs motion** (we only prepare the slots: see `AudioManager`).

## 2. Palette (Queens brand)

| Token | Hex | Use |
|---|---|---|
| `bg_deep` | `#0B1A20` | base of the background swirl (blue-black) |
| `bg_green` | `#0F3A2E` | second swirl hue (velvet green) |
| `bg_warm` | `#2A1A2E` | third swirl hue (wine), low weight |
| `felt` | `#12332B` | table centre, panel fills (alpha 0.9) |
| `ink` | `#06100F` | hard shadows, outlines, text shadow |
| `text` | `#F3EFE4` | body text (warm white) |
| `muted` | `#8FA39B` | secondary text |
| `gold` | `#FFC53D` | your turn, selected, winner, QUEENS armed |
| `red` | `#FF4B5C` | danger, Jack swap, errors, "last turn" |
| `cyan` | `#3BD6FF` | information, other player's turn, King peek |
| `magenta` | `#E05BFF` | foil sheen accent, Queen effect |
| `green_ok` | `#5CF59B` | ready, success, positive deltas |

Rules: background and panels never exceed 35% lightness. Accents appear only
on edges, text, glows, particles and small fills (buttons). A button face is
the accent; its shadow is the accent darkened by 45%. Never pure black
(`#000`) or pure white (`#FFF`) except the specular highlight.

## 3. Typography

- Font: `assets/font/m6x11.ttf` everywhere (pixel font). Render sizes are
  multiples of 11 px when possible: 22 (small), 33 (body), 44 (headings),
  66 (banner), 88–110 (logo). Disable antialiasing-induced blur by keeping
  integer scales; `Label` text is never scaled by fractional amounts at rest.
- Every text on a busy background gets a 2–3 px `ink` shadow offset (+2,+2)
  or an outline of 3 px, never both.
- Numbers that change (scores, deck count, turns left) use the
  `JuicyLabel`/`ScoreCounter` components; they never just set `.text`.

## 4. Motion rules

| Kind | Easing | Duration | Notes |
|---|---|---|---|
| Pop in (banner, label change) | `TRANS_BACK` / `EASE_OUT` | 0.25–0.35 s | scale from 0.6 → 1.0, overshoot ~1.1 |
| Elastic settle (button hover, card return) | `TRANS_ELASTIC` / `EASE_OUT` | 0.35–0.45 s | amplitude small; never on continuous input |
| Exit | `TRANS_BACK` / `EASE_IN` | 0.15–0.2 s | things leave faster than they arrive |
| Card fly (deal, discard) | `TRANS_CUBIC` / `EASE_IN_OUT` | 0.25–0.4 s | plus 1 full rotation if thrown |
| Card follow (idle glide) | exponential lerp | k = 14 | `pos = lerp(pos, target, 1 - exp(-k*dt))` |
| Idle bob | sine | 2.0 rad/s ± 0.3 | amplitude 4–6 px, phase per card |
| Shake (invalid) | sine decay | 0.3 s | ±8 px x, 40 Hz, with a red flash |
| Screen shake (QUEENS, big score) | random decay | 0.3–0.5 s | ≤ 10 px, never on gl_compat < 60 fps |

Timing: no animation longer than 0.5 s unless it is a sequence (result
reveal). Everything is interruptible: a new tween kills the old one on the
same property. Hover reactions start within one frame.

## 5. The card

- Base: the `good_cards/*.png` faces and `assets/card_back-export.png`.
- Layers (back to front): drop shadow (`ink`, alpha 0.5, offset grows with
  lift), card quad with `card_tilt` shader (skew from tilt, specular streak,
  edge glow colour), foil overlay (`foil` shader) on J/Q/K, red flash overlay.
- Hover: lift 18 px, scale 1.08, tilt up to ±12° toward cursor, shadow offset
  12 px. Specular streak sweeps once on enter.
- Selected: lifted, gold edge glow, slow pulse (0.9–1.0 alpha, 1.5 s).
- Pending (waiting for server): desaturate 60%, alpha 0.7, no bob.
- Drag: scale 1.12, z 100, follows cursor with lag (k = 22), rotates
  `clamp(vx * 0.02, -15°, 15°)`. Drop target glows gold when hovered.
- Flip: `scale.x` 1 → 0 (0.12 s, ease in), swap texture, 0 → 1 (0.15 s,
  `TRANS_BACK`). Flip also bumps the card up 10 px.
- Throw to centre: fly 0.3 s with one rotation and a short fading trail
  (3 ghost sprites, alpha 0.4 → 0), land with a scale punch 1.15 → 1.0.
- Foil (J, Q, K): rainbow sheen band following tilt, intensity 0.35. The
  Queen's edge glow is `magenta`, the King's `cyan`, the Jack's `red`.

Public API (card.gd), called by game logic: `play_flip()`, `play_shake()`,
`play_fly_to(global_pos, then: Callable)`, `play_land()`, `set_glow(color)`.

## 6. The table (game screen) hierarchy

1. Background swirl + vignette (full screen).
2. Opponent seats: a plaque (felt panel, 2 px border) with name, card count,
   a face-down fan of their cards. Current player's plaque gets a `cyan`
   pulsing border and a small "▶" chip; a disconnected player's plaque dims
   and shows a countdown.
3. Centre: left the **deck** (a stack: 3–5 offset back sprites giving
   thickness, count label that punches when it changes), right the
   **discard** (last 4 cards with persisted random offsets ±6 px and ±5°,
   the top one crisp). Between them the **drawn-card slot**: an empty dashed
   outline until you draw; when it is your turn to draw the deck glows gold
   and bobs. Below the centre a one-line "last action" text.
4. Your hand (bottom), bigger than everyone else's, bobbing.
5. Overlays: banner layer (YOUR TURN / QUEENS!), toasts, particles, then the
   connection overlay on top of all.

### Per-state look

| State | Look |
|---|---|
| Waiting for others (not your turn) | hand still bobs; deck normal; the current player's plaque pulses `cyan`; status text muted |
| Your turn, step `draw` | banner "YOUR TURN" slams in (gold); deck glows gold and bobs harder; QUEENS button becomes enabled and does one elastic pulse |
| Step `decide` (card drawn) | drawn card flips face-up in the slot with a specular sweep; your hand cards get a faint gold outline (drop targets); the discard slot gets a dashed gold outline; hint text "swap or discard" |
| King peek | banner "KING" (cyan); your cards wiggle once; chosen card flips, holds 4 s with a cyan rim, flips back |
| Jack swap | banner "JACK" (red); your hand then the opponent's hand get red outlines in sequence; chosen cards fly past each other crossing in the middle |
| Queen given | magenta burst at centre; card flies to the next player's hand with a trail |
| QUEENS armed / called | button turns gold and pulses; banner "QUEENS!" (gold, huge, screen shake 6 px); a red "LAST ROUND · N turns" chip under the status |
| Invalid action / server error | the card shakes with a red flash; toast drops in from top with `TRANS_BACK` |
| Game over | screen dims 40%, result screen slides up |

## 7. Screens

- **Menu**: big "QUEENS" logo built from a Label with `ink` shadow, per-letter
  bob (each letter its own Label, phase offset 0.35), a slow gold ↔ magenta
  hue shift. Chunky buttons; the Create and Join panels sit on felt panels.
  Room list rows are flat panels that lift on hover.
- **Lobby**: player plaques in a row that "breathe" (scale 1.0 ↔ 1.015,
  3 s), ready plaques get a `green_ok` border and a "READY" chip that pops
  when toggled; host gets a gold crown glyph "♛". Room code in a big
  copyable chip.
- **Result**: title pops; players revealed one by one (0.5 s apart): plaque
  slides in, cards flip one by one (0.08 s apart), score counts up with
  small shakes, winner gets gold glow + confetti particles.
- **Reconnect overlay**: same felt panel, pulsing `red` border, dots "…"
  animating, attempt counter as a `JuicyLabel`.

## 8. Performance & layout constraints

- Renderer: `gl_compatibility`. Shaders: canvas_item only, no screen-reading
  except the vignette/background; ≤ 2 texture reads per card fragment;
  noise by hashing, no 3D noise textures above 256².
- 60 fps with 4 players (16 cards) at 1920×1080 and at 1280×800 (Steam Deck).
- Layout by anchors and containers; no hardcoded absolute positions except
  centre-relative offsets. Project stretch mode `canvas_items`, aspect
  `expand`, so 1280×800 shows the same scene letterboxed-free.
- All tweens are created with `create_tween()` on the animated node so they
  die with it.
