extends Node

const BUTTON_HOVER_DURATION := 0.2
const BUTTON_PRESS_DURATION := 0.1
const CARD_MOVE_DURATION := 0.3
const TEXT_FADE_DURATION := 0.5

func add_button_effects(button: Control) -> void:
	if button.has_method("get") and button.get("is_center_card"):
		return
		
	button.mouse_entered.connect(func(): _on_button_hover(button, true))
	button.mouse_exited.connect(func(): _on_button_hover(button, false))
	button.pressed.connect(func(): _on_button_press(button))

func _on_button_hover(button: Control, is_hover: bool) -> void:
	var tween = create_tween()
	var scale = Vector2(1.1, 1.1) if is_hover else Vector2(1.0, 1.0)
	tween.tween_property(button, "scale", scale, BUTTON_HOVER_DURATION).set_trans(Tween.TRANS_ELASTIC)

func _on_button_press(button: Control) -> void:
	var tween = create_tween()
	tween.tween_property(button, "scale", Vector2(0.9, 0.9), BUTTON_PRESS_DURATION)
	tween.tween_property(button, "scale", Vector2(1.0, 1.0), BUTTON_PRESS_DURATION)

func animate_card_move(card: Control, target_pos: Vector2) -> void:
	var tween = create_tween()
	tween.tween_property(card, "position", target_pos, CARD_MOVE_DURATION).set_trans(Tween.TRANS_ELASTIC)

func animate_text_fade(label: Label, text: String, duration: float = TEXT_FADE_DURATION) -> void:
	label.text = text
	label.modulate.a = 0
	var tween = create_tween()
	tween.tween_property(label, "modulate:a", 1.0, duration)
	tween.tween_property(label, "modulate:a", 0.0, duration).set_delay(duration)

func animate_text_pop(label: Label, text: String) -> void:
	label.text = text
	label.scale = Vector2(0.5, 0.5)
	var tween = create_tween()
	tween.tween_property(label, "scale", Vector2(1.2, 1.2), 0.2)
	tween.tween_property(label, "scale", Vector2(1.0, 1.0), 0.2)

func play_win_effect(node: Node2D) -> void:
	var tween = create_tween()
	tween.tween_property(node, "scale", Vector2(1.5, 1.5), 0.5)
	tween.tween_property(node, "scale", Vector2(1.0, 1.0), 0.5) 


# --- dev screenshots (keep: used by the UI review workflow) ----------------------
## F12 saves a PNG of the window to QUEENS_SHOT_DIR (default user://shots).
## If QUEENS_AUTOSHOT="3.5" is set, a screenshot is taken 3.5 s after start
## and the game quits (QUEENS_AUTOSHOT_STAY=1 keeps it running).
var _autoshot_done := false

func _ready() -> void:
	var auto := OS.get_environment("QUEENS_AUTOSHOT")
	if not auto.is_empty():
		get_tree().create_timer(float(auto)).timeout.connect(func() -> void:
			save_screenshot()
			if OS.get_environment("QUEENS_AUTOSHOT_STAY").is_empty():
				get_tree().quit())

func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_F12:
		save_screenshot()

func save_screenshot(name_hint: String = "") -> String:
	var dir := OS.get_environment("QUEENS_SHOT_DIR")
	if dir.is_empty():
		dir = "user://shots"
	DirAccess.make_dir_recursive_absolute(dir)
	var stamp := Time.get_datetime_string_from_system(false, true).replace(":", "-").replace(" ", "_")
	var path := "%s/%s%s.png" % [dir, (name_hint + "_") if not name_hint.is_empty() else "", stamp]
	var img := get_viewport().get_texture().get_image()
	img.save_png(path)
	print("screenshot saved: ", path)
	return path
