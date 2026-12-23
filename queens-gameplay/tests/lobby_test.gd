extends SceneTree
## Headless checks of the lobby and Quick Play against a real server:
##   Godot --headless --path queens-gameplay -s res://tests/lobby_test.gd -- \
##       --server=ws://localhost:8080 --profile=lobbytest --name=Tester
## Edits every room option as the host, adds and removes a bot, then queues for
## Quick Play and cancels. Exits 0 when everything passed, 1 otherwise.

const Protocol = preload("res://scripts/protocol.gd")

var failures := 0
var checks := 0
var main: Node
var gs: Node
var errors: Array = []


func _initialize() -> void:
	main = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	gs = root.get_node("GameState")
	root.get_node("Network").clear_session()  # a run that was cut short may have left a seat
	gs.server_error.connect(func(code: String, _t: String, req: String) -> void: errors.append("%s (%s)" % [code, req]))
	_run.call_deferred()
	# A script error stops _run() without ending the process.
	create_timer(40.0).timeout.connect(func() -> void:
		printerr("[lobby] FAIL: did not finish")
		quit(1))


func check(ok: bool, what: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		printerr("[lobby] FAIL: " + what)


func until(cond: Callable, seconds := 5.0) -> bool:
	var end := Time.get_ticks_msec() + int(seconds * 1000.0)
	while Time.get_ticks_msec() < end:
		if cond.call():
			return true
		await process_frame
	return false


func on(screen: String) -> bool:
	return main.get("_current_name") == screen


func option(key: String) -> Variant:
	return Protocol.room_options(gs.room).get(key)


## A second player on a bare socket joins, the host kicks them in two presses.
func _kick_a_guest() -> void:
	var guest := WebSocketPeer.new()
	guest.connect_to_url(root.get_node("Network").url)
	var got: Array = []
	var poll := func() -> void:
		guest.poll()
		while guest.get_available_packet_count() > 0:
			got.append(JSON.parse_string(guest.get_packet().get_string_from_utf8()))
	process_frame.connect(poll)
	await until(func() -> bool: return guest.get_ready_state() == WebSocketPeer.STATE_OPEN)
	guest.send_text(JSON.stringify(Protocol.join_room("Guest", Protocol.room_code(gs.room))))
	check(await until(func() -> bool: return gs.players().size() == 2), "guest joined: %s" % [got.slice(1)])
	await process_frame
	var btn: Button = null
	for b in main.get("_current").find_children("*", "Button", true, false):
		if b.text == "Kick":
			btn = b
	check(btn != null, "host sees Kick")
	if btn != null:
		btn.pressed.emit()
		await create_timer(0.3).timeout
		check(gs.players().size() == 2 and btn.text == "Sure?", "the first press only asks")
		btn.pressed.emit()
	check(await until(func() -> bool: return gs.players().size() == 1), "guest is gone")
	check(await until(func() -> bool: return got.any(func(m: Dictionary) -> bool:
		return m.type == "left" and m.reason == "kicked")), "guest is told why")
	process_frame.disconnect(poll)
	guest.close()


func _run() -> void:
	var net := root.get_node("Network")
	check(await until(func() -> bool: return net.is_connected_to_server()), "connects")
	var menu: Node = main.get("_current")
	check(not menu.get("_create_btn").disabled, "Create is enabled once connected")
	menu.get("_public_check").button_pressed = false
	menu.call("_on_create")
	check(await until(func() -> bool: return on("lobby")), "lobby opens")
	var lobby: Node = main.get("_current")
	var controls: Dictionary = lobby.get("_option_controls")
	check(controls.has("turn_seconds") and controls.has("fill_with_bots") and controls.has("bot_level"), "host sees the options")
	controls["turn_seconds"].item_selected.emit(5)
	check(await until(func() -> bool: return int(option("turn_seconds")) == 60), "turn_seconds changed")
	check(controls["turn_seconds"].selected == 5, "the control shows the server's value")
	controls["bot_level"].item_selected.emit(2)
	check(await until(func() -> bool: return option("bot_level") == "hard"), "bot_level changed")
	lobby.get("_add_bot_btn").pressed.emit()
	check(await until(func() -> bool: return gs.players().size() == 2), "bot added")
	check(Protocol.player_bot_level(gs.players()[1]) == "hard", "the bot has the room's bot level")
	var pickers := lobby.find_children("*", "OptionButton", true, false).filter(func(o: OptionButton) -> bool:
		return o.item_count > 0 and o.get_item_text(0).to_lower() == "easy")
	check(pickers.size() == 1, "one bot level list, found %d" % pickers.size())
	net.send(Protocol.remove_bot(Protocol.player_id_of(gs.players()[1])))
	check(await until(func() -> bool: return gs.players().size() == 1), "bot removed")
	await _kick_a_guest()
	gs.leave_room()
	check(await until(func() -> bool: return on("menu")), "back in the menu")

	main.get("_current").call("_on_quick_play")
	check(await until(func() -> bool: return gs.is_queued()), "queued for Quick Play")
	check(gs.queue_seconds_left() > 5.0 and gs.queue_seconds_left() <= 16.0, "wait %.1f s" % gs.queue_seconds_left())
	lobby = main.get("_current")
	check(not lobby.get("_ready_btn").visible and lobby.get("_leave_btn").text == "CANCEL", "only Cancel while waiting")
	lobby.get("_leave_btn").pressed.emit()
	await create_timer(0.4).timeout
	check(on("menu") and not gs.in_room(), "cancelled and stays in the menu")
	check(errors.is_empty(), "no server errors: %s" % [errors])
	print("[lobby] %d checks, %d failed" % [checks, failures])
	quit(1 if failures > 0 else 0)
