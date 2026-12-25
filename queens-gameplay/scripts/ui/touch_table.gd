extends Control
## The table with fingers (game_screen.gd creates one when Device.is_touch(), and
## for the zoom on every device once there are more than 3 opponents).
##
## Phone layout (about 1470 x 660 logical px on a 360 pt high screen):
##   Leave and Emote in the top left corner; opponents in a row along the top; room chip, my plaque at the middle left;
##   deck, drawn card and pile in the centre; Snap, Discard and QUEENS at the middle
##   right; my hand alone along the whole bottom edge.
## Tablets keep the desktop layout, with Leave and Emote in the top right corner:
## next to QUEENS they would cover a hand of 7 on a 4:3 screen.
##
## Zoom: a rival's cards are far below 44 pt, so for the Jack swap a tap
## anywhere on a rival's plaque opens their hand at full size, in the same order.
## Tapping a card there is the same as clicking the small one. With a single
## rival it opens by itself. A tap outside or the back button closes it.
## With a mouse it is there only for hands whose cards are too narrow to click.
##
## A phone shows 4 to 8 rivals in one row of slim plaques when it is wide enough, and
## more in two rows of tiles without cards: name, card count and what goes on.

const Device = preload("res://scripts/device.gd")
const InputDevice = preload("res://scripts/input_device.gd")
const UI = preload("res://scripts/ui/ui.gd")
const Protocol = preload("res://scripts/protocol.gd")
const HandView = preload("res://scripts/ui/hand_view.gd")
const SeatLayout = preload("res://scripts/ui/seat_layout.gd")

const EDGE := 12.0
const SEAT_H := 150.0
const SEAT_MAX_W := 340.0
const SIDE_W := 310.0
const HAND_CARD := Vector2(124, 186)
const CENTER_CARD := Vector2(116, 174)
const HAND_H := 198.0
const CORNER_W := 128.0            # Leave / "Give up?" and Emote
const ZOOM_CARD := Vector2(150, 225)
const MIN_STRIP := 36.0            # a mouse still hits this much of a card, also on a Steam Deck

## A zoomed card was tapped: the rival's plaque and the card (its card_id counts).
signal card_picked(seat: PanelContainer, card: Control)

var _screen: Control
var _right: VBoxContainer
var _corner: HBoxContainer       # tablets: Emote and Leave
var _hits: Dictionary = {}       # player_id -> Button over the plaque
var _zoom: Control
var _zoom_seat: PanelContainer
var _laid_out_for := -1          # rivals the phone layout was made for
var _dismissed := false          # closed by hand: do not reopen by itself this turn
var _pickable: Array = []        # player ids whose cards I may choose from now
var _zoom_ids: Array = []        # the cards shown in the zoom
var _zoom_hand: Control          # HandView of the zoom


static func create(screen: Control) -> Control:
	var t: Control = (load("res://scripts/ui/touch_table.gd") as GDScript).new()
	t.name = "TouchTable"
	t.set("_screen", screen)
	screen.add_child(t)
	return t


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	z_index = 120  # above cards in flight (100)
	add_to_group("back_handler")


# --- phone layout ----------------------------------------------------------------

