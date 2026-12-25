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
## below on a spring, letters pop in per letter (0 -> 1.2 -> 1) around the
## card, every hover/click juices (wiggle + slab press), light bars
## sweep the panels and pixel sparkles drift so nothing is static for 3 s.
## Pixel Classic pass (docs/STYLE-PIXEL-CLASSIC.md): the title is the pixel
## wordmark assets/ui/logo_card_in_word.png (Canva art, cut by
## tools/cut_canva_logo_card_in_word.py): QUEENS in block letters with a
## Queen of Hearts wedged between the Es. The card and the six letters are
## separate parts, so each still pops in and bobs; panels and
## rows are the theme's felt/gold and navy plaques, no colour overrides.

const Protocol = preload("res://scripts/protocol.gd")
const RoomPresets = preload("res://scripts/room_presets.gd")
const Device = preload("res://scripts/device.gd")
const AppConfig = preload("res://scripts/app_config.gd")
const UI = preload("res://scripts/ui/ui.gd")
const TableBackground = preload("res://scripts/ui/table_background.gd")
const TutorialText = preload("res://scripts/tutorial/tutorial_text.gd")
const LOGO := preload("res://assets/ui/logo_card_in_word.png")

## Parts of assets/ui/logo_card_in_word.png as printed by
## tools/cut_canva_logo_card_in_word.py: [region in the PNG, place in the logo].
## Regenerate together.
const LOGO_SIZE := Vector2(596, 178)
const LOGO_PARTS := [  # card, Q, U, E, E, N, S
	[Rect2(0, 0, 140, 176), Vector2(226, 0)],
	[Rect2(142, 0, 108, 144), Vector2(0, 30)],
	[Rect2(252, 0, 94, 138), Vector2(82, 26)],
	[Rect2(348, 0, 88, 138), Vector2(170, 22)],
	[Rect2(438, 0, 92, 134), Vector2(334, 24)],
	[Rect2(532, 0, 100, 140), Vector2(414, 26)],
	[Rect2(634, 0, 94, 144), Vector2(502, 30)],
]
const LOGO_SCALE := 1             # integer: the PNG is already 2 screen px per art px
const LOGO_BOB_PX := 4.0          # multiples of the 2 px pixel step look crisp at rest
const LOGO_BOB_SPEED := 2.0       # rad/s (art direction: idle bob 2.0 ± 0.3)
const LOGO_PHASE_STEP := 0.35
const ROW_LIFT_PX := 4.0
const ENTRY_SLIDE_PX := 520.0
const LETTER_POP_STAGGER := 0.07
## The server closes connections that sit in the menu for 60 s. Keep the room
## list alive while somebody is here; after AWAY_MSEC without input let it close.
const LIST_REFRESH_SECONDS := 30.0
const AWAY_MSEC := 300000
const VERSION_CLICKS := 5
const VERSION_CLICK_GAP_MSEC := 800

