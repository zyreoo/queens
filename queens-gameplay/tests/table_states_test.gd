extends SceneTree
## The table fed with states by a small server in this process: the situations a
## real server only produces by chance. No other server needed.
##   QUEENS_WINDOW=1920x1080 Godot --headless --path queens-gameplay \
##       -s res://tests/table_states_test.gd -- \
##       --profile=tablestates --server=ws://127.0.0.1:18561 --port=18561 --size=1920x1080
## --size is the logical size the window must give (1280x800 shows 1920x1200); a
## headless window is square without QUEENS_WINDOW. A phone: QUEENS_DEVICE=phone
## QUEENS_POINT_SCALE=2 QUEENS_WINDOW=1688x780 QUEENS_SAFE_AREA=47,0,47,21.
## - snap: the control follows game.snap.can_snap (missed, hand locked, 12 cards);
## - hands of 0, 1, 7 and 12 cards, mine and the rivals', stay on the screen and
##   readable;
## - the caller's locked hand is marked and cannot be aimed at;
## - the Queen steps queen_pick and queen_swap can be played, and a step this
##   client does not know still leaves a way out.
## Exits 0 when every check passes, 1 otherwise.

const Protocol = preload("res://scripts/protocol.gd")
const AppConfig = preload("res://scripts/app_config.gd")
const Device = preload("res://scripts/device.gd")
const NAMES := ["Bartholomew Longname", "Maximiliana Longname", "Bob", "Wilhelmina Wednesday"]  # 20 characters is the limit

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
	var port := int(AppConfig.cmdline_value("port"))
	check(tcp.listen(port, "127.0.0.1") == OK, "the fake server listens on %d" % port)
	main = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	gs.server_error.connect(func(code: String, _t: String, _r: String) -> void: toasts.append(code))
	check(await until(func() -> bool: return net.is_connected_to_server()), "connected to the fake server")
	net.send(Protocol.create_room("Alice", "Table", false, 4))
	check(await until(func() -> bool: return main.get("_current_name") == "lobby"), "in the lobby")
	await wait(1.1)  # the forced window size is applied a few times
	print("[states] logical size %s" % [main.size])
	var want := AppConfig.cmdline_value("size").split("x")
	if want.size() == 2:
		eq(Vector2i(main.size), Vector2i(int(want[0]), int(want[1])), "the logical size")

	await _test_snap()
	await _test_hands()
	await _test_queen_pick()
	await _test_queen_swap()
	await _test_queen_to_center()
	await _test_locked_hands()
	await _test_result_hands()
	await _test_match()
	await _test_guest_note()
	await _test_reconnect_way_out()  # last: it stops the server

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


# --- hands of every size --------------------------------------------------------------------

## --shots=1: a picture of what is on the screen (needs a window).
func _shot(label: String) -> void:
	if AppConfig.cmdline_value("shots") == "1":
		root.get_node("Effects").save_screenshot(label)


## The box around a control on the screen, its rotation and scale included.
func _box(c: Control) -> Rect2:
	return c.get_global_transform() * Rect2(Vector2.ZERO, c.size)


func _settled(hand: Control) -> void:
	await until(func() -> bool:
		return hand.cards().all(func(c: Control) -> bool: return c.position.distance_to(c.home_position) < 6.0), 3.0)
	await wait(0.1)


## Everything that lies on the table, by name; wide labels count as their text.
func _parts() -> Dictionary:
	var out := {}
	for part in ["_me_plaque", "_queens_btn", "_snap_btn", "_leave_btn", "_emote_btn", "_discard_btn", "_deck", "_slot", "_pile", "_left_panel"]:
		if (table.get(part) as Control).is_visible_in_tree():
			out[part] = _box(table.get(part)).grow(-1.0)
	for id in table.get("_seats"):
		out["seat " + id] = _box(table.get("_seats")[id]).grow(-1.0)
	return out


