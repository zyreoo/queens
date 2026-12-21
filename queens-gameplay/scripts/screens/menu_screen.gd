extends Control
## Main menu: player name, create room, public room list, join by code.
## Layout lives in scenes/screens/menu_screen.tscn; this script fills the
## dynamic parts (logo letters, room rows, connection chip) and keeps the
## networking behaviour of the old code-built screen.
##
## Balatro study notes (what this screen borrows from its title screen and
## run-setup panel, feel only, no assets):
## - The logo is the hero: huge letters that each float on their own sine
##   wave, so the word breathes instead of sitting still; the colour drifts
##   slowly (we cycle gold <-> magenta with a per-letter phase).
## - Everything is slightly oversized and chunky: fat rounded panels with a
##   thick lighter border and a hard shadow below, buttons stacked in a
##   column with the primary action biggest and brightest (CREATE ROOM gold,
##   JOIN cyan, REFRESH/QUIT ghost).
## - The main actions sit on a panel to the left, the "pick something" list
##   (decks/stakes there, public rooms here) on a wider panel to the right.
## - Panels enter by sliding in from the sides with an overshoot; the title
##   letters drop in one after another and bounce into place.
## - Hover grows (buttons 1.06x, list rows lift 4 px and brighten), press
##   squashes into the hard shadow. The living swirl background never stops.
## BALATRO-BRIEF pass (docs/BALATRO-BRIEF.md, ART-DIRECTION §0): the swirl is
## the menu's own purple -> magenta -> pink aurora, the screen slides in from
## below on a spring, letters pop in per letter (0 -> 1.2 -> 1) next to the
## crown mark, every hover/click juices (wiggle + slab press), light bars
## sweep the panels and pixel sparkles drift so nothing is static for 3 s.
## Pixel Classic pass (docs/STYLE-PIXEL-CLASSIC.md): the title is the pixel
## wordmark assets/ui/logo_queens.png (Canva art, cleaned by
## tools/clean_canva_logo.py), cut into its crown,
## six letters and heart rule so each part still pops in and bobs; panels and
## rows are the theme's felt/gold and navy plaques, no colour overrides.

const Protocol = preload("res://scripts/protocol.gd")
const AppConfig = preload("res://scripts/app_config.gd")
const UI = preload("res://scripts/ui/ui.gd")
const TableBackground = preload("res://scripts/ui/table_background.gd")
const LOGO := preload("res://assets/ui/logo_queens.png")

## Parts of assets/ui/logo_queens.png in PNG px, as printed by
## tools/clean_canva_logo.py: crown, Q, U, E, E, N, S, heart rule. Regenerate together.
const LOGO_CELLS := [
	Rect2(126, 0, 86, 50), Rect2(6, 50, 68, 92), Rect2(74, 50, 54, 92), Rect2(128, 50, 48, 92),
	Rect2(176, 50, 48, 92), Rect2(224, 50, 54, 92), Rect2(278, 50, 52, 92), Rect2(0, 142, 336, 24),
]
const LOGO_SCALE := 1             # integer: the PNG is already 2 screen px per art px
const LOGO_BOB_PX := 4.0          # multiples of the 2 px pixel step look crisp at rest
const LOGO_BOB_SPEED := 2.0       # rad/s (art direction: idle bob 2.0 ± 0.3)
const LOGO_PHASE_STEP := 0.35
const ROW_LIFT_PX := 4.0
const ENTRY_SLIDE_PX := 520.0
const LETTER_POP_STAGGER := 0.07

