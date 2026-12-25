extends SceneTree
## Custom games in the menu and the lobby, fed by a small server in this process:
## presets, the card-count rule, up to 16 players, and a server without them.
##   Godot --headless --path queens-gameplay -s res://tests/custom_test.gd -- \
##       --profile=custom --name=Alice --server=ws://127.0.0.1:18564 --port=18564 --size=1920x1080
## With --shots=1 in a window it saves pictures (QUEENS_SHOT_DIR). With
## QUEENS_DEVICE=phone (see touch_sizes.sh) it checks the phone layout.

const Protocol = preload("res://scripts/protocol.gd")
const RoomPresets = preload("res://scripts/room_presets.gd")
const Device = preload("res://scripts/device.gd")
const AppConfig = preload("res://scripts/app_config.gd")
const OLD_FEATURES := ["bots", "kick", "quick_play", "snap", "emotes", "room_options"]
const DEFAULTS := {"turn_seconds": 30, "fill_with_bots": false, "bot_level": "medium", "snap": true, "hand_size": 4,
	"failed_call_penalty": 5, "no_queens_first_lap": true, "lock_caller_hand": true,
	"caller_lowest_scores_zero": false, "queen_mode": "classic", "target_score": 0}

var failures := 0
var checks := 0
var main: Control
var gs: Node
var net: Node
var shots := false
var tcp := TCPServer.new()
var peers: Array[WebSocketPeer] = []
var greeted: Array[WebSocketPeer] = []
var custom_server := true
var hold := false                # keep set_options unanswered
var received: Array = []         # create_room and set_options
var version := 0


func _initialize() -> void:
	_run.call_deferred()
	create_timer(50.0).timeout.connect(func() -> void:
		printerr("[custom] FAIL: did not finish")
		quit(1))


func check(ok: bool, what: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		printerr("[custom] FAIL: " + what)


func eq(got: Variant, want: Variant, what: String) -> void:
	check(got == want, "%s: got %s, want %s" % [what, got, want])


func wait(seconds: float) -> void:
	await create_timer(seconds).timeout


func until(cond: Callable, seconds := 5.0) -> bool:
	var end := Time.get_ticks_msec() + int(seconds * 1000.0)
	while Time.get_ticks_msec() < end:
		if cond.call():
			return true
		await process_frame
	return false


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
				"features": OLD_FEATURES + (["custom_games"] if custom_server else [])})
		while ws.get_available_packet_count() > 0:
			var msg: Dictionary = JSON.parse_string(ws.get_packet().get_string_from_utf8())
			var rid: String = msg.get("request_id", "")
			match msg.type:
				"ping":
					_reply({"type": "pong", "request_id": rid})
				"list_rooms":
					_reply({"type": "room_list", "request_id": rid, "rooms": []})
				"create_room":
					received.append(msg)
				"set_options":
					received.append(msg)
					if not hold:
						_answer_options(msg)
	return false


func _reply(msg: Dictionary) -> void:
	for ws in peers:
		if ws.get_ready_state() == WebSocketPeer.STATE_OPEN:
			ws.send_text(JSON.stringify(msg))


## The server's rule: raise decks unless they were named, refuse too few cards.
func _answer_options(msg: Dictionary) -> void:
	var o: Dictionary = gs.room.options.duplicate(true)
	o.merge(msg.room_options, true)
	var seats := Protocol.room_max_players(gs.room)
	var out := Protocol.options_excluded(o)
	var hand := Protocol.options_hand_size(o)
	if o.has("decks") and not msg.room_options.has("decks"):
		while o.decks < 3 and Protocol.max_players_for(int(o.decks), out, hand) < seats:
			o.decks += 1
	if o.has("decks") and Protocol.max_players_for(int(o.decks), out, hand) < seats:
		_reply({"type": "error", "request_id": msg.request_id, "code": "not_enough_cards", "message": "no"})
		return
	_room(gs.players().size(), seats, o, "", gs.room.host_id)


