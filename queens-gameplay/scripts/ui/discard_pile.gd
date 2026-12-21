extends Control
## DiscardPile: the last (up to 4) played cards, messily stacked.
##
## Each card (res://scenes/card.tscn) gets a random offset (±6 px) and rotation
## (±5°) seeded by its id, so re-renders never reshuffle the pile. The newest
## card is on top and crisp (full brightness, half the mess); older ones are
## slightly darker. An empty pile shows a faint dashed outline.
##
## Usage:
##   const DiscardPile = preload("res://scripts/ui/discard_pile.gd")
##   var pile := DiscardPile.new(); parent.add_child(pile); pile.setup(Vector2(140, 210))
##   pile.set_cards(recent_discards)      # on every game_state
##   pile.push_card(card_dict)            # when a card lands (after its fly)
##
## The root's size is card_size; position it freely (only children animate).
##
## API
##   setup(card_size)
##   set_cards(list: Array)          up to 4 most recent {id, suit?, rank?},
##                                   newest LAST; nodes are kept by id (no
##                                   re-animation); extra entries are trimmed
##   push_card(dict)                 adds dict on top with a landing punch
##                                   (1.15 -> 1, TRANS_BACK) and 6 dust particles
##   set_drop_target(on)             dashed gold marching outline (drop zone)
##   set_drop_hover(on)              brighter gold fill while a card hovers it
##   get_drop_rect() -> Rect2        global rect for hit testing (the visible
##                                   card art, grown by the outline padding)
##   top_card() -> Control           the newest card node or null
##   card_global_position() -> Vector2   global top-left where a landing card goes

const CARD_SCENE := preload("res://scenes/card.tscn")
const CardSlot = preload("res://scripts/ui/card_slot.gd")

const MAX_CARDS := 4
const MAX_OFFSET := 6.0
const MAX_ROTATION_DEG := 5.0
const TOP_MESS := 0.5  # the top card keeps this fraction of its mess
const GOLD := Color("#D9A441")   # UI.COLOR_GOLD (Pixel Classic)
const TEXT := Color("#F3EAD3")   # UI.COLOR_CREAM
const INK := Color("#0A080E")   # UI.COLOR_INK
const RADIUS := 10.0
const OUTLINE_PAD := 14.0

var card_size := Vector2(140, 210)

var _cards: Dictionary = {}  # id -> card node
var _order: Array = []  # ids, oldest first
var _drop_target := false
var _drop_hover := false
var _time := 0.0
var _land_tween: Tween
var _overlay: Control  # drop-target dashes, drawn above the cards


func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_overlay = Control.new()
	_overlay.name = "DropOverlay"
	_overlay.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_overlay.z_index = 2
	_overlay.draw.connect(_draw_overlay)
	add_child(_overlay)


func _ready() -> void:
	set_process(_drop_target)


func setup(new_card_size: Vector2) -> void:
	card_size = new_card_size
	custom_minimum_size = card_size
	size = card_size
	_overlay.size = card_size
	for id in _order:
		_cards[id].setup(card_size)
	_layout()
	queue_redraw()


func set_cards(list: Array) -> void:
	var dicts: Array = []
	for c in list:
		if c is Dictionary:
			dicts.append(c)
	if dicts.size() > MAX_CARDS:
		dicts = dicts.slice(dicts.size() - MAX_CARDS)
	var ids: Array = []
	for d in dicts:
		ids.append(str(d.get("id", "")))
	for id in _cards.keys():
		if not ids.has(id):
			_cards[id].queue_free()
			_cards.erase(id)
	for d in dicts:
		var id := str(d.get("id", ""))
		var card: Control = _cards.get(id)
		if card == null:
			card = _make_card(d)
			_cards[id] = card
		elif card.get("rank") != _rank_of(d) or card.get("suit") != _suit_of(d):
			card.set_card(d)
	_order = ids
	_layout()
	queue_redraw()


func push_card(data: Dictionary) -> void:
	var new_id := str(data.get("id", ""))
	var list: Array = []
	for id in _order:
		if id == new_id:
			continue
		var node: Control = _cards[id]
		list.append({"id": id, "suit": node.get("suit"), "rank": node.get("rank")})
	list.append(data)
	set_cards(list)
	var top := top_card()
	if top == null:
		return
	if top.has_method("play_land"):
		top.call("play_land")  # card.gd's own 1.15 -> 1.0 TRANS_BACK punch
	else:
		if _land_tween != null and _land_tween.is_valid():
			_land_tween.kill()
		top.scale = Vector2(1.15, 1.15)
		_land_tween = top.create_tween()
		_land_tween.tween_property(top, "scale", Vector2.ONE, 0.28).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	_spawn_dust()


func set_drop_target(on: bool) -> void:
	_drop_target = on
	if not on:
		_drop_hover = false
	set_process(on)
	queue_redraw()
	_overlay.queue_redraw()


func set_drop_hover(on: bool) -> void:
	_drop_hover = on and _drop_target
	queue_redraw()


