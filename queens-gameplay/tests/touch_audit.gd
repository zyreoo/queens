extends SceneTree
## Walks every screen as a phone or tablet would show it and fails when an
## enabled control is smaller than 44 pt, a visible text smaller than 12 pt, or
## anything that matters sticks out of the safe area. Also plays the finger
## paths with real touch events: draw, discard, long press, Jack swap via the zoom.
## No server needed: the screens are fed fake rooms and games, and a small server in
## this process greets the client and records what it sends.
##
##   QUEENS_DEVICE=phone QUEENS_POINT_SCALE=2 QUEENS_WINDOW=1688x780 \
##   QUEENS_SAFE_AREA=47,0,47,21 QUEENS_QUALITY=mobile QUEENS_SHOT_DIR=/tmp/shots \
##   Godot --path queens-gameplay --windowed -s res://tests/touch_audit.gd -- \
##       --profile=audit --first-launch=1 --name=Alice --server=ws://127.0.0.1:18557 --port=18557 --shots=1
##
## tools/touch_audit.sh runs it at all the sizes we support.
## Exits 0 when every check passes, 1 otherwise.

const Protocol = preload("res://scripts/protocol.gd")
const Device = preload("res://scripts/device.gd")
const AppConfig = preload("res://scripts/app_config.gd")
const TutorialText = preload("res://scripts/tutorial/tutorial_text.gd")
const MIN_TEXT_PT := 11.95       # 22 px is 12.0 pt up to rounding
const ROOMS := [
	{"code": "ABC123", "name": "A room with a rather long name", "players": 1, "max_players": 4},
	{"code": "XYZ789", "name": "Bob's room", "players": 2, "max_players": 2},
	{"code": "QWE456", "name": "Cleo's room", "players": 2, "max_players": 4, "in_game": true}]
const LONG_NAME := "Maximiliana Longname"  # 20 characters, the limit

var failures := 0
var checks := 0
var main: Control
var gs: Node
var net: Node
var shots := false
var tcp := TCPServer.new()
var peers: Array[WebSocketPeer] = []
var greeted: Array[WebSocketPeer] = []


func _initialize() -> void:
	_run.call_deferred()


## The fake server.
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
			ws.send_text(JSON.stringify({"type": "hello", "protocol": Protocol.VERSION, "server": "fake", "features": ["bots", "kick", "quick_play", "snap", "emotes", "room_options"],
				"emotes": ["hi", "nice", "good_game", "oops", "hurry", "thinking"]}))
		while ws.get_available_packet_count() > 0:
			var msg: Dictionary = JSON.parse_string(ws.get_packet().get_string_from_utf8())
			var reply := {"request_id": msg.get("request_id", "")}
			if msg.type == "ping":
				reply["type"] = "pong"
			elif msg.type == "list_rooms":
				reply["type"] = "room_list"
				reply["rooms"] = ROOMS
			else:
				continue
			ws.send_text(JSON.stringify(reply))
	return false


