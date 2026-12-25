extends SceneTree
## Custom games against a real server: every preset is made from the menu, read
## back in the lobby and dealt. On a server without custom_games it checks that
## the menu and the lobby offer nothing of it.
##   Godot --headless --path queens-gameplay -s res://tests/custom_room_test.gd -- \
##       --server=ws://localhost:8080 --profile=customroom --name=Tester

const Protocol = preload("res://scripts/protocol.gd")
const RoomPresets = preload("res://scripts/room_presets.gd")

var failures := 0
var checks := 0
var main: Node
var gs: Node
var net: Node
var errors: Array = []


func _initialize() -> void:
	main = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	gs = root.get_node("GameState")
	net = root.get_node("Network")
	net.clear_session()
	gs.server_error.connect(func(code: String, _t: String, _r: String) -> void: errors.append(code))
	_run.call_deferred()
	create_timer(70.0).timeout.connect(func() -> void:
		printerr("[customroom] FAIL: did not finish")
		quit(1))


func check(ok: bool, what: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		printerr("[customroom] FAIL: " + what)


func until(cond: Callable, seconds := 6.0) -> bool:
	var end := Time.get_ticks_msec() + int(seconds * 1000.0)
	while Time.get_ticks_msec() < end:
		if cond.call():
			return true
		await process_frame
	return false


func on(screen: String) -> bool:
	return main.get("_current_name") == screen


func _controls() -> Dictionary:
	return main.get("_current").get("_option_controls")


func _options() -> Dictionary:
	return Protocol.room_options(gs.room)


## Presses the menu's own controls. False when no lobby opened.
func _create(preset: String, seats: int) -> bool:
	var menu: Node = main.get("_current")
	menu.get("_public_check").button_pressed = false
	var players: OptionButton = menu.get("_max_players")
	players.select(players.get_item_index(seats))
	players.item_selected.emit(players.selected)
	(menu.get("_classic_btn" if preset == "classic" else "_custom_btn") as Button).button_pressed = true
	var list: OptionButton = menu.get("_preset_list")
	for i in list.item_count:
		if preset == str(list.get_item_metadata(i)):
			list.select(i)
	menu.call("_refresh_status")
	check(not menu.get("_create_btn").disabled, "%s for %d can be created" % [preset, seats])
	menu.get("_create_btn").pressed.emit()
	return await until(func() -> bool: return on("lobby"))


func _leave() -> void:
	gs.leave_room()
	check(await until(func() -> bool: return on("menu") and not gs.in_room()), "back in the menu")
	await create_timer(0.6).timeout  # the server takes 10 messages a second


func _run() -> void:
	check(await until(func() -> bool: return net.is_connected_to_server()), "connects")
	await process_frame
	var custom: bool = net.supports(Protocol.FEATURE_CUSTOM_GAMES)
	if custom:
		for p in RoomPresets.PRESETS:
			await _play(p, 4)
			await _play(p, RoomPresets.seats(p))
		await _switch_in_lobby()
	else:
		await _old_server()
	print("[customroom] custom_games %s, %d checks, %d failed" % [custom, checks, failures])
	quit(1 if failures > 0 else 0)


## Creates the room, reads the preset back, fills it with bots and counts the deal.
func _play(p: Dictionary, seats: int) -> void:
	var what := "%s for %d" % [p.id, seats]
	errors.clear()
	if not await _create(p.id, seats):
		check(false, "%s: no lobby, %s" % [what, errors])
		main.get("_current").call("_set_busy", false)
		return
	check((_controls().preset as OptionButton).text == RoomPresets.title(p), "%s reads '%s'" % [what, (_controls().preset as OptionButton).text])
	var want := RoomPresets.full_options(p, seats)
	check(Protocol.options_decks(_options()) == want.decks, "%s: the server took %d decks, we expect %d" % [what, Protocol.options_decks(_options()), want.decks])
	(_controls().fill_with_bots as CheckBox).button_pressed = true
	check(await until(func() -> bool: return _options().fill_with_bots == true), "%s: bots fill the table" % what)
	main.get("_current").get("_ready_btn").pressed.emit()
	if await until(func() -> bool: return Protocol.hands(gs.game).size() == seats, 12.0):
		var total := Protocol.deck_count(gs.game) + Protocol.discard_count(gs.game)
		for h in Protocol.hands(gs.game):
			total += Protocol.hand_cards(h).size()
		if not Protocol.center_card(gs.game).is_empty() and Protocol.discard_count(gs.game) == 0:
			total += 1
		var cards := Protocol.card_count(want.decks, want.excluded_ranks)
		check(total == cards, "%s: %d cards on the table, want %d" % [what, total, cards])
		check(Protocol.hand_cards(Protocol.hands(gs.game)[0]).size() == want.hand_size, "%s: %d cards each" % [what, want.hand_size])
		check(not want.excluded_ranks.has(Protocol.card_rank(Protocol.center_card(gs.game))), "%s: the centre card is an allowed one" % what)
	else:
		check(false, "%s: no game, %s" % [what, errors])
	check(errors.is_empty(), "%s: no server errors: %s" % [what, errors])
	await _leave()


## Each preset after the other in one lobby, then ranks, then a refused change.
func _switch_in_lobby() -> void:
	check(await _create("classic", 9), "a lobby for 9")
	errors.clear()
	for i in [5, 4, 3, 2, 1, 0]:
		(_controls().preset as OptionButton).item_selected.emit(i)
		var want: String = RoomPresets.title(RoomPresets.PRESETS[i])
		check(await until(func() -> bool: return (_controls().preset as OptionButton).text == want), "switches to %s, not '%s'" % [want, (_controls().preset as OptionButton).text])
	var ranks: Dictionary = main.get("_current").get("_rank_buttons")
	for r in [7, 2]:
		(ranks[r] as Button).button_pressed = false
	check(await until(func() -> bool: return Protocol.options_excluded(_options()) == [2, 7]), "two quick presses: %s" % [_options().excluded_ranks])
	check(errors.is_empty(), "no server errors: %s" % [errors])
	net.send(Protocol.set_options({"excluded_ranks": range(1, 13)}))
	check(await until(func() -> bool: return errors == ["not_enough_cards"]), "one rank for 9 is refused: %s" % [errors])
	check((ranks[13] as Button).button_pressed and not (ranks[7] as Button).button_pressed, "the buttons show what the room has")
	await _leave()


func _old_server() -> void:
	var menu: Node = main.get("_current")
	var players: OptionButton = menu.get("_max_players")
	check(players.item_count == 3 and players.get_selected_id() == 4, "2-4 players, 4 chosen")
	check(not menu.get("_mode_row").visible and not menu.get("_preset_list").visible, "no Classic / Custom")
	check(menu.get("_tagline").text.contains("2–4"), "the tagline says 4")
	check(await _create("classic", 4), "a room opens: %s" % [errors])
	for key in ["preset", "decks", "excluded_ranks"]:
		check(not _controls().has(key), "no %s in the lobby" % key)
	(_controls().hand_size as OptionButton).item_selected.emit(1)
	check(await until(func() -> bool: return int(_options().hand_size) == 6), "the old options work")
	(_controls().fill_with_bots as CheckBox).button_pressed = true
	check(await until(func() -> bool: return _options().fill_with_bots == true), "bots fill the table")
	main.get("_current").get("_ready_btn").pressed.emit()
	check(await until(func() -> bool: return Protocol.hands(gs.game).size() == 4, 12.0), "and a game starts")
	check(errors.is_empty(), "no server errors: %s" % [errors])
	await _leave()
