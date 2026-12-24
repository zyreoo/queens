extends "res://tests/table_bot.gd"
## The host of the game that tools/store_shots.sh photographs for the store page.
## It plays through the real screens like tests/table_bot.gd, with three changes:
## it remembers the cards it has been shown, so that it snaps and calls QUEENS
## when a careful player would, and it keeps pictures of the moments a store page
## needs: menu, lobby, table, king peek, snap, QUEENS call, final round, result.
## Pictures are held in memory and written at the end, because writing a PNG stops
## the animation it is meant to show.
##   --out=DIR          where the PNG files go
##   --menu-wait=S      seconds on the menu first, so its room list can fill (default 7)
##   --call-at=N        call QUEENS when the known hand is worth N points or less (default 9)

var out := ""
var menu_wait := 7.0
var call_at := 9
var known := {}  # card id -> card with its face
var pictures: Array = []  # [name, Image]
var seen_shots := {}
var last_action_key := ""
var lobby_at := 0
var result_at := 0


func _initialize() -> void:
	out = AppConfig.cmdline_value("out")
	var w := AppConfig.cmdline_value("menu-wait")
	menu_wait = float(w) if not w.is_empty() else menu_wait
	var c := AppConfig.cmdline_value("call-at")
	call_at = int(c) if not c.is_empty() else call_at
	super()
	root.get_node("GameState").peeked.connect(func(_reason: String, cards: Array) -> void:
		for card in cards:
			known[Protocol.card_id(card)] = card)


func _take(tag: String, delay: float = 0.0) -> void:
	if delay > 0.0:
		await create_timer(delay).timeout
	RenderingServer.force_draw()  # macOS stops drawing a window that is covered
	pictures.append(["%02d_%s" % [pictures.size() + 1, tag], root.get_texture().get_image()])


## The first `limit` times something happens.
func _some(tag: String, limit: int, delays: Array) -> void:
	seen_shots[tag] = int(seen_shots.get(tag, 0)) + 1
	if seen_shots[tag] > limit:
		return
	for d in delays:
		_take("%s_%d_%dms" % [tag, seen_shots[tag], int(d * 1000)], d)


func _menu(screen: Node, gs: Node) -> void:
	if Time.get_ticks_msec() - started < int(menu_wait * 1000.0):
		return
	if not seen_shots.has("rooms_asked"):
		seen_shots["rooms_asked"] = 1
		screen.call("_request_rooms")
		menu_wait += 1.5
		return
	# The footer names the server ("Connected to ws://127.0.0.1..."): not for a store page.
	(screen.get("_status") as Control).modulate.a = 0.0
	if not seen_shots.has("menu"):
		screen.get("_room_name_edit").text = room_name
		_some("menu", 1, [0.1])
		create_timer(0.6).timeout.connect(func() -> void: seen_shots["menu_done"] = true)
	if seen_shots.has("menu_done"):
		super(screen, gs)


func _lobby(screen: Node, gs: Node) -> void:
	if gs.players().size() < players:
		return
	if lobby_at == 0:
		lobby_at = Time.get_ticks_msec()
		_some("lobby", 1, [1.0, 2.4])
	if Time.get_ticks_msec() - lobby_at > 3200:
		super(screen, gs)


func _on_game_changed() -> void:
	super()
	var gs := root.get_node("GameState")
	var game: Dictionary = gs.game
	if game.is_empty():
		return
	_learn(gs.hand_of(gs.player_id))
	var drawn := Protocol.drawn_card(game)
	if not drawn.is_empty() and Protocol.card_has_face(drawn):
		known[Protocol.card_id(drawn)] = drawn
	var a := Protocol.last_action(game)
	var key := str(a) + str(gs.version if Protocol.action_type(a).is_empty() else 0)
	if key == last_action_key:
		return
	last_action_key = key
	match Protocol.action_type(a):
		Protocol.ACTION_SNAP:
			_some("snap_right" if Protocol.action_correct(a) else "snap_wrong", 3, [0.08, 0.14, 0.22])
		Protocol.ACTION_CALL_QUEENS:
			_some("queens", 1, [0.25, 0.6, 1.0, 1.5])
		_:
			if gs.is_my_turn():
				_some("my_turn", 10, [0.9])
			elif not Protocol.queens_called_by(game).is_empty():
				_some("final_round", 4, [0.8])


func _learn(hand: Dictionary) -> void:
	for c in Protocol.hand_cards(hand):
		if Protocol.card_has_face(c):
			known[Protocol.card_id(c)] = c


