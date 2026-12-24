extends SceneTree
## Checks the TableBackground clock: motion_scale 0 freezes it, game speed
## scales it; presets bind and cross-fade their painted tiles. Run: Godot --headless --path . -s res://tests/bg_motion_test.gd
## Prints "BG_MOTION PASS" or "BG_MOTION FAIL ..." and exits 0 / 1.



func _initialize() -> void:
	_run.call_deferred()


## How far the background's clock moves per second. Per second and not per
## frame: on a busy computer the frames do not all take the same time.
func _advance(bg: Control, frames: int) -> float:
	var t0: float = bg.get("_mat").get_shader_parameter("t")
	var seconds := 0.0
	for i in frames:
		await process_frame
		seconds += root.get_process_delta_time()
	return (float(bg.get("_mat").get_shader_parameter("t")) - t0) / seconds


func _run() -> void:
	var fx := root.get_node_or_null("Effects")
	if fx == null:
		print("BG_MOTION FAIL no Effects autoload")
		quit(1)
		return
	# Not a preload(): this script is compiled before the autoloads that one uses exist.
	var TableBackground: GDScript = load("res://scripts/ui/table_background.gd")
	var bg: Control = TableBackground.create()
	root.add_child(bg)
	await process_frame
	var fails: Array[String] = []
	fx.set("speed", 1.0)
	fx.set("motion_scale", 1.0)
	var normal := await _advance(bg, 20)
	fx.set("motion_scale", 0.0)
	var frozen := await _advance(bg, 20)
	fx.set("motion_scale", 1.0)
	fx.set("speed", 4.0)
	var fast := await _advance(bg, 20)
	fx.set("speed", 1.0)
	if normal <= 0.0:
		fails.append("clock does not run (%f)" % normal)
	if frozen != 0.0:
		fails.append("motion_scale 0 does not freeze (%f)" % frozen)
	if fast < normal * 2.0:
		fails.append("speed 4 not faster (%f vs %f)" % [fast, normal])
	# Painted tiles: presets bind their own tile and cross-fade it.
	var mat: ShaderMaterial = bg.get("_mat")
	bg.apply_preset("table", 0.0)
	if mat.get_shader_parameter("paint_tex") != TableBackground.TEX_TABLE:
		fails.append("table preset did not bind its tile")
	bg.apply_preset("result", 0.5)
	await process_frame
	var mid: float = mat.get_shader_parameter("tex_fade")
	if mat.get_shader_parameter("paint_tex_prev") != TableBackground.TEX_TABLE or mid >= 1.0:
		fails.append("no cross-fade from the table tile (tex_fade %f)" % mid)
	await create_timer(0.8).timeout
	if mat.get_shader_parameter("paint_tex") != TableBackground.TEX_RESULT \
			or float(mat.get_shader_parameter("tex_fade")) < 0.999:
		fails.append("cross-fade did not finish on the result tile")
	print("BG_MOTION normal=%.4f frozen=%.4f speed4=%.4f fade_mid=%.2f" % [normal, frozen, fast, mid])
	if fails.is_empty():
		print("BG_MOTION PASS")
		quit(0)
	else:
		print("BG_MOTION FAIL ", ", ".join(fails))
		quit(1)
