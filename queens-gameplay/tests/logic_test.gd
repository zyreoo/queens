extends SceneTree
## Headless checks of client logic that need no server:
##   Godot --headless --path queens-gameplay -s res://tests/logic_test.gd
## Exits 0 when every check passes, 1 otherwise. Uses its own user:// settings
## keys and restores them; run it with a scratch HOME to be safe.

const AppConfig = preload("res://scripts/app_config.gd")
const Protocol = preload("res://scripts/protocol.gd")

var failures := 0
var checks := 0


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	_test_config()
	_test_prompts()
	_test_error_texts()
	await _test_advanced_menu()
	await _test_settings()
	await _test_float_text()
	await _test_lobby_host_controls()
	await _test_address_is_hidden()
	print("[logic] %d checks, %d failed" % [checks, failures])
	quit(1 if failures > 0 else 0)


func check(ok: bool, what: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		printerr("[logic] FAIL: " + what)


func eq(got: Variant, want: Variant, what: String) -> void:
	check(got == want, "%s: got %s, want %s" % [what, got, want])


func _test_config() -> void:
	eq(AppConfig.normalize_url("localhost:9000"), "ws://localhost:9000/ws", "bare host")
	eq(AppConfig.normalize_url("wss://q.example"), "wss://q.example/ws", "adds the path")
	eq(AppConfig.normalize_url("wss://q.example/x"), "wss://q.example/x", "keeps the path")
	eq(AppConfig.url_problem("wss://q.example"), "", "valid url")
	for bad in ["", "http://q.example", "wss://", "ws://:80", "ws://a b"]:
		check(not AppConfig.url_problem(bad).is_empty(), "rejects '%s'" % bad)
	var release := str(ProjectSettings.get_setting("application/config/server_url.release"))
	check(release.begins_with("wss://"), "release server URL is wss")
	check(not release.contains(AppConfig.PLACEHOLDER), "release server URL is filled in: %s" % release)


func _press(key: Key) -> void:
	for down in [true, false]:
		var ev := InputEventKey.new()
		ev.keycode = key
		ev.physical_keycode = key
		ev.pressed = down
		Input.parse_input_event(ev)
	Input.flush_buffered_events()
	await process_frame


func _test_settings() -> void:
	var fx := root.get_node("Effects")
	var before: Dictionary = fx.settings.duplicate()
	# Put the file back as it was: saving the defaults would fix values that
	# the player never chose, such as CRT on for the mobile preset.
	const FILE := "user://settings.cfg"
	var had_file := FileAccess.file_exists(FILE)
	var file_before := FileAccess.get_file_as_bytes(FILE) if had_file else PackedByteArray()
	var main: Node = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	await process_frame
	var panel: Control = main.get("_settings")
	check(not panel.visible, "settings start closed")
	await _press(KEY_ESCAPE)
	check(panel.visible, "Esc opens the settings")
	check(root.gui_get_focus_owner() == panel.get("_sliders")["master_volume"], "focus is in the panel")
	eq(main.get("_screen_host").focus_behavior_recursive, Control.FOCUS_BEHAVIOR_DISABLED, "the screen behind takes no focus")
	panel.get("_sliders")["master_volume"].value = 0.5
	panel.get("_sliders")["music_volume"].value = 0.0
	panel.get("_checks")["reduce_motion"].button_pressed = true
	panel.get("_checks")["crt_enabled"].button_pressed = false
	panel.get("_speed").item_selected.emit(2)
	check(absf(AudioServer.get_bus_volume_db(0) - linear_to_db(0.5)) < 0.01, "master volume applied")
	check(AudioServer.is_bus_mute(AudioServer.get_bus_index("Music")), "music muted at 0")
	eq(fx.speed, 8.0, "instant animations")
	var saved := AppConfig.load_section("fx", {"master_volume": 1.0, "reduce_motion": false, "crt_enabled": true, "game_speed": 1.0})
	eq(saved, {"master_volume": 0.5, "reduce_motion": true, "crt_enabled": false, "game_speed": 8.0}, "saved")
	await _press(KEY_ESCAPE)
	check(not panel.visible, "Esc closes the settings")
	check(not paused, "the tree is never paused")
	for k in before:
		fx.set_setting(k, before[k], false)
	if had_file:
		FileAccess.open(FILE, FileAccess.WRITE).store_buffer(file_before)
	else:
		DirAccess.remove_absolute(ProjectSettings.globalize_path(FILE))
	root.get_node("Network").disconnect_from_server()
	main.queue_free()


func _test_advanced_menu() -> void:
	var before := AppConfig.custom_server_url()
	var net := root.get_node("Network")
	var menu: Control = load("res://scenes/screens/menu_screen.tscn").instantiate()
	root.add_child(menu)
	await process_frame
	var click := InputEventMouseButton.new()
	click.button_index = MOUSE_BUTTON_LEFT
	click.pressed = true
	for i in 4:
		menu.call("_on_version_input", click)
	check(menu.get("_advanced") == null, "4 clicks do not open Advanced")
	menu.call("_on_version_input", click)
	var adv: Control = menu.get("_advanced")
	check(adv != null, "5 clicks open Advanced")
	if adv != null:
		var edit: LineEdit = adv.find_child("ServerEdit", true, false)
		edit.text = "http://nope"
		edit.text_submitted.emit(edit.text)
		check(menu.get("_advanced") != null, "a bad address keeps the panel open")
		edit.text = "ws://127.0.0.1:1"
		edit.text_submitted.emit(edit.text)
		eq(AppConfig.custom_server_url(), "ws://127.0.0.1:1", "address saved")
		eq(net.url, "ws://127.0.0.1:1/ws", "Network switched server")
	AppConfig.save_custom_server_url(before)
	net.disconnect_from_server()
	menu.queue_free()


## Players do not need to see where the game's own server is; an address somebody
## typed in stays visible, so a mistake in it can be found.
func _test_address_is_hidden() -> void:
	const SETTING := "application/config/server_url"
	var shipped: Variant = ProjectSettings.get_setting(SETTING)
	ProjectSettings.set_setting(SETTING, "ws://127.0.0.1:1/ws")  # nobody listens there
	var net := root.get_node("Network")
	var url_before: String = net.url
	var menu: Control = load("res://scenes/screens/menu_screen.tscn").instantiate()
	var overlay: Control = load("res://scripts/ui/connection_overlay.gd").new()
	overlay.debug_force_disconnected = true
	root.add_child(menu)
	root.add_child(overlay)
	var texts := func() -> String:
		menu.call("_refresh_status")
		overlay.call("_process", 10.0)
		return " | ".join([menu.get("_status").text, overlay.get("_detail").text, overlay.get("_countdown").text, net.last_error])
	for own in [true, false]:
		net.last_error = ""
		net.set_server_url("ws://127.0.0.1:1/ws" if own else "ws://127.0.0.1:2/ws")
		var seen: String = texts.call()
		var limit := Time.get_ticks_msec() + 5000
		while net.last_error.is_empty() and Time.get_ticks_msec() < limit:
			await process_frame
		check(net.last_error.contains("connect"), "the connection fails: '%s'" % net.last_error)
		seen += " | " + texts.call()
		net.connection_state = net.State.CONNECTED
		net.set("_session_ready", true)
		check(net.is_connected_to_server(), "the menu thinks it is connected")
		seen += " | " + texts.call()
		check(seen.contains("127.0.0.1") != own, "%s address: %s" % ["the game's own" if own else "a custom", seen])
		net.disconnect_from_server()
	ProjectSettings.set_setting(SETTING, shipped)
	net.url = url_before
	net.last_error = ""
	menu.queue_free()
	overlay.queue_free()
	await process_frame


func _test_prompts() -> void:
	const InputDevice = preload("res://scripts/input_device.gd")
	InputDevice.kind = InputDevice.Kind.KEYS
	eq([InputDevice.prompt("draw"), InputDevice.prompt("snap"), InputDevice.labelled("SNAP", "snap")], ["Space", "S", "SNAP"], "key prompts")
	InputDevice.kind = InputDevice.Kind.PAD
	for pair in [["Xbox Series Controller", "X"], ["Steam Deck", "X"], ["PS5 Controller", "Square"], ["Nintendo Switch Pro Controller", "Y"]]:
		InputDevice.pad_style = InputDevice.style_of(pair[0])
		eq(InputDevice.prompt("draw"), pair[1], "draw on a %s" % pair[0])
	InputDevice.pad_style = "xbox"
	eq(InputDevice.labelled("SNAP", "snap"), "SNAP (Y)", "labelled on a pad")
	InputDevice.kind = InputDevice.Kind.MOUSE
	# Space on a focused button must not press it: it draws a card.
	var space := InputEventKey.new()
	space.keycode = KEY_SPACE
	space.pressed = true
	check(not space.is_action_pressed("ui_accept") and space.is_action_pressed("draw"), "Space draws and presses no button")


## A label over a seat at the edge of the screen stays readable while it rises.
func _test_float_text() -> void:
	var fx := root.get_node("Effects")
	var view := root.get_visible_rect().size
	for at in [Vector2(view.x / 2.0, 20.0), Vector2(5.0, view.y / 2.0), Vector2(view.x - 5.0, view.y - 5.0)]:
		fx.float_text(at, "SNAP!", Color.WHITE, 52)
		var label: Label = fx.call("_fx_layer").get_child(-1)
		var seen := Rect2(label.position, label.size)
		while is_instance_valid(label) and not label.is_queued_for_deletion():
			seen = seen.merge(Rect2(label.position, label.size))
			await process_frame
		check(Rect2(Vector2.ZERO, view).encloses(seen), "float text at %s stays on screen: %s" % [at, seen])
	eq(fx.float_start(Vector2(960, 540), Vector2(100, 40), Vector2(1920, 1080)), Vector2(910, 520), "no shift in the middle")


## What the lobby offers with a host, as a guest, and at a table without a host
## (Quick Play: room.host_id is empty and nobody has is_host).
func _lobby_room(host_id: String) -> Dictionary:
	var players: Array = []
	for i in 3:
		players.append({"id": "p%d" % i, "name": ["Ann", "Ben", "Otto"][i], "seat": i, "ready": false,
			"connected": true, "is_host": "p%d" % i == host_id, "is_bot": i == 2, "bot_level": "medium"})
	return {"code": "ABC123", "name": "Quick Play", "host_id": host_id, "max_players": 4, "public": true,
		"phase": "lobby", "players": players, "options": {"turn_seconds": 30.0, "fill_with_bots": true,
			"bot_level": "medium", "snap": true, "hand_size": 4.0, "failed_call_penalty": 5.0, "no_queens_first_lap": true}}


## [add bot shown, editable options, Kick and Remove buttons, crowns]
func _lobby_controls(lobby: Control) -> Array:
	var editors := 0
	for c in (lobby.get("_option_controls") as Dictionary).values():
		if c is OptionButton or c is CheckBox:
			editors += 1
	var buttons := lobby.find_children("*", "Button", true, false).filter(func(b: Button) -> bool:
		return b.text in ["Kick", "Remove", "Sure?"] and not b.is_queued_for_deletion()).size()
	var crowns := lobby.find_children("*", "Label", true, false).filter(func(l: Label) -> bool:
		return l.text.contains("♛") and not l.is_queued_for_deletion()).size()
	return [(lobby.get("_add_bot_btn") as Button).visible, editors, buttons, crowns]


func _test_lobby_host_controls() -> void:
	var gs := root.get_node("GameState")
	var net := root.get_node("Network")
	var features: Variant = net.get("_features")
	net.set("_features", ["bots", "kick", "room_options", "quick_play"])
	gs.player_id = "p0"
	gs.room = _lobby_room("p0")
	var lobby: Control = load("res://scenes/screens/lobby_screen.tscn").instantiate()
	root.add_child(lobby)
	await process_frame
	check(gs.is_host(), "the player named in host_id is the host")
	eq(_lobby_controls(lobby), [true, 7, 2, 1], "host: add bot, 7 editors, Kick + Remove, one crown")
	gs.room = _lobby_room("p1")
	gs.room_changed.emit()
	await process_frame
	eq(_lobby_controls(lobby), [false, 0, 0, 1], "guest: reads the options, the host wears the crown")
	gs.room = _lobby_room("")
	gs.room_changed.emit()
	await process_frame
	check(not gs.is_host(), "nobody is host at a table without host_id")
	eq(_lobby_controls(lobby), [false, 0, 0, 0], "no host: no controls and no crown for anyone")
	check(not (lobby.get("_ready_btn") as Button).disabled and (lobby.get("_ready_btn") as Button).visible, "no host: Ready is there")
	# Before the first state names us, an empty id must not match an empty host_id.
	gs.player_id = ""
	gs.room_changed.emit()
	await process_frame
	check(not gs.is_host(), "an unknown player is not the host of a host-less table")
	eq(_lobby_controls(lobby), [false, 0, 0, 0], "no host, unknown player: still no controls")
	gs.room = {}
	gs.room_changed.emit()
	net.set("_features", features)
	lobby.queue_free()
	await process_frame


## Every error code has a text of its own: the "Error codes" table of the server's
## PROTOCOL.md (as of queens-server-go 611e87f), plus the codes of its game engine
## that the table leaves out. With PROTOCOL_MD=<path to that file> the table is
## read from the file as well, so a code added there fails here.
const SERVER_ERROR_CODES := ["bad_message", "unknown_type", "rate_limited", "already_in_room", "not_in_room",
	"room_not_found", "kicked", "player_not_found", "room_full", "game_in_progress", "no_game",
	"invalid_player_name", "name_taken", "invalid_room_name", "invalid_turn_seconds", "invalid_max_players", "not_enough_cards",
	"invalid_room_code", "invalid_session_token", "server_restarting", "too_many_rooms", "not_host",
	"invalid_bot_level", "invalid_options", "in_queue", "not_queued", "bot_not_found", "too_many_rooms_from_ip",
	"name_not_allowed", "wrong_phase", "not_your_turn", "wrong_step", "invalid_target", "queens_too_early",
	"hand_locked", "snap_closed", "snap_used", "hand_full", "invalid_emote", "queens_already_called",
	"card_not_in_hand", "invalid_selection", "already_selected", "internal_error"]
const ENGINE_ERROR_CODES := ["invalid_config", "unknown_move", "unknown_player"]


func _test_error_texts() -> void:
	var codes: Array = SERVER_ERROR_CODES + ENGINE_ERROR_CODES
	var file := OS.get_environment("PROTOCOL_MD")
	if not file.is_empty():
		var listed := _error_codes_in(FileAccess.get_file_as_string(file))
		check(listed.size() >= 40, "PROTOCOL_MD has an error table (%d codes in %s)" % [listed.size(), file])
		for code in listed:
			check(SERVER_ERROR_CODES.has(code), "'%s' is in the server's table but not in this test's list" % code)
			if not codes.has(code):
				codes.append(code)
	var missing := codes.filter(func(c: String) -> bool: return not Protocol.ERROR_TEXT.has(c))
	check(missing.is_empty(), "error codes without a player text: %s" % [missing])
	var texts := {}
	for code in Protocol.ERROR_TEXT:
		var text: String = Protocol.ERROR_TEXT[code]
		check(text.length() >= 12 and not text.contains("_") and text.ends_with("."), "'%s' reads as a sentence: %s" % [code, text])
		check(not texts.has(text), "'%s' and '%s' share a text" % [code, texts.get(text, "")])
		texts[text] = code
	eq(Protocol.error_text({"code": "hand_full", "message": "you hold too many cards to snap"}),
		Protocol.ERROR_TEXT.get("hand_full", ""), "hand_full shows the client's text, not the server's")
	eq(Protocol.error_text({"code": "brand_new_code", "message": "something new"}), "something new", "an unknown code falls back to the message")


## The first column of the table under "## Error codes".
func _error_codes_in(markdown: String) -> Array:
	var out: Array = []
	var in_table := false
	for line in markdown.split("\n"):
		if line.begins_with("## "):
			in_table = line.strip_edges() == "## Error codes"
		elif in_table and line.begins_with("| `"):
			out.append(line.get_slice("`", 1))
	return out
