extends Control
## DeckStack: the face-down draw pile, with visible thickness.
##
## Up to 6 layers offset by (-1.2, -1.2) px each: the top one is the back
## sprite (assets/card_back-export.png); the ones under it are drawn as paper
## edges (the back art is black, so stacked black sprites would not read as
## thickness), darker toward the bottom. Soft drop shadow under the art; count
## label (m6x11, 22 px) below. Clicking emits `pressed`.
##
## Usage:
##   const DeckStack = preload("res://scripts/ui/deck_stack.gd")
##   var deck := DeckStack.new(); parent.add_child(deck); deck.setup(Vector2(140, 210))
##   deck.pressed.connect(_on_deck_pressed)
##   deck.set_count(Protocol.deck_count(game)); deck.set_glow(my_turn and step == "draw")
##
## Layout: the root's size is card_size + LABEL_HEIGHT (card on top, label
## under it). Position the root freely: bob/punch only move inner children.
##
## API
##   signal pressed                  left click released over the deck
##   setup(card_size)
##   set_count(n)                    0 = dashed empty outline, 1-5 = n layers,
##                                   more = 6; label punches when n changes
##   set_glow(on)                    pulsing gold outline + stronger idle bob
##                                   (your turn to draw)
##   play_draw()                     top card lifts and fades, stack punches
##                                   (call before or after set_count, both ok)
##   top_global_position() -> Vector2   global TOP-LEFT of the top card, i.e.
##                                   where to spawn a card of card_size
##   card_global_rect() -> Rect2     global rect of the card area (no label)
##   var interactive: bool           false = no hover/cursor/pressed (default true)

signal pressed

const BACK_TEXTURE := preload("res://assets/card_back-export.png")
const FONT := preload("res://assets/font/m6x11.ttf")
const CardSlot = preload("res://scripts/ui/card_slot.gd")

const GOLD := Color("#D9A441")   # UI.COLOR_GOLD (Pixel Classic)
const INK := Color("#0A080E")   # UI.COLOR_INK
const TEXT := Color("#F3EAD3")   # UI.COLOR_CREAM
const MUTED := Color("#A89F8A")   # UI.COLOR_MUTED
const MAX_LAYERS := 6
const LAYER_OFFSET := Vector2(-1.2, -1.2)
const LABEL_HEIGHT := 34.0
const RADIUS := 7.0
const BOB_SPEED := 2.0
const BOB_IDLE := 1.5
const BOB_GLOW := 6.0
const HOVER_LIFT := 6.0
const SHADOW_OFFSET := Vector2(5, 7)
const EDGE_DARK := Color(0.30, 0.29, 0.26)
const EDGE_LIGHT := Color(0.62, 0.60, 0.54)

var card_size := Vector2(140, 210)
var count := -1
var interactive := true:
	set(v):
		interactive = v
		mouse_filter = Control.MOUSE_FILTER_STOP if v else Control.MOUSE_FILTER_IGNORE
		mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND if v else Control.CURSOR_ARROW
		focus_mode = Control.FOCUS_ALL if v else Control.FOCUS_NONE

var _glow := false
var _hovered := false
var _pressing := false
var _time := 0.0
var _lift := 0.0
var _glow_amount := 0.0

var _shadow: Panel
var _visual: Control  # bobs and punches; holds layers + glow
var _top: TextureRect
var _glow_node: Control
var _empty_node: Control
var _label: Label
var _punch_tween: Tween
var _label_tween: Tween