@onready var _body: MarginContainer = $Body
@onready var _logo: HBoxContainer = $Body/Column/LogoBox/Logo
@onready var _play_panel: PanelContainer = $Body/Column/Columns/PlaySlot/PlayPanel
@onready var _rooms_panel: PanelContainer = $Body/Column/Columns/RoomsSlot/RoomsPanel
@onready var _name_edit: LineEdit = $Body/Column/Columns/PlaySlot/PlayPanel/VBox/NameEdit
@onready var _room_name_edit: LineEdit = $Body/Column/Columns/PlaySlot/PlayPanel/VBox/RoomNameEdit
@onready var _public_check: CheckBox = $Body/Column/Columns/PlaySlot/PlayPanel/VBox/Options/PublicCheck
@onready var _max_players: OptionButton = $Body/Column/Columns/PlaySlot/PlayPanel/VBox/Options/MaxPlayers
@onready var _create_btn: Button = $Body/Column/Columns/PlaySlot/PlayPanel/VBox/CreateBtn
@onready var _code_edit: LineEdit = $Body/Column/Columns/PlaySlot/PlayPanel/VBox/JoinRow/CodeEdit
@onready var _join_btn: Button = $Body/Column/Columns/PlaySlot/PlayPanel/VBox/JoinRow/JoinBtn
@onready var _refresh_btn: Button = $Body/Column/Columns/RoomsSlot/RoomsPanel/VBox/Header/RefreshBtn
@onready var _rooms_box: VBoxContainer = $Body/Column/Columns/RoomsSlot/RoomsPanel/VBox/Scroll/Rooms
@onready var _rooms_empty: Label = $Body/Column/Columns/RoomsSlot/RoomsPanel/VBox/Empty
@onready var _rooms_hint: Label = $Body/Column/Columns/RoomsSlot/RoomsPanel/VBox/Hint
@onready var _chip_box: HBoxContainer = $Body/Column/Footer/ChipBox
@onready var _version: Label = $Body/Column/Footer/ChipBox/Version
@onready var _status: JuicyLabel = $Body/Column/Footer/Status
@onready var _quit_btn: Button = $Body/Column/Footer/QuitBtn

var _busy := false
var _conn_chip: PanelContainer
var _chip_tween: Tween
var _chip_state := ""
var _logo_letters: Array[TextureRect] = []   # Q U E E N S
var _logo_pop: Array = []             # Effects.Spring per letter: scale 0 -> 1 pop-in
var _pending_code := ""               # room code from a Steam invite, joined once connected
var _logo_mark: TextureRect                  # the crown part of the wordmark
var _logo_rule: TextureRect                  # gold rule with the heart pip
var _logo_time := 0.0
var _rooms_signature := ""
var _was_connected := false


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var bg := TableBackground.create()
	add_child(bg)
	move_child(bg, 0)
	bg.apply_preset("menu", 0.0)
	var sparkles := Effects.sparkles(self, [UI.COLOR_GOLD, UI.COLOR_CREAM])
	move_child(sparkles, 1)
	_style_panels()
	_fit_to_slot(_play_panel, true)
	_fit_to_slot(_rooms_panel, false)
	_build_logo()
	_build_controls()
	_build_chip()

	Network.state_changed.connect(func(_s: int) -> void: _refresh_status())
	Network.connection_error.connect(func(_m: String) -> void: _refresh_status())
	GameState.room_list_changed.connect(_fill_rooms)
	Network.hello.connect(func(_m: Dictionary) -> void:
		_request_rooms()
		_join_pending())
	# Steam friend invites: "Join game" while running, or a cold launch via invite.
	SteamManager.room_join_requested.connect(_on_invite_code)
	_on_invite_code(SteamManager.take_pending_room_code())
	GameState.server_error.connect(_on_server_error)
	_fill_rooms()
	_refresh_status()
	# One request subscribes this connection: the server pushes list changes.
	_request_rooms()
	_play_entry()


