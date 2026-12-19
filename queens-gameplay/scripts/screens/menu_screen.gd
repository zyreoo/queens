extends Control
## Main menu: player name, create room, public room list, join by code.

const Protocol = preload("res://scripts/protocol.gd")
const AppConfig = preload("res://scripts/app_config.gd")
const UI = preload("res://scripts/ui/ui.gd")

const ROOM_LIST_REFRESH_SECONDS := 4.0

var _name_edit: LineEdit
var _room_name_edit: LineEdit
var _public_check: CheckBox
var _max_players: OptionButton
var _code_edit: LineEdit
var _room_list: ItemList
var _rooms_empty: Label
var _status: Label
var _create_btn: Button
var _join_btn: Button
var _refresh_timer: Timer
var _busy := false


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(UI.background())
	_build()
	Network.state_changed.connect(func(_s: int) -> void: _refresh_status())
	Network.connection_error.connect(func(_m: String) -> void: _refresh_status())
	GameState.room_list_changed.connect(_fill_rooms)
	Network.hello.connect(func(_m: Dictionary) -> void: _request_rooms())
	GameState.server_error.connect(_on_server_error)
	_refresh_timer = Timer.new()
	_refresh_timer.wait_time = ROOM_LIST_REFRESH_SECONDS
	_refresh_timer.timeout.connect(_request_rooms)
	add_child(_refresh_timer)
	_refresh_timer.start()
	_fill_rooms()
	_refresh_status()
	_request_rooms()


func _build() -> void:
	var col := UI.centered_column(self, 760)

	var title := UI.label("QUEENS", 96, UI.COLOR_ACCENT)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	col.add_child(title)

	# Name
	var name_row := UI.hbox()
	name_row.add_child(UI.label("Your name"))
	_name_edit = LineEdit.new()
	_name_edit.max_length = Protocol.MAX_PLAYER_NAME
	_name_edit.placeholder_text = "Player"
	_name_edit.text = Network.player_name
	_name_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_name_edit.text_changed.connect(func(_t: String) -> void: _store_name())
	name_row.add_child(_name_edit)
	col.add_child(name_row)

	col.add_child(HSeparator.new())

	# Create
	var room_row := UI.hbox()
	room_row.add_child(UI.label("Room name"))
	_room_name_edit = LineEdit.new()
	_room_name_edit.max_length = Protocol.MAX_ROOM_NAME
	_room_name_edit.placeholder_text = "My room"
	_room_name_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	room_row.add_child(_room_name_edit)
	col.add_child(room_row)

	var create_row := UI.hbox()
	_create_btn = UI.button("Create room", _on_create)
	_create_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	create_row.add_child(_create_btn)
	_public_check = CheckBox.new()
	_public_check.text = "Public"
	_public_check.button_pressed = true
	create_row.add_child(_public_check)
	create_row.add_child(UI.label("Players"))
	_max_players = OptionButton.new()
	for n in range(Protocol.MIN_PLAYERS, Protocol.MAX_PLAYERS + 1):
		_max_players.add_item(str(n), n)
	_max_players.select(_max_players.item_count - 1)
	create_row.add_child(_max_players)
	col.add_child(create_row)

	# Join by code
	var join_row := UI.hbox()
	_code_edit = LineEdit.new()
	_code_edit.placeholder_text = "Room code"
	_code_edit.max_length = Protocol.ROOM_CODE_LENGTH + 4
	_code_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_code_edit.text_submitted.connect(func(_t: String) -> void: _on_join_code())
	join_row.add_child(_code_edit)
	_join_btn = UI.button("Join", _on_join_code)
	join_row.add_child(_join_btn)
	col.add_child(join_row)

	col.add_child(HSeparator.new())

	# Public rooms
	var rooms_header := UI.hbox()
	var rooms_title := UI.label("Public rooms")
	rooms_title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	rooms_header.add_child(rooms_title)
	rooms_header.add_child(UI.button("Refresh", _request_rooms, 24))
	col.add_child(rooms_header)
	_room_list = ItemList.new()
	_room_list.custom_minimum_size = Vector2(0, 240)
	_room_list.add_theme_font_size_override("font_size", 26)
	_room_list.item_activated.connect(_on_room_activated)
	col.add_child(_room_list)
	_rooms_empty = UI.label("No public rooms yet. Create one!", 24, UI.COLOR_MUTED)
	col.add_child(_rooms_empty)
	var hint := UI.label("Double-click a room to join.", 20, UI.COLOR_MUTED)
	col.add_child(hint)

	_status = UI.label("", 22, UI.COLOR_MUTED)
	_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	col.add_child(_status)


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
		_status.text = "Enter a room code first."
		_status.add_theme_color_override("font_color", UI.COLOR_ERROR)
		return
	_join(code)


func _on_room_activated(index: int) -> void:
	_join(str(_room_list.get_item_metadata(index)))


func _join(code: String) -> void:
	var n := _store_name()
	_set_busy(true)
	Network.send(Protocol.join_room(n, code))


func _request_rooms() -> void:
	if Network.is_connected_to_server():
		Network.send(Protocol.list_rooms())


func _fill_rooms() -> void:
	_room_list.clear()
	for r in GameState.rooms:
		if not (r is Dictionary):
			continue
		var code := Protocol.listed_code(r)
		var count := Protocol.listed_players(r)
		var max_p := Protocol.listed_max_players(r)
		var in_game := Protocol.listed_in_game(r)
		var label := "%s   [%s]   %d/%d players   %s" % [
			Protocol.listed_name(r), code, count, max_p, "in game" if in_game else "waiting"]
		var idx := _room_list.add_item(label)
		_room_list.set_item_metadata(idx, code)
		if count >= max_p or in_game:
			_room_list.set_item_disabled(idx, true)
	_rooms_empty.visible = _room_list.item_count == 0


func _on_server_error(_code: String, text: String, _request_type: String) -> void:
	_set_busy(false)
	_status.text = text
	_status.add_theme_color_override("font_color", UI.COLOR_ERROR)


func _set_busy(b: bool) -> void:
	_busy = b
	_refresh_status()


func _refresh_status() -> void:
	var connected: bool = Network.is_connected_to_server()
	_create_btn.disabled = _busy or not connected
	_join_btn.disabled = _busy or not connected
	var color := UI.COLOR_MUTED
	var text := ""
	if connected:
		text = "Connected to %s" % Network.url
		if _busy:
			text = "Waiting for the server…"
	elif Network.connection_state == Network.State.CONNECTING or Network.connection_state == Network.State.CONNECTED:
		text = "Connecting to %s…" % Network.url
	else:
		color = UI.COLOR_ERROR
		text = "Not connected to %s. %s" % [Network.url, Network.last_error]
	_status.text = text
	_status.add_theme_color_override("font_color", color)
