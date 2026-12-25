extends SceneTree
## The table with 1 to 15 opponents, fed with states by a small server in this process.
##   QUEENS_WINDOW=1920x1080 Godot --headless --path queens-gameplay \
##       -s res://tests/seats_test.gd -- \
##       --profile=seats --server=ws://127.0.0.1:18571 --port=18571 --size=1920x1080
## --size is the logical size the window must give (see table_states_test.gd).
## --shots=1 saves pictures (needs a window), --only=3,7,15 looks at these counts only.
## --dump=1 prints where the plaques of 1 to 3 opponents are, for BASELINE.
## - 1 to 3 opponents sit exactly where they always did (BASELINE);
## - no plaque lies on another one, the centre, the status line, my hand, my plaque,
##   the buttons or the side panel, in the widest states we know;
## - names, card counts, the turn and the QUEENS caller can be read;
## - a Jack reaches every card of every rival with a real click or tap.
## Exits 0 when every check passes, 1 otherwise.

const Protocol = preload("res://scripts/protocol.gd")
const AppConfig = preload("res://scripts/app_config.gd")
const Device = preload("res://scripts/device.gd")
const NAMES := ["Bartholomew Longname", "Maximiliana Longname", "Bob", "Wilhelmina Wednesday", "Ana", "Cleo", "Maximilian Mustermann"]
const MAX_OPPONENTS := 15

var failures := 0
var checks := 0
var tcp := TCPServer.new()
var peers: Array[WebSocketPeer] = []
var greeted: Array[WebSocketPeer] = []
var received: Array = []
var version := 0
var main: Control
var gs: Node
var net: Node
var table: Control


func _initialize() -> void:
	_run.call_deferred()
	create_timer(560.0).timeout.connect(func() -> void:  # game time: 140 s at speed 4
		printerr("[seats] FAIL: did not finish")
		quit(1))


# --- the fake server ------------------------------------------------------------------

func _process(_delta: float) -> bool:
	while tcp.is_listening() and tcp.is_connection_available():
		var ws := WebSocketPeer.new()
		ws.outbound_buffer_size = 1 << 20
		ws.accept_stream(tcp.take_connection())
		peers.append(ws)
	for ws in peers:
		ws.poll()
		if ws.get_ready_state() != WebSocketPeer.STATE_OPEN:
			continue
		if not greeted.has(ws):
			greeted.append(ws)
			_reply({"type": "hello", "protocol": Protocol.VERSION, "server": "fake",
				"features": ["bots", "kick", "quick_play", "snap", "emotes", "room_options", "resume", "custom_games"],
				"emotes": ["hi", "nice", "good_game", "oops", "hurry", "thinking"]})
		while ws.get_available_packet_count() > 0:
			var msg: Dictionary = JSON.parse_string(ws.get_packet().get_string_from_utf8())
			var rid: String = msg.get("request_id", "")
			match msg.type:
				"ping":
					_reply({"type": "pong", "request_id": rid})
				"list_rooms":
					_reply({"type": "room_list", "request_id": rid, "rooms": []})
				"create_room":
					_reply({"type": "joined", "request_id": rid, "room_code": "ABC123", "player_id": "p0", "session_token": "tok"})
					_state({}, 2)
				_:
					received.append(msg)
	return false


func _reply(msg: Dictionary) -> void:
	for ws in peers:
		if ws.get_ready_state() == WebSocketPeer.STATE_OPEN:
			ws.send_text(JSON.stringify(msg))


## people: seats at the table, me included. wide: every rival carries as many chips as
## one can: away, played for by the server, bots.
func _state(game: Dictionary, people: int, wide := false) -> void:
	version += 1
	var now := int(Time.get_unix_time_from_system() * 1000.0)
	var players: Array = []
	for i in people:
		var p := {"id": "p%d" % i, "name": NAMES[i % NAMES.size()], "seat": i, "ready": false, "connected": true,
			"is_host": i == 0, "is_bot": i % 3 == 2, "bot_level": "medium"}
		if wide and i > 0 and i % 3 == 1:
			p.merge({"connected": false, "auto": true, "disconnected_until": now / 1000 + 290}, true)
		if wide and i % 3 == 0:
			p["auto"] = true
		players.append(p)
	var room := {"code": "ABC123", "name": "A room with a rather long name", "host_id": "p0", "max_players": 16, "public": false,
		"phase": "lobby" if game.is_empty() else "in_game", "games_played": 0, "players": players,
		"options": {"turn_seconds": 30, "fill_with_bots": false, "bot_level": "medium", "snap": true, "hand_size": 4,
			"failed_call_penalty": 5, "no_queens_first_lap": true, "lock_caller_hand": true,
			"caller_lowest_scores_zero": false, "queen_mode": "classic", "target_score": 0}}
	var msg := {"type": "state", "version": version, "player_id": "p0", "server_time": now, "room": room,
		"game": game if not game.is_empty() else null}
	if game.get("phase") == "playing":
		msg["turn_deadline"] = now + 119000
		msg["snap_deadline"] = now + 60000
	_reply(msg)