func _process(delta: float) -> void:
	_logo_time += delta
	if _logo_mark != null:
		var mark_bob := sin(_logo_time * LOGO_BOB_SPEED - LOGO_PHASE_STEP) * LOGO_BOB_PX * Effects.motion_scale
		_logo_mark.position.y = float(_logo_mark.get_meta("rest_y")) + snappedf(mark_bob, 2.0)
	for i in _logo_letters.size():
		var l := _logo_letters[i]
		var phase := i * LOGO_PHASE_STEP
		var sp: Effects.Spring = _logo_pop[i]
		l.scale = Vector2.ONE * maxf(0.0, float(sp.step(delta)))
		# Bob snapped to the 2 px grid and no idle rotation: the pixel stems stay crisp.
		var bob := sin(_logo_time * LOGO_BOB_SPEED + phase) * LOGO_BOB_PX * Effects.motion_scale
		l.position.y = float(l.get_meta("rest_y")) + snappedf(bob, 2.0)


# --- build -------------------------------------------------------------------------

## Panels are the theme's felt plaques (gold frame, hard shadow); only the
## light sweep is added here.
func _style_panels() -> void:
	for panel in [_play_panel, _rooms_panel]:
		Effects.light_sweep(panel, Color(UI.COLOR_CREAM, 0.06))


## The wordmark PNG cut into its parts (AtlasTexture per LOGO_CELLS rect), laid
## out at LOGO_SCALE inside one fixed-size box, so each part can pop and bob.
func _build_logo() -> void:
	var box := Control.new()
	box.name = "Wordmark"
	box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	box.custom_minimum_size = LOGO.get_size() * LOGO_SCALE
	_logo.add_child(box)
	for i in LOGO_CELLS.size():
		var cell: Rect2 = LOGO_CELLS[i]
		var atlas := AtlasTexture.new()
		atlas.atlas = LOGO
		atlas.region = cell
		var part := TextureRect.new()
		part.texture = atlas
		part.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
		part.stretch_mode = TextureRect.STRETCH_SCALE
		part.mouse_filter = Control.MOUSE_FILTER_IGNORE
		part.position = cell.position * LOGO_SCALE
		part.size = cell.size * LOGO_SCALE
		part.pivot_offset = part.size / 2.0
		box.add_child(part)
		part.set_meta("rest_y", part.position.y)
		if i == 0:
			_logo_mark = part
		elif i == LOGO_CELLS.size() - 1:
			_logo_rule = part
		else:
			_logo_letters.append(part)
			_logo_pop.append(Effects.Spring.new(1.0, 260.0, 14.0))
	box.move_child(_logo_mark, -1)       # crown drawn over the letters it overlaps


func _build_controls() -> void:
	_name_edit.max_length = Protocol.MAX_PLAYER_NAME
	var saved := Network.player_name.strip_edges()
	if saved.is_empty() or saved == "Player":
		saved = SteamManager.player_name   # Steam persona when available, "Player" otherwise
	_name_edit.text = saved
	_name_edit.text_changed.connect(func(_t: String) -> void: _store_name())
	_room_name_edit.max_length = Protocol.MAX_ROOM_NAME
	for n in range(Protocol.MIN_PLAYERS, Protocol.MAX_PLAYERS + 1):
		_max_players.add_item(str(n), n)
	_max_players.select(_max_players.item_count - 1)
	_code_edit.max_length = Protocol.ROOM_CODE_LENGTH + 4
	_code_edit.text_submitted.connect(func(_t: String) -> void: _on_join_code())
	_wire_button(_create_btn, _on_create)
	_wire_button(_join_btn, _on_join_code)
	_wire_button(_refresh_btn, _on_refresh_pressed)
	_wire_button(_quit_btn, func() -> void: get_tree().quit())
	_version.text = _version_text()


## The panels sit in plain Control slots (laid out by the HBox) and take the
## slot's size by hand, so tweening their position never fights anchors.
## With `hug` the slot is as tall as the panel's content (the Play panel);
## otherwise the slot's height comes from the HBox (the rooms list fills).
func _fit_to_slot(panel: Control, hug: bool) -> void:
	var slot := panel.get_parent() as Control
	var fit := func() -> void: panel.size = slot.size
	slot.resized.connect(fit)
	if hug:
		var hug_fn := func() -> void:
			slot.custom_minimum_size.y = panel.get_combined_minimum_size().y
		panel.minimum_size_changed.connect(hug_fn)
		hug_fn.call()
	fit.call()


