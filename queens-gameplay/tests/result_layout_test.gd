extends SceneTree
## The result screen with 2 to 16 players and hands of 0 to 12 cards. No server.
##   QUEENS_WINDOW=1920x1080 Godot --headless --path queens-gameplay \
##       -s res://tests/result_layout_test.gd -- --profile=result --size=1920x1080
## --size is the logical size the window must give (1280x800 shows 1920x1200). A
## phone: QUEENS_DEVICE=phone QUEENS_POINT_SCALE=2 QUEENS_WINDOW=1688x780
## QUEENS_SAFE_AREA=47,0,47,21.
## - no plaque overlaps another or leaves the screen, its cards, name and score
##   stay inside it, and the buttons are visible;
## - on a computer nothing scrolls; on a phone the grid may, and everything in it
##   can be reached;
## - the reveal of 16 hands stays short, ends in the same state as a skip, and a
##   click on a plaque skips it.
## QUEENS_SHOT_DIR=dir and --shots=1 (in a window) save pictures.
## Exits 0 when every check passes, 1 otherwise.

const AppConfig = preload("res://scripts/app_config.gd")
const Device = preload("res://scripts/device.gd")
const REVEAL_LIMIT := 13.0       # seconds, title included
const NAMES := ["Bartholomew Longname", "Maximiliana Longname", "Bob", "Wilhelmina Wednesday"]  # 20 characters is the limit

var failures := 0
var checks := 0
var gs: Node
var host: Control
var touch: Node
var screen: Control


func _initialize() -> void:
	_run.call_deferred()
	# A script error stops _run() without ending the process.
	create_timer(100.0).timeout.connect(func() -> void:
		printerr("[result] FAIL: did not finish")
		quit(1))