## Puts everything in its phone place. Safe to call on every resize.
func apply_phone_layout() -> void:
	var s := _screen
	var inset := Device.safe_insets()
	var left: float = maxf(EDGE, inset.left)
	var right: float = s.size.x - maxf(EDGE, inset.right)
	var top: float = maxf(8.0, inset.top)
	var bottom: float = s.size.y - maxf(6.0, inset.bottom)
	if right - left < 400.0 or bottom - top < 300.0:
		return  # not laid out yet

	# Leave sits in the top left corner, away from everything pressed in a hurry.
	var leave: Control = s.get("_leave_btn")
	if _right == null:
		_build_right_column(leave)
	var leave_w := maxf(CORNER_W, leave.get_combined_minimum_size().x)
	var leave_h := leave.get_combined_minimum_size().y
	_place(leave, Rect2(left, top, leave_w, leave_h))
	var emote: Control = s.get("_emote_btn")
	if emote != null:
		_place(emote, Rect2(left, top + leave_h + 8.0, leave_w, leave_h))

	# Rivals share the rest of the top edge.
	var x0 := left + leave_w + EDGE
	var w := minf(SEAT_MAX_W, (right - x0 - 2.0 * EDGE) / 3.0)
	var x := {"left": x0, "right": right - w}
	x["top"] = clampf(s.size.x / 2.0 - w / 2.0, x0 + w + EDGE, right - 2.0 * w - EDGE)
	if _seat_count() < 3:
		x["top"] = s.size.x / 2.0 - w / 2.0
	for key in x:
		_place(s.get_node("Seats/" + str(key).capitalize()), Rect2(x[key], top, w, SEAT_H))
	var big: bool = s.is_big_table()
	var seats_h := SeatLayout.phone_height(Device.min_target()) if big else SEAT_H
	if big:
		s.place_ring(SeatLayout.phone(_seat_count(), Rect2(x0, top, right - x0, seats_h), Device.min_target()))

	var hand: Control = s.get_node("Hand")
	if hand.card_size != HAND_CARD:
		hand.rise_fraction = 0.1
		hand.set_card_size(HAND_CARD)
	_place(hand, Rect2(left, bottom - HAND_H, right - left, HAND_H))

	# The band between the rivals and my hand: status, cards, last action.
	var band_top := top + seats_h
	var band_bottom := bottom - HAND_H - 16.0  # room for a raised card
	# The plaques reach a little into the band, and a long line runs under them.
	_place(s.get_node("StatusLabel"), Rect2(left, band_top + (4.0 if big else 14.0), right - left, 30.0))
	_place(s.get_node("ActionLabel"), Rect2(left, band_bottom - 28.0, right - left, 28.0))
	var mid_top := band_top + (32.0 if big else 42.0)
	var mid_h := band_bottom - 26.0 - mid_top
	_place(s.get_node("Center"), Rect2(s.size.x / 2.0 - 250.0, mid_top, 500.0, mid_h))
	(s.get_node("Center/Row") as BoxContainer).add_theme_constant_override("separation", 44)

	var side_w := minf(SIDE_W, s.size.x / 2.0 - 250.0 - left)
	var panel: Control = s.get_node("LeftPanel")
	(panel.get_node("VBox/RoomName") as Control).visible = false
	(panel.get_node("VBox/DeckLabel") as Control).visible = false  # the deck shows it
	_place(panel, Rect2(left, mid_top + 4.0, side_w, 0.0))
	var me: Control = s.get_node("MePlaque")
	var me_h := maxf(64.0, me.get_combined_minimum_size().y)
	_place(me, Rect2(left, band_bottom - me_h, side_w, me_h))
	_fit_name(me.get_node("HBox/Name"))
	_place(_right, Rect2(right - side_w, mid_top, side_w, band_bottom - mid_top))
	if big:  # "I'm back" makes three rows: grow over the empty space, not over my hand
		_right.grow_vertical = Control.GROW_DIRECTION_BEGIN


## Tablets keep the desktop layout, moved off the status bar and the home bar.
func apply_tablet_insets() -> void:
	var inset := Device.safe_insets()
	var shift := {"Seats/Top": inset.top, "LeftPanel": inset.top, "Hand": -inset.bottom,
		"MePlaque": -inset.bottom, "Buttons": -inset.bottom}
	for path in shift:
		var c: Control = _screen.get_node(path)
		if not c.has_meta(&"_offsets"):
			c.set_meta(&"_offsets", Vector2(c.offset_top, c.offset_bottom))
		var own: Vector2 = c.get_meta(&"_offsets")
		c.offset_top = own.x + shift[path]
		c.offset_bottom = own.y + shift[path]
	if _corner == null:
		_corner = UI.hbox(12)
		_corner.name = "TouchCorner"
		_corner.alignment = BoxContainer.ALIGNMENT_END
		_corner.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_screen.add_child(_corner)
		for b in ["_emote_btn", "_leave_btn"]:
			if _screen.get(b) is Button:
				(_screen.get(b) as Button).reparent(_corner, false)
	var h := _corner.get_combined_minimum_size().y
	_place(_corner, Rect2(_screen.size.x - 400.0 - maxf(24.0, inset.right), inset.top + 24.0, 400.0, h))


## What Leave and Emote take of the top edge of a tablet.
func corner_height() -> float:
	return _corner.get_combined_minimum_size().y + 24.0 if _corner != null else 0.0