## Scene-built buttons get the same juice as UI.button() ones.
func _wire_button(b: Button, on_pressed: Callable) -> void:
	b.pressed.connect(on_pressed)
	b.pivot_offset = b.size / 2.0
	b.resized.connect(func() -> void: b.pivot_offset = b.size / 2.0)
	Effects.add_button_effects(b)
	Effects.wire_button(b)


func _build_chip() -> void:
	_conn_chip = UI.chip("OFFLINE", UI.COLOR_RED, UI.FS_SMALL)
	_chip_box.add_child(_conn_chip)
	_chip_box.move_child(_conn_chip, 0)


func _version_text() -> String:
	var v := str(ProjectSettings.get_setting("application/config/version", ""))
	return ("v" + v) if not v.is_empty() else "dev build"


# --- entry animation -------------------------------------------------------------

func _play_entry() -> void:
	# Letters start at scale 0 and pop in one after another (0 -> ~1.2 -> 1 on
	# an underdamped spring); the whole screen rises from below on a spring.
	for i in _logo_letters.size():
		var sp: Effects.Spring = _logo_pop[i]
		sp.snap(0.0)
	_logo_mark.scale = Vector2.ZERO
	_logo_rule.scale = Vector2(0.0, 1.0)
	_body.modulate.a = 0.0
	await get_tree().process_frame
	if not is_inside_tree():
		return
	# Whole screen rises from below on a spring (brief §7), after the first layout.
	Effects.slide_in_from_below(_body, ENTRY_SLIDE_PX)
	var mark_tw := _logo_mark.create_tween()
	mark_tw.tween_interval(0.15)
	mark_tw.tween_property(_logo_mark, "scale", Vector2.ONE, 0.4).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	var rule_tw := _logo_rule.create_tween()
	rule_tw.tween_interval(0.25 + _logo_letters.size() * LETTER_POP_STAGGER)
	rule_tw.tween_property(_logo_rule, "scale", Vector2.ONE, 0.35).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	for i in _logo_letters.size():
		var sp: Effects.Spring = _logo_pop[i]
		var tw := create_tween()
		tw.tween_interval(0.25 + i * LETTER_POP_STAGGER)
		tw.tween_callback(func() -> void:
			sp.target = 1.0
			sp.impulse(14.0)   # kick so it overshoots to ~1.2 before settling
			Effects.play_chain("button_hover", i))


# --- behaviour (unchanged protocol calls) --------------------------------------------

func _store_name() -> String:
	var n := _name_edit.text.strip_edges()
	if n.is_empty():
		n = "Player"
	Network.set_player_name(n)
	AppConfig.save_player_name(n)
	return n


func _on_create() -> void:
	var n := _store_name()
	var room_name := _room_name_edit.text.strip_edges()
	if room_name.is_empty():
		room_name = ("%s's room" % n).left(Protocol.MAX_ROOM_NAME)
	var max_p := _max_players.get_selected_id()
	_set_busy(true)
	Network.send(Protocol.create_room(n, room_name, _public_check.button_pressed, max_p))


func _on_join_code() -> void:
	var code := _code_edit.text.strip_edges()
	if code.is_empty():
		_set_status("Enter a room code first.", UI.COLOR_ERROR)
		Effects.shake(_code_edit, 8.0, 0.3)
		Effects.flash(_code_edit, UI.COLOR_RED_LIGHT, 0.25)
		AudioManager.play("error")
		return
	_join(code)


func _on_refresh_pressed() -> void:
	_request_rooms()


func _join(code: String) -> void:
	if _busy:
		return
	var n := _store_name()
	_set_busy(true)
	Network.send(Protocol.join_room(n, code))


