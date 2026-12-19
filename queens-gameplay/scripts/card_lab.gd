extends Control
## Card juice test bench (not part of the game flow).
##   godot --path . res://scenes/card_lab.tscn
## Keys / buttons: 1 flip all, 2 shake one, 3 fly to centre and back,
## 4 toggle selected, 5 toggle pending.
## QUEENS_LAB_DEMO=hover|drag|fly|flip|states drives the cards with synthetic
## input so an autoshot (QUEENS_AUTOSHOT) captures that state.

const CARD_SCENE := preload("res://scenes/card.tscn")
const CARD_SIZE := Vector2(160, 240)
const DATA := [
	{"id": "lab-back"},
	{"id": "lab-h7", "suit": "Hearts", "rank": 7},
	{"id": "lab-s11", "suit": "Spades", "rank": 11},
	{"id": "lab-h12", "suit": "Hearts", "rank": 12},
	{"id": "lab-c13", "suit": "Clubs", "rank": 13},
	{"id": "lab-d1", "suit": "Diamonds", "rank": 1},
]

var _cards: Array = []
var _row: Control
var _faces_shown := true
var _drag_moves := 0
var _drops := 0
var _clicks := 0
var _info: Label


func _ready() -> void:
	var bg := ColorRect.new()
	bg.color = Color("#0B1A20")
	bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(bg)
	bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

	_row = Control.new()
	_row.mouse_filter = Control.MOUSE_FILTER_PASS
	add_child(_row)
	_row.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

	for i in DATA.size():
		var c: Control = CARD_SCENE.instantiate()
		_row.add_child(c)
		c.setup(CARD_SIZE)
		c.bob_enabled = true
		c.bob_phase = float(i) * 0.6
		c.set_card(DATA[i])
		c.set_interaction(true, true)
		c.clicked.connect(func(_n: Control) -> void: _clicks += 1)
		c.drag_moved.connect(func(_n: Control, _p: Vector2) -> void: _drag_moves += 1)
		c.dropped.connect(func(_n: Control, _p: Vector2) -> void: _drops += 1)
		_cards.append(c)
	_layout()
	for c in _cards:
		c.snap_home()
	resized.connect(_layout)

	var bar := HBoxContainer.new()
	bar.position = Vector2(24, 24)
	bar.add_theme_constant_override("separation", 12)
	add_child(bar)
	for pair in [["1 Flip all", _flip_all], ["2 Shake", _shake_one], ["3 Fly", _fly_one],
			["4 Selected", _toggle_selected], ["5 Pending", _toggle_pending]]:
		var b := Button.new()
		b.text = pair[0]
		b.focus_mode = Control.FOCUS_NONE
		b.pressed.connect(pair[1])
		bar.add_child(b)
	_info = Label.new()
	_info.position = Vector2(24, 70)
	_info.modulate = Color("#8FA39B")
	add_child(_info)

	# Regression check: freshly created cards must not auto-flip.
	for _i in 3:
		await get_tree().process_frame
	var flips: Array = []
	for c in _cards:
		flips.append(c.get("_flip_x"))
	print("LAB spawn flip_x: ", flips)

	var demo := OS.get_environment("QUEENS_LAB_DEMO")
	if not demo.is_empty():
		_run_demo(demo)


func _process(_delta: float) -> void:
	_info.text = "fps %d   drag_moved %d   dropped %d   clicked %d" % [
		Engine.get_frames_per_second(), _drag_moves, _drops, _clicks]


func _layout() -> void:
	var n := _cards.size()
	var step := CARD_SIZE.x + 40.0
	var total := CARD_SIZE.x + step * (n - 1)
	var x0 := (size.x - total) / 2.0
	var y := (size.y - CARD_SIZE.y) / 2.0 + 60.0
	for i in n:
		_cards[i].home_position = Vector2(x0 + step * i, y)


func _unhandled_input(event: InputEvent) -> void:
	if not (event is InputEventKey and event.pressed and not event.echo):
		return
	if not OS.get_environment("QUEENS_LAB_DEMO").is_empty():
		return  # scripted demo: ignore stray keys (the window is on top)
	match (event as InputEventKey).keycode:
		KEY_1: _flip_all()
		KEY_2: _shake_one()
		KEY_3: _fly_one()
		KEY_4: _toggle_selected()
		KEY_5: _toggle_pending()


