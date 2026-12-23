extends SceneTree
## Plays a whole game against one bot with pad events only (keys for the first
## moves), through the real input path. Needs a server:
##   Godot --headless --path queens-gameplay -s res://tests/pad_test.gd -- \
##       --server=ws://localhost:8080 --profile=padtest --name=Tester
## Exits 0 when everything passed, 1 otherwise.

const Protocol = preload("res://scripts/protocol.gd")
const InputDevice = preload("res://scripts/input_device.gd")

var failures := 0
var checks := 0
var main: Node
var gs: Node
var net: Node
var errors: Array = []
var seen: Dictionary = {}


func _initialize() -> void:
	main = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	gs = root.get_node("GameState")
	net = root.get_node("Network")
	net.clear_session()
	gs.server_error.connect(func(code: String, _t: String, req: String) -> void: errors.append("%s (%s)" % [code, req]))
	_run.call_deferred()
	create_timer(70.0).timeout.connect(func() -> void:
		printerr("[pad] FAIL: did not finish; step %s, focus %s" % [Protocol.step(gs.game), focus()])
		quit(1))


func check(ok: bool, what: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		printerr("[pad] FAIL: " + what)


func until(cond: Callable, seconds := 5.0) -> bool:
	var end := Time.get_ticks_msec() + int(seconds * 1000.0)
	while Time.get_ticks_msec() < end:
		if cond.call():
			return true
		await process_frame
	return false


func focus() -> Control:
	return root.gui_get_focus_owner()


func pad(button: JoyButton) -> void:
	for down in [true, false]:
		var ev := InputEventJoypadButton.new()
		ev.button_index = button
		ev.pressed = down
		Input.parse_input_event(ev)
		Input.flush_buffered_events()
	await process_frame
	await process_frame


func key(code: Key) -> void:
	for down in [true, false]:
		var ev := InputEventKey.new()
		ev.keycode = code
		ev.physical_keycode = code
		ev.pressed = down
		Input.parse_input_event(ev)
		Input.flush_buffered_events()
	await process_frame
	await process_frame


func _run() -> void:
	check(await until(func() -> bool: return net.is_connected_to_server()), "connects")
	await create_timer(0.3).timeout
	check(focus() == null, "no cursor at first")
	await pad(JOY_BUTTON_DPAD_DOWN)
	check(focus() != null and focus().name == "QuickBtn", "the first press shows the cursor: %s" % focus())
	await pad(JOY_BUTTON_DPAD_DOWN)
	check(focus() != null and focus().name != "QuickBtn", "the pad moves it: %s" % focus())
	await pad(JOY_BUTTON_START)
	check(main.get("_settings").visible, "Start opens the settings")
	await pad(JOY_BUTTON_B)
	check(not main.get("_settings").visible, "B closes them")

	main.get("_current").get("_public_check").button_pressed = false
	main.get("_current").call("_on_create")
	check(await until(func() -> bool: return main.get("_current_name") == "lobby"), "lobby")
	await create_timer(0.2).timeout
	check(focus() == main.get("_current").get("_ready_btn"), "the cursor starts on READY: %s" % focus())
	net.send(Protocol.add_bot("easy"))
	check(await until(func() -> bool: return gs.players().size() == 2), "bot added")
	await pad(JOY_BUTTON_A)
	check(await until(func() -> bool: return main.get("_current_name") == "game"), "A on READY starts the game")
	await _play()
	check(await until(func() -> bool: return main.get("_current_name") == "result"), "the game ends")
	check(errors.is_empty(), "no refused moves: %s" % [errors])
	print("[pad] moves made: %s" % [seen])
	print("[pad] %d checks, %d failed" % [checks, failures])
	quit(1 if failures > 0 else 0)


func _play() -> void:
	var table: Node = main.get("_current")
	await create_timer(0.3).timeout
	var hand: Array = table.get("_hand").cards()
	check(hand.has(focus()), "the cursor starts on a hand card: %s" % focus())
	await pad(JOY_BUTTON_A)
	var first := focus()
	await pad(JOY_BUTTON_DPAD_RIGHT)
	check(hand.has(focus()) and focus() != first, "right goes to the next card: %s" % focus())
	await pad(JOY_BUTTON_A)
	check(await until(func() -> bool: return gs.phase() == Protocol.PHASE_PLAYING), "two cards selected with the pad")

	var turns := 0
	var acted := -1
	while gs.phase() == Protocol.PHASE_PLAYING:
		await process_frame
		if not gs.is_my_turn() or gs.version == acted or not table.get("_pending_rid").is_empty() \
				or table.get("_drawn_flying"):
			continue
		await create_timer(0.15).timeout
		if not gs.is_my_turn() or gs.version == acted:
			continue
		acted = gs.version
		var step := Protocol.step(gs.game)
		seen[step] = int(seen.get(step, 0)) + 1
		match step:
			Protocol.STEP_DRAW:
				turns += 1
				check(focus() == table.get("_deck"), "my turn: the cursor is on the deck: %s" % focus())
				if turns >= 9 and Protocol.can_call_queens(gs.game) and Protocol.queens_called_by(gs.game).is_empty():
					await pad(JOY_BUTTON_RIGHT_SHOULDER)
					check(table.get("_queens_armed"), "RB arms QUEENS")
					await pad(JOY_BUTTON_B)
					check(not table.get("_queens_armed"), "B takes it back")
					await pad(JOY_BUTTON_RIGHT_SHOULDER)
					await pad(JOY_BUTTON_RIGHT_SHOULDER)
				elif turns == 1:
					# With the settings open nothing reaches the table behind them.
					await pad(JOY_BUTTON_START)
					var before: int = gs.version
					await key(KEY_SPACE)
					await pad(JOY_BUTTON_X)
					await pad(JOY_BUTTON_RIGHT_SHOULDER)
					check(not table.get("_queens_armed") and table.get("_pending_rid").is_empty() and gs.version == before,
						"settings open: no shortcut plays")
					await pad(JOY_BUTTON_B)
					check(not main.get("_settings").visible, "B closes the settings at the table")
					await key(KEY_SPACE)
				elif turns == 2:
					await pad(JOY_BUTTON_A)
				else:
					await pad(JOY_BUTTON_X)
			Protocol.STEP_DECIDE:
				if turns % 3 == 1:
					await pad(JOY_BUTTON_A)
					check(not table.get("_swap_pick").is_empty(), "A picks the card to swap")
					await pad(JOY_BUTTON_A)
				else:
					await pad(JOY_BUTTON_LEFT_SHOULDER)
			Protocol.STEP_KING_PEEK:
				await pad(JOY_BUTTON_A)
			Protocol.STEP_JACK_SWAP:
				await pad(JOY_BUTTON_A)
				var rival: Node = table.get("_seats")[gs.opponents()[0]]
				check(rival.hand_view.cards().has(focus()), "Jack: the cursor goes to the rival's cards: %s" % focus())
				await pad(JOY_BUTTON_A)