func get_drop_rect() -> Rect2:
	var art := CardSlot.art_rect(card_size).grow(OUTLINE_PAD)
	return Rect2(global_position + art.position, art.size)


func top_card() -> Control:
	if _order.is_empty():
		return null
	return _cards.get(_order[-1])


func card_global_position() -> Vector2:
	return global_position


func _process(delta: float) -> void:
	_time += delta
	queue_redraw()
	_overlay.queue_redraw()


func _draw() -> void:
	var rect := CardSlot.art_rect(card_size)
	if _drop_target:
		var r := rect.grow(OUTLINE_PAD)
		var pulse := 0.5 + 0.5 * sin(_time * 5.0)
		var fill := StyleBoxFlat.new()
		fill.bg_color = Color(GOLD, (0.14 if _drop_hover else 0.04) + 0.04 * pulse)
		fill.set_corner_radius_all(int(RADIUS))
		draw_style_box(fill, r)
		CardSlot.draw_glow_ring(self, r, RADIUS, Color(GOLD, (0.5 if _drop_hover else 0.22) + 0.1 * pulse),
			14.0 if _drop_hover else 8.0)
	elif _order.is_empty():
		var fill := StyleBoxFlat.new()
		fill.bg_color = Color(INK, 0.25)
		fill.set_corner_radius_all(int(RADIUS))
		draw_style_box(fill, rect)
		CardSlot.draw_dashed_round_rect(self, rect, RADIUS, Color(TEXT, 0.25), 3.0, 12.0, 8.0)


func _draw_overlay() -> void:
	if not _drop_target:
		return
	var r := CardSlot.art_rect(card_size).grow(OUTLINE_PAD)
	CardSlot.draw_dashed_round_rect(_overlay, r, RADIUS, Color(GOLD, 1.0 if _drop_hover else 0.85),
		4.0 if _drop_hover else 3.0, 12.0, 8.0, _time * 30.0)


func _make_card(d: Dictionary) -> Control:
	var card: Control = CARD_SCENE.instantiate()
	# set_card BEFORE entering the tree: card.gd then shows the face directly
	# instead of playing a flip from the back.
	card.set_card(d)
	add_child(card)
	card.setup(card_size)
	card.set_interaction(false, false)
	card.set("bob_enabled", false)
	return card


func _layout() -> void:
	for i in _order.size():
		var id: String = _order[i]
		var card: Control = _cards[id]
		var is_top := i == _order.size() - 1
		var rng := RandomNumberGenerator.new()
		rng.seed = hash(id)
		var off := Vector2(rng.randf_range(-MAX_OFFSET, MAX_OFFSET), rng.randf_range(-MAX_OFFSET, MAX_OFFSET))
		var rot := rng.randf_range(-MAX_ROTATION_DEG, MAX_ROTATION_DEG)
		if is_top:
			off *= TOP_MESS
			rot *= TOP_MESS
		move_child(card, i)
		card.set("home_position", off)
		card.call("snap_home")
		card.rotation_degrees = rot
		var depth := _order.size() - 1 - i
		var shade := 1.0 - 0.12 * float(depth)
		card.self_modulate = Color(shade, shade, shade)


func _spawn_dust() -> void:
	var p := CPUParticles2D.new()
	p.one_shot = true
	p.amount = 6
	p.explosiveness = 1.0
	p.lifetime = 0.45
	p.local_coords = true
	p.emission_shape = CPUParticles2D.EMISSION_SHAPE_DIRECTED_POINTS
	var h := card_size / 2.0
	p.emission_points = PackedVector2Array([
		Vector2(-h.x, -h.y * 0.3), Vector2(-h.x, h.y * 0.5), Vector2(h.x, -h.y * 0.3),
		Vector2(h.x, h.y * 0.5), Vector2(-h.x * 0.4, h.y), Vector2(h.x * 0.4, h.y)])
	p.emission_normals = PackedVector2Array([
		Vector2(-1, -0.2), Vector2(-1, 0.3), Vector2(1, -0.2),
		Vector2(1, 0.3), Vector2(-0.3, 1), Vector2(0.3, 1)])
	p.spread = 20.0
	p.gravity = Vector2.ZERO
	p.initial_velocity_min = 60.0
	p.initial_velocity_max = 120.0
	p.damping_min = 180.0
	p.damping_max = 240.0
	p.scale_amount_min = 4.0
	p.scale_amount_max = 7.0
	var curve := Curve.new()
	curve.add_point(Vector2(0, 1))
	curve.add_point(Vector2(1, 0.3))
	p.scale_amount_curve = curve
	var grad := Gradient.new()
	grad.set_color(0, Color(TEXT, 0.7))
	grad.set_color(1, Color(TEXT, 0.0))
	p.color_ramp = grad
	p.position = h
	p.z_index = 1
	add_child(p)
	p.emitting = true
	p.finished.connect(p.queue_free)


static func _rank_of(d: Dictionary) -> int:
	var r: Variant = d.get("rank", 0)
	return 0 if r == null else int(r)


static func _suit_of(d: Dictionary) -> String:
	var s: Variant = d.get("suit", "")
	return "" if s == null else str(s)
