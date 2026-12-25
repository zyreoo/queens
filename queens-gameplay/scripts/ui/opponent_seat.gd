extends PanelContainer
## An opponent's plaque around the table (ART-DIRECTION §6.2): felt panel with
## a 2 px border, name, card-count chip, a face-down fan of their cards.
## - their turn: cyan pulsing border and a "▶" chip;
## - disconnected: the plaque dims and a red chip counts down `disconnected_until`;
## - Jack target: red glow border, their cards become clickable (card_clicked).
##
## Usage: var seat := OpponentSeat.new(); add_child(seat)
##        seat.update_seat(id, name, hand, info, is_turn, status_text)
##        seat.set_target(true)            # red outline + clickable cards
##        seat.card_global_center(card_id)
##
## A table with more than 3 opponents gives the plaque another shape (seat_layout.gd)
## and scales its holder, so everything global here goes through the transform.

const Protocol = preload("res://scripts/protocol.gd")
const UI = preload("res://scripts/ui/ui.gd")
const Device = preload("res://scripts/device.gd")
const HandView = preload("res://scripts/ui/hand_view.gd")
const SeatLayout = preload("res://scripts/ui/seat_layout.gd")

signal card_clicked(seat: PanelContainer, card: Control)
## Same event with the player id (UI-HOOKS.md name).
signal card_picked(player_id: String, card: Control)

const SEAT_SIZE := Vector2(340, 196)
const OPP_CARD_SIZE := Vector2(58, 87)
const PULSE_SPEED := 4.2
const NAME_MIN_W := 70.0
const LOCKED_TINT := Color(0.55, 0.55, 0.62)

var player_id := ""
var hand_view  # HandView
var shape := SeatLayout.Shape.FULL

var _name_row: HBoxContainer
var _chip_row: HBoxContainer       # the chips of a slim plaque or a tile
var _name_label: Label
var _count_chip: PanelContainer
var _turn_chip: PanelContainer
var _dc_chip: PanelContainer
var _tag_chip: PanelContainer      # BOT / AUTO
var _lock_chip: PanelContainer     # LOCKED: called QUEENS, nothing may touch the hand
var _timer_chip: PanelContainer    # countdown_chip.gd
var _status_label: Label
var _style: StyleBoxFlat
var _is_turn := false
var _is_target := false
var _disconnected_until := 0.0
var _time := 0.0
var _dim := 1.0
var _away_text := "AWAY"
var _is_locked := false
var _is_caller := false
var _is_away := false
var _has_tag := false


func _init() -> void:
	custom_minimum_size = SEAT_SIZE
	size = SEAT_SIZE
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	minimum_size_changed.connect(func() -> void: _refit.call_deferred())
	_style = UI.panel_style()   # felt/gold plaque; the frame is animated in _apply_border
	_style.set_content_margin_all(10)
	_style.content_margin_top = 6
	add_theme_stylebox_override("panel", _style)

	var v := UI.vbox(2)
	v.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(v)

	var row := UI.hbox(8)
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	v.add_child(row)
	_name_row = row
	_chip_row = UI.hbox(6)
	_chip_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_chip_row.alignment = BoxContainer.ALIGNMENT_CENTER
	_chip_row.visible = false
	v.add_child(_chip_row)
	_turn_chip = UI.chip("▶", UI.COLOR_GOLD, 22)
	_turn_chip.visible = false
	row.add_child(_turn_chip)
	_name_label = UI.label("", 33)
	_name_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	row.add_child(_name_label)
	_count_chip = UI.chip("0", UI.COLOR_MUTED, 22)
	row.add_child(_count_chip)
	_dc_chip = UI.chip("", UI.COLOR_RED, 22)
	_dc_chip.visible = false
	row.add_child(_dc_chip)
	_tag_chip = UI.chip("BOT", UI.COLOR_MUTED, 22)
	_tag_chip.visible = false
	row.add_child(_tag_chip)
	_lock_chip = UI.chip("LOCKED", UI.COLOR_GOLD, 22)
	_lock_chip.visible = false
	row.add_child(_lock_chip)
	_timer_chip = UI.countdown_chip(UI.COLOR_CYAN, 22)
	row.add_child(_timer_chip)
	_timer_chip.visibility_changed.connect(_fit_name)

	_status_label = UI.label("", 22, UI.COLOR_MUTED)
	_status_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_status_label.visible = false
	v.add_child(_status_label)

	hand_view = HandView.new()
	hand_view.card_size = OPP_CARD_SIZE
	hand_view.spacing = 6.0
	hand_view.fan_degrees = 4.0
	hand_view.arc_px = 3.0
	hand_view.empty_text = "no cards left"
	hand_view.custom_minimum_size = Vector2(300, 104)
	hand_view.size_flags_vertical = Control.SIZE_EXPAND_FILL
	hand_view.card_clicked.connect(func(c: Control) -> void:
		card_clicked.emit(self, c)
		card_picked.emit(player_id, c))
	v.add_child(hand_view)


