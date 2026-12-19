extends Control
## Table lab: a sandbox for the table background and props.
## Run: Godot --path . res://scenes/table_lab.tscn
##
## Keys: G deck glow | R draw (deck pops, count -1) | D push a random discard
##       S cycle slot idle/active/target | T discard drop-target | H drop hover
##       M cycle background mood | P red pulse | click the deck = draw
## Env:  QUEENS_LAB_DEMO=1 -> after 0.8 s: glow on, slot active, discard drop
##       target, push a card, gold mood + pulse (for autoshots).
##       QUEENS_LAB_DEMO=2 -> slot target, drop hover, red mood + pulse, deck 0.
##       QUEENS_LAB_DEMO=3 -> self-test: synthetic click on the deck, 6 pushes,
##       set_cards re-render; prints "SELFTEST ..." lines to stdout.
##       QUEENS_LAB_WINDOW=1280x800 -> try to force a windowed size. NOTE: on
##       macOS with window/size/mode=3 (fullscreen) this had no effect in
##       testing, nor did --windowed --resolution; use QUEENS_LAB_STRETCH below.
##       QUEENS_LAB_STRETCH=1 -> apply stretch canvas_items/expand at 1920x1080
##       (what ART-DIRECTION section 8 asks of project.godot) for this run only.
##       QUEENS_LAB_STRETCH=1280x800 -> same with that base size: the viewport
##       is then 1280x800 logical px whatever the window, i.e. a Steam Deck
##       layout check even when the OS keeps the window fullscreen.
## FPS is shown top-left and printed to stdout once a second ("FPS n").

const TableBackground = preload("res://scripts/ui/table_background.gd")
const DeckStack = preload("res://scripts/ui/deck_stack.gd")
const DiscardPile = preload("res://scripts/ui/discard_pile.gd")
const CardSlot = preload("res://scripts/ui/card_slot.gd")
const FONT := preload("res://assets/font/m6x11.ttf")

const CARD_SIZE := Vector2(140, 210)
const GAP := 60.0
const SUITS := ["Clubs", "Diamonds", "Hearts", "Spades"]
const GOLD := Color(1.0, 0.773, 0.239)
const RED := Color(1.0, 0.294, 0.361)
const CYAN := Color(0.231, 0.839, 1.0)
const MAGENTA := Color(0.878, 0.357, 1.0)

var _bg: Control
var _deck: Control
var _pile: Control
var _slot: Control
var _fps: Label
var _info: Label
var _deck_count := 30
var _next_id := 100
var _slot_states := ["idle", "active", "target"]
var _slot_index := 0
var _moods := [Color(0, 0, 0, 0), GOLD, RED, CYAN, MAGENTA]
var _mood_index := 0
var _target := false
var _hover := false
var _fps_timer := 0.0


func _ready() -> void:
	_apply_window_env()
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_bg = TableBackground.create()
	add_child(_bg)

	var center := Control.new()
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(center)
	center.set_anchors_and_offsets_preset(Control.PRESET_CENTER, Control.PRESET_MODE_KEEP_SIZE)
	var top := -CARD_SIZE.y / 2.0 - 20.0

	_slot = CardSlot.new()
	center.add_child(_slot)
	_slot.setup(CARD_SIZE)
	_slot.position = Vector2(-CARD_SIZE.x / 2.0, top)

	_deck = DeckStack.new()
	center.add_child(_deck)
	_deck.setup(CARD_SIZE)
	_deck.position = Vector2(-CARD_SIZE.x * 1.5 - GAP, top)
	_deck.set_count(_deck_count)
	_deck.pressed.connect(_draw_card)

	_pile = DiscardPile.new()
	center.add_child(_pile)
	_pile.setup(CARD_SIZE)
	_pile.position = Vector2(CARD_SIZE.x / 2.0 + GAP, top)
	_pile.set_cards([
		{"id": "c1", "suit": "Hearts", "rank": 7},
		{"id": "c2", "suit": "Spades", "rank": 12},
		{"id": "c3", "suit": "Diamonds", "rank": 3},
	])

	_fps = _label("", 22, Color(0.953, 0.937, 0.894))
	_fps.position = Vector2(16, 12)
	add_child(_fps)
	_info = _label("G glow  R draw  D discard  S slot  T drop target  H hover  M mood  P pulse", 22,
		Color(0.561, 0.639, 0.608))
	add_child(_info)
	_info.set_anchors_and_offsets_preset(Control.PRESET_CENTER_BOTTOM, Control.PRESET_MODE_MINSIZE, 24)
	_info.grow_horizontal = Control.GROW_DIRECTION_BOTH

	var demo := OS.get_environment("QUEENS_LAB_DEMO")
	if not demo.is_empty():
		get_tree().create_timer(0.8).timeout.connect(_run_demo.bind(int(demo)))


