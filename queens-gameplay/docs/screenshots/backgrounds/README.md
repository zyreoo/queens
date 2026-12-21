# Pixel Classic backgrounds

`shaders/table_background.gdshader` style 1 with a painted tile per preset,
presets in `scripts/ui/table_background.gd`. Shots made with
`scenes/bg_lab.tscn` (background alone) and `scenes/table_lab.tscn` (cards on
top), Godot 4.8, gl_compatibility, Apple M2, 21 Dec 2026.

## Art pipeline (Canva)
1. Canva `generate-image`: one image per preset, with
   `docs/concept/pixel-classic-table.png` as the image reference and a prompt for a
   seamless square marble in the preset's palette:
   - table: crimson #8E1022 / navy #152040, near-black veins.
   - menu: navy-dominant.
   - lobby: navy + teal ink.
   - result: crimson + gold veins.
2. Canva `create-design` (square page, the image full bleed), then `export-design`
   to a 2048x2048 PNG. The raw exports are in `assets/raw/backgrounds/marble_<preset>_canva.png`
   (that folder has a `.gdignore`, so it is not imported into the build).
3. `python3 tools/make_bg_tiles.py` downsizes each export to 1024x1024 and makes it wrap
   seamlessly (half-offset cross-blend). Mean edge mismatch drops from 8-20 to about 4,
   which is about the difference between neighbouring pixels. Output:
   `assets/backgrounds/marble_<preset>.png`, shown in `tiles_canva.jpg`.
4. The shader samples the tile as the colour and vein source:
   - ~0.9 tiles per screen height.
   - UVs are domain-warped by a slow fbm and slide on the same periodic orbit, so the paint keeps flowing and loops every `period` s.
   - Grade with `tex_gain` / `tex_sat`, then the usual mood, vignette, lightness cap, flash and grain.
   - Switching presets cross-fades the old tile into the new one (`paint_tex_prev`, `tex_fade`).
   - `tex_mix` 0 falls back to the procedural marble (same palettes, no texture).

| file | what |
|---|---|
| `compare_reference_vs_table.jpg` | concept (left) vs live `table` preset (right) |
| `presets_grid.jpg` | table / menu (top), lobby / result (bottom) |
| `tiles_canva.jpg` | the four processed tiles |
| `<preset>_1920x1080.jpg`, `<preset>_1280x800.jpg` | each preset alone |
| `table_1920x1080_gold.jpg`, `_red.jpg` | `set_mood(c, 0.5)` + `pulse(c)` at the flash peak |
| `table_lab_cards_*_mood_1920x1080.jpg` | table lab with cards, gold (demo 1) / red (demo 2) mood |

Palette (median-cut, background only):

| | crimson | navy | near-black |
|---|---|---|---|
| reference | about 35% | about 40% | about 17% |
| live table, vignette included | about 40% | about 26% | about 30% |

The Canva tile is redder than the concept. If navy should weigh more, use `tex_sat`
or a hue grade, or regenerate the tile.

## Frame rate

Measured with vsync off, `Engine.max_fps = 0`, and the window really at that pixel size
(`QUEENS_WINDOW`). Each preset is measured twice for 3 s and the best run is shown.
`flat` is the same ColorRect without the shader.

| size | flat | table | menu | lobby | result |
|---|---|---|---|---|---|
| 1920x1080 | 690 fps (1.5 ms) | 482 fps (2.1 ms) | 465 fps (2.2 ms) | 479 fps (2.1 ms) | 480 fps (2.1 ms) |
| 1280x800 | 1355 fps (0.7 ms) | 692 fps (1.4 ms) | 767 fps (1.3 ms) | 625 fps (1.6 ms) | 729 fps (1.4 ms) |

The painted marble costs about 0.6 ms a frame at 1080p (2 fbm2 + 1 texture fetch).
The procedural marble (`tex_mix` 0) costs about 2.7 ms. Both are far inside 60 fps.
VRAM: 4 tiles x 1024x1024 RGB.

Reproduce:

    QUEENS_WINDOW=1920x1080 QUEENS_SHOT_DIR=/tmp/bg QUEENS_BG_PRESETS=flat,table,menu,lobby,result QUEENS_BG_HOLD=3 \
      Godot --path . res://scenes/bg_lab.tscn

## Motion

The clock runs at `speed_scale * Effects.motion_scale * Effects.speed`, and the drift
loops every `period` s:

| preset | period |
|---|---|
| table | 50 s |
| menu, lobby | 56 s |
| result | 44 s |

- Reduce motion (0.3) slows the drift.
- `motion_scale` 0 freezes it, film grain included.
- Game speed 2x / 4x speeds it up.
- Mean pixel change on the table is about 14/255 over 4.5 s.

`tests/bg_motion_test.gd` checks the clock and the tile cross-fade:

    Godot --headless --path . -s res://tests/bg_motion_test.gd   # BG_MOTION PASS
