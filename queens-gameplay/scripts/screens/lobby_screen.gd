extends Control
## Room lobby: players, ready toggle, host starts the game, leave.

const Protocol = preload("res://scripts/protocol.gd")
const UI = preload("res://scripts/ui/ui.gd")

var _title: Label
var _info: Label
var _players_box: VBoxContainer
var _ready_btn: Button
var _status: Label


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(UI.background())
	_build()
	GameState.room_changed.connect(_refresh)
	GameState.server_error.connect(func(_c: String, text: String, _t: String) -> void: _set_status(text, true))
	_refresh()


func _build() -> void:
	var col := UI.centered_column(self, 760)

	var title_row := UI.hbox()
	_title = UI.label("Room", 56, UI.COLOR_ACCENT)
	_title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	title_row.add_child(_title)
	title_row.add_child(UI.button("Copy code", _copy_code, 24))
	col.add_child(title_row)

	_info = UI.label("", 24, UI.COLOR_MUTED)
	col.add_child(_info)
	col.add_child(HSeparator.new())

	_players_box = UI.vbox(10)
	col.add_child(_players_box)

	col.add_child(HSeparator.new())
	var buttons := UI.hbox()
	_ready_btn = UI.button("Ready", _toggle_ready)
	_ready_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	buttons.add_child(_ready_btn)
	buttons.add_child(UI.button("Leave", func() -> void: GameState.leave_room()))
	col.add_child(buttons)

	_status = UI.label("", 24, UI.COLOR_MUTED)
	_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	col.add_child(_status)


func _refresh() -> void:
	if not GameState.in_room():
		return
	var room: Dictionary = GameState.room
	var players: Array = GameState.players()
	var code := Protocol.room_code(room)
	_title.text = "%s  [%s]" % [Protocol.room_name(room), code]
	var games := Protocol.room_games_played(room)
	_info.text = "%s room · %d/%d players · %s · share the code to invite friends" % [
		"Public" if Protocol.room_public(room) else "Private",
		players.size(), Protocol.room_max_players(room),
		"no games yet" if games == 0 else "%d game(s) played" % games]

	for c in _players_box.get_children():
		c.queue_free()
	var me_ready := false
	var all_ready := true
	for p in players:
		var id := Protocol.player_id_of(p)
		var is_ready := Protocol.player_ready(p)
		all_ready = all_ready and is_ready
		if id == GameState.player_id:
			me_ready = is_ready
		var row := UI.hbox()
		var name_text := Protocol.player_name_of(p)
		if id == GameState.player_id:
			name_text += " (you)"
		var name_label := UI.label(name_text, 30)
		name_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.add_child(name_label)
		if Protocol.player_is_host(p) or id == Protocol.room_host(room):
			row.add_child(UI.label("HOST", 24, UI.COLOR_ACCENT))
		if not Protocol.player_connected(p):
			row.add_child(UI.label("disconnected", 24, UI.COLOR_ERROR))
		row.add_child(UI.label("READY" if is_ready else "not ready", 26, UI.COLOR_OK if is_ready else UI.COLOR_MUTED))
		_players_box.add_child(row)

	_ready_btn.text = "Not ready" if me_ready else "Ready"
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


func _toggle_ready() -> void:
	var me: Dictionary = GameState.player_info(GameState.player_id)
	Network.send(Protocol.set_ready(not Protocol.player_ready(me)))


func _copy_code() -> void:
	DisplayServer.clipboard_set(Protocol.room_code(GameState.room))
	_set_status("Room code copied.", false)


func _set_status(text: String, is_error: bool) -> void:
	_status.text = text
	_status.add_theme_color_override("font_color", UI.COLOR_ERROR if is_error else UI.COLOR_MUTED)
