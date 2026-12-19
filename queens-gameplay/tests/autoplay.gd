extends SceneTree
## End-to-end bot: runs the real client (scenes/main.tscn, autoloads, screens)
## and plays through it by calling the screens' own input handlers, the same
## ones mouse input reaches. It does not test raw mouse events in card.gd.
##
##   godot --headless --path queens-gameplay -s res://tests/autoplay.gd -- \
##       --server=ws://localhost:8080 --profile=host --name=Host --autoplay=host --players=2
##   godot --headless --path queens-gameplay -s res://tests/autoplay.gd -- \
##       --server=ws://localhost:8080 --profile=g1 --name=Guest1 --autoplay=guest
##
## The host creates a public room named --room (default "Autoplay") for
## --players players; guests join the public room with that exact name. Everyone plays their turn card; the host calls QUEENS
## on its 4th play. After the result screen everyone presses "Play again" once;
## when the rematch reaches the selecting phase, the bot leaves and exits 0.
## Exit code 1 on timeout or any server error.

const Protocol = preload("res://scripts/protocol.gd")
const AppConfig = preload("res://scripts/app_config.gd")
const TIMEOUT_MSEC := 180000

var role := ""
var room_name := "Autoplay"
var players := 2
var main: Node
var plays := 0
var acted_version := -2
var played_again := false
## Ready is pressed once per lobby visit; later states may still show the old flag.
var ready_sent := false
var saw_result := false
var started := 0
var errors := 0
var finishing := false


func _initialize() -> void:
	role = AppConfig.cmdline_value("autoplay")
	var rn := AppConfig.cmdline_value("room")
	if not rn.is_empty():
		room_name = rn
	var p := AppConfig.cmdline_value("players")
	if not p.is_empty():
		players = int(p)
	main = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	started = Time.get_ticks_msec()
	var gs := root.get_node("GameState")
	gs.server_error.connect(func(code: String, text: String, req: String) -> void:
		errors += 1
		_log("SERVER ERROR %s (%s) for %s" % [code, text, req]))


func _process(_delta: float) -> bool:
	if finishing:
		return false
	if Time.get_ticks_msec() - started > TIMEOUT_MSEC:
		_log("TIMEOUT on screen %s" % main.get("_current_name"))
		_finish(1)
		return true
	var gs := root.get_node("GameState")
	var net := root.get_node("Network")
	if not net.is_connected_to_server():
		return false
	var screen: Node = main.get("_current")
	var name: String = main.get("_current_name")
	if screen == null:
		return false
	match name:
		"menu":
			_menu(screen, gs)
		"lobby":
			_lobby(screen, gs)
		"game":
			_game(screen, gs)
		"result":
			_result(screen, gs)
	return false


func _menu(screen: Node, gs: Node) -> void:
	if played_again:
		return
	if screen.get("_busy"):
		return
	if role == "host":
		screen.get("_room_name_edit").text = room_name
		var opt: OptionButton = screen.get("_max_players")
		opt.select(players - Protocol.MIN_PLAYERS)
		_log("create room")
		screen.call("_on_create")
	else:
		for r in gs.rooms:
			if Protocol.listed_name(r) == room_name and not Protocol.listed_in_game(r) \
					and Protocol.listed_players(r) < Protocol.listed_max_players(r):
				_log("join %s" % Protocol.listed_code(r))
				screen.call("_join", Protocol.listed_code(r))
				return
		screen.call("_request_rooms")


func _lobby(screen: Node, gs: Node) -> void:
	# "Play again" on the result screen already sent set_ready(true).
	if played_again or ready_sent:
		return
	var me: Dictionary = gs.player_info(gs.player_id)
	if me.is_empty() or Protocol.player_ready(me):
		return
	if role == "host" and gs.players().size() < players:
		return
	ready_sent = true
	_log("ready (%d players)" % gs.players().size())
	screen.call("_toggle_ready")


func _game(screen: Node, gs: Node) -> void:
	if gs.version == acted_version or not screen.get("_pending_id").is_empty():
		return
	var game: Dictionary = gs.game
	var phase := Protocol.phase(game)
	var hand_view = screen.get("_hand")
	if phase == Protocol.PHASE_SELECTING:
		if played_again:
			_log("rematch started, leaving")
			gs.leave_room()
			_finish(0)
			return
		if Protocol.hand_selection_done(gs.hand_of(gs.player_id)) or screen.get("_selection_sent"):
			return
		acted_version = gs.version
		var cards: Array = hand_view.cards()
		_log("select 2 cards")
		screen.call("_on_card_clicked", cards[0])
		screen.call("_on_card_clicked", cards[1])
	elif phase == Protocol.PHASE_PLAYING and gs.is_my_turn():
		acted_version = gs.version
		var step := Protocol.step(game)
		if step == Protocol.STEP_KING_REVEAL:
			_log("king reveal")
			screen.call("_on_card_clicked", hand_view.cards()[0])
			return
		var turn_card = hand_view.get_card(Protocol.turn_card_id(game))
		if turn_card == null:
			_log("FAIL: turn card %s not in hand view" % Protocol.turn_card_id(game))
			_finish(1)
			return
		if not turn_card.face_up:
			_log("FAIL: turn card is not face up")
			_finish(1)
			return
		plays += 1
		if role == "host" and plays >= 4:
			screen.call("_on_queens_pressed")
		var center: Control = screen.get("_center_slot")
		_log("play %s%s" % [Protocol.card_name({"suit": turn_card.suit, "rank": turn_card.rank}),
			" + QUEENS" if screen.get("_queens_armed") else ""])
		screen.call("_on_card_dropped", turn_card, center.get_global_rect().get_center())


func _result(screen: Node, gs: Node) -> void:
	if not saw_result:
		saw_result = true
		var res := Protocol.result(gs.game)
		var scores: Array = []
		for pr in Protocol.result_players(res):
			scores.append("%s=%d" % [gs.player_name(Protocol.result_player_id(pr)), Protocol.result_score(pr)])
		_log("RESULT %s winners=%s scores=%s title='%s'" % [Protocol.result_reason(res),
			Protocol.result_winners(res).map(func(id: String) -> String: return gs.player_name(id)),
			", ".join(scores), screen.get("_title").text])
	if not played_again:
		played_again = true
		_log("play again")
		screen.call("_on_again")


func _log(text: String) -> void:
	print("[autoplay %s %5.1fs] %s" % [role, (Time.get_ticks_msec() - started) / 1000.0, text])


func _finish(code: int) -> void:
	finishing = true
	if errors > 0 and code == 0:
		code = 1
	_log("exit %d (errors=%d)" % [code, errors])
	# Give the leave message a moment to go out before quitting.
	create_timer(0.3).timeout.connect(func() -> void: quit(code))
