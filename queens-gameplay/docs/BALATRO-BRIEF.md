# Balatro-style Design, UX & Animation Brief (canonical, from the owner)

This is the owner's brief and takes precedence over ART-DIRECTION.md where
they differ. ART-DIRECTION.md maps it onto Queens (palette tokens, screens,
states). Mapping notes for Queens: "chips/mult" → our score and deck counters;
"scoring sequence" → the Result screen's per-player reveal and every card
action on the table; "jokers" → J/Q/K effects (shimmer, bubbles, banners).

Purpose: You are an AI building a UI/game. Recreate the feel of Balatro (LocalThunk, 2024) — not its assets, characters, logo or names. Use original art and branding. This brief explains why Balatro feels the way it does and gives concrete, implementable rules, parameters and code patterns.

## 0. Core philosophy (read this first)
- Feedback IS the product. Without animation and sound it's a calculator. Every number change, every click, every hover must physically react.
- Nothing is static. Every on-screen object is always slightly alive: breathing, swaying, wobbling. Idle ≠ frozen.
- Objects have mass. Things don't teleport or tween linearly — they are pulled there by springs, overshoot a little, and settle.
- Sequence, don't dump. Results are revealed one step at a time, each step with its own pop + sound. Never show the final number instantly.
- Escalation. The bigger the result, the bigger the reaction (shake, pitch, particles, flames). Intensity carries information before the number is read.
- One coherent fiction. Everything — menus, cards, background, pause screen — lives "inside" the same retro CRT screen with the same pixel font, palette and shadow style.
- Everything stays on the table. All important state is always visible. No digging through menus.

## 1. Visual identity
### 1.1 Rendering stack (back to front)
- Animated background: a slow, swirling, "melted paint / lava lamp" shader. Two or three colors, domain-warped spiral around screen center. Color shifts with game state. Moves slowly so it never competes with foreground.
- Game layer: pixel-art cards and panels, rendered crisp (nearest-neighbor), but positions and rotations are sub-pixel and smooth.
- CRT post-process over everything (full-screen shader): slight barrel distortion (~2–4%), faint horizontal scanlines, very small chromatic aberration (~1px, stronger at edges), vignette, optional tiny noise/flicker. All adjustable / disableable in settings (accessibility).
### 1.2 Typography
- One pixel font everywhere (m6x11). ALL text has a hard drop shadow: same text, 1–2px down (and optionally right), in a darker shade of the background — not black blur.
- Important text is animated per letter: letters pop in one by one (scale 0 → 1.2 → 1), then idly bob on a sine wave with a per-letter phase offset (y = sin(t*speed + i*0.6) * 1–2px).
- Numbers that change roll/count up, they never just swap.
### 1.3 Palette & semantic color
Limited palette; colors mean things and are used consistently:
| Meaning | Color |
|---|---|
| Base value / primary action | Blue #009DFF |
| Multiplier / destructive action | Red #FE5F55 |
| Money / reward | Gold #F3B958 |
| Positive / confirm | Green #4BC292 |
| Rare / special | Purple #8867A5 |
| Panels | Dark slate/teal #3A5055, deeper #1E2B2D |
| Panel text | Off-white #FFFFFF / #E8E8E8 |
Background swirl tint reflects the current context.
### 1.4 Panels & buttons ("pressable slab" style)
- Rounded rectangles (pixel-rounded corners), flat fill, no gradients.
- Each panel/button has a solid darker "base" offset downward by 2–4px → thick physical tile.
- Pressed: the top face moves down onto the base for ~80ms, then springs back.
- Hover: small scale-up (1.03–1.05) + a tiny wiggle (juice_up).
- Disabled: desaturated/grey, no hover reaction.
- Panels nest: dark outer container → lighter inner boxes → colored value boxes.