func _apply_window_env() -> void:
	var win := OS.get_environment("QUEENS_LAB_WINDOW")
	if win.contains("x"):
		var parts := win.split("x")
		var want := Vector2i(int(parts[0]), int(parts[1]))
		var win_node := get_window()
		win_node.mode = Window.MODE_WINDOWED
		# macOS leaves fullscreen asynchronously: re-apply the size a few frames later.
		for i in 3:
			get_tree().create_timer(0.2 * (i + 1)).timeout.connect(func() -> void:
				win_node.mode = Window.MODE_WINDOWED
				win_node.size = want
				win_node.move_to_center())
	var stretch := OS.get_environment("QUEENS_LAB_STRETCH")
	if not stretch.is_empty():
		var base := Vector2i(1920, 1080)
		if stretch.contains("x"):
			var p := stretch.split("x")
			base = Vector2i(int(p[0]), int(p[1]))
		var root := get_tree().root
		root.content_scale_mode = Window.CONTENT_SCALE_MODE_CANVAS_ITEMS
		root.content_scale_aspect = Window.CONTENT_SCALE_ASPECT_EXPAND
		root.content_scale_size = base


func _label(text: String, font_size: int, color: Color) -> Label:
	var l := Label.new()
	l.text = text
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	l.add_theme_font_override("font", FONT)
	l.add_theme_font_size_override("font_size", font_size)
	l.add_theme_color_override("font_color", color)
	l.add_theme_color_override("font_shadow_color", Color(0.024, 0.063, 0.059))
	l.add_theme_constant_override("shadow_offset_x", 2)
	l.add_theme_constant_override("shadow_offset_y", 2)
	return l


func _run_demo(mode: int) -> void:
	if mode == 3:
		_self_test()
		return
	if mode == 2:
		_slot.set_state("target")
		_pile.set_drop_target(true)
		_pile.set_drop_hover(true)
		_deck.set_count(0)
		_bg.set_mood(RED, 0.6)
		_bg.pulse(RED)
	else:
		_deck.set_glow(true)
		_slot.set_state("active")
		_pile.set_drop_target(true)
		_push_random()
		_bg.set_mood(GOLD, 0.5)
		_bg.pulse(GOLD)


func _self_test() -> void:
	var presses := [0]
	_deck.pressed.connect(func() -> void: presses[0] += 1)
	# Viewport coords -> window coords (differs when QUEENS_LAB_STRETCH is set).
	var at: Vector2 = get_viewport().get_screen_transform() * _deck.card_global_rect().get_center()
	for down in [true, false]:
		var ev := InputEventMouseButton.new()
		ev.button_index = MOUSE_BUTTON_LEFT
		ev.pressed = down
		ev.position = at
		ev.global_position = at
		Input.parse_input_event(ev)
	await get_tree().process_frame
	await get_tree().process_frame
	print("SELFTEST deck pressed=%d count=%d top=%s" % [presses[0], _deck.count, _deck.top_global_position()])
	for i in 6:
		_push_random()
	var kids := 0
	for c in _pile.get_children():
		if c.has_method("set_card") and not c.is_queued_for_deletion():
			kids += 1
	var top_id: String = _pile.top_card().get("card_id")
	var rot_before: float = _pile.top_card().rotation_degrees
	var list: Array = []
	for id in _pile.get("_order"):
		var n: Control = _pile.get("_cards")[id]
		list.append({"id": id, "suit": n.get("suit"), "rank": n.get("rank")})
	_pile.set_cards(list)
	print("SELFTEST pile cards=%d top=%s stable_rot=%s drop_rect=%s" % [kids, top_id,
		is_equal_approx(rot_before, _pile.top_card().rotation_degrees), _pile.get_drop_rect()])
	_pile.set_cards([])
	print("SELFTEST pile emptied children_cards_pending_free=%s" % _pile.top_card())


func _process(delta: float) -> void:
	_fps_timer += delta
	_fps.text = "FPS %d" % Engine.get_frames_per_second()
	if _fps_timer >= 1.0:
		_fps_timer = 0.0
		print("FPS %d  (%dx%d)" % [Engine.get_frames_per_second(), int(size.x), int(size.y)])


func _unhandled_input(event: InputEvent) -> void:
	if not (event is InputEventKey and event.pressed and not event.echo):
		return
	match (event as InputEventKey).keycode:
		KEY_G:
			_deck.set_glow(not _deck.get("_glow"))
		KEY_R:
			_draw_card()
		KEY_D:
			_push_random()
		KEY_S:
			_slot_index = (_slot_index + 1) % _slot_states.size()
			_slot.set_state(_slot_states[_slot_index])
		KEY_T:
			_target = not _target
			_pile.set_drop_target(_target)
		KEY_H:
			_hover = not _hover
			_pile.set_drop_hover(_hover)
		KEY_M:
			_mood_index = (_mood_index + 1) % _moods.size()
			var c: Color = _moods[_mood_index]
			_bg.set_mood(c, 0.0 if c.a == 0.0 else 0.5)
		KEY_P:
			_bg.pulse(RED)


func _draw_card() -> void:
	if _deck_count <= 0:
		_deck_count = 30
		_deck.set_count(_deck_count)
		return
	_deck.play_draw()
	_deck_count -= 1
	_deck.set_count(_deck_count)


func _push_random() -> void:
	_next_id += 1
	_pile.push_card({"id": "lab%d" % _next_id, "suit": SUITS[randi() % SUITS.size()], "rank": randi_range(1, 13)})