## Puts us (p0) in a lobby. The state goes over the wire, so numbers are floats.
func _room(n: int, seats: int, options: Dictionary, rid := "", host := "p0") -> void:
	version += 1
	var names := ["Alice", "Maximiliana Longname", "Bob", "Cleo"]
	var players: Array = []
	for i in n:
		players.append({"id": "p%d" % i, "name": names[i] if i < 4 else "Player number %d" % i, "seat": i,
			"ready": i % 3 == 1, "connected": i != 6, "is_host": "p%d" % i == host, "is_bot": i % 4 == 3, "bot_level": "medium"})
	var msg := {"type": "state", "version": version, "player_id": "p0", "game": null, "room": {
		"code": "ABC123", "name": "Friday night", "host_id": host, "max_players": seats, "public": true,
		"phase": "lobby", "games_played": 0, "players": players, "options": options}}
	if not rid.is_empty():
		msg["request_id"] = rid
	_reply(msg)


func _enter(n: int, seats: int, options: Dictionary, host := "p0") -> Control:
	if not gs.in_room():
		_reply({"type": "joined", "room_code": "ABC123", "player_id": "p0", "session_token": "tok"})
	_room(n, seats, options, "", host)
	var want := version
	await until(func() -> bool: return gs.version == want and main.get("_current_name") == "lobby")
	await wait(0.2)
	return main.get("_current")


func _custom(extra := {}) -> Dictionary:
	var o := DEFAULTS.duplicate(true)
	o.merge({"decks": 1, "excluded_ranks": []})
	o.merge(extra, true)
	return o


func _last(type: String) -> Dictionary:
	for i in range(received.size() - 1, -1, -1):
		if received[i].type == type:
			return received[i]
	return {}


# --- the checks -----------------------------------------------------------------------------

func _run() -> void:
	shots = AppConfig.cmdline_value("shots") == "1"
	var size := AppConfig.cmdline_value("size").split("x", false)
	if size.size() == 2:
		root.content_scale_size = Vector2i(int(size[0]), int(size[1]))
	_test_cards()
	_test_presets()
	gs = root.get_node("GameState")
	net = root.get_node("Network")
	net.clear_session()
	check(tcp.listen(int(AppConfig.cmdline_value("port")), "127.0.0.1") == OK, "fake server listens")
	main = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	check(await until(func() -> bool: return net.is_connected_to_server()), "connects")
	await wait(0.8)
	print("[custom] window %s, logical %s" % [root.size, main.size])
	await _test_menu()
	await _test_lobby_host()
	await _test_lobby_guest()
	await _test_sizes()
	await _test_old_server()
	print("[custom] %d checks, %d failed" % [checks, failures])
	net.clear_session()
	quit(1 if failures > 0 else 0)


func _test_cards() -> void:
	var numbers := range(1, 10)
	eq(Protocol.card_count(1, []), 52, "one deck")
	eq(Protocol.card_count(3, numbers), 48, "3 decks without 1-9")
	eq(Protocol.cards_needed(16, 4), 81, "16 players with 4 cards")
	eq(Protocol.cards_needed(16, 6), 113, "16 players with 6 cards")
	eq(Protocol.max_players_for(3, numbers, 4), 9, "no numbers seats 9")
	eq(Protocol.max_players_for(3, numbers, 6), 6, "or 6 with 6 cards")
	eq(Protocol.max_players_for(3, [], 4), 16, "never more than 16")
	eq(Protocol.max_players_for(1, range(1, 14), 4), 0, "no cards, no players")
	# The table in the server's WithRoomyDecks: players * (hand + 4) cards must be left over.
	eq([4, 6, 7, 12, 13, 16].map(func(n: int) -> int: return Protocol.default_decks(n, 4, [])), [1, 1, 2, 2, 3, 3], "decks of a new room")
	eq(Protocol.rank_list([13.0, 1.0, 7.0, 7.0, 0.0, "x"]), [1, 7, 13], "ranks from JSON")
	eq(typeof(Protocol.rank_list([7.0])[0]), TYPE_INT, "ranks go back as whole numbers")
	eq(Protocol.option_text({"ranks": true}, [11.0, 1.0, 10.0]), "A, 10, J", "ranks to read")
	eq(Protocol.room_max_players({}), 4, "a server that does not say means 4")
	check(not Protocol.create_room("A", "B", true, 4).has("room_options"), "no options, no field")
	eq(Protocol.create_room("A", "B", true, 4, {"decks": 2}).room_options, {"decks": 2}, "options are sent")