func _build_right_column(leave: Control) -> void:
	_right = UI.vbox(10)
	_right.name = "TouchButtons"
	_right.alignment = BoxContainer.ALIGNMENT_END
	_right.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_screen.add_child(_right)
	leave.reparent(_screen, false)
	if _screen.get("_emote_btn") is Button:
		(_screen.get("_emote_btn") as Button).reparent(_screen, false)
	# Snap and Discard share a row: three rows do not fit on 360 pt.
	var row := UI.hbox(10)
	row.alignment = BoxContainer.ALIGNMENT_END
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	for b in ["_resume_btn", "_snap_btn", "_discard_btn", "_queens_btn"]:
		var button := _screen.get(b) as Button
		if button == null:
			continue
		var shares: bool = b in ["_snap_btn", "_discard_btn"]
		if shares and row.get_parent() == null:
			_right.add_child(row)
		button.reparent(row if shares else _right, false)
		button.size_flags_horizontal = Control.SIZE_SHRINK_END
		button.custom_minimum_size.x = 146.0 if shares else 220.0
	(_screen.get_node("Buttons") as Control).visible = false


func _seat_count() -> int:
	return _screen.get("_opponent_count")


## Long names end in "…" instead of pushing the plaque wider.
func _fit_name(label: Label) -> void:
	label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	label.custom_minimum_size.x = 70.0
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER


static func _place(c: Control, r: Rect2) -> void:
	c.set_anchors_preset(Control.PRESET_TOP_LEFT)
	c.position = r.position
	c.size = r.size


# --- rivals and the zoom ------------------------------------------------------------

## game_screen.gd, after every update of the plaques. `pickable`: the players
## whose cards I may choose from now (Jack or Queen swap); `undo`: the player whose
## card I chose first for the Queen, "" when none: a tap there takes it back.
func seats_changed(seats: Dictionary, pickable: Array, undo := "") -> void:
	for id in _hits.keys():
		if not seats.has(id):
			_hits[id].queue_free()
			_hits.erase(id)
	for id in seats:
		var seat: PanelContainer = seats[id]
		if not _hits.has(id):
			var hit := Button.new()
			hit.name = "SeatHit"
			hit.flat = true
			hit.focus_mode = Control.FOCUS_NONE
			hit.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
			for state in ["normal", "hover", "pressed", "focus"]:
				hit.add_theme_stylebox_override(state, StyleBoxEmpty.new())
			hit.pressed.connect(func() -> void:
				if _pickable.has(seat.player_id):
					open_zoom(seat)
				else:
					_screen.call("_step_back"))
			add_child(hit)
			_hits[id] = hit
		if Device.is_phone() and not _screen.is_big_table() and seat.custom_minimum_size.y != SEAT_H:
			_fit_name(seat.get("_name_label"))
			seat.custom_minimum_size = Vector2(0.0, SEAT_H)
			seat.hand_view.custom_minimum_size = Vector2(0.0, 92.0)
			_shrink_seat.call_deferred(seat)
		# Keys and pads go to the cards themselves, and to the tile when it shows none.
		_hits[id].focus_mode = Control.FOCUS_NONE if seat.hand_view.visible else Control.FOCUS_ALL
		_hits[id].visible = (pickable.has(id) or id == undo) and _needs_zoom(seat)
	if Device.is_phone() and seats.size() != _laid_out_for:
		_laid_out_for = seats.size()
		apply_phone_layout()
	if pickable != _pickable:
		_pickable = pickable.duplicate()
		_dismissed = false
	if _zoom != null and (not is_instance_valid(_zoom_seat) or not pickable.has(_zoom_seat.player_id)):
		close_zoom()
	elif _zoom != null and _zoom_ids != _seat_ids(_zoom_seat):
		open_zoom(_zoom_seat)  # a card came or went meanwhile
	if Device.is_touch() and _zoom == null and pickable.size() == 1 and seats.has(pickable[0]) and not _dismissed:
		open_zoom(seats[pickable[0]])


## Fingers always get the zoom; a mouse only where it could miss the card.
func _needs_zoom(seat: PanelContainer) -> bool:
	return Device.is_touch() or seat.card_strip() < MIN_STRIP


## Take the holder's size again: the plaque grew to the desktop minimum first.
func _shrink_seat(seat: PanelContainer) -> void:
	if is_instance_valid(seat) and seat.get_parent() is Control:
		seat.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)


func _process(_delta: float) -> void:
	# Plaques slide in on springs, so follow them.
	var seats: Dictionary = _screen.get("_seats")
	for id in _hits:
		if _hits[id].visible and seats.has(id):
			var r: Rect2 = seats[id].get_global_rect()
			_hits[id].global_position = r.position
			_hits[id].size = r.size


