extends Control
## Room lobby: players, ready toggle, leave. The server starts the game when
## everyone is ready. A room may have no host (a table that Quick Play opened):
## then nobody gets the options, the bot buttons, Kick or the crown.
## Layout lives in scenes/screens/lobby_screen.tscn; this script fills the
## code chip and the player plaques and keeps the GameState.room_changed
## driven _refresh() and the Protocol.set_ready() call of the old screen.
##
## Balatro study notes (what this screen borrows, feel only, no assets):
## - A run-setup style screen: a short stack of centred elements, each one
##   big and chunky, with lots of air between them; nothing is small.
## - The key fact (there: deck + stake; here: the room code) is a fat chip
##   you can read from across the room, and interacting with it is tactile:
##   click -> it punches and confirms in place ("COPIED ✓").
## - Objects breathe at rest: each plaque scales 1.0 <-> 1.015 over 3 s on
##   its own phase, like Balatro's jokers/cards idling in their slots.
## - State is over-communicated with chips: gold crown for the host, green
##   READY pops when toggled, red DISCONNECTED; a ready plaque's border goes
##   green so the whole row reads at a glance.
## - Join / leave are physical: a plaque pops in with an overshoot, shrinks
##   out when someone leaves. The primary button (READY) is the biggest and
##   turns green once set; LEAVE is a quiet ghost button beside it.
## BALATRO-BRIEF pass (docs/BALATRO-BRIEF.md, ART-DIRECTION §0): the swirl is
## the lobby's own teal -> cyan -> lime wave, the screen rises from below on a
## spring, plaques pop in on springs, every hover/click juices (wiggle + slab
## press), light bars sweep the plaques and pixel sparkles drift.

const Protocol = preload("res://scripts/protocol.gd")
const RoomPresets = preload("res://scripts/room_presets.gd")
const Device = preload("res://scripts/device.gd")
const UI = preload("res://scripts/ui/ui.gd")
const TableBackground = preload("res://scripts/ui/table_background.gd")

const BREATHE_PERIOD := 3.0
const BREATHE_AMPLITUDE := 0.0075     # 1.0 <-> 1.015
const PLAQUE_MIN_SIZE := Vector2(250, 170)
## With more players than this the plaques get small and go in rows of up to
## COMPACT_COLUMNS, so that 16 of them leave room for the options.
const ROOMY_PLAQUES := 4
const COMPACT_COLUMNS := 8
const COMPACT_GAP := 10
const COMPACT_MARGIN := 8.0
const COPIED_SECONDS := 1.2

@onready var _body: MarginContainer = $Body
@onready var _title: JuicyLabel = $Body/Column/RoomName
@onready var _code_box: CenterContainer = $Body/Column/CodeBox
@onready var _info: JuicyLabel = $Body/Column/Info
@onready var _plaques_box: GridContainer = $Body/Column/PlaquesBox/Plaques
@onready var _ready_btn: Button = $Body/Column/Buttons/ReadyBtn
@onready var _leave_btn: Button = $Body/Column/Buttons/LeaveBtn
@onready var _invite_btn: Button = $Body/Column/Buttons/InviteBtn
@onready var _status: JuicyLabel = $Body/Column/Status

