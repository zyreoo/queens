extends Control
## A row of cards laid out by code (no HBoxContainer): each card gets a
## home_position and glides there by itself (see card.gd). Cards are kept
## by id between updates, so a state refresh only adds/removes what changed.

const CARD_SCENE := preload("res://scenes/card.tscn")

signal card_clicked(card: Control)
signal card_drag_moved(card: Control, global_pos: Vector2)
signal card_dropped(card: Control, global_pos: Vector2)

var card_size := Vector2(120, 180)
var spacing := 16.0
var bob := false
## Where new cards fly in from (global position), e.g. the deck. Null = appear in place.
var spawn_global: Variant = null
## Balatro-style fan: the outermost cards rotate by up to this many degrees
## (0 = flat row) and the row bends into an arc: edge cards sit `arc_px`
## lower than the middle one. Rotation goes on the card root (the hit area),
## which card.gd allows.
var fan_degrees := 0.0
var arc_px := 0.0
## Per-card rotation noise, +-degrees, seeded by the card id (brief 1.2).
var jitter_degrees := 2.5
## Selected / drop-target cards rise this fraction of the card height.
var rise_fraction := 0.2
## Of a hand that does not fit, every card shows at least this part of its width.
var min_strip := 0.25
## Where the row is centred while it fits, in px from the left edge (< 0 = the
## middle). A long row moves off this point rather than out of the control.
var centre_x := -1.0
## Shown in the middle of a hand without cards ("" = nothing).
var empty_text := ""
var _empty_note: Label
var _rise_sig := ""

var _cards: Dictionary = {}  # id -> card node
var _order: Array = []


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_PASS
	resized.connect(_layout)


## cards: Array of {id, suit?, rank?} in hand order.
func set_cards(card_list: Array) -> void:
	var ids: Array = []
	for c in card_list:
		if c is Dictionary:
			ids.append(str(c.get("id", "")))
	for id in _cards.keys():
		if not ids.has(id):
			var gone = _cards[id]
			_cards.erase(id)
			gone.queue_free()
	for c in card_list:
		if not (c is Dictionary):
			continue
		var id := str(c.get("id", ""))
		var node = _cards.get(id)
		if node == null:
			node = CARD_SCENE.instantiate()
			add_child(node)
			node.setup(card_size)
			node.bob_enabled = bob
			node.bob_phase = float(_cards.size()) * 0.6
			node.clicked.connect(func(n: Control) -> void: card_clicked.emit(n))
			node.drag_moved.connect(func(n: Control, p: Vector2) -> void: card_drag_moved.emit(n, p))
			node.dropped.connect(func(n: Control, p: Vector2) -> void: card_dropped.emit(n, p))
			_cards[id] = node
			if spawn_global is Vector2:
				node.global_position = spawn_global
				node.mark_placed()
		node.set_card(c)
	_order = ids
	for i in _order.size():
		move_child(_cards[_order[i]], i)
	_show_empty_note()
	_layout()


func _show_empty_note() -> void:
	var empty := _order.is_empty() and not empty_text.is_empty()
	if empty and _empty_note == null:
		_empty_note = Label.new()
		_empty_note.name = "EmptyNote"
		_empty_note.text = empty_text
		_empty_note.theme_type_variation = &"MutedLabel"
		_empty_note.add_theme_font_size_override("font_size", 22)
		_empty_note.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		_empty_note.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		_empty_note.mouse_filter = Control.MOUSE_FILTER_IGNORE
		add_child(_empty_note)
		_empty_note.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	if _empty_note != null:
		_empty_note.visible = empty


## Stable noise in -1..1 from the card id, so a card keeps its tilt all game.
func _jitter_for(id: String) -> float:
	if jitter_degrees <= 0.0:
		return 0.0
	var h := absi(id.hash())
	return (float(h % 2001) / 1000.0 - 1.0) * jitter_degrees


## Raise / lower cards when their selected or highlighted flag changes
## (the screen flips those after set_cards, so the layout re-runs here).
func _process(_delta: float) -> void:
	if _order.is_empty():
		return
	var sig := ""
	for id in _order:
		var node = _cards[id]
		sig += "1" if (node.selected or node.highlighted) else "0"
	if sig != _rise_sig:
		_rise_sig = sig
		_layout()


func get_card(id: String) -> Control:
	return _cards.get(id)


func cards() -> Array:
	var out: Array = []
	for id in _order:
		out.append(_cards[id])
	return out


func count() -> int:
	return _order.size()


## Re-size every card (e.g. compact layout) and lay the hand out again.
func set_card_size(new_size: Vector2) -> void:
	card_size = new_size
	for id in _order:
		_cards[id].setup(new_size)
	_layout()


## Global centre of the card `id`, or of the hand area when the id is unknown.
func card_global_center(id: String) -> Vector2:
	var node = _cards.get(id)
	if node != null:
		return node.get_global_transform() * (card_size / 2.0)
	return get_global_transform() * (size / 2.0)


## How large a card of this hand is on the screen (a big table scales the plaques).
func global_card_size() -> Vector2:
	return card_size * get_global_transform().get_scale()


## Global top-left where the i-th card (0-based) of a hand of n cards rests.
func slot_global_position(i: int, n: int) -> Vector2:
	return get_global_transform() * _slot_position(i, maxi(n, 1))


func _slot_position(i: int, n: int) -> Vector2:
	var step := card_size.x + spacing
	var total := card_size.x + step * (n - 1)
	if total > size.x and n > 1:
		step = maxf(card_size.x * min_strip, (size.x - card_size.x) / float(n - 1))
		total = card_size.x + step * (n - 1)
	var x0 := (size.x - total) / 2.0
	if centre_x >= 0.0:
		x0 = clampf(centre_x - total / 2.0, 0.0, maxf(0.0, size.x - total))
	var y := (size.y - card_size.y) / 2.0
	var t := 0.0 if n <= 1 else (float(i) / float(n - 1)) * 2.0 - 1.0  # -1 .. 1
	return Vector2(x0 + step * i, y + arc_px * t * t)


func _layout() -> void:
	var n := _order.size()
	if n == 0:
		return
	for i in n:
		var node = _cards[_order[i]]
		# Cards overlap when the row would not fit (see _slot_position).
		var home: Vector2 = _slot_position(i, n)
		var raised: bool = node.selected or node.highlighted
		if raised:
			home.y -= card_size.y * rise_fraction
		node.home_position = home
		var t := 0.0 if n <= 1 else (float(i) / float(n - 1)) * 2.0 - 1.0
		node.pivot_offset = Vector2(card_size.x / 2.0, card_size.y)
		node.rotation = deg_to_rad(fan_degrees * t + _jitter_for(_order[i]) * (0.0 if raised else 1.0))
