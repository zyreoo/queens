extends SceneTree
## The tutorial, driven mostly with a pad (keys and clicks too): the first-launch offer, every "How to play"
## page, then a practice game from start to result against a real server.
##   Godot --headless --path queens-gameplay -s res://tests/howto_test.gd -- \
##       --server=ws://localhost:8080 --profile=howto --name=Tester --first-launch=1
## Needs a user:// folder where the offer was never answered (run_all.sh makes
## one). Exits 0 when everything passed, 1 otherwise.

const Protocol = preload("res://scripts/protocol.gd")
const AppConfig = preload("res://scripts/app_config.gd")
const T = preload("res://scripts/tutorial/tutorial_text.gd")
const STATUS_WIDTH := 1120.0     # StatusLabel in game_screen.tscn
const STATUS_FONT := 33

var failures := 0
var checks := 0
var main: Node
var gs: Node
var net: Node
var coach: GDScript              # uses autoloads, so it cannot be preloaded here
var errors: Array = []
var seen: Dictionary = {}


func _initialize() -> void:
	gs = root.get_node("GameState")
	net = root.get_node("Network")
	net.clear_session()
	coach = load("res://scripts/tutorial/coach.gd")
	gs.server_error.connect(func(code: String, _t: String, req: String) -> void: errors.append("%s (%s)" % [code, req]))
	_start_client()
	_run.call_deferred()
	create_timer(140.0).timeout.connect(func() -> void:
		printerr("[howto] FAIL: did not finish; screen %s, step %s, focus %s" % [main.get("_current_name"), gs.step(), focus()])
		quit(1))


func _start_client() -> void:
	main = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)