var _options_box: HFlowContainer
var _option_controls: Dictionary = {}   # option key -> OptionButton / CheckBox (host only)
var _options_sig := ""
var _rank_buttons: Dictionary = {}       # rank -> toggle Button, pressed = in the deck (host only)
var _ranks_sent: Variant = null          # excluded ranks sent and not yet confirmed
var _cards_note: Label                   # how many cards there are, how many a full table needs
var _roomy_gap := 0
var _match_line: Label                   # totals of a match (room option target_score)
var _queue_secs := -1
var _add_bot_btn: Button
var _code_chip: PanelContainer
var _code_label: Label
var _code_text := ""
var _copied_tween: Tween
# player id -> {"node": PanelContainer, "phase": float, "pop": Effects.Spring, "ready": bool, "sig": String}
var _plaques: Dictionary = {}
var _time := 0.0
var _first_refresh := true
var _me_ready := false
var _all_ready_before := false


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var bg := TableBackground.create()
	add_child(bg)
	move_child(bg, 0)
	bg.apply_preset("lobby", 0.0)
	var sparkles := Effects.sparkles(self, [UI.COLOR_GOLD, UI.COLOR_CREAM])
	move_child(sparkles, 1)
	_build_code_chip()
	if Device.is_touch():
		($Body/Column/CodeHint as Label).text = "tap the code to copy it · share it to invite friends"
	_wire_button(_ready_btn, _toggle_ready)
	_wire_button(_leave_btn, func() -> void: GameState.leave_room())
	_wire_button(_invite_btn, _invite_friends)
	_invite_btn.visible = SteamManager.is_steam_ready
	_build_bot_controls()
	_options_box = HFlowContainer.new()
	_options_box.name = "Options"
	_options_box.alignment = FlowContainer.ALIGNMENT_CENTER
	_options_box.add_theme_constant_override("h_separation", 24)
	_ready_btn.get_parent().add_sibling(_options_box)
	_options_box.get_parent().move_child(_options_box, _ready_btn.get_parent().get_index())
	_match_line = UI.label("", UI.FS_SMALL, UI.COLOR_GOLD_LIGHT)
	_match_line.name = "MatchTotals"
	_match_line.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_match_line.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_info.add_sibling(_match_line)
	GameState.room_changed.connect(_refresh)
	GameState.server_error.connect(_on_server_error)
	Network.session_ready.connect(func(_in_room: bool) -> void:
		_ranks_sent = null  # what was on its way when the line dropped is lost
		_refresh())
	_roomy_gap = _plaques_box.get_theme_constant("h_separation")
	_body.resized.connect(_layout_plaques)
	_plaques_box.child_order_changed.connect(_layout_plaques, CONNECT_DEFERRED)
	_refresh()
	_title.pop()
	_body.modulate.a = 0.0
	await get_tree().process_frame
	if is_inside_tree():
		Effects.slide_in_from_below(_body)


func _process(delta: float) -> void:
	_time += delta
	if GameState.is_queued():
		var secs := ceili(GameState.queue_seconds_left())
		if secs != _queue_secs:
			_queue_secs = secs
			_set_status("Finding players… starting in %d s at most, bots take the free seats." % secs, false)
	for id in _plaques:
		var p: Dictionary = _plaques[id]
		var node: Control = p["node"]
		if not is_instance_valid(node):
			continue
		var breathe := 1.0 + BREATHE_AMPLITUDE + BREATHE_AMPLITUDE * sin(_time * TAU / BREATHE_PERIOD + float(p["phase"]))
		var pop: Effects.Spring = p["pop"]
		node.pivot_offset = node.size / 2.0
		node.scale = Vector2.ONE * breathe * maxf(0.0, float(pop.step(delta)))
		node.rotation = sin(_time * 1.2 + float(p["phase"])) * 0.01 * Effects.motion_scale


# --- build -------------------------------------------------------------------------

func _wire_button(b: Button, on_pressed: Callable) -> void:
	b.pressed.connect(on_pressed)
	b.pivot_offset = b.size / 2.0
	b.resized.connect(func() -> void: b.pivot_offset = b.size / 2.0)
	Effects.add_button_effects(b)
	Effects.wire_button(b)


## Host only: "ADD BOT", next to the other buttons.
func _build_bot_controls() -> void:
	_add_bot_btn = UI.button("ADD BOT", func() -> void:
		Network.send(Protocol.add_bot(_chosen_bot_level())), UI.FS_BODY, "cyan")
	Effects.wire_button(_add_bot_btn)
	_ready_btn.get_parent().add_child(_add_bot_btn)


## The room's "Bot level" option, as the host sees it. Read from the control, so
## a level picked a moment ago counts before the server confirms it.
func _chosen_bot_level() -> String:
	var list := _option_controls.get("bot_level") as OptionButton
	if list != null and list.selected >= 0 and list.selected < Protocol.BOT_LEVELS.size():
		return Protocol.BOT_LEVELS[list.selected]
	return Protocol.DEFAULT_BOT_LEVEL