## How much of each card the next one leaves uncovered.
func _strip(hand: Control) -> float:
	var cards: Array = hand.cards()
	var least: float = hand.card_size.x
	for i in cards.size() - 1:
		least = minf(least, cards[i + 1].home_position.x - cards[i].home_position.x)
	return least


func _check_table(label: String) -> void:
	var screen := Rect2(Vector2.ZERO, main.size)
	var hand: Control = table.get("_hand")
	await wait(0.3)  # labels and plaques get their size
	await until(func() -> bool:  # plaques slide in on springs
		return table.get("_seats").values().all(func(s: Control) -> bool: return s.position.length() < 1.0), 3.0)
	await _settled(hand)
	for seat in table.get("_seats").values():
		await _settled(seat.hand_view)
	_shot(label.replace(" ", "_").replace(",", ""))
	var parts := _parts()
	for a in parts:
		check(screen.encloses(parts[a]), "%s: %s %s leaves the screen" % [label, a, parts[a]])
		for b in parts:
			if a < b:
				check(not parts[a].intersects(parts[b]), "%s: %s %s overlaps %s %s" % [label, a, parts[a], b, parts[b]])
	for card in hand.cards():
		var r := _box(card).grow(-3.0)
		check(screen.encloses(r), "%s: my card %s leaves the screen: %s" % [label, card.card_id, r])
		for a in parts:
			check(not r.intersects(parts[a]), "%s: my card %s %s lies on %s %s" % [label, card.card_id, r, a, parts[a]])
	if hand.count() > 1:
		var least := Device.min_target() if Device.is_touch() else 55.0
		check(_strip(hand) >= least, "%s: my cards show %.0f px, at least %.0f" % [label, _strip(hand), least])
	for id in table.get("_seats"):
		var seat: Control = table.get("_seats")[id]
		for card in seat.hand_view.cards():
			check(_box(seat).grow(1.0).encloses(_box(card)), "%s: %s sticks out of the plaque of %s" % [label, card.card_id, id])
		if seat.hand_view.count() > 1:
			check(_strip(seat.hand_view) >= 20.0, "%s: the cards of %s show %.0f px" % [label, id, _strip(seat.hand_view)])


func _test_hands() -> void:
	var drawn := {"id": "d1", "suit": "Clubs", "rank": 5, "points": 5}
	for n in [0, 1, 7, 12]:
		await show(_game([n, n, n, n], "decide", "p0", {"drawn_card": drawn, "snap": {"rank": 9, "can_snap": n < 12}}), 4, {}, 3000)
		await _check_table("%d cards, my turn" % n)
		var hand: Control = table.get("_hand")
		eq(hand.count(), n, "my hand")
		var note := hand.get_node_or_null("EmptyNote") as Label
		eq(note != null and note.is_visible_in_tree(), n == 0, "%d cards: 'no cards left' is shown" % n)
		for seat in table.get("_seats").values():
			eq((seat.get("_count_chip").get_node("Text") as Label).text, str(n), "the count on a plaque")
			eq((seat.hand_view.get_node_or_null("EmptyNote") as Label).is_visible_in_tree() if seat.hand_view.has_node("EmptyNote") else false, n == 0, "%d cards: a plaque says it is empty" % n)
		if n == 0:
			check(table.get("_status").text.to_lower().contains("discard") and not table.get("_status").text.to_lower().contains("swap"),
				"an empty hand can only discard: '%s'" % table.get("_status").text)
			check(table.get("_snap_btn").disabled, "nothing to snap with")
			check(table.default_focus() == table.get("_discard_btn"), "the cursor starts on Discard")
			table.get("_discard_btn").pressed.emit()
			check(await until(func() -> bool: return sent("discard_drawn").size() == 1), "Discard works with an empty hand")
			received.clear()
			table.call("_clear_pending")
		elif n == 12 and not Device.is_touch():
			# A drop goes to the card one sees at that point, not to the one under it.
			for k in [0, 5, 10]:
				var card: Control = hand.cards()[k]
				var at: Vector2 = card.get_global_transform() * Vector2(8.0, 120.0)
				eq(table.call("_hand_card_at", at), card.card_id, "the left edge of card %d is card %d" % [k, k])
		# The widest plaques: somebody else's turn, one rival away, I am on autoplay.
		await _wide(n)
	received.clear()


