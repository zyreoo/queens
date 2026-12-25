extends SceneTree
## The table with 1 to 15 opponents, fed with states by a small server in this process.
##   QUEENS_WINDOW=1920x1080 Godot --headless --path queens-gameplay \
##       -s res://tests/seats_test.gd -- \
##       --profile=seats --server=ws://127.0.0.1:18571 --port=18571 --size=1920x1080
## --size is the logical size the window must give (see table_states_test.gd).
## --shots=1 saves pictures (needs a window), --only=3,7,15 looks at these counts only;
## run_all.sh shares the counts between two processes per size.
## --dump=1 prints where the plaques of 1 to 3 opponents are, for BASELINE.
## - 1 to 3 opponents sit exactly where they always did (BASELINE);
## - no plaque lies on another one, the centre, the status line, my hand, my plaque,
##   the buttons or the side panel, in the widest states we know;
## - names, card counts, the turn and the QUEENS caller can be read;
## - a Jack and a Queen reach the cards of the rivals with a real click, a tap or a pad.
## Exits 0 when every check passes, 1 otherwise.

const Protocol = preload("res://scripts/protocol.gd")
const AppConfig = preload("res://scripts/app_config.gd")
const Device = preload("res://scripts/device.gd")
const NAMES := ["Bartholomew Longname", "Maximiliana Longname", "Bob", "Wilhelmina Wednesday", "Ana", "Cleo", "Maximilian Mustermann"]
const MAX_OPPONENTS := 15
const SeatLayout = preload("res://scripts/ui/seat_layout.gd")
const InputDevice = preload("res://scripts/input_device.gd")
## Position and size of the plaques of 1, 2 and 3 opponents before big tables came,
## by logical size (--dump=1 prints them).
const BASELINE := {
	"1920x1080": [
		[Rect2(790.0, 16.0, 340.0, 196.0)],
		[Rect2(24.0, 382.0, 340.0, 196.0), Rect2(1556.0, 382.0, 340.0, 196.0)],
		[Rect2(24.0, 382.0, 340.0, 196.0), Rect2(790.0, 16.0, 340.0, 196.0), Rect2(1556.0, 382.0, 340.0, 196.0)]],
	"1920x1200": [
		[Rect2(790.0, 16.0, 340.0, 196.0)],
		[Rect2(24.0, 442.0, 340.0, 196.0), Rect2(1556.0, 442.0, 340.0, 196.0)],
		[Rect2(24.0, 442.0, 340.0, 196.0), Rect2(790.0, 16.0, 340.0, 196.0), Rect2(1556.0, 442.0, 340.0, 196.0)]],
	"1280x800": [
		[Rect2(504.0, 16.0, 272.0, 156.8)],
		[Rect2(24.0, 200.0, 340.0, 196.0), Rect2(916.0, 200.0, 340.0, 196.0)],
		[Rect2(24.0, 200.0, 340.0, 196.0), Rect2(504.0, 16.0, 272.0, 156.8), Rect2(916.0, 200.0, 340.0, 196.0)]],
	"1547x715": [
		[Rect2(603.6, 8.0, 340.0, 150.0)],
		[Rect2(226.2, 8.0, 340.0, 150.0), Rect2(1121.0, 8.0, 340.0, 150.0)],
		[Rect2(226.2, 8.0, 340.0, 150.0), Rect2(603.6, 8.0, 340.0, 150.0), Rect2(1121.0, 8.0, 340.0, 150.0)]],
	"1466x660": [
		[Rect2(563.3, 8.0, 340.0, 150.0)],
		[Rect2(191.3, 8.0, 340.0, 150.0), Rect2(1114.7, 8.0, 340.0, 150.0)],
		[Rect2(191.3, 8.0, 340.0, 150.0), Rect2(563.3, 8.0, 340.0, 150.0), Rect2(1114.7, 8.0, 340.0, 150.0)]],
	"1222x687": [
		[Rect2(441.1, 8.0, 340.0, 150.0)],
		[Rect2(152.0, 8.0, 340.0, 150.0), Rect2(870.2, 8.0, 340.0, 150.0)],
		[Rect2(152.0, 8.0, 340.0, 150.0), Rect2(504.0, 8.0, 340.0, 150.0), Rect2(870.2, 8.0, 340.0, 150.0)]],
	"1877x1408": [
		[Rect2(768.7, 52.7, 340.0, 196.0)],
		[Rect2(24.0, 546.0, 340.0, 196.0), Rect2(1513.3, 546.0, 340.0, 196.0)],
		[Rect2(24.0, 546.0, 340.0, 196.0), Rect2(768.7, 52.7, 340.0, 196.0), Rect2(1513.3, 546.0, 340.0, 196.0)]],
}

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
var cards_shot := ""