func _seat_ids(seat: PanelContainer) -> Array:
	return seat.hand_view.cards().map(func(c: Control) -> String: return c.card_id)


func is_zoomed() -> bool:
	return _zoom != null


## Where keys and pads start in the zoom.
func zoom_focus() -> Control:
	return _zoom_hand.cards()[0]


## The tile of this rival when it can be chosen and shows no cards, else null.
func focusable_hit(id: String) -> Control:
	var hit: Button = _hits.get(id)
	return hit if hit != null and hit.visible and hit.focus_mode == Control.FOCUS_ALL else null


func open_zoom(seat: PanelContainer) -> void:
	close_zoom()
	# z_index only draws it on top: a tap goes to the last node, and the buttons came later.
	_screen.move_child(self, -1)
	_zoom_seat = seat
	_zoom_ids = _seat_ids(seat)
	_zoom = Control.new()
	_zoom.name = "Zoom"
	_zoom.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(_zoom)
	_zoom.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_zoom.gui_input.connect(func(e: InputEvent) -> void:
		if e is InputEventMouseButton and (e as InputEventMouseButton).pressed:
			_dismissed = true
			close_zoom())
	var dim := ColorRect.new()
	dim.color = Color(UI.COLOR_INK, 0.72)
	dim.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_zoom.add_child(dim)
	dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

	var cards: Array = []
	for c in seat.hand_view.cards():
		cards.append({"id": c.card_id, "suit": c.suit, "rank": c.rank})
	var inset := Device.safe_insets()
	var room: float = _screen.size.x - inset.left - inset.right - 80.0
	var step := ZOOM_CARD.x + 14.0
	var hand = HandView.new()
	hand.card_size = ZOOM_CARD
	hand.spacing = 14.0
	hand.custom_minimum_size = Vector2(minf(room, step * maxi(cards.size(), 3)), ZOOM_CARD.y + 24.0)
	hand.card_clicked.connect(func(card: Control) -> void:
		if is_instance_valid(_zoom_seat):
			card_picked.emit(_zoom_seat, card))

	var center := CenterContainer.new()
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_zoom.add_child(center)
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var panel := UI.panel()
	panel.mouse_filter = Control.MOUSE_FILTER_STOP
	center.add_child(panel)
	var col := UI.vbox(8)
	panel.add_child(col)
	var title := UI.label(("Swap with one of %s's cards" if GameState.my_step_is(Protocol.STEP_JACK_SWAP) \
		else "Queen: pick one of %s's cards") % GameState.player_name(seat.player_id), UI.FS_BODY, UI.COLOR_GOLD)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	col.add_child(title)
	col.add_child(hand)
	var note := UI.label(Device.hint("Click outside to go back", "Tap outside to go back"), UI.FS_SMALL, UI.COLOR_MUTED)
	note.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	col.add_child(note)
	hand.set_cards(cards)
	_zoom_hand = hand
	var shown: Array = hand.cards()
	for i in shown.size():
		var c: Control = shown[i]
		c.set_interaction(false, true)
		# Keys and pads stay on these cards; what lies under the zoom is not in play.
		c.focus_neighbor_left = c.get_path_to(shown[maxi(i - 1, 0)])
		c.focus_neighbor_right = c.get_path_to(shown[mini(i + 1, shown.size() - 1)])
		c.focus_previous = c.focus_neighbor_left
		c.focus_next = c.focus_neighbor_right
		c.focus_neighbor_top = c.get_path_to(c)
		c.focus_neighbor_bottom = c.focus_neighbor_top
	if InputDevice.kind != InputDevice.Kind.MOUSE and not shown.is_empty():
		shown[0].grab_focus.call_deferred()
	AudioManager.play("card_slide")


func close_zoom() -> void:
	if _zoom != null:
		_zoom.hide()  # gives the focus back at once
		_zoom.queue_free()
		_zoom = null
	_zoom_seat = null


## Android back button (scripts/ui/back_handler.gd).
func handle_back() -> bool:
	if (_screen.get("_emote_popup") as Control).visible:
		_screen.call("_close_emotes")
		return true
	if _zoom == null:
		return false
	_dismissed = true
	var id: String = _zoom_seat.player_id
	close_zoom()
	if InputDevice.kind != InputDevice.Kind.MOUSE and focusable_hit(id) != null:
		focusable_hit(id).grab_focus()
	return true