func _game(screen: Node, gs: Node) -> void:
	var game: Dictionary = gs.game
	if Protocol.phase(game) != Protocol.PHASE_PLAYING:
		super(screen, gs)
		return
	if _try_snap(screen, gs):
		return
	var mine := Protocol.hand_cards(gs.hand_of(gs.player_id))
	if gs.is_my_turn() and not act_pending and Protocol.step(game) == Protocol.STEP_DRAW:
		queens_after = draws + 1 if _ready_to_call(game, mine) else 0
	if gs.is_my_turn() and Protocol.step(game) == Protocol.STEP_DECIDE:
		_decide(screen, gs, mine)
		return
	super(screen, gs)


## Throw in a card I know has the centre card's rank.
func _try_snap(screen: Node, gs: Node) -> bool:
	if not gs.snap_open() or not str(screen.get("_pending_rid")).is_empty():
		return false
	var centre := Protocol.center_card(gs.game)
	for node in screen.get("_hand").cards():
		var c: Dictionary = known.get(node.card_id, {})
		if c.is_empty() or Protocol.card_rank(c) != Protocol.card_rank(centre) or Protocol.card_rank(c) == 12:
			continue
		var tag := "snapped_%s" % Protocol.card_id(centre)
		if seen_shots.has(tag):
			return false
		seen_shots[tag] = 1
		_log("snap %s on %s" % [Protocol.card_name(c), Protocol.card_name(centre)])
		screen.call("_on_snap_pressed")
		_take("snap_armed")
		create_timer(0.35).timeout.connect(func() -> void:
			if is_instance_valid(node):
				screen.call("_on_hand_card_clicked", node))
		return true
	return false


func _ready_to_call(game: Dictionary, mine: Array) -> bool:
	if not Protocol.can_call_queens(game):
		return false
	var total := 0
	for c in mine:
		var k: Dictionary = known.get(Protocol.card_id(c), {})
		if k.is_empty():
			return false
		total += Protocol.card_points(k)
	return total <= call_at


## Put a low card in place of an unknown or the worst known one, discard the rest.
func _decide(screen: Node, gs: Node, mine: Array) -> void:
	if gs.version == acted_version or not str(screen.get("_pending_rid")).is_empty():
		return
	if not act_pending:
		act_pending = true
		act_at_msec = Time.get_ticks_msec() + int(act_delay * 1000.0)
		return
	var drawn: Control = screen.get("_drawn_card")
	if Time.get_ticks_msec() < act_at_msec or drawn == null or not drawn.face_up or screen.get("_drawn_flying") == true:
		return
	act_pending = false
	acted_version = gs.version
	var card := Protocol.drawn_card(gs.game)
	var points := Protocol.card_points(card)
	var worst := ""
	var worst_points := points
	for c in mine:
		var k: Dictionary = known.get(Protocol.card_id(c), {})
		var p := 7 if k.is_empty() else Protocol.card_points(k)
		if p > worst_points:
			worst_points = p
			worst = Protocol.card_id(c)
	for node in screen.get("_hand").cards():
		if node.card_id == worst:
			_log("keep %s" % Protocol.card_name(card))
			known[Protocol.card_id(card)] = card
			screen.call("_on_drawn_dropped", drawn, node.global_position + node.size / 2.0)
			return
	_log("discard %s" % Protocol.card_name(card))
	screen.call("_on_drawn_dropped", drawn, screen.get("_pile").get_drop_rect().get_center())


func _result(_screen: Node, gs: Node) -> void:
	if result_at == 0:
		result_at = Time.get_ticks_msec()
		_some("result", 1, [7.0, 10.0, 13.0])
	elif Time.get_ticks_msec() - result_at > 22000:
		_log("winners %s, called by %s, scores %s" % [
			Protocol.result_winners(Protocol.result(gs.game)).map(func(id: String) -> String: return gs.player_name(id)),
			gs.player_name(Protocol.result_called_by(Protocol.result(gs.game))),
			Protocol.result_players(Protocol.result(gs.game)).map(func(p: Dictionary) -> int: return Protocol.result_score(p))])
		_save()
		_finish(0)


func _save() -> void:
	DirAccess.make_dir_recursive_absolute(out)
	var write := func(i: int) -> void:
		(pictures[i][1] as Image).save_png("%s/%s.png" % [out, pictures[i][0]])
	WorkerThreadPool.wait_for_group_task_completion(WorkerThreadPool.add_group_task(write, pictures.size()))
	_log("%d pictures in %s" % [pictures.size(), out])
