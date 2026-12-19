extends Control
## Room lobby: players, ready toggle, host starts the game, leave.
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

const Protocol = preload("res://scripts/protocol.gd")
const UI = preload("res://scripts/ui/ui.gd")
const TableBackground = preload("res://scripts/ui/table_background.gd")

const BREATHE_PERIOD := 3.0
const BREATHE_AMPLITUDE := 0.0075     # 1.0 <-> 1.015
const PLAQUE_MIN_SIZE := Vector2(250, 170)
const COPIED_SECONDS := 1.2

@onready var _title: JuicyLabel = $Body/Column/RoomName
@onready var _code_box: CenterContainer = $Body/Column/CodeBox
@onready var _info: JuicyLabel = $Body/Column/Info
@onready var _plaques_box: HBoxContainer = $Body/Column/PlaquesBox/Plaques
@onready var _ready_btn: Button = $Body/Column/Buttons/ReadyBtn
@onready var _leave_btn: Button = $Body/Column/Buttons/LeaveBtn
@onready var _status: JuicyLabel = $Body/Column/Status

var _code_chip: PanelContainer
var _code_label: Label
var _code_text := ""
var _copied_tween: Tween
# player id -> {"node": PanelContainer, "phase": float, "pop": float, "ready": bool, "sig": String}
var _plaques: Dictionary = {}
var _time := 0.0
var _first_refresh := true
var _me_ready := false
var _all_ready_before := false
var _ready_styles: Dictionary = {}   # "normal"/"hover"/"pressed"/"hover_pressed" -> green StyleBox


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var bg := TableBackground.create()
	add_child(bg)
	move_child(bg, 0)
	_build_code_chip()
	_wire_button(_ready_btn, _toggle_ready)
	_wire_button(_leave_btn, func() -> void: GameState.leave_room())
	_build_ready_styles()
	GameState.room_changed.connect(_refresh)
	GameState.server_error.connect(func(_c: String, text: String, _t: String) -> void: _set_status(text, true))
	_refresh()
	_title.pop()


func _process(delta: float) -> void:
	_time += delta
	for id in _plaques:
		var p: Dictionary = _plaques[id]
		var node: Control = p["node"]
		if not is_instance_valid(node):
			continue
		var breathe := 1.0 + BREATHE_AMPLITUDE + BREATHE_AMPLITUDE * sin(_time * TAU / BREATHE_PERIOD + float(p["phase"]))
		node.pivot_offset = node.size / 2.0
		node.scale = Vector2.ONE * breathe * float(p["pop"])


# --- build -------------------------------------------------------------------------

func _wire_button(b: Button, on_pressed: Callable) -> void:
	b.pressed.connect(on_pressed)
	b.pivot_offset = b.size / 2.0
	b.resized.connect(func() -> void: b.pivot_offset = b.size / 2.0)
	Effects.add_button_effects(b)


func _build_code_chip() -> void:
	_code_chip = UI.chip("······", UI.COLOR_GOLD, UI.FS_HEADING)
	_code_chip.mouse_filter = Control.MOUSE_FILTER_STOP
	_code_chip.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	_code_chip.tooltip_text = "Click to copy the room code"
	var sb := _code_chip.get_theme_stylebox("panel") as StyleBoxFlat
	if sb != null:
		sb.content_margin_left = 28
		sb.content_margin_right = 28
		sb.content_margin_top = 6
		sb.content_margin_bottom = 10
		sb.border_width_bottom = 6
	_code_label = _code_chip.get_node("Text") as Label
	_code_chip.gui_input.connect(_on_code_input)
	_code_chip.mouse_entered.connect(func() -> void: _hover_chip(true))
	_code_chip.mouse_exited.connect(func() -> void: _hover_chip(false))
	_code_box.add_child(_code_chip)


## The theme has no green button variant: derive one from ButtonGold with the
## palette's green_ok so "READY ✓" reads as done.
func _build_ready_styles() -> void:
	for state in ["normal", "hover", "pressed", "hover_pressed"]:
		var base := get_theme_stylebox(state, &"ButtonGold")
		var sb := base.duplicate() as StyleBoxFlat
		if sb == null:
			continue
		sb.bg_color = UI.COLOR_GREEN.darkened(0.08 if state == "pressed" else 0.0)
		sb.border_color = UI.COLOR_GREEN.darkened(0.45)
		_ready_styles[state] = sb


func _set_ready_look(is_ready: bool) -> void:
	for state in _ready_styles:
		if is_ready:
			_ready_btn.add_theme_stylebox_override(state, _ready_styles[state])
		else:
			_ready_btn.remove_theme_stylebox_override(state)
	_ready_btn.text = "READY ✓" if is_ready else "READY"


# --- code chip ---------------------------------------------------------------------

func _hover_chip(on: bool) -> void:
	_code_chip.pivot_offset = _code_chip.size / 2.0
	var tw := _code_chip.create_tween()
	tw.tween_property(_code_chip, "scale", Vector2.ONE * (1.06 if on else 1.0), 0.15) \
		.set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	if on:
		AudioManager.play("button_hover", 0.08)


func _on_code_input(ev: InputEvent) -> void:
	if ev is InputEventMouseButton and ev.pressed and (ev as InputEventMouseButton).button_index == MOUSE_BUTTON_LEFT:
		_copy_code()