func _wide(n: int) -> void:
	version += 1
	var now := int(Time.get_unix_time_from_system() * 1000.0)
	for turn in ["p1", "p3", "p0"]:
		version += 1
		var room := _room(4, true, {})
		room.players[1].merge({"connected": false, "auto": true, "disconnected_until": now / 1000 + 290}, true)
		room.players[3].merge({"is_bot": false, "auto": true}, true)
		room.players[0]["auto"] = true
		_reply({"type": "state", "version": version, "player_id": "p0", "server_time": now, "turn_deadline": now + 120000,
			"snap_deadline": now + 3000, "room": room, "game": _game([n, n, n, n], "draw", turn, {"snap": {"rank": 9, "can_snap": true}})})
		var want := version
		check(await until(func() -> bool: return gs.version == want), "the wide state arrives")
		await _check_table("%d cards, wide, turn of %s" % [n, turn])


# --- queen_mode ---------------------------------------------------------------------------

## The last action in words, as the table tells it.
func _log_text() -> String:
	return str(table.call("_describe_action", Protocol.last_action(gs.game)))


func _status_text() -> String:
	return table.get("_status").text


func _clickable(hand: Control) -> Array:
	return hand.cards().filter(func(c: Control) -> bool: return c.clickable).map(func(c: Control) -> String: return c.card_id)


## Which rivals' cards I can click, by player.
func _open_seats() -> Array:
	var out: Array = []
	for id in table.get("_seats"):
		if not _clickable(table.get("_seats")[id].hand_view).is_empty():
			out.append(id)
	out.sort()
	return out


## Clicks a rival's card the way this device does it.
func _tap_rival(id: String, index := 0) -> void:
	var touch = table.get("_touch")
	if Device.is_phone():
		if not touch.is_zoomed():
			check(touch.get("_hits")[id].visible, "the seat of %s can be tapped" % id)
			touch.get("_hits")[id].pressed.emit()
		check(touch.is_zoomed(), "the cards of %s open large" % id)
	var seat: Control = table.get("_seats")[id]
	seat.hand_view.card_clicked.emit(seat.hand_view.cards()[index])
	await wait(0.1)


