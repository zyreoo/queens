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


func _layout() -> void:
	var n := _order.size()
	if n == 0:
		return
	var step := card_size.x + spacing
	var total := card_size.x + step * (n - 1)
	if total > size.x and n > 1:
		# Overlap the cards so the hand always fits.
		step = maxf(card_size.x * 0.25, (size.x - card_size.x) / float(n - 1))
		total = card_size.x + step * (n - 1)
	var x0 := (size.x - total) / 2.0
	var y := (size.y - card_size.y) / 2.0
	for i in n:
		var node = _cards[_order[i]]
		node.home_position = Vector2(x0 + step * i, y)