## The host edits the options, everyone else reads them. Rebuilt only when the
## set of options or the host changes; otherwise the values are updated in place
## so an open drop-down survives other people's changes.
func _refresh_options(editable: bool) -> void:
	var options := Protocol.room_options(GameState.room)
	var specs := Protocol.ROOM_OPTIONS.filter(func(s: Dictionary) -> bool: return Protocol.option_shown(s, options))
	var custom := Protocol.options_custom(options)
	# To read, "nothing left out" says nothing.
	if not editable and Protocol.options_excluded(options).is_empty():
		specs = specs.filter(func(s: Dictionary) -> bool: return not s.has("ranks"))
	var sig := "%s|%s|%s" % [editable, custom, specs.map(func(s: Dictionary) -> String: return s.key)]
	if sig != _options_sig:
		_options_sig = sig
		_option_controls.clear()
		_rank_buttons.clear()
		_ranks_sent = null
		_cards_note = null
		for c in _options_box.get_children():
			_options_box.remove_child(c)
			c.queue_free()
		if custom:
			_options_box.add_child(_make_preset(editable))
		for spec in specs:
			_options_box.add_child(_make_option(spec, editable))
	for spec in specs:
		var value: Variant = options[spec.key]
		var control: Control = _option_controls[spec.key]
		if spec.has("ranks") and editable:
			_show_ranks(Protocol.options_excluded(options))
		elif control is OptionButton:
			var list := control as OptionButton
			var at := _option_index(spec, value)
			if at < 0:  # a value we do not offer: show it anyway, in one extra line
				if list.item_count == spec.values.size():
					list.add_item("")
				at = list.item_count - 1
				list.set_item_text(at, Protocol.option_text(spec, value))
			list.select(at)
		elif control is CheckBox:
			(control as CheckBox).set_pressed_no_signal(value == true)
		else:
			(control as Label).text = "%s: %s" % [spec.label, Protocol.option_text(spec, value)]
	if custom:
		_show_preset(options)
		if editable:
			_show_what_fits(options)


func _option_index(spec: Dictionary, value: Variant) -> int:
	for i in spec.values.size():
		# JSON numbers are floats: compare as numbers, not with find().
		if str(spec.values[i]) == (str(int(value)) if value is float else str(value)):
			return i
	return -1


# --- custom games: presets, decks and ranks ---------------------------------------------

func _make_preset(editable: bool) -> Control:
	if not editable:
		var text := UI.label("", UI.FS_SMALL, UI.COLOR_GOLD_LIGHT)
		_option_controls["preset"] = text
		return text
	var row := UI.hbox(8)
	row.add_child(UI.label("Game", UI.FS_BODY, UI.COLOR_GOLD_LIGHT))
	var list := OptionButton.new()
	for p in RoomPresets.PRESETS:
		list.add_item(RoomPresets.title(p))
	list.add_item(RoomPresets.CUSTOM_NAME)  # what other rules are called, nothing to pick
	list.set_item_disabled(list.item_count - 1, true)
	list.item_selected.connect(func(i: int) -> void:
		if i < RoomPresets.PRESETS.size():
			_send_preset(RoomPresets.PRESETS[i]))
	row.add_child(list)
	_option_controls["preset"] = list
	return row


## All of the preset at once, so that no rule of the one before stays. Only
## options that this server has.
func _send_preset(preset: Dictionary) -> void:
	var known := Protocol.room_options(GameState.room)
	var send := {}
	var full := RoomPresets.full_options(preset, Protocol.room_max_players(GameState.room))
	for key in full:
		if known.has(key):
			send[key] = full[key]
	_ranks_sent = null
	Network.send(Protocol.set_options(send))


func _show_preset(options: Dictionary) -> void:
	var preset := RoomPresets.matching(options, Protocol.room_max_players(GameState.room))
	var control: Control = _option_controls["preset"]
	if control is OptionButton:
		(control as OptionButton).select(RoomPresets.PRESETS.find(preset) if not preset.is_empty() else RoomPresets.PRESETS.size())
	else:
		(control as Label).text = "Game: %s" % (RoomPresets.CUSTOM_NAME if preset.is_empty() else RoomPresets.title(preset))


## 13 cards to put in or take out, and what that leaves.
func _make_ranks() -> Control:
	var col := UI.vbox(6)
	var grid := GridContainer.new()
	grid.columns = 7 if Device.is_phone() else Protocol.RANKS
	grid.add_theme_constant_override("h_separation", 6)
	grid.add_theme_constant_override("v_separation", 6)
	grid.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	for rank in range(1, Protocol.RANKS + 1):
		var b := UI.button(Protocol.rank_short(rank), Callable(), UI.FS_BODY, "green")
		b.toggle_mode = true
		b.button_pressed = true
		b.custom_minimum_size.x = 64.0
		b.toggled.connect(func(_on: bool) -> void: _send_ranks())
		b.draw.connect(_cross_out.bind(b))
		_rank_buttons[rank] = b
		grid.add_child(b)
	_cards_note = UI.label("", UI.FS_SMALL, UI.COLOR_TEXT)
	_cards_note.name = "CardsNote"
	_cards_note.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_cards_note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	col.add_child(grid)
	col.add_child(_cards_note)
	return col


