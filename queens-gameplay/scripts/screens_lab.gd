extends Control
## Screens lab: preview the Menu and Lobby screens with fake GameState data,
## no server needed. Run: Godot --path . res://scenes/screens_lab.tscn
##
## Keys: 1 menu | 2 lobby | J fake player joins | L last fake player leaves
##       R toggle my ready | A everyone ready | D toggle a disconnect
##       F fill fake public rooms (menu) | E clear rooms
## Env:  QUEENS_LAB_SCREEN=menu|lobby  (default lobby)
##       QUEENS_LAB_PLAYERS=16          a custom room of that size, full
##       QUEENS_LAB_SIZE=1280x800       root content scale (Steam Deck check)
##       QUEENS_LAB_DEMO=1              after 1.2 s: a player joins, then
##                                      another readies up (for autoshots)
##       QUEENS_LAB_DEMO=2              self-test: synthetic hover/click on a
##                                      room row, copy the code, toggle ready,
##                                      join/leave/disconnect; prints SELFTEST
##       QUEENS_AUTOSHOT / QUEENS_SHOT_DIR as in Effects.

const MENU := preload("res://scenes/screens/menu_screen.tscn")
const LOBBY := preload("res://scenes/screens/lobby_screen.tscn")

const FAKE_NAMES := ["Simone", "Ada", "Bea", "Chen", "Dov", "Eli"]

var _current: Node
var _next_fake := 0


func _ready() -> void:
	var lab_size := OS.get_environment("QUEENS_LAB_SIZE")
	if not lab_size.is_empty():
		var parts := lab_size.split("x")
		var root := get_tree().root
		root.content_scale_size = Vector2i(int(parts[0]), int(parts[1]))
		root.content_scale_mode = Window.CONTENT_SCALE_MODE_CANVAS_ITEMS
		root.content_scale_aspect = Window.CONTENT_SCALE_ASPECT_KEEP
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	GameState.player_id = "me"
	_fake_rooms()
	var which := OS.get_environment("QUEENS_LAB_SCREEN")
	if which == "menu":
		_show_menu()
	else:
		_show_lobby()
	if OS.get_environment("QUEENS_LAB_DEMO") == "1":
		get_tree().create_timer(1.2).timeout.connect(_fake_join)
		get_tree().create_timer(2.2).timeout.connect(func() -> void: _set_ready(1, true))
	if OS.get_environment("QUEENS_LAB_DEMO") == "2":
		_selftest()
	get_tree().create_timer(1.5).timeout.connect(_report_overflow)


func _show_menu() -> void:
	_swap(MENU.instantiate())


func _show_lobby() -> void:
	if not GameState.in_room():
		GameState.room = {
			"code": "QX7K2A", "name": "Friday night", "host_id": "me", "phase": "lobby",
			"public": true, "max_players": 4, "games_played": 2,
			"players": [
				{"id": "me", "name": "You", "ready": false, "connected": true, "is_host": true},
				{"id": "p1", "name": "Ada", "ready": true, "connected": true},
			],
		}
		_next_fake = 2
		_custom_room(int(OS.get_environment("QUEENS_LAB_PLAYERS")))
	_swap(LOBBY.instantiate())
	GameState.room_changed.emit()


func _custom_room(n: int) -> void:
	if n < 2:
		return
	GameState.room["max_players"] = n
	GameState.room["options"] = {"turn_seconds": 30, "fill_with_bots": true, "bot_level": "medium", "snap": true,
		"hand_size": 4, "failed_call_penalty": 5, "no_queens_first_lap": true, "queen_mode": "classic",
		"decks": 3, "excluded_ranks": [7]}
	while GameState.room["players"].size() < n:
		_fake_join()


func _swap(n: Node) -> void:
	if _current != null:
		_current.queue_free()
	_current = n
	add_child(n)


func _fake_rooms() -> void:
	GameState.rooms = [
		{"code": "QX7K2A", "name": "Friday night", "players": 2, "max_players": 4, "in_game": false},
		{"code": "BR4V0Z", "name": "Simone's table", "players": 1, "max_players": 2, "in_game": false},
		{"code": "K1NGS9", "name": "Queens only, no jacks", "players": 4, "max_players": 4, "in_game": true},
		{"code": "FULL77", "name": "Packed house", "players": 3, "max_players": 3, "in_game": false},
	]
	GameState.room_list_changed.emit()


func _fake_join() -> void:
	if not GameState.in_room():
		return
	var players: Array = GameState.room["players"]
	if players.size() >= int(GameState.room["max_players"]):
		return
	var nm: String = FAKE_NAMES[_next_fake % FAKE_NAMES.size()]
	players.append({"id": "p%d" % _next_fake, "name": nm, "ready": false, "connected": true})
	_next_fake += 1
	GameState.room_changed.emit()