func _initialize() -> void:
	_run.call_deferred()
	create_timer(920.0).timeout.connect(func() -> void:  # game time: 230 s at speed 4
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
	check(await until(func() -> bool: return net.is_connected_to_server(), 25.0), "connected to the fake server")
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
	_test_plan()
	for n in _counts():
		await _test_places(n)
	for n in _counts():
		if n in [4, 7, 15]:
			await _test_jack(n)
			await _test_queen(n)
			await _test_pad(n)
	if _counts().has(3):
		await _test_shrinks()
	print("[seats] %d checks, %d failed" % [checks, failures])
	quit(1 if failures > 0 else 0)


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


# --- places ----------------------------------------------------------------------------

## The numbers alone, for every count and more sizes than one run can show.
func _test_plan() -> void:
	for size: Vector2 in [Vector2(1920, 1080), Vector2(1920, 1200), Vector2(1877, 1408), Vector2(2560, 1080), Vector2(1280, 800)]:
		for n in range(4, MAX_OPPONENTS + 1):
			var plan := SeatLayout.around(n, size, size.y / 2.0 - (174.0 if size.y < 900.0 else 240.0))
			_check_plan("around(%d, %s)" % [n, size], n, plan, Rect2(Vector2.ZERO, size))
			var sides: Array = plan.map(func(s: Dictionary) -> String: return s.side)
			var ordered := sides.duplicate()
			ordered.sort_custom(func(a: String, b: String) -> bool: return ["left", "top", "right"].find(a) < ["left", "top", "right"].find(b))
			check(sides == ordered, "%d: left, then top, then right: %s" % [n, sides])
			for i in n - 1:
				var a: Vector2 = plan[i].position
				var b: Vector2 = plan[i + 1].position
				if sides[i] == sides[i + 1]:
					check(b.y < a.y if sides[i] == "left" else (b.x > a.x if sides[i] == "top" else b.y > a.y), "%d: seat %d follows %d around the table" % [n, i + 1, i])
			if size.x >= 1800.0:
				check(plan[0].scale >= 0.78, "%d at %s: scale %.2f can still be read" % [n, size, plan[0].scale])
	for width in [1050.0, 1260.0, 1390.0]:
		for n in range(4, MAX_OPPONENTS + 1):
			var area := Rect2(152.0, 8.0, width, SeatLayout.phone_height(81.0))
			_check_plan("phone(%d, %.0f)" % [n, width], n, SeatLayout.phone(n, area, 81.0), area.grow(0.01))


func _check_plan(label: String, n: int, plan: Array, area: Rect2) -> void:
	check(plan.size() == n, "%s: %d places" % [label, plan.size()])
	for i in plan.size():
		var a := Rect2(plan[i].position, plan[i].size * plan[i].scale)
		check(area.encloses(a), "%s: place %d %s is on the table" % [label, i, a])
		check(plan[i].scale <= 1.0 and plan[i].scale == plan[0].scale, "%s: one scale, at most 1" % label)
		for j in range(i + 1, plan.size()):
			check(not a.intersects(Rect2(plan[j].position, plan[j].size * plan[j].scale)), "%s: %d and %d apart" % [label, i, j])


func _test_places(n: int) -> void:
	var people := n + 1
	var drawn := {"id": "d1", "suit": "Clubs", "rank": 5, "points": 5}
	await show(_game(people, 4, "draw", "p2" if n > 1 else "p1"), people)
	_check_places("%d, plain" % n)
	_check_baseline(n)
	await _shot("%02d_plain" % n)
	# Who called, who is away, the longest side panel, 12 cards each, Discard shown.
	await show(_called(_game(people, 12, "decide", "p0", {"drawn_card": drawn}), 1), people, true)
	_check_places("%d, last round, 12 cards" % n)
	if n > 3:
		check(_seats()["p1"].get("_lock_chip").is_visible_in_tree(), "%d: the caller is marked" % n)
		check((_seats()["p1"].get("_lock_chip").get_node("Text") as Label).text == "QUEENS", "with QUEENS")
	await _shot("%02d_last_round" % n)
	# Every rival in turn has the widest set of chips.
	for turn in range(1, mini(people, 4)):
		await show(_called(_game(people, 6, "draw", "p%d" % turn), people - 1, false), people, true)
		_check_places("%d, turn of %d" % [n, turn])
		var seat: Control = _seats()["p%d" % turn]
		if gs.player_info("p%d" % turn).connected:
			check(seat.get("_timer_chip").is_visible_in_tree(), "%d: the turn of %d shows its time" % [n, turn])
	await show(_game(people, 0, "decide", "p0", {"drawn_card": drawn}), people, true)
	_check_places("%d, no cards" % n)
	await show(_game(people, 6, "queen_pick", "p0", {"queen_cards": [drawn, {"id": "d2", "suit": "Hearts", "rank": 8, "points": 8}]}), people)
	_check_places("%d, queen_pick" % n)
	var choosing := _game(people, 6, "")
	choosing["phase"] = "selecting"
	for h in choosing["hands"]:
		h["selection_done"] = h["player_id"] == "p2"
	await show(choosing, people, true)
	_check_places("%d, first cards" % n)
	await _shot("%02d_selecting" % n)


func _check_baseline(n: int) -> void:
	var key := "%dx%d" % [main.size.x, main.size.y]
	if n > 3 or not BASELINE.has(key):
		return
	for i in n:
		var r: Rect2 = _seats()["p%d" % (i + 1)].get_global_rect()
		var want: Rect2 = BASELINE[key][n - 1][i]
		check(r.position.distance_to(want.position) < 1.0 and r.size.distance_to(want.size) < 1.0, "%d opponents: plaque %d is at %s, always was at %s" % [n, i + 1, r, want])


## A line of text as wide as its text, not as its label.
func _text_box(l: Label) -> Rect2:
	var w := l.get_theme_font("font").get_string_size(l.text, HORIZONTAL_ALIGNMENT_LEFT, -1, l.get_theme_font_size("font_size")).x
	var r := _box(l)
	return Rect2(r.get_center().x - w / 2.0, r.position.y, w, r.size.y)


func _check_places(label: String) -> void:
	var screen := Rect2(Vector2.ZERO, main.size)
	var parts := {}
	for part in ["_me_plaque", "_queens_btn", "_snap_btn", "_leave_btn", "_emote_btn", "_discard_btn", "_resume_btn", "_deck", "_slot", "_pile", "_choice", "_left_panel"]:
		var c: Control = table.get(part)
		if c.is_visible_in_tree():
			parts[part] = _box(c).grow(-1.0)
	parts["status"] = _text_box(table.get("_status")).grow(-1.0)
	parts["action"] = _text_box(table.get("_action")).grow(-1.0)
	for card in table.get("_hand").cards():
		parts["my " + card.card_id] = _box(card).grow(-3.0)
	var seats := {}
	for id in _seats():
		seats[id] = _box(_seats()[id]).grow(-1.0)
	for id in seats:
		check(screen.encloses(seats[id]), "%s: plaque %s %s leaves the screen" % [label, id, seats[id]])
		for part in parts:
			check(not seats[id].intersects(parts[part]), "%s: plaque %s %s lies on %s %s" % [label, id, seats[id], part, parts[part]])
		for other in seats:
			check(id >= other or not seats[id].intersects(seats[other]), "%s: plaque %s %s lies on %s %s" % [label, id, seats[id], other, seats[other]])
		_check_readable(label, _seats()[id], seats[id])


func _check_readable(label: String, seat: Control, box: Rect2) -> void:
	var id: String = seat.player_id
	var scale := seat.get_global_transform().get_scale().x
	var name_label: Label = seat.get("_name_label")
	check(name_label.is_visible_in_tree() and _box(name_label).size.x >= 45.0, "%s: the name of %s has %.0f px" % [label, id, _box(name_label).size.x])
	check(seat.get("_count_chip").is_visible_in_tree(), "%s: the card count of %s is shown" % [label, id])
	check((seat.get("_count_chip").get_node("Text") as Label).text == str(seat.hand_view.count()), "%s: and right" % label)
	var texts: Array = [name_label]
	for chip in ["_turn_chip", "_count_chip", "_dc_chip", "_tag_chip", "_lock_chip", "_timer_chip"]:
		if (seat.get(chip) as Control).is_visible_in_tree():
			texts.append(seat.get(chip))
	if (seat.get("_status_label") as Control).is_visible_in_tree():
		texts.append(seat.get("_status_label"))
	for i in texts.size():
		check(box.grow(1.0).encloses(_box(texts[i]).grow(-2.0)), "%s: %s of %s %s leaves its plaque %s" % [label, texts[i], id, _box(texts[i]), box])
		for j in range(i + 1, texts.size()):
			check(not _box(texts[i]).grow(-2.0).intersects(_box(texts[j]).grow(-2.0)), "%s: chips %d and %d of %s overlap" % [label, i, j, id])
	if main.size.x >= 1800.0:
		check(22.0 * scale >= 17.0, "%s: the small text of %s is %.1f px" % [label, id, 22.0 * scale])
	if Device.is_phone():
		check(is_equal_approx(scale, 1.0), "%s: phones do not scale text" % label)
		check(box.size.y + 2.0 >= Device.min_target() - 0.5, "%s: plaque %s is as high as a finger" % [label, id])
	if seat.hand_view.visible:
		for card in seat.hand_view.cards():
			check(box.grow(3.0).encloses(Rect2(card.get_global_transform().get_origin(), Vector2.ZERO)), "%s: %s starts in the plaque of %s" % [label, card.card_id, id])
			check(box.grow(5.0).encloses(seat.hand_view.get_global_transform() * Rect2(card.home_position, card.size)), "%s: %s sticks out of the plaque of %s" % [label, card.card_id, id])


## The game goes on with fewer players: the plaques of a small table come back.
func _test_shrinks() -> void:
	await show(_game(8, 4, "draw", "p1"), 8)
	await show(_game(4, 4, "draw", "p1"), 4)
	_check_places("8 to 4 players")
	_check_baseline(3)


# --- choosing a card ---------------------------------------------------------------------

func _sent(type: String) -> Array:
	return received.filter(func(m: Dictionary) -> bool: return m.type == type)


## A press on the screen where this device presses, through the real input path.
func _press(at: Vector2) -> void:
	var p := root.get_final_transform() * at
	if not Device.is_touch():
		var move := InputEventMouseMotion.new()
		move.position = p
		move.global_position = p
		move.relative = Vector2(5, 0)
		Input.parse_input_event(move)
	for down in [true, false]:
		if Device.is_touch():
			var t := InputEventScreenTouch.new()
			t.position = p
			t.pressed = down
			Input.parse_input_event(t)
		else:
			var b := InputEventMouseButton.new()
			b.button_index = MOUSE_BUTTON_LEFT
			b.pressed = down
			b.position = p
			b.global_position = p
			Input.parse_input_event(b)
		Input.flush_buffered_events()
		await process_frame
	await process_frame


## The middle of the part of a card that no other card covers.
func _free_spot(hand: Control, index: int) -> Vector2:
	var cards: Array = hand.cards()
	var card: Control = cards[index]
	var strip: float = card.size.x
	if index + 1 < cards.size():
		strip = minf(strip, cards[index + 1].home_position.x - card.home_position.x)
	return card.get_global_transform() * Vector2(strip / 2.0, card.size.y / 2.0)


func _settled(hand: Control) -> void:
	await until(func() -> bool:
		return hand.cards().all(func(c: Control) -> bool: return c.position.distance_to(c.home_position) < 2.0), 3.0)


## Chooses a rival's card as a player would: on the plaque, or in the zoom.
func _choose(id: String, index: int) -> void:
	var touch: Control = table.get("_touch")
	var seat: Control = _seats()[id]
	await _settled(seat.hand_view)
	if touch.get("_hits")[id].visible:
		await _press(_box(seat).get_center())
		check(touch.is_zoomed() and touch.get("_zoom_seat") == seat, "a press on the plaque of %s opens their cards" % id)
		if not touch.is_zoomed():
			return
		var hand: Control = touch.get("_zoom_hand")
		await wait(0.3)
		await _settled(hand)
		if cards_shot != id:
			cards_shot = id
			await _shot("zoom_%d" % hand.count())
		check(Rect2(Vector2.ZERO, main.size).grow(4.0).encloses(_box(hand)), "the zoom fits: %s" % _box(hand))
		await _press(_free_spot(hand, index))
	else:
		check(not Device.is_touch(), "fingers get the zoom")
		await _press(_free_spot(seat.hand_view, index))


func _test_jack(n: int) -> void:
	for cards in [4, 6, 12]:
		var rivals: Array = range(1, n + 1) if cards == 6 else [1, n / 2 + 1, n]
		for r in rivals:
			var id := "p%d" % r
			received.clear()
			table.call("_clear_pending")
			table.call("_clear_picks")
			await show(_game(n + 1, cards, "jack_swap"), n + 1)
			await _settled(table.get("_hand"))
			await _press(_free_spot(table.get("_hand"), 1))
			check(table.get("_jack_pick") == "c0_1", "%d, %d cards: a press picks my card (%s)" % [n, cards, table.get("_jack_pick")])
			await process_frame
			if r == rivals[0]:
				await wait(0.3)
				_check_places("%d, Jack, %d cards" % [n, cards])
				await _shot("%02d_jack_%d" % [n, cards])
			var index: int = [0, cards - 1, cards / 2][r % 3]
			await _choose(id, index)
			check(await until(func() -> bool: return _sent("jack_swap").size() == 1, 2.0), "%d, %d cards: the swap with %s is sent" % [n, cards, id])
			if _sent("jack_swap").size() == 1:
				var m: Dictionary = _sent("jack_swap")[0]
				check([m.get("target_player_id"), m.get("target_card_id")] == [id, "c%d_%d" % [r, index]], "%d, %d cards: with the card pressed, c%d_%d: %s" % [n, cards, r, index, m])
	table.call("_clear_pending")


func _test_queen(n: int) -> void:
	received.clear()
	await show(_game(n + 1, 12, "queen_swap"), n + 1)
	await _choose("p2", 3)
	check([table.get("_queen_player"), table.get("_queen_card")] == ["p2", "c2_3"], "%d: the first card of a Queen swap: %s" % [n, table.get("_queen_card")])
	check(not table.get("_touch").is_zoomed(), "%d: the zoom closes for the next rival" % n)
	await wait(0.3)
	await _shot("%02d_queen_second" % n)
	await _press(_box(_seats()["p2"]).get_center())
	check(table.get("_queen_player") == "", "%d: a press on that plaque takes it back" % n)
	await _choose("p2", 5)
	await _choose("p%d" % n, 11)
	check(await until(func() -> bool: return _sent("queen_swap").size() == 1, 2.0), "%d: the Queen swap is sent" % n)
	if _sent("queen_swap").size() == 1:
		var m: Dictionary = _sent("queen_swap")[0]
		check([m.target_card_id, m.second_card_id] == ["c2_5", "c%d_11" % n], "%d: with both cards: %s" % [n, m])
	table.call("_clear_pending")


func _pad(button: JoyButton) -> void:
	for down in [true, false]:
		var ev := InputEventJoypadButton.new()
		ev.button_index = button
		ev.pressed = down
		Input.parse_input_event(ev)
		Input.flush_buffered_events()
		await process_frame
	await process_frame


## Walks from `start` with the four directions; the steps to the control, [] = never.
func _way_to(start: Control, goal: Control) -> Array:
	var ways := {start: []}
	var queue := [start]
	while not queue.is_empty():
		var at: Control = queue.pop_front()
		if at == goal:
			return ways[at] + [JOY_BUTTON_INVALID]
		for step in [[SIDE_LEFT, JOY_BUTTON_DPAD_LEFT], [SIDE_RIGHT, JOY_BUTTON_DPAD_RIGHT], [SIDE_TOP, JOY_BUTTON_DPAD_UP], [SIDE_BOTTOM, JOY_BUTTON_DPAD_DOWN]]:
			var next := at.find_valid_focus_neighbor(step[0])
			if next != null and not ways.has(next):
				ways[next] = ways[at] + [step[1]]
				queue.append(next)
	return []


## A Jack with a controller only: my card, any rival, any of their cards.
func _test_pad(n: int) -> void:
	for r in [1, n / 2 + 1, n]:
		var id := "p%d" % r
		received.clear()
		table.call("_clear_pending")
		table.call("_clear_picks")
		await _pad(JOY_BUTTON_LEFT_STICK)  # any pad event: the cursor appears
		check(InputDevice.kind == InputDevice.Kind.PAD, "the pad is in use")
		await show(_game(n + 1, 12, "jack_swap"), n + 1)
		await _settled(table.get("_hand"))
		await wait(0.2)
		if not table.get("_hand").is_ancestor_of(root.gui_get_focus_owner()):
			table.get("_hand").cards()[0].grab_focus()
		await _pad(JOY_BUTTON_A)
		check(not table.get("_jack_pick").is_empty(), "%d, pad: A picks my card" % n)
		await wait(0.3)
		var start := root.gui_get_focus_owner()
		check(start != null and start.is_visible_in_tree(), "%d, pad: the cursor is on something" % n)
		if start == null:
			return
		var seat: Control = _seats()[id]
		var goal: Control = seat.hand_view.cards()[7] if seat.hand_view.visible else table.get("_touch").get("_hits")[id]
		for other in _seats().values():
			var c: Control = other.hand_view.cards()[7] if other.hand_view.visible else table.get("_touch").get("_hits")[other.player_id]
			check(not _way_to(start, c).is_empty(), "%d, pad: %s can be reached" % [n, other.player_id])
		await _walk(_way_to(start, goal))
		check(root.gui_get_focus_owner() == goal, "%d, pad: the cursor walks to %s" % [n, id])
		await _pad(JOY_BUTTON_A)
		if not seat.hand_view.visible:
			var touch: Control = table.get("_touch")
			check(touch.is_zoomed(), "%d, pad: A opens the cards of %s" % [n, id])
			if not touch.is_zoomed():
				continue
			await wait(0.2)
			await _pad(JOY_BUTTON_B)
			check(not touch.is_zoomed() and not table.get("_jack_pick").is_empty(), "%d, pad: B goes back and keeps my pick" % n)
			check(root.gui_get_focus_owner() == goal, "%d, pad: and the cursor is on the same tile" % n)
			await _pad(JOY_BUTTON_A)
			await wait(0.2)
			var cards: Array = touch.get("_zoom_hand").cards()
			check(cards.has(root.gui_get_focus_owner()), "%d, pad: the cursor is in the zoom" % n)
			await _pad(JOY_BUTTON_DPAD_UP)
			await _walk(_way_to(root.gui_get_focus_owner(), cards[7]))
			if r == 1:
				await _shot("%02d_pad_zoom" % n)
			await _pad(JOY_BUTTON_A)
		check(await until(func() -> bool: return _sent("jack_swap").size() == 1, 2.0), "%d, pad: the swap with %s is sent" % [n, id])
		if _sent("jack_swap").size() == 1:
			check(_sent("jack_swap")[0].get("target_card_id") == "c%d_7" % r, "%d, pad: with that card: %s" % [n, _sent("jack_swap")[0]])
	table.call("_clear_pending")
	InputDevice.kind = InputDevice.Kind.MOUSE


func _walk(way: Array) -> void:
	for b in way:
		if b != JOY_BUTTON_INVALID:
			await _pad(b)