## A red cross in the corner of a rank that is left out; the rank stays readable.
## One that is only greyed out is in the deck and has to stay.
func _cross_out(b: Button) -> void:
	if b.button_pressed:
		return
	var arm := clampf(minf(b.size.x, b.size.y) * 0.13, 6.0, 11.0)
	var at := Vector2(b.size.x - arm - 9.0, arm + 8.0)
	for line in [[UI.COLOR_INK, 9.0], [UI.COLOR_RED_LIGHT, 5.0]]:
		b.draw_line(at - Vector2(arm, arm), at + Vector2(arm, arm), line[0], line[1])
		b.draw_line(at - Vector2(arm, -arm), at + Vector2(arm, -arm), line[0], line[1])


## The ranks as the buttons show them, so that a second press right after the
## first one does not undo it.
func _ranks_out() -> Array:
	return _rank_buttons.keys().filter(func(rank: int) -> bool: return not (_rank_buttons[rank] as Button).button_pressed)


## Without `decks` the server adds decks when the table needs them.
func _send_ranks() -> void:
	_ranks_sent = _ranks_out()
	_look_of_ranks()
	Network.send(Protocol.set_options({"excluded_ranks": _ranks_sent}))


func _show_ranks(excluded: Array) -> void:
	if _ranks_sent != null and _ranks_sent != excluded:
		return  # an answer to an earlier press: the last one is still on its way
	_ranks_sent = null
	for rank in _rank_buttons:
		(_rank_buttons[rank] as Button).set_pressed_no_signal(not excluded.has(rank))
	_look_of_ranks()


func _look_of_ranks() -> void:
	for rank in _rank_buttons:
		var b: Button = _rank_buttons[rank]
		var in_deck := b.button_pressed
		b.theme_type_variation = &"ButtonGreen" if in_deck else &"ButtonGhost"
		b.queue_redraw()  # _cross_out
		b.tooltip_text = "%s: %s" % [Protocol.rank_name(rank), "in the deck" if in_deck else "left out"]


## Turns off what would leave too few cards for a full table, and says why.
func _show_what_fits(options: Dictionary) -> void:
	var seats := Protocol.room_max_players(GameState.room)
	var hand := Protocol.options_hand_size(options)
	var decks := Protocol.options_decks(options)
	var excluded := _ranks_out() if not _rank_buttons.is_empty() else Protocol.options_excluded(options)
	var fits := func(d: int, out: Array, h: int) -> bool: return Protocol.max_players_for(d, out, h) >= seats
	var blocked := false
	for rank in _rank_buttons:
		var b: Button = _rank_buttons[rank]
		b.disabled = b.button_pressed and not fits.call(Protocol.MAX_DECKS, excluded + [rank], hand)
		blocked = blocked or b.disabled
	for spec in Protocol.ROOM_OPTIONS:
		var list := _option_controls.get(spec.key) as OptionButton
		if list == null or not spec.key in ["decks", "hand_size"]:
			continue
		for i in spec.values.size():
			var ok: bool = fits.call(spec.values[i], excluded, hand) if spec.key == "decks" \
				else fits.call(Protocol.MAX_DECKS, excluded, spec.values[i])
			list.set_item_disabled(i, not ok)
			blocked = blocked or not ok
	var presets := _option_controls.get("preset") as OptionButton
	for i in RoomPresets.PRESETS.size():
		var p: Dictionary = RoomPresets.PRESETS[i]
		var ok := RoomPresets.fits(p, seats)
		presets.set_item_disabled(i, not ok)
		presets.set_item_text(i, RoomPresets.title(p) if ok else "%s · up to %d players" % [p.name, RoomPresets.seats(p)])
		blocked = blocked or not ok
	if _cards_note != null:
		_cards_note.text = "%s cards in play · %d players need %d.%s" % [Protocol.card_count(decks, excluded), seats,
			Protocol.cards_needed(seats, hand), " Greyed-out choices would leave too few." if blocked else ""]


## A refused change brings no new state: show what the room really has.
func _on_server_error(_code: String, text: String, request_type: String) -> void:
	if request_type == Protocol.C_SET_OPTIONS:
		_ranks_sent = null
		_refresh_options(GameState.is_host() and Protocol.room_phase(GameState.room) != Protocol.ROOM_IN_GAME)
	_set_status(text, true)