@onready var _body: MarginContainer = $Body
@onready var _logo: HBoxContainer = $Body/Column/LogoBox/Logo
@onready var _play_panel: PanelContainer = $Body/Column/Columns/PlaySlot/PlayPanel
@onready var _rooms_panel: PanelContainer = $Body/Column/Columns/RoomsSlot/RoomsPanel
@onready var _name_edit: LineEdit = $Body/Column/Columns/PlaySlot/PlayPanel/VBox/NameEdit
@onready var _room_name_edit: LineEdit = $Body/Column/Columns/PlaySlot/PlayPanel/VBox/RoomNameEdit
@onready var _public_check: CheckBox = $Body/Column/Columns/PlaySlot/PlayPanel/VBox/Options/PublicCheck
@onready var _max_players: OptionButton = $Body/Column/Columns/PlaySlot/PlayPanel/VBox/Options/MaxPlayers
@onready var _tagline: Label = $Body/Column/Tagline
@onready var _mode_row: HBoxContainer = $Body/Column/Columns/PlaySlot/PlayPanel/VBox/ModeRow
@onready var _classic_btn: Button = $Body/Column/Columns/PlaySlot/PlayPanel/VBox/ModeRow/ClassicBtn
@onready var _custom_btn: Button = $Body/Column/Columns/PlaySlot/PlayPanel/VBox/ModeRow/CustomBtn
@onready var _preset_list: OptionButton = $Body/Column/Columns/PlaySlot/PlayPanel/VBox/PresetList
@onready var _preset_note: Label = $Body/Column/Columns/PlaySlot/PlayPanel/VBox/PresetNote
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
var _quick_btn: Button
var _conn_chip: PanelContainer
var _chip_tween: Tween
var _chip_state := ""
var _logo_letters: Array[TextureRect] = []   # Q U E E N S
var _logo_pop: Array = []             # Effects.Spring per letter: scale 0 -> 1 pop-in
var _logo_mark: TextureRect                  # the card part of the wordmark
var _logo_time := 0.0
var _rooms_signature := ""
var _was_connected := false
var _advanced: Control = null
var _version_clicks := 0
var _version_click_msec := 0
var _last_input_msec := 0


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
	Network.session_ready.connect(func(in_room: bool) -> void:
		_refresh_status()
		if not in_room:
			_request_rooms())
	# A request that was on its way when the line dropped gets no answer.
	Network.session_lost.connect(func() -> void: _set_busy(false))
	# Steam friend invites: "Join game" while running, or a cold launch via invite.
	GameState.server_error.connect(_on_server_error)
	_fill_rooms()
	_refresh_status()
	# One request subscribes this connection: the server pushes list changes.
	_request_rooms()
	_last_input_msec = Time.get_ticks_msec()
	var refresh := Timer.new()
	refresh.wait_time = LIST_REFRESH_SECONDS
	refresh.autostart = true
	refresh.timeout.connect(func() -> void:
		if Time.get_ticks_msec() - _last_input_msec < AWAY_MSEC:
			_request_rooms())
	add_child(refresh)
	_play_entry()


## Somebody is here: wake the connection if the server closed it for idling.
func _input(_event: InputEvent) -> void:
	_last_input_msec = Time.get_ticks_msec()
	if Network.asleep:
		Network.connect_to_server()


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


## The wordmark PNG cut into its parts (AtlasTexture per LOGO_PARTS entry), laid
## out at LOGO_SCALE inside one fixed-size box, so each part can pop and bob.
func _build_logo() -> void:
	var box := Control.new()
	box.name = "Wordmark"
	box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	box.custom_minimum_size = LOGO_SIZE * LOGO_SCALE
	_logo.add_child(box)
	for i in LOGO_PARTS.size():
		var cell: Rect2 = LOGO_PARTS[i][0]
		var atlas := AtlasTexture.new()
		atlas.atlas = LOGO
		atlas.region = cell
		var part := TextureRect.new()
		part.texture = atlas
		part.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
		part.stretch_mode = TextureRect.STRETCH_SCALE
		part.mouse_filter = Control.MOUSE_FILTER_IGNORE
		part.position = LOGO_PARTS[i][1] * LOGO_SCALE
		part.size = cell.size * LOGO_SCALE
		part.pivot_offset = part.size / 2.0
		box.add_child(part)
		part.set_meta("rest_y", part.position.y)
		if i == 0:
			_logo_mark = part
		else:
			_logo_letters.append(part)
			_logo_pop.append(Effects.Spring.new(1.0, 260.0, 14.0))
	box.move_child(_logo_mark, -1)       # card drawn over the letters it overlaps