func _request_rooms() -> void:
	if Network.is_connected_to_server():
		Network.send(Protocol.list_rooms())


func _fill_rooms() -> void:
	# Rebuild only when the listing changed, so hover/lift state survives polls.
	var sig := JSON.stringify(GameState.rooms)
	if sig == _rooms_signature:
		return
	_rooms_signature = sig
	var had := _rooms_box.get_child_count()
	for c in _rooms_box.get_children():
		_rooms_box.remove_child(c)
		c.queue_free()
	var i := 0
	for r in GameState.rooms:
		if not (r is Dictionary):
			continue
		var row := _make_room_row(r)
		_rooms_box.add_child(row)
		row.custom_minimum_size = Vector2(0, (row.get_child(0) as Control).get_combined_minimum_size().y)
		if had == 0:
			_pop_in(row, i * 0.05)
		i += 1
	var none := _rooms_box.get_child_count() == 0
	_rooms_empty.visible = none
	_rooms_hint.visible = not none
	if had == 0 and not none:
		AudioManager.play("card_slide")


func _make_room_row(r: Dictionary) -> Control:
	var code := Protocol.listed_code(r)
	var count := Protocol.listed_players(r)
	var max_p := Protocol.listed_max_players(r)
	var in_game := Protocol.listed_in_game(r)
	var full := count >= max_p
	var joinable := not (full or in_game)

	# Slot (laid out by the VBox) holding the panel we lift on hover.
	var slot := Control.new()
	slot.mouse_filter = Control.MOUSE_FILTER_IGNORE
	slot.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var panel := UI.panel(&"PanelNavy")
	panel.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	panel.mouse_filter = Control.MOUSE_FILTER_STOP
	panel.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND if joinable else Control.CURSOR_ARROW
	panel.set_meta("code", code)
	panel.set_meta("joinable", joinable)
	panel.tooltip_text = "Click to join %s" % code if joinable else ("Full" if full else "A game is running")
	slot.add_child(panel)

	var row := UI.hbox(14)
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	panel.add_child(row)
	var name_label := UI.label(Protocol.listed_name(r), UI.FS_BODY, UI.COLOR_TEXT if joinable else UI.COLOR_MUTED)
	name_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	name_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	name_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(name_label)
	row.add_child(UI.chip(code, UI.COLOR_GOLD if joinable else UI.COLOR_MUTED))
	var players := UI.label("%d/%d" % [count, max_p], UI.FS_BODY, UI.COLOR_GOLD_LIGHT if joinable else UI.COLOR_MUTED)
	players.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(players)
	if in_game:
		row.add_child(UI.chip("IN GAME", UI.COLOR_RED))
	elif full:
		row.add_child(UI.chip("FULL", UI.COLOR_MUTED))
	else:
		row.add_child(UI.chip("WAITING", UI.COLOR_GREEN))

	if not joinable:
		panel.modulate = Color(0.75, 0.75, 0.75)
	else:
		panel.mouse_entered.connect(func() -> void: _lift_row(panel, true))
		panel.mouse_exited.connect(func() -> void: _lift_row(panel, false))
	panel.gui_input.connect(func(ev: InputEvent) -> void: _on_row_input(panel, ev))
	return slot


func _lift_row(panel: Control, up: bool) -> void:
	if not is_instance_valid(panel):
		return
	var tw := panel.create_tween().set_parallel(true)
	tw.tween_property(panel, "position:y", -ROW_LIFT_PX if up else 0.0, 0.15) \
		.set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	(panel as PanelContainer).theme_type_variation = &"PanelNavyHot" if up else &"PanelNavy"
	if up:
		Effects.juice_up(panel, 0.03, 0.004, 0.35)
		AudioManager.play("button_hover", 0.08)