## 2. Motion system (the most important part)
### 2.1 Target vs. visual transform (spring-follow)
Every movable object has T (target: x, y, rotation, scale) and VT (visual). Every frame VT chases T with a damped spring. Logic only sets T.
```
// Semi-implicit Euler damped spring, per axis
force = (target - pos) * stiffness - vel * damping   // stiffness 300, damping 22
vel += force * dt; pos += vel * dt
// slightly underdamped → tiny overshoot, which is the look.
```
Cheaper: vt += (t - vt) * (1 - exp(-speed * dt)) with speed 12–20, plus a wobble from 2.3.
### 2.2 Velocity → rotation
rot = lerp(rot, clamp(vel.x * 0.0015, -0.35, 0.35) + t.rot, 0.2). While dragging the card swings like it's held by the top.
### 2.3 juice_up — the universal "pop"
```
juice = {start: now, amount, rotAmount, dur: 0.4}
k = (now - start)/dur; decay = (1-k)^2
extraScale = amount * decay * sin(k*PI*4); extraRot = rotAmount * decay * sin(k*PI*5)
```
Small for hover (0.05), medium for triggers (0.3), large for big events (0.5+).
### 2.4 Idle "breathing"
rot += sin(t*1.2 + phase) * 0.02 rad; y += sin(t*0.9 + phase) * 1.5 px. Never identical across objects.
### 2.5 Fake 3D tilt on hover
Cursor offset from card centre normalised to [-1,1] → perspective skew (±12°), lift y −8px, scale ~1.05, drop shadow pushed further; spring back on leave.
### 2.6 The hand
Fan layout (slight arc, rotation ±5–8° at edges), spacing compresses as the hand grows, selected cards rise ~20% of card height via T, drag to reorder with others springing aside, dealing 60–100ms apart with a pitch-randomised flick, ±2–3° random rotation jitter.
### 2.7 Destruction / spawning
Dissolve shader: noise threshold 0 → 1 with a bright coloured edge band. Spawn: scale 0 → 1.15 → 1 with a pop sound.

## 3. The scoring sequence (the signature moment)
Timed event queue: animate → pop → sound → wait → next. Never parallel-dump. Per item left to right: juice_up(0.3) + lift, floating "+N" text in the semantic colour, the value box rolls up with its own juice, a sound whose pitch rises each step (+1 semitone). Final: boxes multiply into the total; if it beats the target the box ignites (flame shader) growing with the margin. Escalation by magnitude: intensity = clamp(log10(score/target + 1), 0, 1) scales shake, particles, flames, sound. Timing ~150–300ms per step, shortening as a chain gets long. Provide a game speed setting (1×, 2×, 4×).

## 4. Screen shake & particles
Shake = small random offset + tiny rotation of the whole game layer, decaying over ~150–300ms, 2–6px, never > ~1% of width except huge moments. Shake is information. Particles are chunky pixel squares in the event's semantic colour with gravity and fade. Always provide a reduce-motion toggle.

## 5. Special-card visual editions (shader overlays)
Foil: moving diagonal metallic sheen, blue-silver. Holographic: rainbow noise shifting with time and tilt. Polychrome: strong hue-shifting gradient. Negative: inverted with dark outline. All react to the fake-3D tilt.

## 6. Sound design rules
Every animation has a sound; every sound an animation. Randomise pitch ±5–10%. Chained triggers raise pitch progressively. Soft, warm, lo-fi; looping chill music whose mood shifts by context. Hover quiet, confirms crisp, big wins layered.

## 7. UX rules
Readable state at a glance (sidebar/top bar). Two primary actions under the hand, big and colour-coded. Tooltips with coloured keywords, quick scale pop. Show consequences before commit. Confirmation through motion, not dialogs. Screens slide in from below with springs — never hard cuts. Mouse, touch and controller (focus highlight that also juices).

## 8. Implementation notes
Fixed-timestep spring update (60Hz substeps). Global event queue with delays × game speed. Render through the CRT shader. Background swirl: polar coords around centre rotating with time, domain warping (uv += 0.3*sin(uv.yx*3.0 + t)), quantised to 2–3 colours with soft edges.

## 9. Do / Don't
Do: springs for every state change; juice_up + sound on every event; sequential reveals with rising pitch; intensity scales with magnitude; everything idles subtly; hard drop shadows, one pixel font, strict semantic palette; game-speed and reduce-motion/CRT settings.
Don't: linear tweens, instant jumps, instant number swaps; soft blurred shadows, gradients or mixed fonts; animate everything at once; shake on minor events; copy Balatro's art, designs, logo or name.
