extends Node
## Autoload "Effects": juice helpers shared by every screen.
##   Effects.add_button_effects(btn)        hover/press scale + sounds (UI.button does this)
##   Effects.shake(ctrl, 8, 0.3)             sine-decay x shake (invalid action)
##   Effects.punch_scale(node, 1.2, 0.25)    scale punch, TRANS_BACK settle
##   Effects.flash(node, Color.RED, 0.2)     modulate flash back to normal
##   Effects.screen_shake(root, 8, 0.4)      random-decay shake of a CanvasLayer/Control/Node2D
##   Effects.burst(global_pos, color, 16)    one-shot pixel sparks
##   Effects.confetti(global_pos, 60)        multicolour confetti fountain
##   Effects.float_text(global_pos, "+10", color)  rising, fading label
## Tweens are created on the animated node, so they die with it. A new effect of
## the same kind kills the previous one and restarts from the stored base value.

const Particles = preload("res://scripts/ui/particles.gd")
const THEME_PATH := "res://theme/queens_theme.tres"
const FX_LAYER_NAME := "QueensFxLayer"
const FX_LAYER := 90

const BUTTON_HOVER_SCALE := 1.06
const BUTTON_HOVER_DURATION := 0.15
const BUTTON_PRESS_SCALE := 0.94
const BUTTON_PRESS_DURATION := 0.06
const BUTTON_RELEASE_DURATION := 0.4
const CARD_MOVE_DURATION := 0.3
const TEXT_FADE_DURATION := 0.5

var _theme: Theme


# --- buttons ---------------------------------------------------------------------

func add_button_effects(button: Control) -> void:
	if button.get("is_center_card"):
		return
	if button.has_meta("_fx_button"):
		return
	button.set_meta("_fx_button", true)
	button.mouse_entered.connect(func() -> void: _on_button_hover(button, true))
	button.mouse_exited.connect(func() -> void: _on_button_hover(button, false))
	if button is BaseButton:
		button.button_down.connect(func() -> void: _on_button_down(button))
		button.button_up.connect(func() -> void: _on_button_up(button))
	elif button.has_signal("pressed"):
		var on_pressed := func() -> void:
			_on_button_down(button)
			_on_button_up(button)
		button.connect("pressed", on_pressed)


func _is_disabled(button: Control) -> bool:
	return button is BaseButton and (button as BaseButton).disabled


func _on_button_hover(button: Control, is_hover: bool) -> void:
	if not is_instance_valid(button):
		return
	if is_hover and _is_disabled(button):
		return
	button.pivot_offset = button.size / 2.0
	var target := Vector2.ONE * (BUTTON_HOVER_SCALE if is_hover else 1.0)
	var tw := _restart_tween(button, "_fx_btn_tween")
	tw.tween_property(button, "scale", target, BUTTON_HOVER_DURATION) \
		.set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	if is_hover:
		_sfx("button_hover", 0.08)


func _on_button_down(button: Control) -> void:
	if not is_instance_valid(button) or _is_disabled(button):
		return
	button.pivot_offset = button.size / 2.0
	var tw := _restart_tween(button, "_fx_btn_tween")
	tw.tween_property(button, "scale", Vector2.ONE * BUTTON_PRESS_SCALE, BUTTON_PRESS_DURATION) \
		.set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	_sfx("button_press")


func _on_button_up(button: Control) -> void:
	if not is_instance_valid(button):
		return
	var hovered := button.get_global_rect().has_point(button.get_global_mouse_position())
	var target := Vector2.ONE * (BUTTON_HOVER_SCALE if hovered and not _is_disabled(button) else 1.0)
	var tw := _restart_tween(button, "_fx_btn_tween")
	tw.tween_property(button, "scale", target, BUTTON_RELEASE_DURATION) \
		.set_trans(Tween.TRANS_ELASTIC).set_ease(Tween.EASE_OUT)


# --- generic juice -----------------------------------------------------------------

## Horizontal sine-decay shake (+-px, 40 Hz). Restores the original position.
func shake(node: CanvasItem, px := 8.0, dur := 0.3) -> void:
	if not is_instance_valid(node):
		return
	var base: Vector2 = _base_value(node, "_fx_shake", "position")
	var tw := _restart_tween(node, "_fx_shake_tween")
	var step := func(t: float) -> void:
		if is_instance_valid(node):
			node.position = base + Vector2(sin(t * dur * 40.0 * TAU) * px * (1.0 - t), 0.0)
	tw.tween_method(step, 0.0, 1.0, dur)
	tw.tween_callback(func() -> void: _end_base(node, "_fx_shake", "position"))