func _init() -> void:
	interactive = true
	_shadow = Panel.new()
	_shadow.name = "Shadow"
	_shadow.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(INK, 0.45)
	sb.set_corner_radius_all(int(RADIUS))
	sb.shadow_color = Color(INK, 0.35)
	sb.shadow_size = 10
	_shadow.add_theme_stylebox_override("panel", sb)
	add_child(_shadow)

	_empty_node = Control.new()
	_empty_node.name = "Empty"
	_empty_node.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_empty_node.draw.connect(_draw_empty)
	add_child(_empty_node)

	_visual = Control.new()
	_visual.name = "Visual"
	_visual.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_visual)

	_glow_node = Control.new()
	_glow_node.name = "GlowAndEdges"
	_glow_node.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_glow_node.draw.connect(_draw_under)
	_visual.add_child(_glow_node)

	_top = _make_back()
	_top.name = "Top"
	_visual.add_child(_top)

	_label = Label.new()
	_label.name = "Count"
	_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_label.add_theme_font_override("font", FONT)
	_label.add_theme_font_size_override("font_size", 22)
	_label.add_theme_color_override("font_color", MUTED)
	_label.add_theme_color_override("font_shadow_color", INK)
	_label.add_theme_constant_override("shadow_offset_x", 2)
	_label.add_theme_constant_override("shadow_offset_y", 2)
	add_child(_label)

	mouse_entered.connect(func() -> void: _hovered = true)
	mouse_exited.connect(func() -> void:
		_hovered = false
		_pressing = false)


func _ready() -> void:
	if count < 0:
		setup(card_size)
		set_count(0)


func setup(new_card_size: Vector2) -> void:
	card_size = new_card_size
	custom_minimum_size = card_size + Vector2(0, LABEL_HEIGHT)
	size = custom_minimum_size
	var art := CardSlot.art_rect(card_size)
	_shadow.position = art.position + SHADOW_OFFSET
	_shadow.size = art.size
	_empty_node.size = card_size
	_visual.size = card_size
	_visual.pivot_offset = card_size / 2.0
	_glow_node.size = card_size
	_top.size = card_size
	_top.pivot_offset = card_size / 2.0
	_label.position = Vector2(0, card_size.y + 6)
	_label.size = Vector2(card_size.x, LABEL_HEIGHT - 6)
	_label.pivot_offset = _label.size / 2.0
	_apply_layers()


func set_count(n: int) -> void:
	n = maxi(n, 0)
	var changed := n != count and count >= 0
	count = n
	_label.text = "Deck %d" % n if n > 0 else "Empty"
	_apply_layers()
	if changed:
		_punch_label()


func set_glow(on: bool) -> void:
	_glow = on
	_label.add_theme_color_override("font_color", GOLD if on else MUTED)


func play_draw() -> void:
	# Works whether it is called before or after set_count(new): when the
	# stack is already empty the ghost still lifts off the empty outline.
	# Ghost of the top card lifts off and fades.
	var ghost := _make_back()
	ghost.size = card_size
	ghost.pivot_offset = card_size / 2.0
	ghost.position = _top.position
	_visual.add_child(ghost)
	var gt := ghost.create_tween().set_parallel(true)
	gt.tween_property(ghost, "position:y", ghost.position.y - 26.0, 0.22).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	gt.tween_property(ghost, "scale", Vector2(1.12, 1.12), 0.22).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	gt.tween_property(ghost, "modulate:a", 0.0, 0.22).set_ease(Tween.EASE_IN)
	gt.chain().tween_callback(ghost.queue_free)
	# Stack punch.
	if _punch_tween != null and _punch_tween.is_valid():
		_punch_tween.kill()
	_visual.scale = Vector2(0.93, 0.93)
	_punch_tween = _visual.create_tween()
	_punch_tween.tween_property(_visual, "scale", Vector2.ONE, 0.3).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)


func top_global_position() -> Vector2:
	return _top.global_position


func card_global_rect() -> Rect2:
	return Rect2(global_position, card_size)


func _visible_layers() -> int:
	return clampi(count, 0, MAX_LAYERS) if count <= 5 else MAX_LAYERS


func _apply_layers() -> void:
	var n := _visible_layers()
	_top.visible = n > 0
	_top.position = LAYER_OFFSET * float(maxi(n - 1, 0))
	_shadow.visible = n > 0
	_empty_node.visible = n == 0
	_empty_node.queue_redraw()
	_glow_node.queue_redraw()


