extends SceneTree
## Checks the TableBackground clock: motion_scale 0 freezes it, game speed
## scales it. Run: Godot --headless --path . -s res://tests/bg_motion_test.gd
## Prints "BG_MOTION PASS" or "BG_MOTION FAIL ..." and exits 0 / 1.

const TableBackground = preload("res://scripts/ui/table_background.gd")


func _initialize() -> void:
	_run.call_deferred()


func _advance(bg: Control, frames: int) -> float:
	var t0: float = bg.get("_mat").get_shader_parameter("t")
	for i in frames:
		await process_frame
	return float(bg.get("_mat").get_shader_parameter("t")) - t0


func _run() -> void:
	var fx := root.get_node_or_null("Effects")
	if fx == null:
		print("BG_MOTION FAIL no Effects autoload")
		quit(1)
		return
	var bg := TableBackground.create()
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
	print("BG_MOTION normal=%.4f frozen=%.4f speed4=%.4f" % [normal, frozen, fast])
	if fails.is_empty():
		print("BG_MOTION PASS")
		quit(0)
	else:
		print("BG_MOTION FAIL ", ", ".join(fails))
		quit(1)