func _make_option(spec: Dictionary, editable: bool) -> Control:
	var key: String = spec.key
	if not editable or Protocol.option_read_only(spec):
		var text := UI.label("", UI.FS_SMALL, UI.COLOR_TEXT)
		_option_controls[key] = text
		return text
	if spec.has("ranks"):
		var ranks := _make_ranks()
		_option_controls[key] = ranks
		return ranks
	if not spec.has("values"):
		var check := CheckBox.new()
		check.text = spec.label
		check.toggled.connect(func(on: bool) -> void: Network.send(Protocol.set_options({key: on})))
		_option_controls[key] = check
		return check
	var row := UI.hbox(8)
	row.add_child(UI.label(spec.label, UI.FS_BODY))
	var list := OptionButton.new()
	for v in spec.values:
		list.add_item(Protocol.option_text(spec, v))
	list.item_selected.connect(func(i: int) -> void:
		if i < spec.values.size():
			Network.send(Protocol.set_options({key: spec.values[i]})))
	row.add_child(list)
	_option_controls[key] = list
	return row


## Where keys and pads start on this screen.
func default_focus() -> Control:
	return _ready_btn if _ready_btn.is_visible_in_tree() else _leave_btn


func _build_code_chip() -> void:
	_code_chip = UI.chip("······", UI.COLOR_GOLD, UI.FS_HEADING)
	_code_chip.mouse_filter = Control.MOUSE_FILTER_STOP
	_code_chip.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	_code_chip.tooltip_text = Device.hint("Click to copy the room code", "Tap to copy the room code")
	var sb := _code_chip.get_theme_stylebox("panel") as StyleBoxFlat
	if sb != null:
		sb.content_margin_left = 28
		sb.content_margin_right = 28
		sb.content_margin_top = 6
		sb.content_margin_bottom = 10
		sb.border_width_bottom = 6
	_code_label = _code_chip.get_node("Text") as Label
	_code_chip.focus_mode = Control.FOCUS_ALL
	_code_chip.gui_input.connect(_on_code_input)
	_code_chip.mouse_entered.connect(func() -> void: _hover_chip(true))
	_code_chip.mouse_exited.connect(func() -> void: _hover_chip(false))
	if Device.is_touch():
		_code_chip.custom_minimum_size.y = Device.min_target()
	_code_box.add_child(_code_chip)


## READY is the gold slab; once you are ready it turns into the theme's green
## slab (ButtonGreen) so "READY ✓" reads as done.
func _set_ready_look(is_ready: bool) -> void:
	_ready_btn.theme_type_variation = &"ButtonGreen" if is_ready else &"ButtonGold"
	_ready_btn.text = "READY ✓" if is_ready else "READY"


# --- code chip ---------------------------------------------------------------------

func _hover_chip(on: bool) -> void:
	if on:
		Effects.juice_up(_code_chip, 0.06, 0.04, 0.35)
		AudioManager.play("button_hover", 0.08)


func _on_code_input(ev: InputEvent) -> void:
	if ev.is_action_pressed("ui_accept"):
		_copy_code()
		_code_chip.accept_event()
		return
	if ev is InputEventMouseButton and ev.pressed and (ev as InputEventMouseButton).button_index == MOUSE_BUTTON_LEFT:
		_copy_code()


## Steam overlay invite dialog; falls back to copying the code.
func _invite_friends() -> void:
	if SteamManager.open_invite_dialog(Protocol.room_code(GameState.room)):
		_set_status("Pick friends in the Steam overlay.", false)
	else:
		_copy_code()


func _copy_code() -> void:
	DisplayServer.clipboard_set(Protocol.room_code(GameState.room))
	_set_status("Room code copied.", false)
	AudioManager.play("button_press")
	Effects.juice_up(_code_chip, 0.4, 0.12)
	Effects.burst(_code_chip.global_position + _code_chip.size / 2.0, UI.COLOR_GOLD, 14)
	_code_label.text = "COPIED ✓"
	if _copied_tween != null:
		_copied_tween.kill()
	_copied_tween = _code_chip.create_tween()
	_copied_tween.tween_interval(COPIED_SECONDS)
	_copied_tween.tween_callback(func() -> void: _code_label.text = _code_text)


# --- refresh (GameState.room_changed) -------------------------------------------------