func _build_controls() -> void:
	_name_edit.max_length = Protocol.MAX_PLAYER_NAME
	var saved := Network.player_name.strip_edges()
	if saved.is_empty() or saved == "Player":
		saved = SteamManager.player_name   # Steam persona when available, "Player" otherwise
	_name_edit.text = saved
	_name_edit.text_changed.connect(func(_t: String) -> void: _store_name())
	# Not clear(): that emits text_changed, which would save a name again.
	AppLifecycle.data_deleted.connect(func() -> void: _name_edit.text = "")
	_room_name_edit.max_length = Protocol.MAX_ROOM_NAME
	_build_modes()
	_code_edit.max_length = Protocol.ROOM_CODE_LENGTH + 4
	_rooms_hint.text = Device.hint("Click a room to join.", "Tap a room to join.")
	_code_edit.virtual_keyboard_type = LineEdit.KEYBOARD_TYPE_URL  # no autocorrect on a code
	_code_edit.text_changed.connect(_uppercase_code)
	_code_edit.text_submitted.connect(func(_t: String) -> void: _on_join_code())
	_quick_btn = UI.button("QUICK PLAY", _on_quick_play, UI.FS_HEADING, "red")
	_quick_btn.name = "QuickBtn"
	_quick_btn.tooltip_text = "Play right away: people first, bots in the free seats after a few seconds."
	Effects.wire_button(_quick_btn)
	_name_edit.add_sibling(_quick_btn)
	_wire_button(_create_btn, _on_create)
	_wire_button(_join_btn, _on_join_code)
	_wire_button(_refresh_btn, _on_refresh_pressed)
	var settings_btn := UI.button("SETTINGS", func() -> void: get_tree().call_group("app", "open_settings"), 22, "ghost")
	settings_btn.name = "SettingsBtn"
	_quit_btn.add_sibling(settings_btn)
	_quit_btn.get_parent().move_child(settings_btn, _quit_btn.get_index())
	var rules_btn := UI.button(TutorialText.t("menu.button"), func() -> void: get_tree().call_group("app", "open_how_to_play"), 22, "cyan")
	rules_btn.name = "RulesBtn"
	settings_btn.get_parent().add_child(rules_btn)
	settings_btn.get_parent().move_child(rules_btn, settings_btn.get_index())
	_wire_button(_quit_btn, func() -> void: get_tree().quit())
	_version.text = _version_text()
	_version.mouse_filter = Control.MOUSE_FILTER_STOP
	_version.gui_input.connect(_on_version_input)


## Classic or Custom, and which preset. Only for servers with custom games.
func _build_modes() -> void:
	var group := ButtonGroup.new()
	for b in [_classic_btn, _custom_btn]:
		b.button_group = group
		_wire_button(b, _refresh_status)
	for p in RoomPresets.PRESETS:
		if p.id != RoomPresets.CLASSIC:
			_preset_list.add_item("")
			_preset_list.set_item_metadata(_preset_list.item_count - 1, p.id)
	_preset_list.item_selected.connect(func(_i: int) -> void: _refresh_status())
	_max_players.item_selected.connect(func(_i: int) -> void: _refresh_status())


## The preset the next room gets.
func _chosen_preset() -> Dictionary:
	if not _custom_games() or not _custom_btn.button_pressed:
		return RoomPresets.by_id(RoomPresets.CLASSIC)
	return RoomPresets.by_id(str(_preset_list.get_selected_metadata()))


func _custom_games() -> bool:
	return Network.supports(Protocol.FEATURE_CUSTOM_GAMES)