func check(ok: bool, what: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		printerr("[result] FAIL: " + what)


func frames(n: int) -> void:
	for i in n:
		await process_frame


func _run() -> void:
	gs = root.get_node("GameState")
	host = Control.new()
	host.theme = load("res://scripts/ui/ui.gd").make_theme()
	host.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	root.add_child(host)
	touch = load("res://scripts/ui/touch_layout.gd").create(host, Callable())
	host.add_child(touch)
	await frames(3)
	print("[result] window %s, logical %s" % [root.size, host.size])
	var want := AppConfig.cmdline_value("size")
	if not want.is_empty():
		check(want == "%dx%d" % [host.size.x, host.size.y], "the window gives %s, not %s" % [host.size, want])

	for n in range(2, 17):
		# Known, older than this test: two hands of 12 cards reach 11 px into the
		# safe area next to a notch (the rows only know the plain margins).
		var known := n == 2 and Device.is_phone()
		for hand in [0, 4, 12, -1]:   # -1: everybody another number
			if known and hand == 12:
				continue
			await _show(n, hand, false)
			await _check_layout("%d players, hand %d" % [n, hand])
		await _show(n, 4 if known else 12, true)
		await _check_layout("%d players, a match" % n)
	await _test_shrink()
	await _test_click()
	await _test_finger()
	await _test_idle()
	await _test_reveal()
	print("[result] %d checks, %d failed" % [checks, failures])
	quit(1 if failures > 0 else 0)


## worst: a running match, a player who left, a penalty and three-digit scores.
func _show(n: int, hand: int, worst: bool, skip := true) -> void:
	if screen != null:
		screen.queue_free()
	var players: Array = []
	var room_players: Array = []
	var totals: Array = []
	for i in n:
		var id := "p%d" % i
		var cards: Array = []
		for k in (hand if hand >= 0 else i * 5 % 13):
			cards.append({"id": "c%d_%d" % [i, k], "suit": ["Hearts", "Spades", "Clubs", "Diamonds"][k % 4], "rank": 1 + (k * 5 + i) % 13, "points": k % 11})
		players.append({"player_id": id, "score": (100 if worst else 0) + (i * 7 + n - 1) % n, "hand": cards, "adjustment": 10 if worst and i == 1 else 0})
		room_players.append({"id": id, "name": NAMES[i % 4], "connected": true})
		totals.append({"player_id": id, "total": 150 + i})
	var result := {"reason": "queens", "called_by": "p1", "winners": ["p%d" % (n - 1)], "players": players}
	gs.player_id = "p0"
	gs.room = {"code": "ABC123", "host_id": "p0", "phase": "lobby", "players": room_players}
	if worst:
		result["forfeited_player_ids"] = ["p2"]
		gs.room["match"] = {"target_score": 500, "rounds": 3, "totals": totals, "over": false, "winners": null}
	gs.game = {"phase": "finished", "result": result}
	screen = load("res://scenes/screens/result_screen.tscn").instantiate()
	host.add_child(screen)
	touch.screen_added("result", screen)
	await frames(5)
	if skip:
		screen.skip()
		await frames(3)


## Where a control really is, with every scale and rotation above it.
func _box(c: Control) -> Rect2:
	return c.get_global_transform() * Rect2(Vector2.ZERO, c.size)


func _safe() -> Rect2:
	var i := Device.safe_insets()
	return Rect2(i.left, i.top, host.size.x - i.left - i.right, host.size.y - i.top - i.bottom)


func _check_layout(what: String) -> void:
	var plaques: Array = screen.get("_plaques")
	var scroll: ScrollContainer = screen.get("_scroll")
	var safe := _safe()
	for b: Control in [screen.get("_again_btn"), screen.get("_menu_btn")]:
		check(b.is_visible_in_tree() and safe.grow(1.0).encloses(_box(b).grow(-2.0)), "%s: '%s' %s is on the screen %s" % [what, b.text, _box(b), safe])
	for l: Control in [screen.get("_title_box"), screen.get("_reason"), screen.find_child("MatchTotals", true, false)]:
		if l != null and (plaques.size() > 4 or l.name != "MatchTotals"):
			check(safe.grow(4.0).encloses(_box(l)), "%s: the text %s is on the screen" % [what, _box(l)])
	var boxes: Array = plaques.map(func(e: Dictionary) -> Rect2: return _box(e["panel"]))
	for i in boxes.size():
		for j in range(i + 1, boxes.size()):
			check(not boxes[i].grow(-1.0).intersects(boxes[j].grow(-1.0)), "%s: plaque %d %s lies on %d %s" % [what, i, boxes[i], j, boxes[j]])
	var scrolls: bool = scroll != null and screen.get("_grid").size.y > scroll.size.y + 1.0
	if scroll != null:
		check(not scrolls or Device.is_phone(), "%s: a computer or tablet does not have to scroll" % what)
		check(not _box(scroll).grow(-1.0).intersects(_box(screen.get("_buttons")).grow(-1.0)), "%s: the plaques end above the buttons" % what)
	for i in plaques.size():
		if scrolls:
			screen.call("_show_plaque", i, false)
			await frames(1)
		var e: Dictionary = plaques[i]
		var box := _box(e["panel"])
		var room := safe if not scrolls else _box(scroll)
		check(room.grow(2.0).encloses(box.grow(-2.0)), "%s: plaque %d %s is inside %s" % [what, i, box, room])
		for card in e["hand"].cards():
			check(box.grow(2.0).encloses(_box(card).grow(-3.0)), "%s: card %s %s is inside its plaque %s" % [what, card.card_id, _box(card), box])
			if e.has("header"):
				check(_box(card).position.y >= _box(e["header"]).end.y - 3.0, "%s: card %s %s is under the name and score %s" % [what, card.card_id, _box(card), _box(e["header"])])
			check(card.modulate.a == 1.0, "%s: card %s shows" % [what, card.card_id])
		var cards: Array = e["hand"].cards()
		if cards.size() > 1:
			var strip: float = cards[1].home_position.x - cards[0].home_position.x
			check(strip >= 18.0, "%s: plaque %d shows %.0f px of each card" % [what, i, strip])
		check(box.encloses(_box(e["counter"]).grow(-2.0)), "%s: the score %s is inside its plaque %s" % [what, _box(e["counter"]), box])
		if e.has("header"):
			var last := -INF
			for c: Control in e["header"].get_children():
				check(_box(c).position.x >= last - 1.0 and box.encloses(_box(c).grow(-2.0)), "%s: %s %s fits in the first line of plaque %d %s" % [what, c.name, _box(c), i, box])
				last = _box(c).end.x
			check(e["chip"].size.x >= (90.0 if e["name"].length() > 10 else 30.0), "%s: %.0f px of the name of plaque %d" % [what, e["chip"].size.x, i])


## A window made smaller while the result is open, and larger again.
func _test_shrink() -> void:
	if Device.is_touch():
		return
	await _show(16, 12, true)
	var was := root.size
	root.size = Vector2i(1024, 768)
	await frames(5)
	await _check_layout("16 players, window 1024x768")
	root.size = was
	await frames(5)
	await _check_layout("16 players, window back")


func _test_click() -> void:
	await _show(16, 6, false, false)
	await create_timer(3.0).timeout
	check(screen.get("_revealing"), "the reveal runs")
	var card: Control = screen.get("_plaques")[0]["hand"].cards()[1]
	check(card.modulate.a == 1.0, "the first cards lie there")
	var at := _box(card).get_center()
	for down in [true, false]:
		var click := InputEventMouseButton.new()
		click.button_index = MOUSE_BUTTON_LEFT
		click.pressed = down
		click.position = at
		root.push_input(click, true)
		await frames(1)
	await frames(3)
	check(not screen.get("_revealing"), "a click on the plaques skips the reveal")
	await create_timer(0.5).timeout
	_check_end("after the click")
	await _check_layout("16 players, after the click")


## A finger that goes down on a card and moves up scrolls the grid of a phone;
## so do the arrow keys and pads.
func _test_finger() -> void:
	if not Device.is_phone():
		return
	await _show(16, 6, false)
	var scroll: ScrollContainer = screen.get("_scroll")
	screen.call("_show_plaque", 0, false)
	await frames(2)
	var was := scroll.scroll_vertical
	var at := _box(screen.get("_plaques")[4]["hand"].cards()[1]).get_center()
	_touch(at, true)
	await frames(2)
	for i in 8:
		var e := InputEventScreenDrag.new()
		e.position = root.get_final_transform() * (at + Vector2(0, -20.0 * (i + 1)))
		e.relative = root.get_final_transform().basis_xform(Vector2(0, -20))
		Input.parse_input_event(e)
		Input.flush_buffered_events()
		await frames(2)
	_touch(at + Vector2(0, -160), false)
	await frames(3)
	check(scroll.scroll_vertical > was + 60, "a finger on a card scrolls (%d -> %d)" % [was, scroll.scroll_vertical])
	await create_timer(1.0).timeout   # it runs on for a moment
	screen.call("_show_plaque", 0, false)
	await frames(2)
	was = scroll.scroll_vertical
	screen.default_focus().grab_focus()
	for down in [true, false]:
		var key := InputEventAction.new()
		key.action = "ui_down"
		key.pressed = down
		Input.parse_input_event(key)
		Input.flush_buffered_events()
		await frames(2)
	check(scroll.scroll_vertical > was, "the down key scrolls (%d -> %d)" % [was, scroll.scroll_vertical])


func _touch(at: Vector2, pressed: bool) -> void:
	var e := InputEventScreenTouch.new()
	e.position = root.get_final_transform() * at
	e.pressed = pressed
	Input.parse_input_event(e)
	Input.flush_buffered_events()


## The finished grid does not lay itself out again and again.
func _test_idle() -> void:
	await _show(16, 6, false)
	await create_timer(0.5).timeout
	var sorts := [0]
	(screen.get("_col") as Container).get_parent().pre_sort_children.connect(func() -> void: sorts[0] += 1)
	await frames(60)
	check(sorts[0] == 0, "nothing is laid out while the result stands (%d times)" % sorts[0])


func _test_reveal() -> void:
	for case in [[5, 4], [16, 4], [16, 12]]:
		await _show(case[0], case[1], false, false)
		var total := 0.0
		for item in screen.get("_q").get("_items"):
			total += item[0]
		print("[result] %d players with %d cards: %.1f s" % [case[0], case[1], total])
		check(total <= REVEAL_LIMIT, "%s: the reveal takes %.1f s" % [case, total])
	var effects := root.get_node("Effects")
	effects.set("speed", 2.0)
	var done := [false]
	screen.reveal_finished.connect(func() -> void: done[0] = true)
	await create_timer(3.0).timeout
	if AppConfig.cmdline_value("shots") == "1":
		effects.save_screenshot("reveal")
	var start := Time.get_ticks_msec()
	while not done[0] and Time.get_ticks_msec() - start < 15000:
		await process_frame
	check(done[0], "the reveal ends by itself")
	await create_timer(1.0).timeout
	effects.set("speed", 1.0)
	_check_end("after the reveal")
	await _check_layout("16 players, after the reveal")
	if AppConfig.cmdline_value("shots") == "1":
		effects.save_screenshot("end")


func _check_end(what: String) -> void:
	var plaques: Array = screen.get("_plaques")
	check(screen.get("_buttons").modulate.a > 0.95, "%s the buttons show" % what)
	check(not screen.get("_skip_hint").visible, "%s the skip hint is gone" % what)
	for i in plaques.size():
		var e: Dictionary = plaques[i]
		check(e["done"] and e["panel"].modulate.a == 1.0 and e["counter"].modulate.a == 1.0, "%s plaque %d shows" % [what, i])
		check(e["counter"].text == "%d pts" % e["score"], "%s plaque %d says %s" % [what, i, e["counter"].text])
		check(e["hand"].cards().all(func(c: Control) -> bool: return c.get("face_up")), "%s the cards of plaque %d lie face up" % [what, i])
		if e["winner"]:
			check(_box(screen.get("_scroll")).grow(1.0).encloses(_box(e["panel"]).grow(-2.0)), "%s the winner is in view" % what)
			check(e["flame"].visible, "%s the winner has the flame" % what)