func _refresh() -> void:
	if not GameState.in_room():
		return
	var room: Dictionary = GameState.room
	var players: Array = GameState.players()
	var code := Protocol.room_code(room)
	_title.set_text_juicy(Protocol.room_name(room))
	if code != _code_text:
		_code_text = code
		if _copied_tween == null or not _copied_tween.is_running():
			_code_label.text = code
		Effects.juice_up(_code_chip, 0.3, 0.08)
	var games := Protocol.room_games_played(room)
	_info.set_text_juicy("%s room · %d/%d players · %s" % [
		"Public" if Protocol.room_public(room) else "Private",
		players.size(), Protocol.room_max_players(room),
		"no games yet" if games == 0 else "%d game(s) played" % games])

	_match_line.text = GameState.match_text()
	_match_line.visible = not _match_line.text.is_empty()

	var me_ready := false
	var all_ready := true
	var seen: Dictionary = {}
	var index := 0
	for p in players:
		if not (p is Dictionary):
			continue
		var id := Protocol.player_id_of(p)
		var is_ready := Protocol.player_ready(p)
		all_ready = all_ready and (is_ready or Protocol.player_is_bot(p))
		if id == GameState.player_id:
			me_ready = is_ready
		seen[id] = true
		var is_host: bool = GameState.has_host() and (Protocol.player_is_host(p) or id == Protocol.room_host(room))
		_upsert_plaque(id, p, is_host, index)
		index += 1
	for id in _plaques.keys():
		if not seen.has(id):
			_remove_plaque(id)
	_layout_plaques()

	if me_ready != _me_ready or _first_refresh:
		_me_ready = me_ready
		_set_ready_look(me_ready)
		if not _first_refresh:
			Effects.juice_up(_ready_btn, 0.3, 0.05)
	var enough := players.size() >= Protocol.MIN_PLAYERS
	var waiting: bool = GameState.is_queued()
	var in_game := Protocol.room_phase(room) == Protocol.ROOM_IN_GAME
	_ready_btn.disabled = in_game
	_ready_btn.visible = not waiting
	_leave_btn.text = "CANCEL" if waiting else "LEAVE"
	var can_add_bots: bool = GameState.is_host() and Network.supports(Protocol.FEATURE_BOTS) \
		and not in_game and not waiting
	_add_bot_btn.visible = can_add_bots
	_options_box.visible = not waiting
	_refresh_options(GameState.is_host() and not in_game)
	_add_bot_btn.disabled = players.size() >= Protocol.room_max_players(room)

	# The server starts the game by itself once 2+ players are all ready.
	if waiting:
		_queue_secs = -1  # _process writes the countdown
	elif in_game:
		_set_status("A game is running in this room…", false)
	elif not enough and not (Protocol.room_options(room).get("fill_with_bots", false) == true):
		_set_status("Waiting for more players (at least %d). %s" % [Protocol.MIN_PLAYERS,
			"Invite someone or add a bot." if can_add_bots else "The game starts when everyone is ready."], false)
	elif not all_ready:
		_set_status("The game starts as soon as everyone is ready.", false)
	else:
		_set_status("Everyone is ready. Starting…", false)
	var everyone_ready := enough and all_ready and not waiting
	if everyone_ready and not _all_ready_before:
		AudioManager.play("your_turn")
		Effects.juice_up(_status, 0.2, 0.02)
	_all_ready_before = everyone_ready
	_first_refresh = false


# --- plaques ------------------------------------------------------------------------