func _game(people: int, cards: int, step: String, turn := "p0", extra := {}) -> Dictionary:
	var hands: Array = []
	for i in people:
		var out: Array = []
		for k in cards:
			out.append({"id": "c%d_%d" % [i, k]})
		hands.append({"player_id": "p%d" % i, "cards": out, "selection_done": true})
	var game := {"phase": "playing", "step": step, "turn_player_id": turn, "deck_count": 90, "discard_count": 3,
		"reshuffles": 0, "can_call_queens": step == "draw", "center_card": {"id": "x1", "suit": "Hearts", "rank": 9, "points": 9},
		"snap": {"rank": 9, "can_snap": true}, "hands": hands, "last_action": null, "result": null}
	game.merge(extra, true)
	return game


## p(caller) called QUEENS and their hand is locked.
func _called(game: Dictionary, caller: int, locked := true) -> Dictionary:
	game["queens_called_by"] = "p%d" % caller
	game["final_turns_left"] = game["hands"].size() - 1
	if locked:
		game["hands"][caller]["locked"] = true
	return game


# --- helpers ---------------------------------------------------------------------------

func check(ok: bool, what: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		if failures < 60:
			printerr("[seats] FAIL: " + what)


func until(cond: Callable, seconds := 8.0) -> bool:
	var end := Time.get_ticks_msec() + int(seconds * 1000.0)
	while Time.get_ticks_msec() < end:
		if cond.call():
			return true
		await process_frame
	return false


func wait(seconds: float) -> void:
	await create_timer(seconds).timeout


func show(game: Dictionary, people: int, wide := false) -> void:
	_state(game, people, wide)
	var want := version
	check(await until(func() -> bool: return gs.version == want), "state %d arrives" % want)
	table = main.get("_current")
	await wait(0.5)  # labels and chips get their size
	await until(func() -> bool:  # plaques slide in on springs, then stop popping
		return _seats().values().all(func(s: Control) -> bool:
			return s.position.length() < 0.5 and s.scale.is_equal_approx(Vector2.ONE)), 4.0)


func _seats() -> Dictionary:
	return table.get("_seats")


## The box around a control on the screen, its rotation and scale included.
func _box(c: Control) -> Rect2:
	return c.get_global_transform() * Rect2(Vector2.ZERO, c.size)


func _shot(label: String) -> void:
	if AppConfig.cmdline_value("shots") == "1":
		await wait(1.6)  # banners and floating texts are gone
		root.get_node("Effects").save_screenshot(label)


func _counts() -> Array:
	var only := AppConfig.cmdline_value("only")
	if not only.is_empty():
		return Array(only.split(",")).map(func(s: String) -> int: return int(s))
	return range(1, MAX_OPPONENTS + 1)


func _run() -> void:
	gs = root.get_node("GameState")
	net = root.get_node("Network")
	net.clear_session()
	var port := int(AppConfig.cmdline_value("port"))
	check(tcp.listen(port, "127.0.0.1") == OK, "the fake server listens on %d" % port)
	main = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	check(await until(func() -> bool: return net.is_connected_to_server()), "connected to the fake server")
	net.send(Protocol.create_room("Alice", "Table", false, 4))
	check(await until(func() -> bool: return main.get("_current_name") == "lobby"), "in the lobby")
	await wait(1.1)  # the forced window size is applied a few times
	print("[seats] logical size %s" % [main.size])
	var want := AppConfig.cmdline_value("size").split("x")
	if want.size() == 2:
		check(Vector2i(main.size) == Vector2i(int(want[0]), int(want[1])), "the logical size is %s" % main.size)
	if AppConfig.cmdline_value("dump") == "1":
		await _dump()
		quit(0)
		return
	if AppConfig.cmdline_value("before") == "1":  # pictures only
		for n in _counts():
			await show(_game(n + 1, 4, "draw", "p2"), n + 1)
			await _shot("before_%02d" % n)
		quit(0)
		return
	quit(1)


func _dump() -> void:
	for n in [1, 2, 3]:
		await show(_game(n + 1, 4, "draw", "p1"), n + 1)
		await wait(3.0)
		var line := {}
		for id in _seats():
			line[id] = _seats()[id].get_global_rect()
		for part in ["_deck", "_pile", "_hand", "_me_plaque", "_queens_btn", "_status", "_action"]:
			line[part] = table.get(part).get_global_rect()
		print("BASE %d %s" % [n, var_to_str(line).replace("\n", " ")])