func _test_queen_pick() -> void:
	var faces := [{"id": "q1", "suit": "Clubs", "rank": 3, "points": 3}, {"id": "q2", "suit": "Hearts", "rank": 8, "points": 8}]
	var queen := {"type": "discard", "player_id": "p3", "to_player_id": "p0", "effect": "queen",
		"card": {"id": "x1", "suit": "Hearts", "rank": 12, "points": 0}}
	var center := {"id": "x1", "suit": "Hearts", "rank": 12, "points": 0}
	await show(_game([4, 4, 4, 4], "decide", "p3", {}), 4)
	var choice: Control = table.get("_choice")
	check(not choice.is_visible_in_tree(), "no choice outside the step")
	await show(_game([4, 4, 4, 4], "queen_pick", "p0", {"queen_cards": faces, "last_action": queen, "center_card": center}), 4)
	await _settled(choice)
	check(choice.is_visible_in_tree(), "the two cards are shown")
	eq(choice.cards().map(func(c: Control) -> int: return c.rank), [3, 8], "with their faces")
	eq(_clickable(choice), ["q1", "q2"], "both can be chosen")
	eq(_clickable(table.get("_hand")), [], "my hand cannot")
	check(_status_text().contains("Keep one"), "the status says what to do: '%s'" % _status_text())
	check(choice.cards().has(table.default_focus()), "keys and pads start on the two cards")
	for part in ["_deck", "_pile", "_hand"]:
		for card in choice.cards():
			check(not _box(card).grow(-3.0).intersects(_box(table.get(part)).grow(-1.0)), "choice %s does not lie on %s" % [_box(card), part])
	for card in choice.cards():
		check(Rect2(Vector2.ZERO, main.size).encloses(_box(card)), "the choice is on the screen")
	await wait(0.6)
	_shot("queen_pick")
	received.clear()
	choice.card_clicked.emit(choice.cards()[1])
	check(await until(func() -> bool: return sent("queen_pick").size() == 1), "the choice is sent")
	eq(sent("queen_pick").map(func(m: Dictionary) -> String: return m.card_id), ["q2"], "with the card I keep")
	choice.card_clicked.emit(choice.cards()[0])
	await wait(0.1)
	eq(sent("queen_pick").size(), 1, "once")

	# The kept card is in my hand, the other on the pile, and I play my turn.
	var after := _game([4, 4, 4, 4], "draw", "p0", {"center_card": faces[0],
		"last_action": {"type": "queen_pick", "player_id": "p0", "card_id": "q2", "card": faces[0]}})
	after.hands[0].cards.append({"id": "q2"})
	_state(after, 4, sent("queen_pick")[0].request_id)
	check(await until(func() -> bool: return not choice.is_visible_in_tree()), "the choice goes away")
	eq(table.get("_hand").count(), 5, "my hand grew by the card")
	eq(table.get("_pending_rid"), "", "and I can play on")
	check(table.call("_can_draw"), "by drawing")

	# One card left in the deck, and somebody else's choice.
	await show(_game([4, 4, 4, 4], "queen_pick", "p0", {"queen_cards": [faces[0]]}), 4)
	eq(_clickable(choice), ["q1"], "a single card can be taken")
	await show(_game([4, 4, 4, 4], "queen_pick", "p1", {"queen_cards": [{"id": "q1"}, {"id": "q2"}]}), 4)
	eq([choice.count(), _clickable(choice)], [2, []], "a rival's two cards are face down and not mine to click")
	check(not choice.cards()[0].face_up, "face down")
	check(_status_text().contains("Maximiliana"), "the status names who chooses: '%s'" % _status_text())
	received.clear()


func _test_queen_swap() -> void:
	# p2 has no cards, p3 is locked in the second half.
	await show(_game([4, 4, 0, 4], "queen_swap", "p0"), 4)
	eq(_open_seats(), ["p1", "p3"], "every rival with cards can be chosen first")
	eq(_clickable(table.get("_hand")), [], "my own cards cannot")
	check(_status_text().contains("one rival"), "the status asks for the first card: '%s'" % _status_text())
	check(table.default_focus() != null and table.default_focus().is_visible_in_tree(), "keys and pads start somewhere")
	received.clear()
	await _tap_rival("p1", 2)
	eq(sent("queen_swap").size(), 0, "one card is not a swap yet")
	await wait(0.4)
	_shot("queen_swap")
	check(_status_text().contains("another rival"), "the status asks for the second: '%s'" % _status_text())
	eq(_open_seats().has("p3"), true, "another rival can follow")
	eq(_clickable(table.get("_seats")["p1"].hand_view), ["c1_2"], "of the first one only the chosen card, to take it back")
	check(table.get("_seats")["p1"].hand_view.cards()[2].selected, "which is marked")

	# Take it back, then choose again.
	if Device.is_phone():
		table.get("_touch").close_zoom()
	check(table.call("_step_back"), "back undoes the first choice")
	await wait(0.1)
	eq(_open_seats(), ["p1", "p3"], "and both are open again")
	await _tap_rival("p1", 1)
	await _tap_rival("p3", 0)
	check(await until(func() -> bool: return sent("queen_swap").size() == 1), "two cards are a swap")
	if sent("queen_swap").size() == 1:
		var m: Dictionary = sent("queen_swap")[0]
		eq([m.target_player_id, m.target_card_id, m.second_player_id, m.second_card_id], ["p1", "c1_1", "p3", "c3_0"], "of these two")
		eq(_open_seats(), [], "nothing can be clicked while it is under way")
		var after := _game([4, 4, 0, 4], "draw", "p1", {"last_action": {"type": "queen_swap", "player_id": "p0",
			"to_player_id": "p1", "target_card_id": "c1_1", "second_player_id": "p3", "second_card_id": "c3_0"}})
		after.hands[1].cards[1] = {"id": "c3_0"}
		after.hands[3].cards[0] = {"id": "c1_1"}
		_state(after, 4, m.request_id)
		check(await until(func() -> bool: return table.get("_pending_rid") == ""), "the swap is done")
		check(_log_text().contains("Maximiliana") and _log_text().contains("Wilhelmina"),
			"the log names both: '%s'" % _log_text())
	await wait(0.8)

	# A snap takes the card I chose first: choose again.
	await show(_game([4, 4, 4, 4], "queen_swap", "p0"), 4)
	await _tap_rival("p1", 3)
	eq(table.get("_queen_card"), "c1_3", "chosen")
	await show(_game([4, 3, 4, 4], "queen_swap", "p0"), 4)
	eq([table.get("_queen_card"), _open_seats()], ["", ["p1", "p2", "p3"]], "a card that is gone is no longer chosen")

	await show(_game([4, 4, 4, 4], "queen_swap", "p2"), 4)
	eq(_open_seats(), [], "a rival's swap is not mine to click")
	check(_status_text().contains("Bob"), "the status names them: '%s'" % _status_text())
	received.clear()