func _test_presets() -> void:
	var offered := {}
	for spec in Protocol.ROOM_OPTIONS:
		if spec.has("values"):
			offered[spec.key] = spec.values
	for p in RoomPresets.PRESETS:
		var seats_of := RoomPresets.seats(p)
		for n in range(2, seats_of + 1):
			var o := RoomPresets.full_options(p, n)
			check(Protocol.max_players_for(o.decks, o.excluded_ranks, o.hand_size) >= n, "%s fits %d players" % [p.id, n])
			var json: Dictionary = JSON.parse_string(JSON.stringify(o))
			eq(RoomPresets.matching(json, n).get("id"), p.id, "%s recognised for %d players" % [p.id, n])
			for key in offered:
				if o.has(key):
					check((offered[key] as Array).has(o[key]), "%s: the lobby offers %s = %s" % [p.id, key, o[key]])
		check(not RoomPresets.fits(p, seats_of + 1) or seats_of == 16, "%s stops at %d" % [p.id, seats_of])
	eq(RoomPresets.PRESETS.map(RoomPresets.seats), [16, 16, 16, 16, 9, 16], "seats per preset")
	eq(RoomPresets.create_options(RoomPresets.by_id("classic")), {}, "Classic sends nothing")
	eq(RoomPresets.matching(_custom({"turn_seconds": 45.0}), 4), {}, "other values are Custom")
	eq(RoomPresets.matching(_custom({"decks": 2}), 4), {}, "other decks are Custom")
	eq(RoomPresets.matching(_custom({"fill_with_bots": true, "target_score": 100}), 4).get("id"), "classic", "bots and match length do not count")


func _test_menu() -> void:
	var menu: Control = main.get("_current")
	var players: OptionButton = menu.get("_max_players")
	var create: Button = menu.get("_create_btn")
	eq([players.item_count, players.get_selected_id()], [15, 4], "2-16 players, 4 to start with")
	eq(players.get_item_text(14), "16", "the last is 16")
	check((menu.get("_tagline") as Label).text.contains("2–16"), "the tagline says so")
	check((menu.get("_mode_row") as Control).visible and not (menu.get("_preset_list") as Control).visible, "Classic first")
	_inside(menu, "menu")
	_shot("menu_classic")
	create.pressed.emit()
	check(await until(func() -> bool: return not _last("create_room").is_empty()), "room asked for")
	check(not _last("create_room").has("room_options") and int(_last("create_room").max_players) == 4, "Classic sends no options")
	menu.call("_set_busy", false)
	received.clear()

	(menu.get("_custom_btn") as Button).button_pressed = true
	(menu.get("_custom_btn") as Button).pressed.emit()
	await wait(0.2)
	var list: OptionButton = menu.get("_preset_list")
	check(list.visible and list.item_count == RoomPresets.PRESETS.size() - 1, "Custom shows the presets")
	var numbers := -1
	for i in list.item_count:
		if list.get_item_metadata(i) == "no_numbers":
			numbers = i
	list.select(numbers)
	list.item_selected.emit(numbers)
	check(not create.disabled, "No numbers for 4 players")
	await wait(0.2)
	_inside(menu, "menu, custom")
	for c: Control in [create, list]:
		check(_safe().encloses(c.get_global_rect()) and (c.get_global_rect().end.y <= (menu.get("_play_panel") as Control).get_global_rect().end.y), "Custom: %s is in sight" % c.name)
	_shot("menu_custom")
	players.select(players.get_item_index(10))
	players.item_selected.emit(8)
	check(create.disabled and list.is_item_disabled(numbers), "No numbers for 10 is refused here")
	check((menu.get("_preset_note") as Label).text.contains("9 players"), "with the reason: %s" % (menu.get("_preset_note") as Label).text)
	check(list.get_item_text(numbers).contains("up to 9"), "also in the list")
	await wait(0.2)
	_inside(menu, "menu, too many players")
	_shot("menu_too_many")
	players.select(players.get_item_index(9))
	players.item_selected.emit(7)
	check(not create.disabled, "9 is fine")
	create.pressed.emit()
	check(await until(func() -> bool: return not _last("create_room").is_empty()), "custom room asked for")
	eq(Protocol.rank_list(_last("create_room").room_options.excluded_ranks), range(1, 10), "without 1-9")
	eq((_last("create_room").room_options as Dictionary).keys(), ["excluded_ranks"], "and nothing else")
	menu.call("_set_busy", false)
	received.clear()


