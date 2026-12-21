extends Control
## Background lab: shows TableBackground alone, cycles its presets, screenshots
## each and measures frame rate with vsync off.
## Run: QUEENS_WINDOW=1920x1080 Godot --path . res://scenes/bg_lab.tscn
## Env:  QUEENS_BG_PRESETS="table,menu,lobby,result" (default; "flat" = shader off,
##       the fill-rate baseline), QUEENS_BG_HOLD=3 (s measured per preset),
##       QUEENS_SHOT_DIR (shots named bg_<preset>_<W>x<H>), QUEENS_BG_MOOD=gold|red
##       (set_mood 0.5 + pulse just before the shot).
## Prints "BGLAB <preset> <W>x<H> fps=<n> ms=<frame ms>" per preset, then quits.
## Interactive (no env): keys 1-4 table/menu/lobby/result, 0 default swirl.

const TableBackground = preload("res://scripts/ui/table_background.gd")
const KEYS := {KEY_1: "table", KEY_2: "menu", KEY_3: "lobby", KEY_4: "result", KEY_0: "default"}

var _bg: Control


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_bg = TableBackground.create()
	add_child(_bg)
	_bg.apply_preset("table", 0.0)
	if OS.get_environment("QUEENS_BG_PRESETS").is_empty() and OS.get_environment("QUEENS_BG_HOLD").is_empty():
		return
	_run.call_deferred()


func _run() -> void:
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	Engine.max_fps = 0
	var list := OS.get_environment("QUEENS_BG_PRESETS")
	if list.is_empty():
		list = "table,menu,lobby,result"
	var hold := float(OS.get_environment("QUEENS_BG_HOLD")) if not OS.get_environment("QUEENS_BG_HOLD").is_empty() else 3.0
	await get_tree().create_timer(1.6).timeout  # window settles (Effects re-applies size)
	for preset in list.split(","):
		var rect: ColorRect = _bg.get_node("Swirl")
		if preset == "flat":
			rect.material = null
		else:
			rect.material = _bg.get("_mat")
			_bg.apply_preset(preset, 0.0)
		await get_tree().create_timer(0.5).timeout
		var f0 := Engine.get_frames_drawn()
		var t0 := Time.get_ticks_usec()
		await get_tree().create_timer(hold).timeout
		var frames := Engine.get_frames_drawn() - f0
		var secs := (Time.get_ticks_usec() - t0) / 1e6
		var vp := get_window().size  # pixels rendered (the texture size can lag on macOS)
		print("BGLAB %s %dx%d fps=%.0f ms=%.2f (window %s, screen %s, scale %.2f)" % [preset, vp.x, vp.y, frames / secs, secs * 1000.0 / frames, get_window().size, DisplayServer.screen_get_size(), DisplayServer.screen_get_scale()])
		var mood := OS.get_environment("QUEENS_BG_MOOD")
		if mood != "":
			var c := Color("#D9A441") if mood == "gold" else Color("#E0303A")
			_bg.set_mood(c, 0.5)
			await get_tree().create_timer(0.7).timeout
			_bg.pulse(c)
			await get_tree().create_timer(0.09).timeout
		Effects.save_screenshot("bg_%s_%dx%d%s" % [preset, vp.x, vp.y, ("_" + mood) if mood != "" else ""])
	get_tree().quit()


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo:
		var k := (event as InputEventKey).keycode
		if KEYS.has(k):
			_bg.apply_preset(KEYS[k])