## A Queen that stays in the center: the other two modes, or no hand to take it.
func _test_queen_to_center() -> void:
	var card := {"id": "x9", "suit": "Spades", "rank": 12, "points": 0}
	var action := {"type": "discard", "player_id": "p1", "effect": "queen", "card": card}
	await show(_game([4, 4, 4, 4], "decide", "p1"), 4)
	await show(_game([4, 4, 4, 4], "draw", "p2", {"center_card": card, "last_action": action}), 4)
	await wait(1.2)
	check(_log_text().contains("no effect"), "it is not passed to nobody: '%s'" % _log_text())
	eq(table.get("_pile").get("_order").back(), "x9", "it lies on the pile")

	# classic: it goes into the next hand.
	var passed := action.duplicate()
	passed["to_player_id"] = "p2"
	passed["card"] = {"id": "y9", "suit": "Clubs", "rank": 12, "points": 0}
	await show(_game([4, 4, 5, 4], "draw", "p2", {"center_card": card, "last_action": passed}), 4)
	check(_log_text().contains("passed the") and _log_text().contains("Bob"),
		"classic still passes it on: '%s'" % _log_text())


# --- locked hands --------------------------------------------------------------------------

## p1 called QUEENS: their hand is locked and answers hand_locked.
func _locked_game(step: String, extra := {}) -> Dictionary:
	var game := _game([4, 4, 4, 4], step, "p0", extra)
	game["queens_called_by"] = "p1"
	game["final_turns_left"] = 2
	game["hands"][1]["locked"] = true
	return game


func _test_locked_hands() -> void:
	await show(_locked_game("draw"), 4)
	var seats: Dictionary = table.get("_seats")
	for id in seats:
		eq(seats[id].get("_lock_chip").is_visible_in_tree(), id == "p1", "LOCKED on the plaque of %s" % id)
	await _check_table("locked")

	await show(_locked_game("jack_swap"), 4)
	table.get("_hand").card_clicked.emit(table.get("_hand").cards()[0])
	await wait(0.1)
	eq(_open_seats(), ["p2", "p3"], "a Jack cannot aim at the locked hand")
	check(not seats["p1"].is_target(), "which has no red frame")
	received.clear()
	seats["p1"].hand_view.card_clicked.emit(seats["p1"].hand_view.cards()[0])
	await wait(0.2)
	eq(sent("jack_swap").size(), 0, "and a click there sends nothing")
	await _tap_rival("p2")
	check(await until(func() -> bool: return sent("jack_swap").size() == 1), "another rival works")
	table.call("_clear_pending")

	await show(_locked_game("queen_swap"), 4)
	eq(_open_seats(), ["p2", "p3"], "a Queen cannot either")
	await show(_game([4, 4, 4, 4], "draw", "p0"), 4)
	check(not seats["p1"].get("_lock_chip").visible, "the chip goes with the next game")
	received.clear()


