extends TextureButton
## One card on screen: visuals and mouse input only. No game rules, no
## networking. The owner (HandView) decides what clicks and drops mean.
##
## Movement: the card glides toward `home_position` every frame (_process),
## with an optional idle bob, so layouts can simply set home_position.

signal clicked(card: Control)
signal drag_moved(card: Control, global_pos: Vector2)
signal dropped(card: Control, global_pos: Vector2)

const BACK_TEXTURE_PATH := "res://assets/card_back-export.png"
const DRAG_THRESHOLD := 10.0
const FOLLOW_SPEED := 14.0
const BOB_SPEED := 2.0
const BOB_AMPLITUDE := 5.0
const HOVER_LIFT := 18.0

static var _texture_cache: Dictionary = {}

var card_id := ""
var suit := ""
var rank := 0
var face_up := false

## Can be dragged (to play it).
var draggable := false
## Emits `clicked` on a short click (initial selection, King reveal).
var clickable := false
## Lifted and tinted to show it is selected.
var selected := false:
	set(v):
		selected = v
		_refresh_tint()
## Greyed out while an action on it waits for the server.
var pending := false:
	set(v):
		pending = v
		_refresh_tint()
## Highlighted (e.g. the card drawn this turn).
var highlighted := false:
	set(v):
		highlighted = v
		_refresh_tint()

var home_position := Vector2.ZERO
var bob_enabled := false
var bob_phase := 0.0

var _pressing := false
var _dragging := false
var _press_pos := Vector2.ZERO
var _drag_offset := Vector2.ZERO
var _hovered := false
var _time := 0.0
var _snapped := false


func _ready() -> void:
	# card.tscn carries editor defaults (min size, scale); size comes from the owner.
	custom_minimum_size = Vector2.ZERO
	scale = Vector2.ONE
	ignore_texture_size = true
	stretch_mode = TextureButton.STRETCH_KEEP_ASPECT_CENTERED
	focus_mode = Control.FOCUS_NONE
	mouse_entered.connect(func() -> void: _hovered = true)
	mouse_exited.connect(func() -> void: _hovered = false)
	_update_texture()
	_refresh_interaction()


func setup(card_size: Vector2) -> void:
	# Clear card.tscn's minimum size first, or `size` is clamped to it.
	custom_minimum_size = Vector2.ZERO
	scale = Vector2.ONE
	size = card_size
	pivot_offset = card_size / 2.0


## data: {id, suit?, rank?}. A card without suit/rank is shown face down.
func set_card(data: Dictionary) -> void:
	card_id = str(data.get("id", ""))
	var s: Variant = data.get("suit", "")
	var r: Variant = data.get("rank", 0)
	suit = "" if s == null else str(s)
	rank = 0 if r == null else int(r)
	face_up = rank > 0 and not suit.is_empty()
	_update_texture()


func set_interaction(can_drag: bool, can_click: bool) -> void:
	draggable = can_drag
	clickable = can_click
	_refresh_interaction()


## Jump to home_position without gliding (for freshly created cards).
func snap_home() -> void:
	position = home_position
	_snapped = true


## The card was placed by its owner (e.g. at the deck); glide from there.
func mark_placed() -> void:
	_snapped = true


func is_dragging() -> bool:
	return _dragging


func _process(delta: float) -> void:
	_time += delta
	if _dragging:
		return
	var target := home_position
	if bob_enabled:
		target.y += sin(_time * BOB_SPEED + bob_phase) * BOB_AMPLITUDE
	if selected or (_hovered and (draggable or clickable)):
		target.y -= HOVER_LIFT
	if not _snapped:
		snap_home()
	position = position.lerp(target, 1.0 - exp(-FOLLOW_SPEED * delta))


func _gui_input(event: InputEvent) -> void:
	if not (draggable or clickable):
		return
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		var mb := event as InputEventMouseButton
		if mb.pressed:
			_pressing = true
			_press_pos = mb.global_position
			_drag_offset = global_position - mb.global_position
		elif _pressing:
			_pressing = false
			if _dragging:
				_dragging = false
				z_index = 0
				scale = Vector2.ONE
				dropped.emit(self, mb.global_position)
			elif clickable and _press_pos.distance_to(mb.global_position) < DRAG_THRESHOLD:
				clicked.emit(self)
		accept_event()
	elif event is InputEventMouseMotion and _pressing:
		var mm := event as InputEventMouseMotion
		if not _dragging and draggable and _press_pos.distance_to(mm.global_position) > DRAG_THRESHOLD:
			_dragging = true
			z_index = 100
			scale = Vector2(1.08, 1.08)
		if _dragging:
			global_position = mm.global_position + _drag_offset
			drag_moved.emit(self, mm.global_position)
		accept_event()


## Cancel a drag in progress (e.g. the turn ended while dragging).
func cancel_drag() -> void:
	_pressing = false
	if _dragging:
		_dragging = false
		z_index = 0
		scale = Vector2.ONE


func _update_texture() -> void:
	if not is_inside_tree():
		return
	texture_normal = _texture_for(suit, rank) if face_up else _load_cached(BACK_TEXTURE_PATH)


func _refresh_interaction() -> void:
	if draggable or clickable:
		mouse_filter = Control.MOUSE_FILTER_STOP
		mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	else:
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		mouse_default_cursor_shape = Control.CURSOR_ARROW
		cancel_drag()


func _refresh_tint() -> void:
	if pending:
		modulate = Color(0.6, 0.6, 0.6, 0.8)
	elif selected:
		modulate = Color(1.0, 1.0, 0.7)
	elif highlighted:
		modulate = Color(1.0, 0.95, 0.75)
	else:
		modulate = Color.WHITE


static func face_path(card_suit: String, card_rank: int) -> String:
	# good_cards/ files are named "<Suit> <rank>.png", e.g. "Hearts 12.png".
	return "res://good_cards/%s %d.png" % [card_suit.capitalize(), card_rank]


static func _texture_for(card_suit: String, card_rank: int) -> Texture2D:
	var path := face_path(card_suit, card_rank)
	if not ResourceLoader.exists(path):
		push_warning("Missing card texture %s" % path)
		return _load_cached(BACK_TEXTURE_PATH)
	return _load_cached(path)


static func _load_cached(path: String) -> Texture2D:
	if not _texture_cache.has(path):
		_texture_cache[path] = load(path)
	return _texture_cache[path]