func _copy_code() -> void:
	DisplayServer.clipboard_set(Protocol.room_code(GameState.room))
	_set_status("Room code copied.", false)
	AudioManager.play("button_press")
	Effects.punch_scale(_code_chip, 1.25, 0.3)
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
		Effects.punch_scale(_code_chip, 1.15, 0.25)
	var games := Protocol.room_games_played(room)
	_info.set_text_juicy("%s room · %d/%d players · %s" % [
		"Public" if Protocol.room_public(room) else "Private",
		players.size(), Protocol.room_max_players(room),
		"no games yet" if games == 0 else "%d game(s) played" % games])

	var me_ready := false
	var all_ready := true
	var seen: Dictionary = {}
	var index := 0
	for p in players:
		if not (p is Dictionary):
			continue
		var id := Protocol.player_id_of(p)
		var is_ready := Protocol.player_ready(p)
		all_ready = all_ready and is_ready
		if id == GameState.player_id:
			me_ready = is_ready
		seen[id] = true
		var is_host := Protocol.player_is_host(p) or id == Protocol.room_host(room)
		_upsert_plaque(id, p, is_host, index)
		index += 1
	for id in _plaques.keys():
		if not seen.has(id):
			_remove_plaque(id)

	if me_ready != _me_ready or _first_refresh:
		_me_ready = me_ready
		_set_ready_look(me_ready)
		if not _first_refresh:
			Effects.punch_scale(_ready_btn, 1.12, 0.3)
	var enough := players.size() >= Protocol.MIN_PLAYERS
	_ready_btn.disabled = Protocol.room_phase(room) == Protocol.ROOM_IN_GAME

	# The server starts the game by itself once 2+ players are all ready.
	if Protocol.room_phase(room) == Protocol.ROOM_IN_GAME:
		_set_status("A game is running in this room…", false)
	elif not enough:
		_set_status("Waiting for more players (at least %d). The game starts when everyone is ready." % Protocol.MIN_PLAYERS, false)
	elif not all_ready:
		_set_status("The game starts as soon as everyone is ready.", false)
	else:
		_set_status("Everyone is ready. Starting…", false)
	var everyone_ready := enough and all_ready
	if everyone_ready and not _all_ready_before:
		AudioManager.play("your_turn")
		Effects.punch_scale(_status, 1.1, 0.3)
	_all_ready_before = everyone_ready
	_first_refresh = false


# --- plaques ------------------------------------------------------------------------

func _upsert_plaque(id: String, p: Dictionary, is_host: bool, index: int) -> void:
	var is_me := id == GameState.player_id
	var is_ready := Protocol.player_ready(p)
	var connected := Protocol.player_connected(p)
	var sig := "%s|%s|%s|%s|%s" % [Protocol.player_name_of(p), is_host, is_ready, connected, is_me]
	var entry: Dictionary = _plaques.get(id, {})
	var node: PanelContainer = entry.get("node", null)
	var is_new := node == null or not is_instance_valid(node)
	if not is_new and entry.get("sig", "") == sig:
		_plaques_box.move_child(node, mini(index, _plaques_box.get_child_count() - 1))
		return
	if is_new:
		node = PanelContainer.new()
		node.custom_minimum_size = PLAQUE_MIN_SIZE
		node.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_plaques_box.add_child(node)
		entry = {"node": node, "phase": index * 1.1 + randf() * 0.3, "pop": 0.0, "ready": is_ready, "sig": ""}
		_plaques[id] = entry
		var delay := index * 0.08 if _first_refresh else 0.0
		var tw := node.create_tween()
		tw.tween_interval(delay)
		tw.tween_method(func(v: float) -> void: entry["pop"] = v, 0.0, 1.0, 0.35) \
			.set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
		if not _first_refresh:
			AudioManager.play("card_pick")
	_plaques_box.move_child(node, mini(index, _plaques_box.get_child_count() - 1))
	var ready_changed := not is_new and bool(entry.get("ready", false)) != is_ready
	entry["ready"] = is_ready
	entry["sig"] = sig

	# Border: green when ready, cyan for you, felt otherwise.
	var border := UI.COLOR_FELT_LIGHT
	if is_ready:
		border = UI.COLOR_GREEN
	elif is_me:
		border = UI.COLOR_CYAN
	var sb := UI.panel_style(UI.COLOR_PANEL, border, 3 if is_ready else 2)
	sb.set_content_margin_all(16)
	node.add_theme_stylebox_override("panel", sb)
	node.modulate = Color.WHITE if connected else Color(0.7, 0.7, 0.7)

	for c in node.get_children():
		node.remove_child(c)
		c.queue_free()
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
		var you := UI.label("(you)", UI.FS_SMALL, UI.COLOR_CYAN)
		you.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		col.add_child(you)

	var chips := UI.hbox(8)
	chips.alignment = BoxContainer.ALIGNMENT_CENTER
	chips.mouse_filter = Control.MOUSE_FILTER_IGNORE
	if not connected:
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
	col.add_child(chips)
	if ready_changed:
		Effects.punch_scale(node, 1.08, 0.25)
		AudioManager.play("card_drop" if is_ready else "card_slide")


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
	AudioManager.play("card_slide")


# --- actions (unchanged protocol calls) -----------------------------------------------

func _toggle_ready() -> void:
	var me: Dictionary = GameState.player_info(GameState.player_id)
	Network.send(Protocol.set_ready(not Protocol.player_ready(me)))


func _set_status(text: String, is_error: bool) -> void:
	_status.add_theme_color_override("font_color", UI.COLOR_ERROR if is_error else UI.COLOR_MUTED)
	if _status.set_text_juicy(text) and is_error:
		Effects.shake(_status, 8.0, 0.3)
		AudioManager.play("error")