## The totals of a match, on the result screen and in the lobby.
func _test_match() -> void:
	var totals := [{"player_id": "p0", "total": 45}, {"player_id": "p1", "total": 130}, {"player_id": "p2", "total": 118}, {"player_id": "p3", "total": 99}]
	var running := {"target_score": 200, "rounds": 3, "totals": totals, "over": false, "winners": null}
	var players: Array = []
	for i in 4:
		players.append({"player_id": "p%d" % i, "score": 9, "hand_points": 9, "hand": [{"id": "c%d" % i, "suit": "Hearts", "rank": 9, "points": 9}]})
	var options := {"target_score": 200, "queen_mode": "draw2"}
	gs.acknowledge_result()
	check(await until(func() -> bool: return main.get("_current_name") == "lobby"), "back in the lobby")
	var in_match := func(m: Dictionary) -> void:
		_state(_game([1, 1, 1, 1], "draw"), 4, "", options, 0, {"match": m})
		check(await until(func() -> bool: return main.get("_current_name") == "game"), "a game of the match")
		_state(_finished(players), 4, "", options, 0, {"match": m})
		check(await until(func() -> bool: return main.get("_current_name") == "result"), "its result")
	await in_match.call(running)
	_check_match_line("after 3 games", ["45", "130", "118", "99", "200"])
	var over := running.duplicate()
	over.merge({"over": true, "winners": ["p0"], "rounds": 4}, true)
	gs.acknowledge_result()
	await in_match.call(over)
	await wait(0.3)
	main.get("_current").call("skip")
	await wait(1.0)
	_check_match_line("Match over", ["Bartholomew", "45"])
	_shot("match_result")
	check(Rect2(Vector2.ZERO, main.size).encloses(_box(main.get("_current").get("_again_btn"))), "Play again is still on the screen")

	gs.acknowledge_result()
	check(await until(func() -> bool: return main.get("_current_name") == "lobby"), "the lobby after the match")
	await wait(1.2)
	_check_match_line("Match over", ["130"])
	var shown: Dictionary = main.get("_current").get("_option_controls")
	check(shown.get("target_score") is Label and (shown.get("target_score") as Label).text.contains("200"), "the host reads the target")
	check(shown.get("queen_mode") is Label and (shown.get("queen_mode") as Label).text.contains("keeps 1 of 2"), "and the Queen rule")
	_shot("match_lobby")
	for b in ["_ready_btn", "_leave_btn"]:
		check(Rect2(Vector2.ZERO, main.size).encloses(_box(main.get("_current").get(b))), "lobby: %s is on the screen" % b)
	# Standard rules: nothing more is shown than before.
	_state({}, 4, "", {"target_score": 0, "queen_mode": "classic"})
	check(await until(func() -> bool: return not main.get("_current").get("_option_controls").has("queen_mode")), "standard values are not listed")
	check(not main.get("_current").get("_option_controls").has("target_score"), "nor is a target of 0")
	check(not main.get("_current").find_child("MatchTotals", true, false).visible, "nor a match line")


## Steam sign-in failed: one visible note, not one per reconnect.
func _test_guest_note() -> void:
	var toast: Label = main.get("_toast")
	toast.visible = false
	_reply({"type": "hello_ok", "authenticated": true})
	await wait(0.2)
	check(not toast.visible, "no note when signed in")
	_reply({"type": "hello_ok", "authenticated": false, "auth_error": "steam_unavailable"})
	check(await until(func() -> bool: return toast.visible and toast.text.contains("guest")), "a failed Steam sign-in says: guest")
	toast.visible = false
	_reply({"type": "hello_ok", "authenticated": false, "auth_error": "steam_unavailable"})
	await wait(0.2)
	check(not toast.visible, "once")


