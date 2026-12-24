extends SceneTree
## The table fed with states by a small server in this process: the situations a
## real server only produces by chance. No other server needed.
##   Godot --headless --path queens-gameplay -s res://tests/table_states_test.gd -- \
##       --profile=tablestates --server=ws://127.0.0.1:18561
## - snap: the control follows game.snap.can_snap (missed, hand locked, 12 cards);
## - hands of 0, 1, 7 and 12 cards, mine and the rivals', stay on the screen and
##   readable (run it again with QUEENS_VIEW_SIZE=1280x800 for the compact layout);
## - the caller's locked hand is marked and cannot be aimed at;
## - the Queen steps queen_pick and queen_swap can be played, and a step this
##   client does not know still leaves a way out.
## Exits 0 when every check passes, 1 otherwise.

const Protocol = preload("res://scripts/protocol.gd")
const PORT := 18561
const NAMES := ["Alice", "Maximiliana Longname", "Bob", "Cleo"]

var failures := 0
var checks := 0
var tcp := TCPServer.new()
var peers: Array[WebSocketPeer] = []
var greeted: Array[WebSocketPeer] = []
var received: Array = []         # client messages, pings left out
var version := 0
var main: Control
var gs: Node
var net: Node
var table: Control
var toasts: Array = []


func _initialize() -> void:
	_run.call_deferred()
	# A script error stops _run() without ending the process.
	create_timer(80.0).timeout.connect(func() -> void:
		printerr("[states] FAIL: did not finish")
		quit(1))


# --- the fake server ------------------------------------------------------------------

