# Pixel Classic backgrounds

`shaders/table_background.gdshader` style 1 ("marble"), presets in
`scripts/ui/table_background.gd`. Shots made with `scenes/bg_lab.tscn`
(background alone) and `scenes/table_lab.tscn` (cards on top), Godot 4.8,
gl_compatibility, Apple M2, 21 Dec 2026.

| file | what |
|---|---|
| `compare_reference_vs_table.jpg` | `docs/concept/pixel-classic-table.png` (left) vs the live `table` preset (right) |
| `presets_grid.jpg` | table / menu (top), lobby / result (bottom) |
| `<preset>_1920x1080.jpg`, `<preset>_1280x800.jpg` | each preset alone |
| `table_1920x1080_gold.jpg`, `_red.jpg` | `set_mood(c, 0.5)` + `pulse(c)` at the flash peak |
| `table_lab_cards_*_mood_1920x1080.jpg` | table lab with cards, gold (demo 1) / red (demo 2) mood |

Palette check (median-cut, background regions only): reference about
35% crimson / 40% navy / 17% near-black; live table 32-35% / 45% / 16-21%
(it drifts, so shares move a few points over the 50 s loop).

## Frame rate

vsync off, `Engine.max_fps = 0`, window really at that pixel size
(`QUEENS_WINDOW`), 3-4 s measured per preset (`QUEENS_BG_PRESETS=flat,...`;
`flat` = the same ColorRect without the shader, i.e. the engine baseline).

| size | flat | table | menu | lobby | result |
|---|---|---|---|---|---|
| 1920x1080 | 660 fps (1.5 ms) | 233 fps (4.3 ms) | 238 fps (4.2 ms) | 239 fps (4.2 ms) | 238 fps (4.2 ms) |
| 1280x800 | 1230 fps (0.8 ms) | 409 fps (2.4 ms) | 387 fps (2.6 ms) | 365 fps (2.7 ms) | 349 fps (2.9 ms) |

So the marble costs about 2.7 ms a frame at 1920x1080 and 1.7 ms at
1280x800 on an M2: about 4x headroom over 60 fps at 1080p. (16 value-noise
lookups per pixel; the old swirl, style 0, is still there and cheaper.)
A Steam Deck GPU has roughly a third of an M2's fill rate but renders
1280x800, so the estimate is ~5 ms there. That has not been measured.

Reproduce:

    QUEENS_WINDOW=1920x1080 QUEENS_SHOT_DIR=/tmp/bg QUEENS_BG_PRESETS=flat,table,menu,lobby,result QUEENS_BG_HOLD=4 \
      Godot --path . res://scenes/bg_lab.tscn

## Motion

The clock runs at `speed_scale * Effects.motion_scale * Effects.speed`: drift
loops every `period` s (table 50, menu/lobby 56, result 44). Reduce motion
(0.3) slows it, motion_scale 0 freezes it (film grain included), game speed
2x / 4x speeds it up. `tests/bg_motion_test.gd` checks this:

    Godot --headless --path . -s res://tests/bg_motion_test.gd   # BG_MOTION PASS