## The connection is gone for good: on touch devices, which have no Quit, the
## dialog leads back to the menu.
func _test_reconnect_way_out() -> void:
	tcp.stop()
	for ws in peers:
		ws.close()
	var overlay: Control = main.get("_overlay")
	check(await until(func() -> bool: return overlay.visible, 5.0), "the reconnect dialog opens")
	await wait(0.4)
	var ways := overlay.find_children("*", "Button", true, false).filter(func(b: Button) -> bool:
		return b.is_visible_in_tree()).map(func(b: Button) -> String: return b.text)
	eq(ways, ["Retry now", "Back to menu"] if Device.is_touch() else ["Retry now", "Quit"], "the ways out")
	if not Device.is_touch():
		return
	for b in overlay.find_children("*", "Button", true, false):
		if b.text == "Back to menu":
			check(_box(b).size.y >= Device.min_target() - 1.0, "as large as a finger: %s" % _box(b))
			b.pressed.emit()
	check(await until(func() -> bool: return main.get("_current_name") == "menu"), "back in the menu")
	check(await until(func() -> bool: return not overlay.visible), "without the dialog")
	check(not net.has_session(), "and the room is not joined again")


func _check_match_line(start: String, parts: Array) -> void:
	var line := main.get("_current").find_child("MatchTotals", true, false) as Label
	check(line != null and line.is_visible_in_tree() and line.text.contains(start), "the match line says '%s': %s" % [start, line.text if line != null else "missing"])
	for part in parts:
		check(line != null and line.text.contains(part), "the match line has %s" % part)
	if line != null:
		check(Rect2(Vector2.ZERO, main.size).encloses(_box(line).grow(-2.0)), "the match line fits: %s" % _box(line))


## The result screen with an empty hand and with 12 cards.
func _test_result_hands() -> void:
	var players: Array = []
	for i in 4:
		var cards: Array = []
		for k in [0, 12, 12, 5][i]:
			cards.append({"id": "c%d_%d" % [i, k], "suit": "Hearts", "rank": 1 + k % 13, "points": k % 11})
		players.append({"player_id": "p%d" % i, "score": 10 * i, "hand_points": 10 * i, "hand": cards})
	_state(_finished(players))
	check(await until(func() -> bool: return main.get("_current_name") == "result"), "the result screen opens")
	var result: Control = main.get("_current")
	await wait(0.3)
	result.call("skip")
	await wait(1.2)
	var screen := Rect2(Vector2.ZERO, main.size)
	var plaques: Array = result.get("_plaques")
	eq(plaques.size(), 4, "one plaque each")
	for i in plaques.size():
		var panel: Control = plaques[i]["panel"]
		check(screen.encloses(_box(panel).grow(-2.0)), "result: plaque %d %s stays on the screen" % [i, _box(panel)])
		for card in plaques[i]["hand"].cards():
			check(_box(panel).grow(2.0).encloses(_box(card).grow(-3.0)), "result: %s %s is inside its plaque %s" % [card.card_id, _box(card), _box(panel)])
		if plaques[i]["hand"].count() > 1:
			check(_strip(plaques[i]["hand"]) >= 18.0, "result: plaque %d shows %.0f px of each card" % [i, _strip(plaques[i]["hand"])])
	_shot("result")
	check(screen.encloses(_box(result.get("_again_btn"))), "result: Play again %s is on the screen" % _box(result.get("_again_btn")))


func _finished(players: Array) -> Dictionary:
	var game := _game([1, 1, 1, 1], "")
	for key in ["step", "turn_player_id", "can_call_queens"]:
		game.erase(key)
	game.phase = "finished"
	game.queens_called_by = "p1"
	for i in 4:
		game.hands[i].cards = players[i].hand
	game.result = {"reason": "queens", "called_by": "p1", "winners": ["p0"], "players": players}
	return game