func _make_back() -> TextureRect:
	var tr := TextureRect.new()
	tr.texture = BACK_TEXTURE
	tr.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	tr.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	tr.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return tr


func _punch_label() -> void:
	if _label_tween != null and _label_tween.is_valid():
		_label_tween.kill()
	_label.scale = Vector2(1.3, 1.3)
	_label_tween = _label.create_tween()
	_label_tween.tween_property(_label, "scale", Vector2.ONE, 0.25).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)


func _process(delta: float) -> void:
	_time += delta
	var prev_glow := _glow_amount
	_glow_amount = move_toward(_glow_amount, 1.0 if _glow else 0.0, delta / 0.2)
	var target_lift := HOVER_LIFT if (_hovered and interactive and count > 0) else 0.0
	_lift = lerpf(_lift, target_lift, 1.0 - exp(-14.0 * delta))
	var amp := lerpf(BOB_IDLE, BOB_GLOW, _glow_amount)
	var bob := sin(_time * BOB_SPEED) * amp
	_visual.position = Vector2(0, bob - _lift)
	# Shadow stays on the table, grows as the stack rises.
	_shadow.position = CardSlot.art_rect(card_size).position + SHADOW_OFFSET \
		+ Vector2(1, 1.5) * (_lift - bob * 0.5) * 0.5
	if _glow_amount > 0.0 or prev_glow > 0.0:
		_glow_node.queue_redraw()


func _draw_under() -> void:
	var n := _visible_layers()
	if n <= 0:
		return
	var art := CardSlot.art_rect(card_size)
	# Paper edges of the cards under the top one, bottom first.
	for i in n - 1:
		var f := float(i) / float(maxi(n - 2, 1))
		var c := EDGE_DARK.lerp(EDGE_LIGHT, f)
		if i % 2 == 1:
			c = c.darkened(0.12)
		var sb := StyleBoxFlat.new()
		sb.bg_color = c
		sb.set_corner_radius_all(int(RADIUS))
		_glow_node.draw_style_box(sb, Rect2(art.position + LAYER_OFFSET * float(i), art.size))
	if _glow_amount > 0.0:
		# Outline wraps the whole stack (bottom layer to top layer).
		var top_art := Rect2(art.position + _top.position, art.size)
		var rect := top_art.merge(art).grow(4.0)
		var pulse := 0.5 + 0.5 * sin(_time * 4.2)
		CardSlot.draw_glow_ring(_glow_node, rect, RADIUS + 3.0, Color(GOLD, (0.35 + 0.35 * pulse) * _glow_amount),
			10.0 + 8.0 * pulse)
		var line := StyleBoxFlat.new()
		line.draw_center = false
		line.border_color = Color(GOLD, (0.8 + 0.2 * pulse) * _glow_amount)
		line.set_border_width_all(3)
		line.set_corner_radius_all(int(RADIUS + 3.0))
		line.anti_aliasing = false
		_glow_node.draw_style_box(line, rect)


func _draw_empty() -> void:
	var rect := CardSlot.art_rect(card_size)
	var fill := StyleBoxFlat.new()
	fill.bg_color = Color(INK, 0.3)
	fill.set_corner_radius_all(int(RADIUS))
	_empty_node.draw_style_box(fill, rect)
	CardSlot.draw_dashed_round_rect(_empty_node, rect, RADIUS, Color(TEXT, 0.25), 3.0, 12.0, 8.0)


func _gui_input(event: InputEvent) -> void:
	if interactive and event.is_action_pressed("ui_accept"):
		pressed.emit()
		accept_event()
		return
	if not interactive:
		return
	if event is InputEventMouseButton and (event as InputEventMouseButton).button_index == MOUSE_BUTTON_LEFT:
		var mb := event as InputEventMouseButton
		if mb.pressed:
			_pressing = true
		elif _pressing:
			_pressing = false
			if Rect2(Vector2.ZERO, size).has_point(mb.position):
				pressed.emit()
		accept_event()