func _test_lobby_host() -> void:
	var lobby := await _enter(4, 16, _custom({"decks": 3}))
	var c: Dictionary = lobby.get("_option_controls")
	var preset: OptionButton = c.preset
	eq(preset.text, "Classic · Normal", "a new room for 16 is Classic")
	eq((c.decks as OptionButton).get_selected_id(), 2, "3 decks")
	check((c.decks as OptionButton).is_item_disabled(0) and not (c.decks as OptionButton).is_item_disabled(1), "one deck is too few for 16, two are enough")
	check(preset.is_item_disabled(4) and preset.get_item_text(4).contains("up to 9"), "No numbers is off for 16: %s" % preset.get_item_text(4))
	check(preset.is_item_disabled(preset.item_count - 1), "Custom is a name, not a choice")

	# c is filled again when the Queen rule appears, so read the control from it.
	# Chaos, then Classic: nothing of Chaos stays.
	c.preset.item_selected.emit(5)
	check(await until(func() -> bool: return c.preset.text.begins_with("Chaos")), "Chaos is on: %s" % c.preset.text)
	eq([gs.room.options.queen_mode, int(gs.room.options.hand_size), int(gs.room.options.decks)], ["double_swap", 6, 3], "its rules")
	c.preset.item_selected.emit(0)
	check(await until(func() -> bool: return c.preset.text.begins_with("Classic")), "back to Classic: %s" % c.preset.text)
	eq([gs.room.options.queen_mode, int(gs.room.options.hand_size)], ["classic", 4], "with its rules")

	# Two ranks pressed before the first answer: both are out.
	var ranks: Dictionary = lobby.get("_rank_buttons")
	eq(ranks.size(), 13, "13 ranks")
	hold = true
	received.clear()
	(ranks[7] as Button).button_pressed = false
	(ranks[2] as Button).button_pressed = false
	check(await until(func() -> bool: return received.size() == 2), "two requests")
	_answer_options(received[0])
	await wait(0.2)
	check(not (ranks[2] as Button).button_pressed and not (ranks[7] as Button).button_pressed, "the first answer does not undo the second press")
	_answer_options(received[1])
	hold = false
	check(await until(func() -> bool: return Protocol.options_excluded(gs.room.options) == [2, 7]), "2 and 7 are out")
	await process_frame
	eq(c.preset.text, "Custom", "that is a game of its own")
	check((lobby.get("_cards_note") as Label).text.begins_with("132 cards"), "132 cards: %s" % (lobby.get("_cards_note") as Label).text)

	# 81 cards are needed: 7 ranks in 3 decks (84). Taking out one more is off.
	net.send(Protocol.set_options({"excluded_ranks": [1, 2, 3, 4, 5, 6]}))
	check(await until(func() -> bool: return Protocol.options_excluded(gs.room.options).size() == 6), "6 ranks out")
	await process_frame
	check((ranks[13] as Button).disabled and not (ranks[1] as Button).disabled, "no more out, but back in")
	check((lobby.get("_cards_note") as Label).text.contains("Greyed-out"), "and it says why")
	check((c.hand_size as OptionButton).is_item_disabled(1), "6 cards are off too")

	# A refused change shows what the room has.
	(c.decks as OptionButton).select(0)
	(c.decks as OptionButton).item_selected.emit(0)
	check(await until(func() -> bool: return (lobby.get("_status") as Label).text == Protocol.ERROR_TEXT.not_enough_cards), "refused with a reason")
	eq((c.decks as OptionButton).selected, 2, "still 3 decks")
	if Device.is_phone():
		(lobby.find_child("OptionsBtn", true, false) as Button).pressed.emit()
		await wait(0.3)
		var sheet: Control = lobby.get_node("TouchSheet")
		var panel := sheet.find_children("*", "PanelContainer", true, false)[0] as Control
		check(_safe().encloses(panel.get_global_rect()), "the options sheet %s fits in %s" % [panel.get_global_rect(), _safe()])
		_shot("lobby_options_top")
		(lobby.find_child("OptionsScroll", true, false) as ScrollContainer).scroll_vertical = 10000
		await wait(0.2)
		_shot("lobby_options_ranks")
		sheet.call("close")


func _test_lobby_guest() -> void:
	var o := _custom({"excluded_ranks": [1, 2, 3, 4, 5, 6, 7, 8, 9], "decks": 3})
	var lobby := await _enter(4, 4, o, "p2")
	var c: Dictionary = lobby.get("_option_controls")
	check(c.values().all(func(x: Control) -> bool: return x is Label), "a guest only reads")
	eq((c.preset as Label).text, "Game: No numbers · Hard", "the game")
	eq((c.excluded_ranks as Label).text, "Cards left out: A, 2, 3, 4, 5, 6, 7, 8, 9", "the ranks")
	_shot("lobby_guest_4")
	lobby = await _enter(4, 4, _custom(), "p2")
	check(not (lobby.get("_option_controls") as Dictionary).has("excluded_ranks"), "nothing left out: not mentioned")


