extends SceneTree
## Headless checks of the table against a real server, alone with one bot:
##   Godot --headless --path queens-gameplay -s res://tests/table_test.gd -- \
##       --server=ws://localhost:8080 --profile=tabletest --name=Tester
## Errors that are not ours leave the table alone, leaving takes two presses, a
## Steam invite mid-game asks first. Exits 0 when everything passed, 1 otherwise.

const Protocol = preload("res://scripts/protocol.gd")

var failures := 0
var checks := 0
var main: Node
var gs: Node
var net: Node
var toasts: Array = []
var friend := WebSocketPeer.new()
var friend_got: Array = []


func _initialize() -> void:
	main = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	gs = root.get_node("GameState")
	net = root.get_node("Network")
	net.clear_session()  # a run that was cut short may have left a seat
	gs.server_error.connect(func(code: String, _t: String, _r: String) -> void: toasts.append(code))
	_run.call_deferred()
	# A script error stops _run() without ending the process.
	create_timer(40.0).timeout.connect(func() -> void:
		printerr("[table] FAIL: did not finish")
		quit(1))


func check(ok: bool, what: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		printerr("[table] FAIL: " + what)


func until(cond: Callable, seconds := 5.0) -> bool:
	var end := Time.get_ticks_msec() + int(seconds * 1000.0)
	while Time.get_ticks_msec() < end:
		if cond.call():
			return true
		await process_frame
	return false


func on(screen: String) -> bool:
	return main.get("_current_name") == screen


func error(code: String, rid: String, request_type: String) -> void:
	var msg := {"type": "error", "code": code, "request_type": request_type}
	if not rid.is_empty():
		msg["request_id"] = rid
	net.server_error.emit(msg)


func _friend_poll() -> void:
	friend.poll()
	while friend.get_available_packet_count() > 0:
		friend_got.append(JSON.parse_string(friend.get_packet().get_string_from_utf8()))


## Plays the selection; the first centre card opens a snap window at once.
func _snap_and_emote(table: Node) -> void:
	table.set("_selection", [])
	var hand_view: Node = table.get("_hand")
	table.call("_on_hand_card_clicked", hand_view.cards()[0])
	table.call("_on_hand_card_clicked", hand_view.cards()[1])
	check(await until(func() -> bool: return gs.snap_open()), "a snap window opens")
	await process_frame
	check(not table.get("_snap_btn").disabled, "SNAP is enabled")
	var before: int = Protocol.hand_cards(gs.hand_of(gs.player_id)).size()
	table.get("_snap_btn").pressed.emit()
	check(table.get("_snap_armed"), "SNAP waits for a card")
	table.call("_on_hand_card_clicked", hand_view.cards()[0])
	check(await until(func() -> bool:
		var a: Dictionary = Protocol.last_action(gs.game)
		return a.get("type") == "snap" and a.get("player_id") == gs.player_id), "the snap was played")
	var right: bool = Protocol.action_correct(Protocol.last_action(gs.game))
	check(Protocol.hand_cards(gs.hand_of(gs.player_id)).size() == before + (-1 if right else 1), "one card %s" % ("less" if right else "more"))
	check(Protocol.card_points(Protocol.action_card(Protocol.last_action(gs.game))) >= 0, "points come from the server")
	check(await until(func() -> bool: return table.get("_snap_btn").disabled and not table.get("_snap_armed")), "the window closes")
	var got: Array = []
	net.emote.connect(func(m: Dictionary) -> void: got.append(m.id))
	check(net.emotes.size() >= 6, "emotes offered")
	table.call("_open_emotes")
	table.call("_send_emote", "nice")
	table.call("_send_emote", "hi")  # too soon: not sent
	await create_timer(0.4).timeout
	check(got == ["nice"], "emote shown once: %s" % [got])


func _run() -> void:
	check(await until(func() -> bool: return net.is_connected_to_server()), "connects")
	main.get("_current").get("_public_check").button_pressed = false
	main.get("_current").call("_on_create")
	check(await until(func() -> bool: return on("lobby")), "lobby")
	main.get("_current").get("_add_bot_btn").pressed.emit()
	check(await until(func() -> bool: return gs.players().size() == 2), "bot added")
	main.get("_current").call("_toggle_ready")
	check(await until(func() -> bool: return on("game")), "game starts")
	check(main.get("_presence") == "In game", "presence: %s" % main.get("_presence"))
	var table: Node = main.get("_current")
	var hand: Array = Protocol.hand_cards(gs.hand_of(gs.player_id))

	# A half-made selection survives errors that are not about it.
	table.set("_selection", [Protocol.card_id(hand[0])])
	error("rate_limited", "c9999", "list_rooms")
	check(table.get("_selection").size() == 1 and toasts.is_empty(), "list_rooms error is invisible")
	error("bad_message", "c9998", "resume")
	check(table.get("_selection").size() == 1, "another request's error keeps the selection")

	# An error without an id unlocks the table and keeps the picks.
	table.set("_pending_rid", "c5000")
	table.set("_pending_since_msec", Time.get_ticks_msec())
	error("rate_limited", "", "")
	check(table.get("_pending_rid") == "" and table.get("_selection").size() == 1, "rate_limited without id: unlocked, pick kept")
	# Our own request refused: picks are dropped.
	table.set("_pending_rid", "c5001")
	table.set("_pending_since_msec", Time.get_ticks_msec())
	table.set("_jack_pick", "x")
	error("wrong_step", "c5001", "jack_swap")
	check(table.get("_pending_rid") == "" and table.get("_jack_pick") == "", "our own error resets the move")
	# No answer at all.
	table.set("_pending_rid", "c5002")
	table.set("_pending_since_msec", Time.get_ticks_msec() - 6000)
	check(await until(func() -> bool: return table.get("_pending_rid") == "", 1.0), "an unanswered move unlocks the table")

	table.call("_render")
	await _snap_and_emote(table)

	# Leave: the first press only asks.
	var leave: Button = table.get("_leave_btn")
	leave.pressed.emit()
	await create_timer(0.3).timeout
	check(on("game") and leave.text == "Give up?", "the first Leave only asks")

	# A friend's invite mid-game.
	friend.connect_to_url(net.url)
	process_frame.connect(_friend_poll)
	await until(func() -> bool: return friend.get_ready_state() == WebSocketPeer.STATE_OPEN)
	friend.send_text(JSON.stringify(Protocol.create_room("Friend", "friend", false, 4)))
	var joined := func() -> Array: return friend_got.filter(func(m: Dictionary) -> bool: return m.type == "joined")
	check(await until(func() -> bool: return joined.call().size() == 1), "friend has a room")
	var code: String = joined.call()[0].room_code
	var steam := root.get_node("SteamManager")
	var dialog: ConfirmationDialog = main.get("_invite_dialog")
	steam.room_join_requested.emit(code)
	check(dialog.visible and on("game"), "an invite mid-game asks first")
	dialog.canceled.emit()
	dialog.hide()
	await create_timer(0.3).timeout
	check(on("game") and main.get("_invite_code") == "", "declined: the game goes on")
	steam.room_join_requested.emit(code)
	dialog.hide()
	dialog.confirmed.emit()
	check(await until(func() -> bool: return Protocol.room_code(gs.room) == code), "accepted: in the friend's room")
	check(on("lobby") and main.get("_presence") == "In room %s" % code, "presence: %s" % main.get("_presence"))
	check(toasts == ["bad_message", "rate_limited", "wrong_step"], "errors shown: %s" % [toasts])

	friend.close()
	gs.leave_room()
	await until(func() -> bool: return on("menu"))
	check(main.get("_presence") == "", "presence cleared")
	print("[table] %d checks, %d failed" % [checks, failures])
	quit(1 if failures > 0 else 0)