## Another shape and size (before the scale of the holder).
func set_shape(new_shape: SeatLayout.Shape, new_size: Vector2) -> void:
	custom_minimum_size = new_size
	size = new_size
	pivot_offset = new_size / 2.0
	if new_shape == shape:
		return
	shape = new_shape
	var full := shape == SeatLayout.Shape.FULL
	var tile := shape == SeatLayout.Shape.TILE
	var chips := [_turn_chip, _count_chip, _dc_chip, _tag_chip, _lock_chip, _timer_chip]
	for c in chips:
		c.reparent(_name_row if full else _chip_row, false)
	if full:
		_name_row.move_child(_turn_chip, 0)
	_status_label.reparent(_chip_row.get_parent() if full else _chip_row, false)
	if full:
		_chip_row.get_parent().move_child(_status_label, _chip_row.get_index() + 1)
	_chip_row.visible = not full
	_name_label.size_flags_horizontal = Control.SIZE_FILL if full else Control.SIZE_EXPAND_FILL
	_name_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT if full else HORIZONTAL_ALIGNMENT_CENTER
	_name_label.custom_minimum_size.x = 0.0
	_name_label.add_theme_font_size_override("font_size", 22 if tile or (Device.is_phone() and not full) else 33)
	_style.set_content_margin_all(10 if not tile else 5)
	_chip_row.add_theme_constant_override("separation", 6 if not tile else 2)
	_style.content_margin_top = 6
	hand_view.visible = not tile
	hand_view.min_strip = 0.25 if full else 0.1
	hand_view.custom_minimum_size = Vector2(300, 104) if full else Vector2(0, 92)
	_fit_name()


## Back to the size of the holder when the content gets smaller: a spring that moves
## the plaque while it is stretched would keep it stretched.
func _refit() -> void:
	if get_parent() is Control:
		size = (get_parent() as Control).size


## On a big table the plaque also names the player who called QUEENS.
func set_caller(on: bool) -> void:
	_is_caller = on
	_show_chips()
	_fit_name()


## Shows the chips. A slim plaque or a tile has one line for all of them, so the
## least important ones go until the rest fits; the frame and the golden name still
## show whose turn it is.
func _show_chips() -> void:
	_lock_chip.visible = _is_locked or _is_caller
	_set_chip_text(_lock_chip, "QUEENS" if _is_caller else "LOCKED", false)
	_tag_chip.visible = _has_tag
	_turn_chip.visible = _is_turn and not _is_away
	if shape == SeatLayout.Shape.FULL:
		_tag_chip.visible = _has_tag and not (_is_caller and _is_away)
		return
	_dc_chip.visible = _is_away
	_status_label.visible = not _status_label.text.is_empty()
	_timer_chip.active = _is_turn
	var gap := _chip_row.get_theme_constant("separation")
	var free := custom_minimum_size.x - _style.content_margin_left - _style.content_margin_right + gap
	for c: Control in [_count_chip, _lock_chip, _dc_chip, _timer_chip, _status_label, _turn_chip, _tag_chip]:
		if not (c.visible or (c == _timer_chip and _is_turn)):
			continue
		var wide := c.get_combined_minimum_size().x + gap
		if wide <= free:
			free -= wide
		elif c == _timer_chip:
			_timer_chip.active = false  # it hides itself
		else:
			c.visible = false


## hand: game hand entry; info: room player entry.
func update_seat(id: String, display_name: String, hand: Dictionary, info: Dictionary, is_turn: bool, status_text: String) -> void:
	player_id = id
	_name_label.text = display_name
	var cards := Protocol.hand_cards(hand)
	hand_view.set_cards(cards)
	_set_chip_text(_count_chip, "%d" % cards.size())
	var gone := Protocol.player_left(info)
	var bot := Protocol.player_is_bot(info)
	var connected := info.is_empty() or Protocol.player_connected(info)
	# AWAY says enough: the server plays for them.
	_has_tag = bot or (Protocol.player_auto(info) and not gone and connected)
	_set_chip_text(_tag_chip, "BOT" if bot else "AUTO", false)
	_is_locked = Protocol.hand_locked(hand)
	hand_view.modulate = LOCKED_TINT if _is_locked else Color.WHITE
	_timer_chip.active = is_turn
	_disconnected_until = 0.0 if connected else float(Protocol.player_disconnected_until(info))
	_is_away = not connected
	_dc_chip.visible = _is_away
	if gone:
		_disconnected_until = 0.0
	_away_text = "LEFT" if gone else "AWAY"
	_status_label.text = status_text
	_status_label.visible = not status_text.is_empty()
	var turn_began := is_turn and not _is_turn
	_is_turn = is_turn
	_update_countdown()
	_show_chips()
	if turn_began:
		if _turn_chip.visible:
			Effects.punch_scale(_turn_chip, 1.3, 0.3)
	_name_label.add_theme_color_override("font_color", UI.COLOR_GOLD_LIGHT if is_turn else UI.COLOR_TEXT)
	if _is_target:
		set_target(true)  # new card nodes need the glow too
	_apply_border()
	_fit_name()