## Fits the choices to the server and to each other. The server can change while
## the menu is open; what the player picked stays when it still exists.
func _refresh_modes() -> void:
	var custom_games := _custom_games()
	var most := Protocol.MAX_PLAYERS if custom_games else Protocol.CLASSIC_MAX_PLAYERS
	if _max_players.item_count != most - Protocol.MIN_PLAYERS + 1:
		var players := _max_players.get_selected_id() if _max_players.selected >= 0 else Protocol.CLASSIC_MAX_PLAYERS
		_max_players.clear()
		for n in range(Protocol.MIN_PLAYERS, most + 1):
			_max_players.add_item(str(n), n)
		_max_players.select(_max_players.get_item_index(mini(players, most)))
		_tagline.text = "a memory card game for %d–%d players" % [Protocol.MIN_PLAYERS, most]
	var custom := custom_games and _custom_btn.button_pressed
	_mode_row.visible = custom_games
	_classic_btn.theme_type_variation = &"ButtonGhost" if custom else &"ButtonGreen"
	_custom_btn.theme_type_variation = &"ButtonGreen" if custom else &"ButtonGhost"
	_preset_list.visible = custom
	_preset_note.visible = custom
	var max_p := _max_players.get_selected_id()
	for i in _preset_list.item_count:
		var p := RoomPresets.by_id(str(_preset_list.get_item_metadata(i)))
		var fits := RoomPresets.fits(p, max_p)
		_preset_list.set_item_text(i, RoomPresets.title(p) if fits else _too_many(p))
		_preset_list.set_item_disabled(i, not fits)
	var preset := _chosen_preset()
	if RoomPresets.fits(preset, max_p):
		_preset_note.text = "%s You can change every rule in the lobby." % preset.about
		_preset_note.remove_theme_color_override("font_color")
	else:
		_preset_note.text = "%s has cards for %d players at most. Pick fewer players or another game." % [preset.name, RoomPresets.seats(preset)]
		_preset_note.add_theme_color_override("font_color", UI.COLOR_ERROR)


func _too_many(preset: Dictionary) -> String:
	return "%s · up to %d players" % [preset.name, RoomPresets.seats(preset)]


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
	_body.modulate.a = 0.0
	await get_tree().process_frame
	if not is_inside_tree():
		return
	# Whole screen rises from below on a spring (brief §7), after the first layout.
	Effects.slide_in_from_below(_body, ENTRY_SLIDE_PX)
	var mark_tw := _logo_mark.create_tween()
	mark_tw.tween_interval(0.15)
	mark_tw.tween_property(_logo_mark, "scale", Vector2.ONE, 0.4).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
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
	Network.send(Protocol.create_room(n, room_name, _public_check.button_pressed, max_p,
		RoomPresets.create_options(_chosen_preset())))


## Where keys and pads start on this screen.
func default_focus() -> Control:
	return _quick_btn if _quick_btn.is_visible_in_tree() and not _quick_btn.disabled else _name_edit


func _on_quick_play() -> void:
	if _busy:
		return
	var n := _store_name()
	_set_busy(true)
	Network.send(Protocol.quick_play(n))


## Codes are upper case; phones start in lower case.
func _uppercase_code(text: String) -> void:
	var caret := _code_edit.caret_column
	if text != text.to_upper():
		_code_edit.text = text.to_upper()
		_code_edit.caret_column = caret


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
	if Network.is_connected_to_server():
		_request_rooms()
	else:
		Network.retry_now()


# --- Advanced -> Server (hidden: 5 clicks on the version) -------------------------------

func _on_version_input(ev: InputEvent) -> void:
	if not (ev is InputEventMouseButton and ev.pressed and (ev as InputEventMouseButton).button_index == MOUSE_BUTTON_LEFT):
		return
	var now := Time.get_ticks_msec()
	_version_clicks = _version_clicks + 1 if now - _version_click_msec < VERSION_CLICK_GAP_MSEC else 1
	_version_click_msec = now
	if _version_clicks >= VERSION_CLICKS:
		_version_clicks = 0
		_open_advanced()