## Scale up to `to` quickly, then settle to the base scale with TRANS_BACK.
func punch_scale(node: CanvasItem, to := 1.2, dur := 0.25) -> void:
	if not is_instance_valid(node):
		return
	if node is Control:
		node.pivot_offset = node.size / 2.0
	var base: Vector2 = _base_value(node, "_fx_punch", "scale")
	var tw := _restart_tween(node, "_fx_punch_tween")
	tw.tween_property(node, "scale", base * to, dur * 0.25).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	tw.tween_property(node, "scale", base, dur * 0.75).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	tw.tween_callback(func() -> void: _end_base(node, "_fx_punch", "scale"))


## Modulate to `color`, then back to the node's normal modulate.
func flash(node: CanvasItem, color: Color, dur := 0.2) -> void:
	if not is_instance_valid(node):
		return
	var base: Color = _base_value(node, "_fx_flash", "modulate")
	var tw := _restart_tween(node, "_fx_flash_tween")
	node.modulate = color
	tw.tween_property(node, "modulate", base, dur).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	tw.tween_callback(func() -> void: _end_base(node, "_fx_flash", "modulate"))


## Random-decay shake. CanvasLayer -> offset, Control/Node2D -> position.
func screen_shake(root: Node, px := 8.0, dur := 0.4) -> void:
	if not is_instance_valid(root):
		return
	var prop := "offset" if root is CanvasLayer else "position"
	if not (root is CanvasLayer or root is CanvasItem):
		return
	# Art direction: no screen shake when the game is already struggling.
	var fps := Engine.get_frames_per_second()
	if fps > 0.0 and fps < 50.0:
		return
	px = minf(px, 10.0)
	var base: Vector2 = _base_value(root, "_fx_sshake", prop)
	var tw := _restart_tween(root, "_fx_sshake_tween")
	var step := func(t: float) -> void:
		if is_instance_valid(root):
			var k := px * pow(1.0 - t, 2.0)
			root.set(prop, base + Vector2(randf_range(-k, k), randf_range(-k, k)))
	tw.tween_method(step, 0.0, 1.0, dur)
	tw.tween_callback(func() -> void: _end_base(root, "_fx_sshake", prop))


func burst(global_pos: Vector2, color: Color, amount := 16) -> void:
	var p := Particles.burst(color, amount)
	_emit(p, global_pos)


func confetti(global_pos: Vector2, amount := 60) -> void:
	var p := Particles.confetti(amount)
	_emit(p, global_pos)


## A label that pops in at `global_pos`, rises ~90 px and fades out (e.g. "+10").
func float_text(global_pos: Vector2, text: String, color: Color = Color("#FFC53D"), font_size := 44) -> void:
	var layer := _fx_layer()
	if layer == null:
		return
	var l := Label.new()
	l.theme = _get_theme()
	l.text = text
	l.add_theme_font_size_override("font_size", font_size)
	l.add_theme_color_override("font_color", color)
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	layer.add_child(l)
	var sz := l.get_combined_minimum_size()
	l.size = sz
	l.pivot_offset = sz / 2.0
	l.position = global_pos - sz / 2.0
	l.scale = Vector2.ONE * 0.6
	var tw := l.create_tween()
	tw.set_parallel(true)
	tw.tween_property(l, "scale", Vector2.ONE, 0.25).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	tw.tween_property(l, "position:y", l.position.y - 90.0, 0.9).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	tw.tween_property(l, "modulate:a", 0.0, 0.35).set_delay(0.55)
	tw.chain().tween_callback(l.queue_free)


# --- legacy helpers (kept for existing callers) -------------------------------------

func animate_card_move(card: Control, target_pos: Vector2) -> void:
	var tween := card.create_tween()
	tween.tween_property(card, "position", target_pos, CARD_MOVE_DURATION) \
		.set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_IN_OUT)


func animate_text_fade(label: Label, text: String, duration: float = TEXT_FADE_DURATION) -> void:
	label.text = text
	label.modulate.a = 0
	var tween := label.create_tween()
	tween.tween_property(label, "modulate:a", 1.0, duration)
	tween.tween_property(label, "modulate:a", 0.0, duration).set_delay(duration)


func animate_text_pop(label: Label, text: String) -> void:
	label.text = text
	label.pivot_offset = label.size / 2.0
	label.scale = Vector2(0.6, 0.6)
	var tween := label.create_tween()
	tween.tween_property(label, "scale", Vector2(1.1, 1.1), 0.15).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	tween.tween_property(label, "scale", Vector2.ONE, 0.1)