func check(ok: bool, what: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		printerr("[howto] FAIL: " + what)


func until(cond: Callable, seconds := 20.0) -> bool:
	var end := Time.get_ticks_msec() + int(seconds * 1000.0)
	while Time.get_ticks_msec() < end:
		if cond.call():
			return true
		await process_frame
	return false


func focus() -> Control:
	return root.gui_get_focus_owner()


func on(screen: String) -> bool:
	return main.get("_current_name") == screen


func tutorial() -> Control:
	return main.get("_tutorial")


func rules() -> Control:
	return tutorial().get("_rules")


func status() -> String:
	return main.get("_current").get("_status").text


func pad(button: JoyButton) -> void:
	for down in [true, false]:
		var ev := InputEventJoypadButton.new()
		ev.button_index = button
		ev.pressed = down
		Input.parse_input_event(ev)
		Input.flush_buffered_events()
	await process_frame
	await process_frame


func stick(x: float) -> void:
	var ev := InputEventJoypadMotion.new()
	ev.axis = JOY_AXIS_LEFT_X
	ev.axis_value = x
	Input.parse_input_event(ev)
	Input.flush_buffered_events()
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


func click(target: Control) -> void:
	var at := root.get_final_transform() * (target.get_global_transform_with_canvas() * (target.size / 2.0))
	var move := InputEventMouseMotion.new()
	move.position = at
	move.global_position = at
	Input.parse_input_event(move)
	for down in [true, false]:
		var ev := InputEventMouseButton.new()
		ev.button_index = MOUSE_BUTTON_LEFT
		ev.position = at
		ev.global_position = at
		ev.pressed = down
		Input.parse_input_event(ev)
		Input.flush_buffered_events()
	await process_frame
	await process_frame


func _run() -> void:
	await _first_launch()
	await _pages()
	await _keyboard_and_mouse()
	await _practice()
	await _rules_at_the_table()
	await _play()
	check(await until(func() -> bool: return on("result")), "the practice game ends")
	check(Protocol.result_reason(Protocol.result(gs.game)) == "queens", "with QUEENS")
	gs.leave_room()
	check(await until(func() -> bool: return on("menu")), "back in the menu")
	check(not coach.active(), "the coach is gone")
	await _cancelled_practice()
	_coach_lines()
	_text_fits()
	check(errors.is_empty(), "no refused messages: %s" % [errors])
	print("[howto] steps coached: %s" % [seen])
	print("[howto] %d checks, %d failed" % [checks, failures])
	quit(1 if failures > 0 else 0)


func _first_launch() -> void:
	await process_frame
	check(tutorial().get_node_or_null("FirstLaunch") != null, "the first launch offers to teach")
	check(await until(func() -> bool: return net.is_connected_to_server()), "connects")
	check(focus() == null, "no cursor before the first press")
	await pad(JOY_BUTTON_DPAD_DOWN)
	check(focus() is Button and focus().text == T.t("first.rules"), "the pad starts on Learn the rules: %s" % focus())
	await pad(JOY_BUTTON_DPAD_RIGHT)
	check(focus().text == T.t("first.practice"), "right goes to Practice game: %s" % focus())
	await pad(JOY_BUTTON_DPAD_RIGHT)
	check(focus().text == T.t("first.skip"), "then to Skip: %s" % focus())
	await pad(JOY_BUTTON_DPAD_RIGHT)
	await pad(JOY_BUTTON_A)
	check(rules() != null and tutorial().get_node_or_null("FirstLaunch") == null, "Learn the rules opens the pages")
	check(AppConfig.has_value("tutorial", "offered"), "the answer is saved")
	await pad(JOY_BUTTON_B)
	check(not tutorial().is_open(), "B closes the pages")
	# The next start of the game.
	main.queue_free()
	await process_frame
	_start_client()
	await process_frame
	check(not tutorial().is_open(), "the second start does not ask again")
	check(await until(func() -> bool: return net.is_connected_to_server()), "connects again")


func _pages() -> void:
	var button: Button = main.get("_current").find_child("RulesBtn", true, false)
	button.grab_focus()
	await pad(JOY_BUTTON_A)
	check(rules() != null, "How to play opens from the menu")
	var count: int = rules().PAGES.size()
	check(count == 7, "seven pages")
	check(focus() == rules().get("_next_btn"), "the cursor starts on Next: %s" % focus())
	for i in count:
		check(rules().page == i, "page %d, on %d" % [i, rules().page])
		_check_page(i)
		await pad(JOY_BUTTON_DPAD_RIGHT)
	check(rules().page == count - 1, "right stops at the last page")
	for i in count:
		await pad(JOY_BUTTON_DPAD_LEFT)
	check(rules().page == 0, "left goes back to the first page, on %d" % rules().page)
	for x in [0.4, 0.7, 0.9, 1.0, 1.0, 0.8]:
		await stick(x)
	check(rules().page == 1, "one tilt of the stick is one page, on %d" % rules().page)
	await stick(0.0)
	await stick(1.0)
	await stick(0.0)
	check(rules().page == 2, "the next tilt is the next page")
	await stick(-1.0)
	await stick(0.0)
	check(rules().page == 1, "and back")
	var timers := func() -> int: return rules().get("_picture").find_children("*", "Timer", true, false).size()
	check(timers.call() == 1, "the cards of the start page turn over")
	root.get_node("Effects").set_setting("reduce_motion", true, false)
	rules().show_page(1)
	check(timers.call() == 0 and rules().get("_body").modulate.a == 1.0, "nothing moves with Reduce motion")
	root.get_node("Effects").set_setting("reduce_motion", false, false)
	await pad(JOY_BUTTON_B)
	await process_frame
	check(rules() == null and not tutorial().is_open(), "B closes it")
	check(focus() == button, "the cursor returns to the button: %s" % focus())


func _check_page(i: int) -> void:
	var id: String = rules().page_id()
	check(T.TEXT.has("page.%s.title" % id) and T.TEXT.has("page.%s.lead" % id), "%s has its text" % id)
	check(T.lines(id).size() >= 3, "%s has its lines" % id)
	var cards: Array = rules().get("_picture").get_children().filter(func(c: Node) -> bool: return c.has_signal("dropped"))
	check(cards.size() >= 2, "page %d (%s) shows real cards" % [i, id])


## The same pages with the arrows, Enter and Esc, then with clicks.
func _keyboard_and_mouse() -> void:
	var button: Button = main.get("_current").find_child("RulesBtn", true, false)
	button.grab_focus()
	await key(KEY_ENTER)
	check(rules() != null, "Enter opens How to play")
	if rules() != null:
		await key(KEY_RIGHT)
		await key(KEY_RIGHT)
		check(rules().page == 2, "the right arrow turns pages, on %d" % rules().page)
		await key(KEY_LEFT)
		check(rules().page == 1, "the left arrow goes back, on %d" % rules().page)
		await key(KEY_ENTER)
		check(rules().page == 2, "Enter presses Next, on %d" % rules().page)
		await key(KEY_ESCAPE)
		await process_frame
	check(not tutorial().is_open(), "Esc closes it")
	await click(button)
	check(rules() != null, "a click opens How to play")
	if rules() != null:
		await process_frame
		await click(rules().get("_next_btn"))
		check(rules().page == 1, "a click on Next turns the page, on %d" % rules().page)
		await click(rules().get("_back_btn"))
		check(rules().page == 0, "a click on Back returns, on %d" % rules().page)
		await click(rules().get("_close_btn"))
		await process_frame
	check(not tutorial().is_open(), "a click on Close closes it")
	button.grab_focus()


## From the last page, with the pad only.
func _practice() -> void:
	await pad(JOY_BUTTON_A)
	for i in rules().PAGES.size() - 1:
		await pad(JOY_BUTTON_A)
	check(focus() == rules().get("_next_btn") and focus().text == T.t("nav.done"), "A walks to the last page: %s" % focus())
	await pad(JOY_BUTTON_DPAD_UP)
	check(focus() == rules().get("_back_btn"), "up goes to Back: %s" % focus())
	await pad(JOY_BUTTON_DPAD_DOWN)
	await pad(JOY_BUTTON_DPAD_DOWN)
	check(focus() == rules().get("_practice_btn"), "down goes to Practice game: %s" % focus())
	await pad(JOY_BUTTON_A)
	check(await until(func() -> bool: return on("game")), "the practice game starts by itself")
	check(not tutorial().is_open(), "nothing covers the table")
	var options := Protocol.room_options(gs.room)
	check(options.get("fill_with_bots") == true and options.get("bot_level") == "easy", "easy bots: %s" % options)
	check(gs.players().size() == 3 and not gs.room.get("public", true), "a private table for me and two bots")
	check(coach.active(), "the coach is on")


## Opening the rules in a game: nothing reaches the table, nobody leaves it.
func _rules_at_the_table() -> void:
	var table: Node = main.get("_current")
	await create_timer(0.3).timeout
	check(status() == T.t("coach.select", [0, 2]), "coach: pick two: '%s'" % status())
	var before := focus()
	await click(table.find_child("RulesBtn", true, false))
	check(rules() != null, "a click on Rules opens them at the table")
	await key(KEY_ESCAPE)
	await process_frame
	check(rules() == null and on("game") and not main.get("_settings").visible, "Esc closes only the rules")
	before.grab_focus()   # the click left the cursor on Rules
	main.call("open_how_to_play")
	await process_frame
	check(rules() != null and focus() == rules().get("_next_btn"), "the rules open at the table: %s" % focus())
	check(not rules().get("_practice_btn").visible, "no practice game from inside a game")
	for b in [JOY_BUTTON_X, JOY_BUTTON_RIGHT_SHOULDER, JOY_BUTTON_Y, JOY_BUTTON_DPAD_RIGHT]:
		await pad(b)
	check(table.get("_selection").is_empty() and table.get("_pending_rid").is_empty(), "no button plays behind them")
	await pad(JOY_BUTTON_START)
	check(rules() == null and not main.get("_settings").visible, "Start closes them")
	await process_frame
	check(on("game") and focus() == before, "the cursor is back on the table: %s" % focus())


func _play() -> void:
	var table: Node = main.get("_current")
	await pad(JOY_BUTTON_A)
	check(focus() == table.get("_hand").cards()[0], "the cursor is on my first card: %s" % focus())
	check(status() == T.t("coach.select", [1, 2]), "coach: one more: '%s'" % status())
	await pad(JOY_BUTTON_DPAD_RIGHT)
	await pad(JOY_BUTTON_A)
	check(await until(func() -> bool: return gs.phase() == Protocol.PHASE_PLAYING), "two cards selected")
	var acted := -1
	var turns := 0
	while gs.phase() == Protocol.PHASE_PLAYING:
		await process_frame
		if not gs.is_my_turn() or gs.version == acted or not table.get("_pending_rid").is_empty() or table.get("_drawn_flying"):
			continue
		await create_timer(0.15).timeout
		if not gs.is_my_turn() or gs.version == acted:
			continue
		acted = gs.version
		var step: String = gs.step()
		var line := status()
		check(T.keys("coach.").any(func(k: String) -> bool: return _matches(T.TEXT[k], line)), "%s has a coach line: '%s'" % [step, line])
		seen[step] = int(seen.get(step, 0)) + 1
		match step:
			Protocol.STEP_DRAW:
				turns += 1
				if turns >= 3 and Protocol.can_call_queens(gs.game) and Protocol.queens_called_by(gs.game).is_empty():
					await pad(JOY_BUTTON_RIGHT_SHOULDER)
					await pad(JOY_BUTTON_RIGHT_SHOULDER)
				else:
					await pad(JOY_BUTTON_X)
			Protocol.STEP_DECIDE:
				if turns == 1:
					await pad(JOY_BUTTON_A)
					check(status().contains("again to swap"), "coach: once more to swap: '%s'" % status())
					await pad(JOY_BUTTON_A)
					check(await until(func() -> bool: return status() == T.t("coach.after.swap")), "coach: swapped: '%s'" % status())
				else:
					await pad(JOY_BUTTON_LEFT_SHOULDER)
			Protocol.STEP_KING_PEEK:
				check(line == T.t("coach.king"), "coach: King: '%s'" % line)
				await pad(JOY_BUTTON_A)
			Protocol.STEP_JACK_SWAP:
				check(line == T.t("coach.jack.mine"), "coach: Jack: '%s'" % line)
				await pad(JOY_BUTTON_A)
				check(status() == T.t("coach.jack.theirs"), "coach: Jack, their card: '%s'" % status())
				await pad(JOY_BUTTON_A)


## `line` is `pattern` with its %s and %d filled in.
func _matches(pattern: String, line: String) -> bool:
	return line.match(pattern.replace("%s", "*").replace("%d", "*"))


## Giving up before the room exists must not leave a room behind.
func _cancelled_practice() -> void:
	tutorial().start_practice()
	check(tutorial().get_node_or_null("PracticeWait") != null, "a panel while the table is set up")
	await pad(JOY_BUTTON_B)
	check(not tutorial().is_open(), "B cancels it")
	# The room still arrives, and is left at once.
	check(await until(func() -> bool: return tutorial().get("_practice") == 0 and not gs.in_room()), "the late room is left")
	await create_timer(0.3).timeout
	check(on("menu") and not gs.in_room() and not net.has_session(), "and nothing is left behind")


## Every step and event, without waiting for the right card to come.
func _coach_lines() -> void:
	gs.player_id = "me"
	gs.room = {"code": "COACH1", "players": [{"id": "me", "name": "Me"}, {"id": "bot", "name": "Bot"}]}
	coach.start("COACH1")
	var game := {"phase": "playing", "turn_player_id": "me", "queens_called_by": "", "can_call_queens": true, "last_action": {}}
	var say := func(step: String, changes: Dictionary, swap := "", jack := "") -> String:
		gs.game = game.merged({"step": step}).merged(changes, true)
		gs.version += 1
		return coach.line("nothing", 0, swap, jack, false)
	var drawn := func(rank: int, points: int) -> Dictionary:
		return {"drawn_card": {"id": "d", "suit": "Hearts", "rank": rank, "points": points}}
	check(say.call("draw", {}) == T.t("coach.draw.opening"), "the first draw of the game")
	game["last_action"] = {"type": "discard", "effect": "none", "player_id": "bot"}
	check(say.call("draw", {}) == T.t("coach.draw"), "draw")
	check(say.call("draw", {"can_call_queens": false}).begins_with("Your turn: press"), "draw on the first lap, pad")
	check(say.call("draw", {"queens_called_by": "bot"}) == T.t("coach.draw.final"), "last turn")
	check(say.call("decide", drawn.call(13, 10)) == "A King (10 points): discard it to peek at one of your cards", "drew a King")
	check(say.call("decide", drawn.call(11, 10)).begins_with("A Jack (10 points)"), "drew a Jack")
	check(say.call("decide", drawn.call(12, 0)).begins_with("A Queen (0 points): swap"), "drew a Queen")
	check(say.call("decide", drawn.call(1, 1)).begins_with("A low card (1 point):"), "drew an Ace")
	check(say.call("decide", drawn.call(6, 6)).begins_with("Middling (6 points)"), "drew a 6")
	check(say.call("decide", drawn.call(9, 9)).begins_with("A high card (9 points)"), "drew a 9")
	check(say.call("king_peek", {}) == T.t("coach.king"), "King")
	check(say.call("jack_swap", {}) == T.t("coach.jack.mine"), "Jack")
	check(say.call("jack_swap", {}, "", "c1") == T.t("coach.jack.theirs"), "Jack, second card")
	var events := [
		[{"type": "discard", "effect": "queen", "player_id": "bot", "to_player_id": "me"}, "coach.got_queen"],
		[{"type": "jack_swap", "player_id": "bot", "to_player_id": "me"}, "coach.was_swapped"],
		[{"type": "king_peek", "player_id": "me"}, "coach.after.peek"],
		[{"type": "jack_swap", "player_id": "me", "to_player_id": "bot"}, "coach.after.jack"],
		[{"type": "snap", "player_id": "me", "correct": true}, "coach.after.snap"],
		[{"type": "snap", "player_id": "me", "correct": false}, "coach.after.miss"],
		[{"type": "call_queens", "player_id": "bot"}, "coach.queens_called"]]
	for e in events:
		var got: String = say.call("draw", {"turn_player_id": "bot", "last_action": e[0]})
		check(got == T.t(e[1]), "%s: '%s'" % [e[1], got])
	check(say.call("decide", {"turn_player_id": "bot"}) == T.t("coach.queens_called"), "what happened stays readable for a moment")
	coach.stop()
	check(say.call("draw", {}) == "nothing", "no coach outside the practice game")
	gs.room = {}
	gs.game = {}
	gs.player_id = ""


## The coach speaks in a one-line label.
func _text_fits() -> void:
	var label: Label = load("res://scenes/screens/game_screen.tscn").instantiate().get_node("StatusLabel")
	var font: Font = load("res://theme/queens_theme.tres").default_font
	for key in T.keys("coach."):
		var s: String = T.TEXT[key]
		var worst := s.replace("%s", " (10 points)" if key.begins_with("coach.decide.") and not key.contains("again") else "Triangle").replace("%d", "2")
		var w := font.get_string_size(worst, HORIZONTAL_ALIGNMENT_LEFT, -1, STATUS_FONT).x
		check(w <= STATUS_WIDTH, "%s is %d px wide" % [key, w])
	label.get_parent().free()