func _upsert_plaque(id: String, p: Dictionary, is_host: bool, index: int) -> void:
	var is_me := id == GameState.player_id
	var is_ready := Protocol.player_ready(p)
	var connected := Protocol.player_connected(p)
	var is_bot := Protocol.player_is_bot(p)
	var removable: bool = is_bot and GameState.is_host() and Protocol.room_phase(GameState.room) != Protocol.ROOM_IN_GAME \
		and not GameState.is_queued()
	var kickable: bool = not is_bot and not is_me and Network.supports(Protocol.FEATURE_KICK) and GameState.is_host() \
		and Protocol.room_phase(GameState.room) != Protocol.ROOM_IN_GAME and not GameState.is_queued()
	var compact: bool = GameState.players().size() > ROOMY_PLAQUES
	var sig := "%s|%s|%s|%s|%s|%s|%s|%s" % [compact, Protocol.player_name_of(p), is_host, is_ready, connected, is_me, removable, kickable]
	var entry: Dictionary = _plaques.get(id, {})
	var node: PanelContainer = entry.get("node", null)
	var is_new := node == null or not is_instance_valid(node)
	if not is_new and entry.get("sig", "") == sig:
		_plaques_box.move_child(node, mini(index, _plaques_box.get_child_count() - 1))
		return
	if is_new:
		node = PanelContainer.new()
		node.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_plaques_box.add_child(node)
		var pop := Effects.Spring.new(0.0, 260.0, 14.0)
		entry = {"node": node, "phase": index * 1.1 + randf() * 0.3, "pop": pop, "ready": is_ready, "sig": ""}
		_plaques[id] = entry
		var delay := 0.35 + index * 0.08 if _first_refresh else 0.0
		var tw := node.create_tween()
		tw.tween_interval(delay)
		tw.tween_callback(func() -> void:
			pop.target = 1.0
			pop.impulse(14.0)   # overshoot to ~1.15, then settle (brief §2.7)
			if delay <= 0.0: AudioManager.play("player_join")  # someone arrived, not the first cascade
			Effects.play_chain("card_pick", index))
		Effects.light_sweep(node, Color(UI.COLOR_CREAM, 0.06), randf_range(1.0, 5.0))
	_plaques_box.move_child(node, mini(index, _plaques_box.get_child_count() - 1))
	var ready_changed := not is_new and bool(entry.get("ready", false)) != is_ready
	entry["ready"] = is_ready
	entry["sig"] = sig

	# Felt plaque with the gold frame; the frame lights up cream when ready and
	# turns red while the player is disconnected (theme Panel* variations).
	var plaque := &"PanelPlaque"
	if not connected:
		plaque = &"PanelAlert"
	elif is_ready:
		plaque = &"PanelGlow"
	node.theme_type_variation = plaque
	node.remove_theme_stylebox_override("panel")
	if compact:
		var tight := node.get_theme_stylebox("panel").duplicate() as StyleBox
		tight.set_content_margin_all(COMPACT_MARGIN)
		node.add_theme_stylebox_override("panel", tight)
	node.modulate = Color.WHITE if connected else Color(0.7, 0.7, 0.7)

	for c in node.get_children():
		node.remove_child(c)
		c.queue_free()
	if compact:
		node.add_child(_compact_plaque(id, p, is_host, removable, kickable))
		if ready_changed:
			_ready_juice(node, is_ready)
		return
	var col := UI.vbox(10)
	col.mouse_filter = Control.MOUSE_FILTER_IGNORE
	col.alignment = BoxContainer.ALIGNMENT_CENTER
	node.add_child(col)

	var top := UI.hbox(8)
	top.alignment = BoxContainer.ALIGNMENT_CENTER
	top.mouse_filter = Control.MOUSE_FILTER_IGNORE
	if is_host:
		top.add_child(UI.chip("♛", UI.COLOR_GOLD, UI.FS_BODY))
	var name_label := UI.label(Protocol.player_name_of(p), UI.FS_BODY, UI.COLOR_GOLD if is_host else UI.COLOR_TEXT)
	name_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	top.add_child(name_label)
	col.add_child(top)
	if is_me:
		var you := UI.label("(you)", UI.FS_SMALL, UI.COLOR_GOLD_LIGHT)
		you.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		col.add_child(you)

	var chips := UI.hbox(8)
	chips.alignment = BoxContainer.ALIGNMENT_CENTER
	chips.mouse_filter = Control.MOUSE_FILTER_IGNORE
	if is_bot:
		chips.add_child(UI.chip("BOT · %s" % Protocol.player_bot_level(p).to_upper(), UI.COLOR_CYAN))
		if removable:
			chips.add_child(UI.button("Remove", func() -> void: Network.send(Protocol.remove_bot(id)), UI.FS_SMALL, "ghost"))
	elif not connected:
		chips.add_child(UI.chip("DISCONNECTED", UI.COLOR_RED))
	elif is_ready:
		var ready_chip := UI.chip("READY", UI.COLOR_GREEN)
		chips.add_child(ready_chip)
		if ready_changed:
			ready_chip.scale = Vector2.ONE * 0.6
			var tw := ready_chip.create_tween()
			tw.tween_property(ready_chip, "scale", Vector2.ONE, 0.3).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	else:
		var waiting := UI.label("not ready", UI.FS_SMALL, UI.COLOR_MUTED)
		waiting.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		chips.add_child(waiting)
	if kickable:
		chips.add_child(_kick_button(id))
	col.add_child(chips)
	if ready_changed:
		_ready_juice(node, is_ready)


func _ready_juice(node: Control, is_ready: bool) -> void:
	Effects.juice_up(node, 0.25, 0.04)
	AudioManager.play("card_drop" if is_ready else "card_slide")