func _open_advanced() -> void:
	if _advanced != null:
		return
	_advanced = Control.new()
	_advanced.name = "Advanced"
	_advanced.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_advanced.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(_advanced)
	var dim := ColorRect.new()
	dim.color = Color(UI.COLOR_INK, 0.72)
	dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	dim.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_advanced.add_child(dim)
	var col := UI.centered_column(_advanced, 820.0)
	col.add_child(UI.heading("Advanced"))
	col.add_child(UI.label("Server", UI.FS_SMALL, UI.COLOR_MUTED))
	var edit := LineEdit.new()
	edit.name = "ServerEdit"
	edit.placeholder_text = AppConfig.default_server_url()
	edit.text = AppConfig.custom_server_url()
	col.add_child(edit)
	var note := UI.label("Leave empty to use the game's own server.", UI.FS_SMALL, UI.COLOR_MUTED)
	col.add_child(note)
	var save := func() -> void:
		var text := edit.text.strip_edges()
		var problem := AppConfig.url_problem(text) if not text.is_empty() else ""
		if not problem.is_empty():
			note.text = problem
			note.add_theme_color_override("font_color", UI.COLOR_RED)
			AudioManager.play("error")
			return
		AppConfig.save_custom_server_url(text)
		_close_advanced()
		Network.set_server_url(AppConfig.server_url())
	edit.text_submitted.connect(func(_t: String) -> void: save.call())
	var buttons := UI.hbox(16)
	buttons.alignment = BoxContainer.ALIGNMENT_CENTER
	buttons.add_child(UI.button("Save", save, UI.FS_BODY, "gold"))
	buttons.add_child(UI.button("Cancel", _close_advanced, UI.FS_BODY, "ghost"))
	col.add_child(buttons)
	edit.grab_focus()


func _close_advanced() -> void:
	if _advanced != null:
		_advanced.queue_free()
		_advanced = null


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
	panel.tooltip_text = Device.hint("Click to join %s", "Tap to join %s") % code if joinable else ("Full" if full else "A game is running")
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
	panel.focus_mode = Control.FOCUS_ALL
	panel.gui_input.connect(func(ev: InputEvent) -> void: _on_row_input(panel, ev))
	if Device.is_touch():
		panel.mouse_filter = Control.MOUSE_FILTER_PASS  # a drag scrolls the list
		panel.custom_minimum_size.y = Device.min_target()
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
	var click := ev as InputEventMouseButton
	if click != null and click.button_index != MOUSE_BUTTON_LEFT:
		return
	var clicked: bool = click != null and click.pressed
	if click != null and Device.is_touch():
		# Act when the finger leaves, unless it scrolled the list.
		if click.pressed:
			panel.set_meta("press", click.global_position)
			return
		clicked = Device.is_tap(panel.get_meta("press", Vector2.INF), click.global_position)
	if not clicked and not ev.is_action_pressed("ui_accept"):
		return
	panel.accept_event()
	# Single click joins; a double click arrives as press + press(double_click)
	# and the busy flag swallows the second one.
	if not panel.get_meta("joinable", false):
		Effects.shake(panel, 6.0, 0.25)
		AudioManager.play("error")
		return
	Effects.juice_up(panel, 0.08, 0.01)
	AudioManager.play("button_press")
	_on_room_activated(str(panel.get_meta("code")))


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
	_refresh_modes()
	_create_btn.disabled = _busy or not connected \
		or not RoomPresets.fits(_chosen_preset(), _max_players.get_selected_id())
	_quick_btn.disabled = _busy or not connected
	_quick_btn.visible = not connected or Network.supports(Protocol.FEATURE_QUICK_PLAY)
	_join_btn.disabled = _busy or not connected
	_refresh_btn.text = "REFRESH" if connected else "RETRY"
	var color := UI.COLOR_MUTED
	var text := ""
	var chip_state := "offline"
	if connected:
		text = "Connected to %s" % AppConfig.server_label(Network.url)
		chip_state = "online"
		if _busy:
			text = "Waiting for the server…"
	elif Network.connection_state == Network.State.CONNECTING or Network.connection_state == Network.State.CONNECTED:
		text = "Connecting to %s…" % AppConfig.server_label(Network.url)
		chip_state = "connecting"
	elif Network.asleep:
		text = "Paused while you were away"
	else:
		color = UI.COLOR_ERROR
		text = "Not connected to %s. %s" % [AppConfig.server_label(Network.url), Network.last_error]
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