## 1 to 16 players: everything on the screen, no two plaques on each other.
func _test_sizes() -> void:
	for n in [4, 5, 8, 11, 16, 3]:
		var lobby := await _enter(n, 16, _custom({"decks": 3, "excluded_ranks": [7]}))
		await wait(1.2)
		_inside(lobby, "lobby with %d" % n)
		var plaques := lobby.get_node("Body/Column/PlaquesBox/Plaques").get_children()
		eq(plaques.size(), n, "plaques")
		for i in plaques.size():
			for j in range(i + 1, plaques.size()):
				check(not (plaques[i] as Control).get_rect().intersects((plaques[j] as Control).get_rect()), "%d players: plaques %d and %d overlap" % [n, i, j])
		check((plaques[0] as Control).size.x >= Device.pt(60.0) if Device.is_touch() else (plaques[0] as Control).size.x >= 200.0, "%d players: plaques are %d wide" % [n, (plaques[0] as Control).size.x])
		if n in [4, 8, 16]:
			_shot("lobby_%d" % n)


## The same menu and lobby as before custom games.
func _test_old_server() -> void:
	custom_server = false
	gs.leave_room()
	_reply({"type": "left", "reason": "left"})
	check(await until(func() -> bool: return main.get("_current_name") == "menu"), "back in the menu")
	await wait(0.3)
	var menu: Control = main.get("_current")
	var players: OptionButton = menu.get("_max_players")
	(menu.get("_custom_btn") as Button).button_pressed = true
	players.select(players.get_item_index(16))
	menu.call("_refresh_status")
	check((menu.get("_preset_list") as Control).visible, "custom before the server changes")
	for ws in peers:
		ws.close()
	check(await until(func() -> bool: return not net.is_connected_to_server()), "line drops")
	net.retry_now()
	check(await until(func() -> bool: return net.is_connected_to_server()), "an old server answers")
	await process_frame
	eq([players.item_count, players.get_selected_id()], [3, 4], "2-4 players")
	check((menu.get("_tagline") as Label).text.contains("2–4"), "the tagline says 4")
	for part in ["_mode_row", "_preset_list", "_preset_note"]:
		check(not (menu.get(part) as Control).visible, "no %s" % part)
	received.clear()
	(menu.get("_create_btn") as Button).pressed.emit()
	check(await until(func() -> bool: return not _last("create_room").is_empty()), "room asked for")
	check(not _last("create_room").has("room_options"), "without options")
	var lobby := await _enter(4, 4, DEFAULTS)
	var c: Dictionary = lobby.get("_option_controls")
	eq(c.keys(), ["turn_seconds", "fill_with_bots", "bot_level", "snap", "hand_size", "failed_call_penalty", "no_queens_first_lap"], "the options of before")
	check(not (c.hand_size as OptionButton).is_item_disabled(1), "all of them on")
	_shot("old_lobby")


func _safe() -> Rect2:
	var inset := Device.safe_insets()
	return Rect2(inset.left, inset.top, main.size.x - inset.left - inset.right, main.size.y - inset.top - inset.bottom).grow(2.0)


func _inside(screen: Control, label: String) -> void:
	for c: Control in screen.find_children("*", "Control", true, false):
		if not c.is_visible_in_tree() or not (c is BaseButton or c is Label or c is LineEdit) or c.size.x < 1.0:
			continue
		var scrolled := false
		var up: Node = c
		while up != screen:
			scrolled = scrolled or up is ScrollContainer
			up = up.get_parent()
		if c is BaseButton and Device.is_touch():
			check(minf(c.size.x, c.size.y) >= Device.min_target() - 1.0, "%s: %s '%s' is only %s" % [label, c.name, c.get("text"), c.size])
		if scrolled or c.get_parent().name == "Logo":
			continue
		var r := Rect2(c.global_position, c.size)
		check(_safe().grow(4.0).encloses(r), "%s: %s '%s' %s is outside %s" % [label, c.name, c.get("text"), r, _safe()])


func _shot(label: String) -> void:
	if shots:
		root.get_node("Effects").save_screenshot(label)