## The same facts as on a big plaque in two short lines; the button goes below
## them when the plaque is narrow.
func _compact_plaque(id: String, p: Dictionary, is_host: bool, removable: bool, kickable: bool) -> Control:
	var is_me := id == GameState.player_id
	var col := UI.vbox(4)
	col.mouse_filter = Control.MOUSE_FILTER_IGNORE
	col.alignment = BoxContainer.ALIGNMENT_CENTER
	var name_label := UI.label(("♛ " if is_host else "") + Protocol.player_name_of(p), UI.FS_SMALL,
		UI.COLOR_GOLD if is_host else UI.COLOR_TEXT)
	name_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	name_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	name_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	col.add_child(name_label)
	var line := HFlowContainer.new()
	line.alignment = FlowContainer.ALIGNMENT_CENTER
	line.mouse_filter = Control.MOUSE_FILTER_IGNORE
	line.add_theme_constant_override("h_separation", 6)
	line.add_theme_constant_override("v_separation", 4)
	if Protocol.player_is_bot(p):
		line.add_child(UI.chip("BOT %s" % Protocol.player_bot_level(p).to_upper(), UI.COLOR_CYAN))
	elif not Protocol.player_connected(p):
		line.add_child(UI.chip("OFFLINE", UI.COLOR_RED))
	elif Protocol.player_ready(p):
		line.add_child(UI.chip("READY", UI.COLOR_GREEN))
	else:
		line.add_child(UI.label("not ready", UI.FS_SMALL, UI.COLOR_MUTED))
	if is_me:
		line.add_child(UI.label("(you)", UI.FS_SMALL, UI.COLOR_GOLD_LIGHT))
	if removable:
		line.add_child(UI.button("Remove", func() -> void: Network.send(Protocol.remove_bot(id)), UI.FS_SMALL, "ghost"))
	if kickable:
		line.add_child(_kick_button(id))
	col.add_child(line)
	return col


## touch_layout.gd: less air between the big plaques on a phone.
func set_plaque_gap(gap: int) -> void:
	_roomy_gap = gap
	_layout_plaques()


## One row of big plaques, or up to two rows of small ones as wide as the screen
## allows. Counts the children: a plaque that is shrinking away still has a place.
func _layout_plaques() -> void:
	if not is_inside_tree():
		return
	var count := _plaques_box.get_child_count()
	var compact: bool = GameState.players().size() > ROOMY_PLAQUES
	var columns := maxi(1, count)
	if compact and count > COMPACT_COLUMNS:
		columns = ceili(count / 2.0)
	var gap := COMPACT_GAP if compact else _roomy_gap
	_plaques_box.columns = columns
	_plaques_box.add_theme_constant_override("h_separation", gap)
	var least := PLAQUE_MIN_SIZE
	if compact:
		var free := _body.size.x - _body.get_theme_constant("margin_left") - _body.get_theme_constant("margin_right")
		least = Vector2(floorf(minf(PLAQUE_MIN_SIZE.x, (free - gap * (columns - 1)) / columns)), 0)
	for node in _plaques_box.get_children():
		(node as Control).custom_minimum_size = least


## The player cannot come back, so the first press only asks.
func _kick_button(id: String) -> Button:
	var btn := UI.button("Kick", Callable(), UI.FS_SMALL, "ghost")
	btn.tooltip_text = "Remove this player. They cannot join this room again."
	var armed_until := [0]
	btn.pressed.connect(func() -> void:
		if Time.get_ticks_msec() < armed_until[0]:
			Network.send(Protocol.kick(id))
			return
		armed_until[0] = Time.get_ticks_msec() + 3000
		btn.text = "Sure?"
		var tw := btn.create_tween()
		tw.tween_interval(3.0)
		tw.tween_callback(func() -> void: btn.text = "Kick"))
	return btn


func _remove_plaque(id: String) -> void:
	var entry: Dictionary = _plaques[id]
	_plaques.erase(id)
	var node: Control = entry["node"]
	if not is_instance_valid(node):
		return
	node.pivot_offset = node.size / 2.0
	var tw := node.create_tween()
	tw.tween_property(node, "scale", Vector2.ZERO, 0.18).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_IN)
	tw.tween_callback(node.queue_free)
	Effects.juice_up(_plaques_box, 0.03, 0.0, 0.3)
	AudioManager.play("card_slide")


# --- actions (unchanged protocol calls) -----------------------------------------------

func _toggle_ready() -> void:
	var me: Dictionary = GameState.player_info(GameState.player_id)
	Network.send(Protocol.set_ready(not Protocol.player_ready(me)))


func _set_status(text: String, is_error: bool) -> void:
	# Warm white, not muted grey: the teal waves behind are bright (ART-DIRECTION §0).
	_status.add_theme_color_override("font_color", UI.COLOR_ERROR if is_error else UI.COLOR_TEXT)
	if _status.set_text_juicy(text) and is_error:
		Effects.shake(_status, 8.0, 0.3)
		AudioManager.play("error")
