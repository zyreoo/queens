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
## --players players; guests join the public room with that exact name. On each
## turn a bot draws, then discards (always for J/Q/K, so the King peek and Jack
## swap get exercised) or swaps the drawn card into its hand; the host calls
## QUEENS on its --queens-after turn (default 4). After the result screen everyone presses "Play again" once;
## when the rematch reaches the selecting phase, the bot exits 0.
## Exit code 1 on timeout or any server error.

const Protocol = preload("res://scripts/protocol.gd")
const AppConfig = preload("res://scripts/app_config.gd")
const TIMEOUT_MSEC := 85000

var role := ""
var room_name := "Autoplay"
var players := 2
## The host calls QUEENS on this turn (--queens-after=N).
var queens_after := 4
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
var seen: Dictionary = {}
var last_list_request := 0
var last_screen := ""
## The server allows about 10 messages a second; pause between game actions.
const ACTION_GAP_MSEC := 150
var next_action_at := 0


func _initialize() -> void:
	role = AppConfig.cmdline_value("autoplay")
	var rn := AppConfig.cmdline_value("room")
	if not rn.is_empty():
		room_name = rn
	var p := AppConfig.cmdline_value("players")
	if not p.is_empty():
		players = int(p)
	var qa := AppConfig.cmdline_value("queens-after")
	if not qa.is_empty():
		queens_after = int(qa)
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
	if name != last_screen:
		last_screen = name
		_log("screen %s (game %s, room %s, v%d, ack=%s)" % [name, Protocol.phase(gs.game),
			Protocol.room_phase(gs.room), gs.version, gs.result_acknowledged])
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
		# The server pushes list updates; ask again at most once a second.
		if Time.get_ticks_msec() - last_list_request > 1000:
			last_list_request = Time.get_ticks_msec()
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
	if gs.version == acted_version or not screen.get("_pending_rid").is_empty():
		return
	if Time.get_ticks_msec() < next_action_at or screen.get("_drawn_flying"):
		return
	next_action_at = Time.get_ticks_msec() + ACTION_GAP_MSEC
	var game: Dictionary = gs.game
	var phase := Protocol.phase(game)
	var hand_view = screen.get("_hand")
	if phase == Protocol.PHASE_SELECTING:
		if played_again:
			# Do not leave_room here: that would abandon the rematch for the
			# bots that have not seen it start yet. Quitting closes the socket;
			# the server frees the seat after its reconnect grace.
			_log("rematch started, exiting (seen: %s)" % str(seen))
			_finish(0)
			return
		if Protocol.hand_selection_done(gs.hand_of(gs.player_id)) or screen.get("_selection_sent"):
			return
		acted_version = gs.version
		var cards: Array = hand_view.cards()
		_log("select 2 cards")
		screen.call("_on_hand_card_clicked", cards[0])
		screen.call("_on_hand_card_clicked", cards[1])
	elif phase == Protocol.PHASE_PLAYING and gs.is_my_turn():
		acted_version = gs.version
		var step := Protocol.step(game)
		var hand_cards: Array = hand_view.cards()
		if step == Protocol.STEP_DRAW:
			plays += 1
			if role == "host" and plays >= queens_after and Protocol.queens_called_by(game).is_empty():
				_log("call QUEENS")
				screen.call("_on_queens_pressed")
				screen.call("_on_queens_pressed")
				_count("queens")
			else:
				_log("draw")
				screen.call("_on_deck_pressed")
		elif step == Protocol.STEP_DECIDE:
			var drawn = screen.get("_drawn_card")
			if drawn == null or not drawn.face_up:
				_log("FAIL: drawn card missing or not face up for its owner")
				_finish(1)
				return
			var name := Protocol.card_name({"suit": drawn.suit, "rank": drawn.rank})
			# Discard specials (to exercise King/Jack/Queen) and every other card;
			# swap the rest into the hand.
			if drawn.rank >= 11 or plays % 2 == 0:
				_log("discard %s" % name)
				_count("discard")
				var pile: Rect2 = screen.get("_pile").get_drop_rect()
				screen.call("_on_drawn_dropped", drawn, pile.get_center())
			else:
				var target = hand_cards[plays % hand_cards.size()]
				_count("swap")
				if plays % 4 == 1:
					_log("swap %s into the hand (click, click)" % name)
					screen.call("_on_hand_card_clicked", target)
					screen.call("_on_hand_card_clicked", target)
				else:
					_log("swap %s into the hand (drag)" % name)
					screen.call("_on_drawn_dropped", drawn, target.get_global_rect().get_center())
		elif step == Protocol.STEP_KING_PEEK:
			_log("king peek")
			_count("king")
			screen.call("_on_hand_card_clicked", hand_cards[0])
		elif step == Protocol.STEP_JACK_SWAP:
			var opp: String = gs.opponents()[0]
			var seat = screen.get("_seats")[opp]
			var targets: Array = seat.hand_view.cards()
			_log("jack swap with %s" % gs.player_name(opp))
			_count("jack")
			screen.call("_on_hand_card_clicked", hand_cards[0])
			screen.call("_on_seat_card_clicked", seat, targets[targets.size() - 1])


func _count(kind: String) -> void:
	seen[kind] = int(seen.get(kind, 0)) + 1


func _result(screen: Node, gs: Node) -> void:
	if not saw_result:
		saw_result = true
		var res := Protocol.result(gs.game)
		var scores: Array = []
		for pr in Protocol.result_players(res):
			scores.append("%s=%d" % [gs.player_name(Protocol.result_player_id(pr)), Protocol.result_score(pr)])
		_log("RESULT %s winners=%s scores=%s" % [Protocol.result_reason(res),
			Protocol.result_winners(res).map(func(id: String) -> String: return gs.player_name(id)),
			", ".join(scores)])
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