func _fake_leave() -> void:
	if not GameState.in_room():
		return
	var players: Array = GameState.room["players"]
	if players.size() <= 1:
		return
	players.pop_back()
	GameState.room_changed.emit()


func _set_ready(index: int, value: bool) -> void:
	if not GameState.in_room():
		return
	var players: Array = GameState.room["players"]
	if index < players.size():
		players[index]["ready"] = value
		GameState.room_changed.emit()


func _unhandled_key_input(event: InputEvent) -> void:
	if not (event is InputEventKey and event.pressed and not event.echo):
		return
	match (event as InputEventKey).keycode:
		KEY_1:
			_show_menu()
		KEY_2:
			_show_lobby()
		KEY_J:
			_fake_join()
		KEY_L:
			_fake_leave()
		KEY_R:
			if GameState.in_room():
				_set_ready(0, not bool(GameState.room["players"][0]["ready"]))
		KEY_A:
			if GameState.in_room():
				for p in GameState.room["players"]:
					p["ready"] = true
				GameState.room_changed.emit()
		KEY_D:
			if GameState.in_room() and GameState.room["players"].size() > 1:
				var p: Dictionary = GameState.room["players"][1]
				p["connected"] = not p.get("connected", true)
				GameState.room_changed.emit()
		KEY_F:
			_fake_rooms()
		KEY_E:
			GameState.rooms = []
			GameState.room_list_changed.emit()


func _selftest() -> void:
	await get_tree().create_timer(0.8).timeout
	_show_menu()
	await get_tree().create_timer(0.5).timeout
	var rows := _current.get_node("Body/Column/Columns/RoomsSlot/RoomsPanel/VBox/Scroll/Rooms")
	print("SELFTEST menu rows=", rows.get_child_count())
	var panel: Control = rows.get_child(0).get_child(0)
	panel.mouse_entered.emit()
	await get_tree().create_timer(0.3).timeout
	print("SELFTEST row lifted y=", panel.position.y)
	var click := InputEventMouseButton.new()
	click.button_index = MOUSE_BUTTON_LEFT
	click.pressed = true
	panel.gui_input.emit(click)
	(rows.get_child(2).get_child(0) as Control).gui_input.emit(click)   # in-game row: shake
	panel.mouse_exited.emit()
	_current.call("_on_join_code")                                        # empty code: shake
	_current.call("_on_server_error", "x", "Fake server error", "join_room")
	GameState.rooms = []
	GameState.room_list_changed.emit()
	_fake_rooms()
	await get_tree().create_timer(0.3).timeout
	_show_lobby()
	await get_tree().create_timer(0.6).timeout
	_current.call("_copy_code")
	print("SELFTEST clipboard=", DisplayServer.clipboard_get())
	_fake_join()
	await get_tree().create_timer(0.4).timeout
	_set_ready(0, true)
	await get_tree().create_timer(0.3).timeout
	for p in GameState.room["players"]:
		p["ready"] = true
	GameState.room_changed.emit()
	await get_tree().create_timer(0.3).timeout
	GameState.room["players"][1]["connected"] = false
	GameState.room_changed.emit()
	await get_tree().create_timer(0.3).timeout
	_fake_leave()
	_fake_leave()
	await get_tree().create_timer(0.5).timeout
	var plaques := _current.get_node("Body/Column/PlaquesBox/Plaques")
	print("SELFTEST plaques=", plaques.get_child_count())
	_current.call("_set_status", "Fake lobby error", true)
	await get_tree().create_timer(1.5).timeout
	print("SELFTEST done")
	if OS.get_environment("QUEENS_AUTOSHOT").is_empty():
		get_tree().quit()


## Prints visible Controls that stick out of the viewport (dev aid for 1280x800).
func _report_overflow() -> void:
	var vp := get_viewport_rect().size
	print("lab: viewport ", vp)
	var stack: Array[Node] = [self]
	while not stack.is_empty():
		var n: Node = stack.pop_back()
		for c in n.get_children():
			stack.append(c)
		var ctl := n as Control
		if ctl == null or not ctl.is_visible_in_tree() or ctl.name == "LightSweep" or (ctl.get_parent() != null and ctl.get_parent().name == "LightSweep"):
			continue
		var r := ctl.get_global_rect()
		if r.end.y > vp.y + 1.0 or r.end.x > vp.x + 1.0 or r.position.y < -1.0:
			print("lab: overflow %s %s rect=%s min=%s" % [ctl.get_class(), ctl.name, r, ctl.get_combined_minimum_size()])
		elif OS.get_environment("QUEENS_LAB_RECTS") == "1" and not ctl.name.begins_with("@"):
			print("lab: rect %s %s rect=%s min=%s" % [ctl.get_class(), ctl.name, r, ctl.get_combined_minimum_size()])