## A long name ends in "…" instead of pushing the plaque over its neighbours or
## off the screen. On phones touch_table.gd gives the name the room that is left.
func _fit_name() -> void:
	if _name_label.size_flags_horizontal & Control.SIZE_EXPAND:
		return
	var row := _name_label.get_parent() as HBoxContainer
	var free := SEAT_SIZE.x - 20.0
	for c in row.get_children():
		if c != _name_label and (c as Control).visible:
			free -= (c as Control).get_combined_minimum_size().x + row.get_theme_constant("separation")
	var wide := _name_label.get_theme_font("font").get_string_size(_name_label.text, HORIZONTAL_ALIGNMENT_LEFT, -1,
		_name_label.get_theme_font_size("font_size")).x
	_name_label.custom_minimum_size.x = maxf(NAME_MIN_W, minf(ceilf(wide) + 1.0, free))


## Jack swap: outline the plaque red and make the cards clickable.
func set_target(on: bool) -> void:
	_is_target = on
	for c in hand_view.cards():
		c.set_interaction(false, on)
		c.set_glow(Color(UI.COLOR_RED, 0.9) if on else Color(0, 0, 0, 0))
	_apply_border()


func is_locked() -> bool:
	return _is_locked


## UI-HOOKS.md name for set_target().
func set_pickable(on: bool, highlighted_id: String = "") -> void:
	set_target(on)
	for c in hand_view.cards():
		c.selected = on and c.card_id == highlighted_id


func is_target() -> bool:
	return _is_target


## Global centre of the hand (where a card given to this player flies).
func hand_global_center() -> Vector2:
	if not hand_view.visible:
		return get_global_transform() * (size / 2.0)
	return hand_view.get_global_transform() * (hand_view.size / 2.0)


## Global centre of a card; of the plaque when it shows no cards.
func card_global_center(id: String) -> Vector2:
	return hand_view.card_global_center(id) if hand_view.visible else hand_global_center()


## The part of each card that can be clicked, in px on the table: a long hand
## overlaps its cards.
func card_strip() -> float:
	if not hand_view.visible:
		return 0.0
	var n: int = hand_view.count()
	var free := custom_minimum_size.x - 20.0
	var strip := OPP_CARD_SIZE.x if n < 2 else minf(OPP_CARD_SIZE.x, (free - OPP_CARD_SIZE.x) / (n - 1))
	return strip * get_global_transform().get_scale().x


func _process(delta: float) -> void:
	_time += delta
	# At a big table the names are small: keep an away player's readable.
	var want := 1.0 if not _is_away else (0.45 if shape == SeatLayout.Shape.FULL else 0.65)
	_dim = move_toward(_dim, want, delta * 2.0)
	modulate = Color(_dim, _dim, _dim, 1.0)
	if _dc_chip.visible:
		_update_countdown()
	if _is_turn or _is_target:
		_apply_border()


func _update_countdown() -> void:
	if not _dc_chip.visible:
		return
	var left := int(maxf(0.0, _disconnected_until - GameState.server_now_msec() / 1000.0))
	if _disconnected_until > 0.0 and shape != SeatLayout.Shape.TILE:
		_set_chip_text(_dc_chip, "%s %d:%02d" % [_away_text, left / 60, left % 60], false)
	else:
		_set_chip_text(_dc_chip, _away_text, false)


## Pixel Classic: the frame changes colour, the shadow stays hard (no glow blur).
## Jack target: red frame pulsing; turn: gold <-> cream pulse; idle: gold.
func _apply_border() -> void:
	_style.shadow_color = Color(UI.COLOR_INK, 0.85)
	_style.shadow_size = 1
	_style.shadow_offset = Vector2(4, 4)
	_style.set_border_width_all(4)
	if _is_target:
		var p := 0.5 + 0.5 * sin(_time * PULSE_SPEED * 1.3)
		_style.border_color = UI.COLOR_RED.lerp(UI.COLOR_RED_LIGHT, p)
	elif _is_turn:
		var p := 0.5 + 0.5 * sin(_time * PULSE_SPEED)
		_style.border_color = UI.COLOR_GOLD.lerp(UI.COLOR_CREAM, p)
	else:
		_style.border_color = UI.COLOR_GOLD
	queue_redraw()


static func _set_chip_text(chip: PanelContainer, text: String, punch := true) -> void:
	var l := chip.get_node_or_null("Text") as Label
	if l != null and l.text != text:
		l.text = text
		if punch:
			Effects.punch_scale(chip, 1.25, 0.25)