func _flip_all() -> void:
	# Toggling the face through set_card() triggers play_flip() automatically.
	_faces_shown = not _faces_shown
	for i in _cards.size():
		var d: Dictionary = DATA[i]
		if i == 0:
			_cards[i].play_flip()  # the back card: explicit flip, stays a back
		elif _faces_shown:
			_cards[i].set_card(d)
		else:
			_cards[i].set_card({"id": d["id"]})


func _shake_one() -> void:
	_cards[1].play_shake()


func _fly_one() -> void:
	var c: Control = _cards[2]
	var back: Vector2 = c.global_position
	var centre := get_viewport_rect().size * 0.5 - CARD_SIZE * 0.5 - Vector2(0, 220)
	c.play_fly_to(centre, func() -> void:
		get_tree().create_timer(0.5).timeout.connect(func() -> void:
			c.play_fly_to(back)))


func _toggle_selected() -> void:
	_cards[3].selected = not _cards[3].selected


func _toggle_pending() -> void:
	_cards[5].pending = not _cards[5].pending


# --- scripted demos for screenshots ------------------------------------------

func _run_demo(demo: String) -> void:
	# Wait for the window to settle (macOS fullscreen transition stalls drawing).
	await get_tree().create_timer(2.5).timeout
	match demo:
		"hover":
			_cards[4].highlighted = true
			_cards[3].selected = true
			_cards[5].pending = true
			_cards[1].set_glow(Color("#3BD6FF"))
			# Hover the Jack near its top-right corner.
			var c: Control = _cards[2]
			# Re-push while the real mouse may also be moving over the window.
			for _f in 30:
				_move_mouse(c.global_position + c.size * Vector2(0.9, 0.15))
				await get_tree().process_frame
			print("LAB hover: scale=%.3f lift=%.1f tilt=%s" % [c.get("_hover_scale"), c.get("_lift"), c.get("_tilt")])
			await _slowmo_shot("hover", 0.0)
		"drag":
			var c: Control = _cards[1]
			var start: Vector2 = c.global_position + c.size * 0.5
			_move_mouse(start)
			_button(start, true)
			for i in 40:
				await get_tree().process_frame
				_move_mouse(start + Vector2(18.0 * (i + 1), -6.0 * (i + 1)))
			await get_tree().create_timer(0.05).timeout
			print("LAB drag: drag_moved=%d dropped=%d dragging=%s" % [_drag_moves, _drops, c.is_dragging()])
			if OS.get_environment("QUEENS_LAB_RELEASE") == "1":
				_button(start + Vector2(720, -240), false)
				await get_tree().create_timer(0.1).timeout
				print("LAB drop: drag_moved=%d dropped=%d dragging=%s" % [_drag_moves, _drops, c.is_dragging()])
		"fly":
			_fly_one()
			await _slowmo_shot("fly_mid", 0.2)
		"perf":
			# 17 cards total (4 hands + centre), all bobbing; report fps.
			for i in 11:
				var c: Control = CARD_SCENE.instantiate()
				_row.add_child(c)
				c.setup(Vector2(100, 150))
				c.bob_enabled = true
				var d: Dictionary = DATA[i % DATA.size()].duplicate()
				d["id"] = "perf-%d" % i
				c.set_card(d)
				c.set_interaction(true, true)
				c.home_position = Vector2(120 + i * 150, 140)
				c.snap_home()
			await get_tree().create_timer(2.0).timeout
			print("LAB perf: fps=%d cards=%d" % [Engine.get_frames_per_second(), _row.get_child_count()])
		"flip":
			_flip_all()
			await _slowmo_shot("flip_mid", 0.08)
		"shake":
			_shake_one()
			await _slowmo_shot("shake_mid", 0.06)


## Slow time down right after an action so a mid-animation frame is captured.
func _slowmo_shot(label: String, game_seconds: float) -> void:
	Engine.time_scale = 0.1
	await get_tree().create_timer(game_seconds).timeout
	var fx := get_node_or_null("/root/Effects")
	if fx:
		fx.call("save_screenshot", label)
	Engine.time_scale = 1.0


func _move_mouse(p: Vector2) -> void:
	var e := InputEventMouseMotion.new()
	e.position = p
	e.global_position = p
	get_viewport().push_input(e, true)


func _button(p: Vector2, pressed: bool) -> void:
	var e := InputEventMouseButton.new()
	e.button_index = MOUSE_BUTTON_LEFT
	e.pressed = pressed
	e.position = p
	e.global_position = p
	get_viewport().push_input(e, true)