func _check(ok: bool, what: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		print("[audit] FAIL: %s" % what)


func _run() -> void:
	shots = AppConfig.cmdline_value("shots") == "1"
	gs = root.get_node("GameState")
	net = root.get_node("Network")
	main = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	await _wait(1.3)
	_check(Device.is_touch(), "QUEENS_DEVICE is set")
	print("[audit] window %s, logical %s, target %d px, %s" % [root.size, main.size, Device.min_target(),
		"phone" if Device.is_phone() else "tablet"])

	await _first_launch()
	await _audit("menu_offline")
	_check(tcp.listen(int(AppConfig.cmdline_value("port")), "127.0.0.1") == OK, "fake server listens")
	net.retry_now()
	await _wait(1.0)
	_check(net.is_connected_to_server(), "connected to the fake server")
	await _audit("menu")
	await _keyboard()
	await _how_to_play()
	await _tap(_middle((main.get("_current") as Control).find_child("SettingsBtn", true, false)))
	await _wait(0.3)
	_check((main.get("_settings") as Control).visible, "Settings opens from the menu")
	await _audit("settings")
	root.propagate_notification(Node.NOTIFICATION_WM_GO_BACK_REQUEST)
	await _wait(0.2)
	_check(not (main.get("_settings") as Control).visible, "back closes the settings")
	main.open_settings()
	(main.get("_settings") as Control).find_children("*", "Button", true, false).filter(func(b: Button) -> bool: return b.text == "Privacy")[0].pressed.emit()
	await _wait(0.2)
	await _audit("settings_privacy")
	root.propagate_notification(Node.NOTIFICATION_WM_GO_BACK_REQUEST)
	await _wait(0.2)
	_check((main.get("_settings") as Control).visible and not (main.get("_settings") as Control).has_node("PrivacyDialog"), "back closes Privacy, then the settings")
	root.propagate_notification(Node.NOTIFICATION_WM_GO_BACK_REQUEST)
	await _wait(0.2)
	await _tap(_middle((main.get("_current") as Control).find_child("PrivacyBtn", true, false)))
	await _wait(0.3)
	await _audit("privacy")
	_check((main.get("_current") as Control).has_node("PrivacyDialog"), "Privacy opens from the menu")
	root.propagate_notification(Node.NOTIFICATION_WM_GO_BACK_REQUEST)
	await _wait(0.2)
	_check(not (main.get("_current") as Control).has_node("PrivacyDialog"), "back closes it")
	_check(not (main.get("_current") as Control).get("_quit_btn").is_visible_in_tree(), "no Quit on a touch device")
	ProjectSettings.set_setting("application/config/store_url", "https://example.com/queens")
	net.incompatible = true
	net.connection_state = net.State.DISCONNECTED
	await _wait(1.2)
	await _audit("update_required")
	var update := main.find_children("*", "Button", true, false).filter(func(b: Button) -> bool:
		return b.is_visible_in_tree() and b.text in ["Get the update", "Retry now"])
	_check(update.size() == 1 and update[0].text == "Get the update", "Update required offers the store")
	net.incompatible = false
	net.retry_now()
	await _wait(1.0)

	for n in [2, 4]:
		_lobby(n)
		await _wait(1.2)
		await _audit("lobby_%d" % n)
		if Device.is_phone():
			await _tap(_middle((main.get("_current") as Control).find_child("OptionsBtn", true, false)))
			await _wait(0.3)
			await _audit("lobby_%d_options" % n)
			root.propagate_notification(Node.NOTIFICATION_WM_GO_BACK_REQUEST)
			await _wait(0.1)
			_check(gs.in_room() and not (main.get("_current") as Control).get_node("TouchSheet").visible, "back closes the options, not the room")
		_game(n, 4, Protocol.STEP_DRAW)
		await _wait(1.6)
		await _audit("table_%d_draw" % n)
		_check_overlaps("table_%d_draw" % n)
		var table: Control = main.get("_current")
		await _tap(_middle(table.find_child("RulesBtn", true, false)))
		_check(tutorial().is_open(), "the rules open at the table")
		await _audit("table_%d_rules" % n)
		root.propagate_notification(Node.NOTIFICATION_WM_GO_BACK_REQUEST)
		await _wait(0.1)
		_check(not tutorial().is_open() and main.find_child("LeaveDialog", true, false) == null, "back closes the rules, not the game")
		await _tap(_middle(table.get("_emote_btn")))
		await _wait(0.3)
		_check((table.get("_emote_popup") as Control).visible, "Emote opens its list")
		await _audit("table_%d_emotes" % n)
		root.propagate_notification(Node.NOTIFICATION_WM_GO_BACK_REQUEST)
		await _wait(0.1)
		_check(not (table.get("_emote_popup") as Control).visible and main.find_child("LeaveDialog", true, false) == null, "back closes the emotes, not the game")
		table.get("_status").set_text_juicy(TutorialText.t("coach.jack.mine"), Color.GREEN)  # a long one
		await _wait(0.7)
		await _audit("table_%d_coach" % n)
		_check_overlaps("table_%d_coach" % n)
		table.set("_snap_armed", true)
		table.get("_status").set_text_juicy(Device.hint("", "Snap: tap your card that matches the centre card"), Color.GREEN)
		await _wait(0.7)  # the text pops in
		await _audit("table_%d_snap" % n)
		table.set("_snap_armed", false)
		_game(n, 7, Protocol.STEP_DECIDE)
		await _wait(1.6)
		await _audit("table_%d_decide_7_cards" % n)
		_check_overlaps("table_%d" % n)
		for cards in [0, 12]:  # snapped away; the most a player can snap up to
			_game(n, cards, Protocol.STEP_DECIDE)
			await _wait(1.2)
			await _audit("table_%d_decide_%d_cards" % [n, cards])
			_check_overlaps("table_%d_%d_cards" % [n, cards])
			if Device.is_phone():
				_check_hand(table.get("_hand"), "table_%d_%d_cards" % [n, cards])
		_game(n, 7, Protocol.STEP_JACK_SWAP)
		await _wait(1.0)
		await _jack(n)
		_result(n)
		await _wait(1.0)
		await _tap(main.size / 2.0)  # skip the reveal
		await _wait(1.0)
		await _audit("result_%d" % n)
		gs.game = {}
		gs.room = {}
		gs.player_id = ""
		gs.room_changed.emit()
		await _wait(0.3)
	await _touch_paths()

	print("[audit] %d checks, %d failed" % [checks, failures])
	quit(1 if failures > 0 else 0)


# --- the tutorial --------------------------------------------------------------------

func tutorial() -> Control:
	return main.get("_tutorial")


func _first_launch() -> void:
	_check(tutorial().has_node("FirstLaunch"), "the first launch offers to teach (--first-launch=1)")
	await _audit("first_launch")
	root.propagate_notification(Node.NOTIFICATION_WM_GO_BACK_REQUEST)
	await _wait(0.1)
	_check(not tutorial().is_open(), "back skips the offer")
	tutorial().start_practice()  # still offline: it waits
	await _audit("practice_wait")
	root.propagate_notification(Node.NOTIFICATION_WM_GO_BACK_REQUEST)
	await _wait(0.1)
	_check(not tutorial().is_open(), "back gives up the practice game")


func _how_to_play() -> void:
	await _tap(_middle((main.get("_current") as Control).find_child("RulesBtn", true, false)))
	var rules: Control = tutorial().get("_rules")
	_check(rules != null, "How to play opens from the menu")
	if rules == null:
		return
	for id in rules.PAGES:
		await _wait(0.3)
		_check(rules.page_id() == id, "Next goes to %s, on %s" % [id, rules.page_id()])
		await _audit("rules_" + id)
		if id != rules.PAGES.back():
			await _tap(_middle(rules.get("_next_btn")))
	root.propagate_notification(Node.NOTIFICATION_WM_GO_BACK_REQUEST)
	await _wait(0.1)
	_check(not tutorial().is_open(), "back closes How to play")


# --- the audit itself -------------------------------------------------------------

func _audit(label: String) -> void:
	await _wait(0.1)
	var inset := Device.safe_insets()
	var safe := Rect2(inset.left, inset.top, main.size.x - inset.left - inset.right, main.size.y - inset.top - inset.bottom).grow(1.0)
	var units_per_pt := Device.pt(1.0)
	_walk(root, label, safe, units_per_pt)
	if shots:
		root.get_node("Effects").save_screenshot(label)


func _walk(n: Node, label: String, safe: Rect2, units: float) -> void:
	if n is CanvasItem and not (n as CanvasItem).visible:
		return
	if n is CanvasLayer or n is SubViewport:
		return
	if n is Control:
		var c := n as Control
		var r := _rect(c)
		var where := "%s: %s %s" % [label, c.name, r]
		var small := minf(c.size.x, c.size.y) / units
		if _is_target(c):
			_check(small >= Device.MIN_TARGET_PT - 0.6, "%s is a %.0f pt target" % [where, small])
			if not _in_scroll(c):
				_check(safe.encloses(r.grow(-2.0)), "%s leaves the safe area %s" % [where, safe])
		var text := _text_of(c)
		if not text.is_empty() and c.is_visible_in_tree() and _alpha(c) > 0.05:
			var pt := c.get_theme_font_size("font_size") / units
			_check(pt >= MIN_TEXT_PT, "%s '%s' is %.1f pt" % [where, text, pt])
			if not _in_scroll(c):
				_check(safe.grow(4.0).encloses(r) or c.get_parent().name == "Logo", "%s '%s' leaves the safe area %s" % [where, text, safe])
	for c in n.get_children():
		_walk(c, label, safe, units)


## Things a player presses. The version label (hidden developer entry) is not one.
func _is_target(c: Control) -> bool:
	if c.name == "Version" or c is ScrollBar:
		return false
	if c is BaseButton or c is LineEdit or c is Slider:
		return c.is_visible_in_tree()
	if c.has_signal("dropped"):  # a card: big enough by its uncovered part
		return false
	return c.mouse_filter == Control.MOUSE_FILTER_STOP and c is PanelContainer and c.gui_input.get_connections().size() > 0


func _text_of(c: Control) -> String:
	if c is Label or c is Button:
		return str(c.get("text")).strip_edges()
	if c is LineEdit:
		return c.text if not c.text.is_empty() else c.placeholder_text
	return ""


func _in_scroll(c: Node) -> bool:
	while c != null:
		if c is ScrollContainer:
			return true
		c = c.get_parent()
	return false


func _alpha(c: CanvasItem) -> float:
	var a := 1.0
	var n: Node = c
	while n is CanvasItem:
		a *= (n as CanvasItem).modulate.a
		n = n.get_parent()
	return a


func _rect(c: Control) -> Rect2:
	var r := c.get_global_transform() * Rect2(Vector2.ZERO, c.size)
	var w := c.get_window()
	if w != null and w != root:  # a popup: its controls count from its own corner
		r.position += Vector2(w.position)
	return r


## Nothing on the phone table may lie on something else.
func _check_overlaps(label: String) -> void:
	var table: Control = main.get("_current")
	var parts := {"status": table.get("_status"), "deck": table.get("_deck"), "slot": table.get("_slot"),
		"pile": table.get("_pile"), "room chip": table.get("_left_panel"), "my plaque": table.get("_me_plaque"),
		"discard": table.get("_discard_btn"), "snap": table.get("_snap_btn"), "emote": table.get("_emote_btn"), "queens": table.get("_queens_btn"), "leave": table.get("_leave_btn")}
	for id in table.get("_seats"):
		parts["seat " + id] = table.get("_seats")[id]
	if table.get("_hand").count() > 0:
		parts["first card"] = table.get("_hand").cards().front()
		parts["last card"] = table.get("_hand").cards().back()
	var names := parts.keys().filter(func(k: String) -> bool: return (parts[k] as Control).is_visible_in_tree())
	for i in names.size():
		for j in range(i + 1, names.size()):
			var a := _rect(parts[names[i]]).grow(-2.0)
			var b := _rect(parts[names[j]]).grow(-2.0)
			if names[i] == "status":  # a wide label: only its text counts
				var w: float = table.get("_status").get_minimum_size().x
				a = Rect2(a.get_center().x - w / 2.0, a.position.y, w, a.size.y)
			if names[i] == "first card" and names[j] == "last card":
				continue
			_check(not a.intersects(b), "%s: %s %s overlaps %s %s" % [label, names[i], a, names[j], b])


## Every card of a hand must show a strip a finger can hit.
func _check_hand(hand: Control, label: String) -> void:
	var cards: Array = hand.cards()
	for i in cards.size():
		var w: float = cards[i].size.x
		if i + 1 < cards.size():
			w = minf(w, cards[i + 1].home_position.x - cards[i].home_position.x)
		var pt := w / Device.pt(1.0)
		_check(pt >= Device.MIN_TARGET_PT, "%s: card %d of %d shows only %.0f pt" % [label, i + 1, cards.size(), pt])


# --- fake rooms and games -------------------------------------------------------------

func _players(n: int) -> Array:
	var out: Array = []
	for i in n:
		out.append({"id": "p%d" % i, "name": ["Alice", LONG_NAME, "Bob", "Cleo"][i],
			"ready": i == 1, "connected": true, "is_bot": i == 3, "bot_level": "medium"})
	return out


func _lobby(n: int) -> void:
	gs.player_id = "p0"
	gs.game = {}
	gs.room = {"code": "ABC123", "name": "Alice's room", "host_id": "p0", "max_players": 4, "public": true,
		"phase": "lobby", "players": _players(n), "options": {"turn_seconds": 30.0, "fill_with_bots": true,
			"bot_level": "medium", "snap": true, "hand_size": 4.0, "failed_call_penalty": 10.0, "no_queens_first_lap": false}}
	gs.room_changed.emit()


func _hand(i: int, cards: int, faces := false) -> Dictionary:
	var out: Array = []
	for k in cards:
		var c := {"id": "c%d_%d" % [i, k]}
		if faces:
			c.merge({"suit": ["Hearts", "Spades", "Clubs", "Diamonds"][k % 4], "rank": 1 + (k * 5 + i) % 13})
		out.append(c)
	return {"player_id": "p%d" % i, "cards": out, "selection_done": true}


func _game(n: int, cards: int, step: String) -> void:
	var hands: Array = []
	for i in n:
		hands.append(_hand(i, cards))
	gs.game = {"phase": "playing", "step": step, "turn_player_id": "p0", "deck_count": 31,
		"center_card": {"id": "x1", "suit": "Hearts", "rank": 11}, "hands": hands, "final_turns_left": -1,
		"queens_called_by": "", "last_action": {}}
	if step == Protocol.STEP_DECIDE:
		gs.game["drawn_card"] = {"id": "d1", "suit": "Clubs", "rank": 12}
	gs.room["phase"] = "in_game"
	gs.version += 1
	gs.game_changed.emit()


func _result(n: int) -> void:
	var players: Array = []
	for i in n:
		var h := _hand(i, 6, true)
		h["score"] = 10 + i * 12
		h["hand"] = h["cards"]
		players.append(h)
	gs.game["phase"] = "finished"
	gs.game["result"] = {"reason": "queens", "winners": ["p0"], "called_by": "p1", "players": players}
	gs.version += 1
	gs.game_changed.emit()


# --- fingers ----------------------------------------------------------------------------

func _wait(s: float) -> void:
	await create_timer(s).timeout


## A finger in logical coordinates, through the same path as a real one.
func _touch(at: Vector2, pressed: bool) -> void:
	var e := InputEventScreenTouch.new()
	e.position = root.get_final_transform() * at
	e.pressed = pressed
	Input.parse_input_event(e)
	Input.flush_buffered_events()


func _drag(from: Vector2, to: Vector2) -> void:
	var e := InputEventScreenDrag.new()
	e.position = root.get_final_transform() * to
	e.relative = root.get_final_transform().basis_xform(to - from)
	Input.parse_input_event(e)
	Input.flush_buffered_events()


func _tap(at: Vector2, hold := 0.05, wobble := Vector2.ZERO) -> void:
	_touch(at, true)
	await _wait(hold)
	if wobble != Vector2.ZERO:
		_drag(at, at + wobble)
		await _wait(0.03)
	_touch(at + wobble, false)
	await _wait(0.1)


func _middle(c: Control) -> Vector2:
	return _rect(c).get_center()


func _keyboard() -> void:
	OS.set_environment("QUEENS_KEYBOARD", "200")
	var screen: Control = main.get("_current")
	var code: LineEdit = screen.get("_code_edit")
	code.grab_focus()
	await _wait(0.8)
	var keyboard_top := main.size.y - Device.keyboard_height()
	_check(_rect(code).end.y <= keyboard_top + 1.0, "the code field (%.0f) is above the keyboard (%.0f)" % [_rect(code).end.y, keyboard_top])
	if shots:
		root.get_node("Effects").save_screenshot("menu_keyboard")
	code.text = "ab"
	code.caret_column = 1
	code.insert_text_at_caret("x")
	code.text_changed.emit(code.text)
	_check(code.text == "AXB" and code.caret_column == 2, "codes turn upper case and keep the caret (%s, %d)" % [code.text, code.caret_column])
	code.text = ""
	code.release_focus()
	OS.set_environment("QUEENS_KEYBOARD", "")
	await _wait(0.6)
	_check(is_zero_approx((main.get("_screen_host") as Control).position.y), "the screen comes back down")


func _jack(n: int) -> void:
	var table: Control = main.get("_current")
	table._render()
	_check_hand(table.get("_hand"), "table_%d" % n)
	var mine: Control = table.get("_hand").cards()[2]
	await _tap(_rect(mine).position + Vector2(40, 100), 0.08, Vector2(14, 3))
	_check(table.get("_jack_pick") == "c0_2", "Jack: a wobbly tap picks my card (%s)" % table.get("_jack_pick"))
	var touch: Control = table.get("_touch")
	if n == 2:
		_check(touch.is_zoomed(), "one rival: the zoom opens by itself")
	else:
		_check(not touch.is_zoomed(), "several rivals: choose one first")
		await _wait(0.6)  # the new status text pops in
		await _audit("table_4_jack")
		await _tap(_middle(table.get("_seats")["p1"]))
		_check(touch.is_zoomed(), "a tap on the plaque opens the zoom")
	await _wait(0.4)
	var zoom: Control = touch.get("_zoom")
	if zoom != null:
		var view: Control = zoom.find_children("*", "", true, false).filter(func(c: Node) -> bool: return c.has_method("card_global_center"))[0]
		_check_hand(view, "zoom_%d" % n)
		var ids: Array = view.cards().map(func(c: Control) -> String: return c.card_id)
		_check(ids == table.get("_seats")["p1"].hand_view.cards().map(func(c: Control) -> String: return c.card_id), "the zoom keeps the card order")
		await _audit("table_%d_zoom" % n)
		await _tap(Vector2(main.size.x / 2.0, main.size.y - 20.0))
		_check(not touch.is_zoomed(), "a tap outside closes the zoom")
		_check(table.get("_jack_pick") == "c0_2", "and keeps my pick")
		table._render()
		_check(not touch.is_zoomed(), "a dismissed zoom does not reopen by itself")
		await _tap(_middle(table.get("_seats")["p1"]))
		await _wait(0.4)
		zoom = touch.get("_zoom")
		view = zoom.find_children("*", "", true, false).filter(func(c: Node) -> bool: return c.has_method("card_global_center"))[0]
		var got: Array = []
		var note := func(type: String, data: Dictionary) -> void: got.append([type, data])
		table.intent_sent.connect(note)
		await _tap(_rect(view.cards()[3]).position + Vector2(40, 110))
		_check(got.size() == 1 and str(got[0][1]).contains("c1_3") and str(got[0][1]).contains("c0_2"), "a zoomed card sends the swap: %s" % [got])


func _touch_paths() -> void:
	_lobby(2)
	_game(2, 4, Protocol.STEP_DRAW)
	await _wait(1.6)
	var table: Control = main.get("_current")
	table._render()
	var got: Array = []
	table.intent_sent.connect(func(type: String, data: Dictionary) -> void: got.append(type))
	var queens: Button = table.get("_queens_btn")
	await _tap(_middle(table.get("_leave_btn")), 0.8)
	_check((table.get("_leave_timer") as Timer).is_stopped(), "a long press on Leave shows the hint and does not press it")
	_check((main.get("_toast") as Label).visible, "the hint is a toast")
	await _tap(_middle(queens))
	_check(table.get("_queens_armed"), "a tap arms QUEENS")
	await _tap(_middle(table.get("_deck")))
	_check(got == [Protocol.C_DRAW_CARD], "a tap on the deck draws: %s" % [got])
	table._clear_pending()
	_game(2, 4, Protocol.STEP_DECIDE)
	await _wait(1.2)
	got.clear()
	await _tap(_middle(table.get("_discard_btn")))
	_check(got == [Protocol.C_DISCARD_DRAWN], "Discard works: %s" % [got])
	table._clear_pending()
	table._render()
	await _wait(0.2)
	got.clear()
	# Drag the drawn card onto the second card of my hand.
	var from := _middle(table.get("_drawn_card"))
	var to := _middle(table.get("_hand").cards()[1])
	_touch(from, true)
	await _wait(0.05)
	for i in 10:
		_drag(from.lerp(to, i / 10.0), from.lerp(to, (i + 1) / 10.0))
		await _wait(0.02)
	_touch(to, false)
	await _wait(0.2)
	_check(got == [Protocol.C_SWAP_DRAWN], "dragging the drawn card swaps it: %s" % [got])
	var hovered := root.gui_get_hovered_control()
	_check(hovered == null, "nothing stays hovered after the finger left (%s)" % [hovered])