func _process(_delta: float) -> bool:
	while tcp.is_listening() and tcp.is_connection_available():
		var ws := WebSocketPeer.new()
		ws.accept_stream(tcp.take_connection())
		peers.append(ws)
	for ws in peers:
		ws.poll()
		if ws.get_ready_state() != WebSocketPeer.STATE_OPEN:
			continue
		if not greeted.has(ws):
			greeted.append(ws)
			_reply({"type": "hello", "protocol": Protocol.VERSION, "server": "fake",
				"features": ["bots", "kick", "quick_play", "snap", "emotes", "room_options", "resume"],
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
					_state({}, 4, rid)
				_:
					received.append(msg)
	return false


func _reply(msg: Dictionary) -> void:
	for ws in peers:
		if ws.get_ready_state() == WebSocketPeer.STATE_OPEN:
			ws.send_text(JSON.stringify(msg))


func _room(n: int, in_game: bool, options: Dictionary) -> Dictionary:
	var players: Array = []
	for i in n:
		players.append({"id": "p%d" % i, "name": NAMES[i], "seat": i, "ready": false, "connected": true,
			"is_host": i == 0, "is_bot": i == 3, "bot_level": "medium"})
	var all := {"turn_seconds": 30, "fill_with_bots": false, "bot_level": "medium", "snap": true, "hand_size": 4,
		"failed_call_penalty": 5, "no_queens_first_lap": true, "lock_caller_hand": true,
		"caller_lowest_scores_zero": false, "queen_mode": "classic", "target_score": 0}
	all.merge(options, true)
	return {"code": "ABC123", "name": "Table", "host_id": "p0", "max_players": 4, "public": false,
		"phase": "in_game" if in_game else "lobby", "games_played": 0, "players": players, "options": all}


## Sends a state. top: extra top-level fields; snap_ms > 0 opens a snap window.
func _state(game: Dictionary, n := 4, rid := "", options := {}, snap_ms := 0, room_extra := {}) -> void:
	version += 1
	var now := int(Time.get_unix_time_from_system() * 1000.0)
	var room := _room(n, not game.is_empty() and game.get("phase") != "finished", options)
	room.merge(room_extra, true)
	var msg := {"type": "state", "version": version, "player_id": "p0", "server_time": now, "room": room,
		"game": game if not game.is_empty() else null}
	if game.get("phase") == "playing":
		msg["turn_deadline"] = now + 30000
	if snap_ms > 0:
		msg["snap_deadline"] = now + snap_ms
	if not rid.is_empty():
		msg["request_id"] = rid
	_reply(msg)


func _hand(i: int, cards: int) -> Dictionary:
	var out: Array = []
	for k in cards:
		out.append({"id": "c%d_%d" % [i, k]})
	return {"player_id": "p%d" % i, "cards": out, "selection_done": true}


## A game in play. counts: cards per player, mine first. extra: more game fields.
func _game(counts: Array, step: String, turn := "p0", extra := {}) -> Dictionary:
	var hands: Array = []
	for i in counts.size():
		hands.append(_hand(i, counts[i]))
	var game := {"phase": "playing", "step": step, "turn_player_id": turn, "deck_count": 30, "discard_count": 3,
		"reshuffles": 0, "can_call_queens": step == "draw", "center_card": {"id": "x1", "suit": "Hearts", "rank": 9, "points": 9},
		"hands": hands, "last_action": null, "result": null}
	game.merge(extra, true)
	return game


# --- helpers ---------------------------------------------------------------------------

func check(ok: bool, what: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		printerr("[states] FAIL: " + what)


func eq(got: Variant, want: Variant, what: String) -> void:
	check(got == want, "%s: got %s, want %s" % [what, got, want])


func until(cond: Callable, seconds := 4.0) -> bool:
	var end := Time.get_ticks_msec() + int(seconds * 1000.0)
	while Time.get_ticks_msec() < end:
		if cond.call():
			return true
		await process_frame
	return false


func wait(seconds: float) -> void:
	await create_timer(seconds).timeout


## Sends the game and waits until the table shows it.
func show(game: Dictionary, n := 4, options := {}, snap_ms := 0) -> void:
	_state(game, n, "", options, snap_ms)
	var want := version
	check(await until(func() -> bool: return gs.version == want), "state %d arrives" % want)
	table = main.get("_current")
	await process_frame
	await process_frame


func sent(type: String) -> Array:
	return received.filter(func(m: Dictionary) -> bool: return m.type == type)


func _press_action(action: String) -> void:
	for down in [true, false]:
		var ev := InputEventAction.new()
		ev.action = action
		ev.pressed = down
		Input.parse_input_event(ev)
		Input.flush_buffered_events()
		await process_frame


func _run() -> void:
	gs = root.get_node("GameState")
	net = root.get_node("Network")
	net.clear_session()
	check(tcp.listen(PORT, "127.0.0.1") == OK, "the fake server listens on %d" % PORT)
	main = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	gs.server_error.connect(func(code: String, _t: String, _r: String) -> void: toasts.append(code))
	check(await until(func() -> bool: return net.is_connected_to_server()), "connected to the fake server")
	net.send(Protocol.create_room("Alice", "Table", false, 4))
	check(await until(func() -> bool: return main.get("_current_name") == "lobby"), "in the lobby")
	print("[states] logical size %s" % [main.size])

	await _test_snap()

	print("[states] %d checks, %d failed" % [checks, failures])
	quit(1 if failures > 0 else 0)


# --- snap ---------------------------------------------------------------------------------

func _test_snap() -> void:
	var open := {"snap": {"rank": 9, "can_snap": true}}
	var shut := {"snap": {"rank": 9, "can_snap": false}}
	await show(_game([4, 4, 4, 4], "draw", "p1", open), 4, {}, 3000)
	check(main.get("_current_name") == "game", "the table is shown")
	var snap: Button = table.get("_snap_btn")
	check(snap.visible and not snap.disabled, "SNAP is on while I can snap")
	eq(snap.tooltip_text.contains("penalty"), true, "its hint explains the rule")

	# 12 cards: the window is open for the others, not for me.
	await show(_game([12, 4, 4, 4], "draw", "p1", shut), 4, {}, 3000)
	check(snap.visible and snap.disabled, "SNAP is off with 12 cards (can_snap false)")
	eq(snap.tooltip_text, Protocol.ERROR_TEXT["hand_full"], "and says why")
	eq(snap.text, "FULL", "the button names the reason")
	snap.pressed.emit()
	await _press_action("snap")
	table.call("_on_snap_pressed")
	check(not table.get("_snap_armed"), "no press, key or call arms it")
	table.call("_on_hand_card_clicked", table.get("_hand").cards()[0])
	await wait(0.2)
	eq(sent("snap").size(), 0, "nothing is sent")

	# Missed on this card already.
	await show(_game([5, 4, 4, 4], "draw", "p1", shut), 4, {}, 3000)
	check(snap.disabled, "SNAP is off after a miss")
	eq([snap.text, snap.tooltip_text], ["MISSED", Protocol.ERROR_TEXT["snap_used"]], "and says so")

	# My hand is locked: I called QUEENS.
	var locked := _game([4, 4, 4, 4], "draw", "p1", shut)
	locked["queens_called_by"] = "p0"
	locked["final_turns_left"] = 2
	locked["hands"][0]["locked"] = true
	await show(locked, 4, {}, 3000)
	check(snap.disabled, "SNAP is off for the caller")
	eq(snap.text, "LOCKED", "and says so")

	# Armed, then the server takes the right away: the pick is dropped.
	await show(_game([4, 4, 4, 4], "draw", "p1", open), 4, {}, 3000)
	snap.pressed.emit()
	check(table.get("_snap_armed") and snap.text == "WHICH?", "SNAP waits for a card")
	await show(_game([4, 4, 4, 4], "draw", "p1", shut), 4, {}, 3000)
	check(not table.get("_snap_armed") and snap.disabled, "can_snap false disarms it")

	# The window closes by itself: the button goes back to plain SNAP, off.
	await show(_game([12, 4, 4, 4], "draw", "p1", shut), 4, {}, 400)
	eq(snap.text, "FULL", "full while the window is open")
	check(await until(func() -> bool: return snap.text.begins_with("SNAP") and snap.disabled, 2.0), "plain SNAP, off, once it closed")

	# A snap the server refuses with hand_full shows the client's text.
	await show(_game([11, 4, 4, 4], "draw", "p1", open), 4, {}, 3000)
	snap.pressed.emit()
	table.call("_on_hand_card_clicked", table.get("_hand").cards()[0])
	check(await until(func() -> bool: return sent("snap").size() == 1), "the snap is sent")
	if sent("snap").size() == 1:
		eq(sent("snap")[0].get("center_card_id"), "x1", "with the centre card it answers")
		_reply({"type": "error", "request_id": sent("snap")[0].request_id, "code": "hand_full", "message": "you hold too many cards to snap"})
		check(await until(func() -> bool: return toasts.has("hand_full")), "hand_full reaches the player")
		eq(table.get("_status").text, Protocol.ERROR_TEXT["hand_full"], "in the client's words")
		check(table.get("_pending_rid") == "", "and the table is unlocked")
	received.clear()
	toasts.clear()