func _on_row_input(panel: Control, ev: InputEvent) -> void:
	if not (ev is InputEventMouseButton):
		return
	var mb := ev as InputEventMouseButton
	if mb.button_index != MOUSE_BUTTON_LEFT or not mb.pressed:
		return
	# Single click joins; a double click arrives as press + press(double_click)
	# and the busy flag swallows the second one.
	if not panel.get_meta("joinable", false):
		Effects.shake(panel, 6.0, 0.25)
		AudioManager.play("error")
		return
	Effects.juice_up(panel, 0.08, 0.01)
	AudioManager.play("button_press")
	_on_room_activated(str(panel.get_meta("code")))


## A room code from a Steam invite: join now if connected, else once hello arrives.
func _on_invite_code(code: String) -> void:
	code = code.strip_edges()
	if code.is_empty():
		return
	_pending_code = code
	_code_edit.text = code
	_set_status("Joining %s from your Steam invite…" % code, UI.COLOR_GOLD_LIGHT)
	_join_pending()


func _join_pending() -> void:
	if _pending_code.is_empty() or not Network.is_connected_to_server():
		return
	var code := _pending_code
	_pending_code = ""
	_join(code)


## Kept for callers of the old ItemList API: joins the room with that code.
func _on_room_activated(code: String) -> void:
	_join(code)


func _pop_in(node: Control, delay: float) -> void:
	node.modulate.a = 0.0
	var tw := node.create_tween()
	tw.tween_interval(delay)
	tw.tween_property(node, "modulate:a", 1.0, 0.2)


func _on_server_error(_code: String, text: String, _request_type: String) -> void:
	_set_busy(false)
	_set_status(text, UI.COLOR_ERROR)
	Effects.shake(_play_panel, 8.0, 0.3)
	AudioManager.play("error")


func _set_busy(b: bool) -> void:
	_busy = b
	_refresh_status()


func _set_status(text: String, color: Color) -> void:
	_status.add_theme_color_override("font_color", color)
	if _status.set_text_juicy(text):
		Effects.juice_up(_status, 0.08, 0.01)


func _refresh_status() -> void:
	var connected: bool = Network.is_connected_to_server()
	_create_btn.disabled = _busy or not connected
	_join_btn.disabled = _busy or not connected
	_refresh_btn.disabled = not connected
	var color := UI.COLOR_MUTED
	var text := ""
	var chip_state := "offline"
	if connected:
		text = "Connected to %s" % Network.url
		chip_state = "online"
		if _busy:
			text = "Waiting for the server…"
	elif Network.connection_state == Network.State.CONNECTING or Network.connection_state == Network.State.CONNECTED:
		text = "Connecting to %s…" % Network.url
		chip_state = "connecting"
	else:
		color = UI.COLOR_ERROR
		text = "Not connected to %s. %s" % [Network.url, Network.last_error]
	_set_status(text, color)
	_set_chip(chip_state)
	if connected and not _was_connected:
		AudioManager.play("card_pick")
	_was_connected = connected


func _set_chip(state: String) -> void:
	if state == _chip_state:
		return
	_chip_state = state
	var text := "OFFLINE"
	var color := UI.COLOR_RED
	match state:
		"online":
			text = "ONLINE"
			color = UI.COLOR_GREEN
		"connecting":
			text = "CONNECTING"
			color = UI.COLOR_GOLD
	UI.set_chip_color(_conn_chip, color)
	(_conn_chip.get_node("Text") as Label).text = text
	Effects.juice_up(_conn_chip, 0.35, 0.12)
	if _chip_tween != null:
		_chip_tween.kill()
		_chip_tween = null
	_conn_chip.modulate.a = 1.0
	if state == "connecting":
		_chip_tween = _conn_chip.create_tween().set_loops()
		_chip_tween.tween_property(_conn_chip, "modulate:a", 0.45, 0.5).set_trans(Tween.TRANS_SINE)
		_chip_tween.tween_property(_conn_chip, "modulate:a", 1.0, 0.5).set_trans(Tween.TRANS_SINE)