func play_win_effect(node: Node2D) -> void:
	var tween := node.create_tween()
	tween.tween_property(node, "scale", Vector2(1.5, 1.5), 0.25).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	tween.tween_property(node, "scale", Vector2(1.0, 1.0), 0.25)


# --- internals -----------------------------------------------------------------------

func _restart_tween(node: Node, key: String) -> Tween:
	if node.has_meta(key):
		var old: Variant = node.get_meta(key)
		if old is Tween and (old as Tween).is_valid():
			(old as Tween).kill()
	var tw := node.create_tween()
	node.set_meta(key, tw)
	return tw


## Value of `prop` before any running effect of this kind touched it.
func _base_value(node: Object, key: String, prop: String) -> Variant:
	var mk := key + "_base"
	if node.has_meta(mk):
		return node.get_meta(mk)
	var v: Variant = node.get(prop)
	node.set_meta(mk, v)
	return v


func _end_base(node: Object, key: String, prop: String) -> void:
	if not is_instance_valid(node):
		return
	var mk := key + "_base"
	if node.has_meta(mk):
		node.set(prop, node.get_meta(mk))
		node.remove_meta(mk)


func _emit(p: CPUParticles2D, global_pos: Vector2) -> void:
	var layer := _fx_layer()
	if layer == null:
		p.free()
		return
	layer.add_child(p)
	p.global_position = global_pos
	p.finished.connect(p.queue_free)
	p.emitting = true


## A CanvasLayer above the UI inside the current scene (dies with the scene).
func _fx_layer() -> CanvasLayer:
	var tree := get_tree()
	if tree == null:
		return null
	var host: Node = tree.current_scene
	if host == null:
		host = tree.root
	var layer := host.get_node_or_null(FX_LAYER_NAME) as CanvasLayer
	if layer == null:
		layer = CanvasLayer.new()
		layer.name = FX_LAYER_NAME
		layer.layer = FX_LAYER
		host.add_child(layer)
	return layer


func _get_theme() -> Theme:
	if _theme == null:
		_theme = load(THEME_PATH)
	return _theme


func _sfx(event_name: String, pitch_var := 0.05) -> void:
	var am := get_node_or_null("/root/AudioManager")
	if am != null:
		am.play(event_name, pitch_var)


# --- dev screenshots (keep: used by the UI review workflow) ----------------------
## F12 saves a PNG of the window to QUEENS_SHOT_DIR (default user://shots).
## If QUEENS_AUTOSHOT="3.5" is set, a screenshot is taken 3.5 s after start
## and the game quits (QUEENS_AUTOSHOT_STAY=1 keeps it running).
## QUEENS_WINDOW="1920x1080" forces a windowed window of that pixel size
## (project.godot asks for fullscreen) so screenshots have a known size;
## QUEENS_VIEW_SIZE="1280x800" sets the logical viewport (content scale size)
## to preview a smaller layout, e.g. Steam Deck, whatever the window is.
var _autoshot_done := false

func _ready() -> void:
	_apply_window_env()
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
	# macOS stops the main loop's drawing while the window is occluded; force a
	# frame so the readback is never stale.
	RenderingServer.force_draw()
	var img := get_viewport().get_texture().get_image()
	img.save_png(path)
	print("screenshot saved: %s (frame %d, %d fps)" % [path, Engine.get_frames_drawn(), int(Engine.get_frames_per_second())])
	return path


func _apply_window_env() -> void:
	var win := OS.get_environment("QUEENS_WINDOW")
	if win.contains("x"):
		var parts := win.split("x")
		var want := Vector2i(int(parts[0]), int(parts[1]))
		var w := get_window()
		w.mode = Window.MODE_WINDOWED
		w.size = want
		# macOS skips rendering an occluded window (stale screenshots): stay on top.
		w.always_on_top = true
		# macOS leaves fullscreen asynchronously: re-apply a few times.
		for i in 4:
			get_tree().create_timer(0.25 * (i + 1)).timeout.connect(func() -> void:
				w.mode = Window.MODE_WINDOWED
				w.size = want
				w.move_to_center())
	var view := OS.get_environment("QUEENS_VIEW_SIZE")
	if view.contains("x"):
		var p := view.split("x")
		var root := get_tree().root
		root.content_scale_mode = Window.CONTENT_SCALE_MODE_CANVAS_ITEMS
		root.content_scale_aspect = Window.CONTENT_SCALE_ASPECT_EXPAND
		root.content_scale_size = Vector2i(int(p[0]), int(p[1]))
