extends SceneTree
## Table e2e bot for protocol v2: runs the real client (scenes/main.tscn with
## its autoloads and screens) and plays through the table screen's own input
## handlers, so the UI path is exercised, not just the wire.
##
##   Godot --path queens-gameplay -s res://tests/table_bot.gd -- \
##       --server=ws://localhost:8080 --profile=host --name=Alice --bot=host --players=2
##   Godot --headless --path queens-gameplay -s res://tests/table_bot.gd -- \
##       --server=ws://localhost:8080 --profile=g1 --name=Bob --bot=guest
##
## Host creates a public room named --room ("TableBot"); guests join it by
## name. Everyone picks 2 cards, then on their turn: draw, then discard the
## drawn card (so Kings/Jacks/Queens trigger) or, every 3rd turn, swap it for
## the first hand card. King: peek at the first card. Jack: swap the first
## own card with the first card of the next opponent. --queens-after=N makes
## this bot call QUEENS on its N-th draw step (0 = never).
## --ai=N makes the host add N server bots in the lobby (--players counts them).
## --quick=1 uses Quick Play instead of creating / joining a room.
## --fill=1 (host) turns on the room option "fill with bots" and plays alone.
## --rematch=first|second (with --quick=1, one client of each): after the result
## both go back to the lobby of the Quick Play table, which has no host, check
## that nobody is offered a host control, and start the next game with Ready.
## Prints "REMATCH ok" when that game starts.
## --options=JSON (host) sets room options in the lobby, e.g. {"queen_mode":"draw2"}.
## --until=ACTION plays without calling QUEENS until somebody did that
## (last_action.type, e.g. queen_pick), then calls it; fails if it never came.
## --shots=1 saves a screenshot (Effects.save_screenshot) ~0.7 s after every
## state change and after the final animations, named by phase/step.
## --act-delay=S waits S seconds before acting (lets animations play).
## Exits 0 when the game finishes (result screen), 1 on timeout, server error or
## a game that ended "abandoned".

const Protocol = preload("res://scripts/protocol.gd")
const AppConfig = preload("res://scripts/app_config.gd")
const TIMEOUT_MSEC := 420000

var role := ""
var room_name := "TableBot"
var players := 2
var ai := 0
var quick := false
var fill := false
var rematch := ""
var options := {}
var options_sent := false
var until_action := ""
var actions_seen := {}
var results := 0
var again_sent := false
var lobby_checked := false
var ai_sent := 0
var queens_after := 0
var shots := false
var act_delay := 1.2
var main: Node
var acted_version := -2
var ready_at_msec := 0           # the last press of READY
var started := 0
var errors := 0
var finishing := false
var draws := 0
var decisions := 0
var last_shot_version := -1
var shot_index := 0
var seen_effects := {}
var act_at_msec := 0
var act_pending := false
var next_list_msec := 0


func _initialize() -> void:
	role = AppConfig.cmdline_value("bot")
	var rn := AppConfig.cmdline_value("room")
	if not rn.is_empty():
		room_name = rn
	var p := AppConfig.cmdline_value("players")
	if not p.is_empty():
		players = int(p)
	var q := AppConfig.cmdline_value("queens-after")
	if not q.is_empty():
		queens_after = int(q)
	quick = AppConfig.cmdline_value("quick") == "1"
	fill = AppConfig.cmdline_value("fill") == "1"
	rematch = AppConfig.cmdline_value("rematch")
	until_action = AppConfig.cmdline_value("until")
	var o: Variant = JSON.parse_string(AppConfig.cmdline_value("options")) if not AppConfig.cmdline_value("options").is_empty() else {}
	options = o if o is Dictionary else {}
	for key in options:  # JSON numbers are floats here, the server wants whole ones
		if options[key] is float:
			options[key] = int(options[key])
	ai = int(AppConfig.cmdline_value("ai"))
	shots = AppConfig.cmdline_value("shots") == "1"
	var d := AppConfig.cmdline_value("act-delay")
	if not d.is_empty():
		act_delay = float(d)
	main = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	started = Time.get_ticks_msec()
	var gs := root.get_node("GameState")
	gs.server_error.connect(func(code: String, text: String, req: String) -> void:
		errors += 1
		_log("SERVER ERROR %s (%s) for %s" % [code, text, req]))
	gs.game_changed.connect(_on_game_changed)


func _on_game_changed() -> void:
	var gs := root.get_node("GameState")
	if gs.game.is_empty():
		return
	var game: Dictionary = gs.game
	var a := Protocol.last_action(game)
	actions_seen[Protocol.action_type(a)] = true
	var tag := "%s_%s" % [Protocol.phase(game), Protocol.step(game)]
	if Protocol.action_type(a) == Protocol.ACTION_DISCARD and Protocol.action_effect(a) != Protocol.EFFECT_NONE:
		tag += "_" + Protocol.action_effect(a)
		seen_effects[Protocol.action_effect(a)] = true
	elif not Protocol.action_type(a).is_empty():
		tag += "_" + Protocol.action_type(a)
	if not Protocol.queens_called_by(game).is_empty():
		tag += "_queens"
	if gs.is_my_turn():
		tag += "_mine"
	if shots:
		var v: int = gs.version
		create_timer(0.75).timeout.connect(func() -> void:
			if gs.version == v and not finishing:
				_shot(tag))


func _shot(tag: String) -> void:
	shot_index += 1
	var fx := root.get_node("Effects")
	fx.save_screenshot("%02d_%s" % [shot_index, tag])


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
	var sname: String = main.get("_current_name")
	if screen == null:
		return false
	match sname:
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
	if screen.get("_busy"):
		return
	if quick:
		_log("quick play")
		screen.call("_on_quick_play")
	elif role == "host":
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
		if Time.get_ticks_msec() >= next_list_msec:
			next_list_msec = Time.get_ticks_msec() + 2000
			screen.call("_request_rooms")


## The lobby of a Quick Play table after its game: room.host_id is empty.
func _lobby_again(screen: Node, gs: Node) -> void:
	if lobby_checked:
		return
	lobby_checked = true
	var problems: Array = []
	if not Protocol.room_host(gs.room).is_empty():
		problems.append("the table has a host: %s" % Protocol.room_host(gs.room))
	if gs.players().any(func(p: Dictionary) -> bool: return Protocol.player_is_host(p)):
		problems.append("a player has is_host")
	if gs.is_host() or gs.is_queued():
		problems.append("is_host %s, is_queued %s" % [gs.is_host(), gs.is_queued()])
	if screen.get("_add_bot_btn").visible:
		problems.append("ADD BOT is shown")
	for key in screen.get("_option_controls"):
		if not (screen.get("_option_controls")[key] is Label):
			problems.append("option %s can be edited" % key)
	if (screen.get("_option_controls") as Dictionary).is_empty():
		problems.append("the options are not shown at all")
	for b in screen.find_children("*", "Button", true, false):
		if b.text in ["Kick", "Remove", "Sure?"]:
			problems.append("a %s button is shown" % b.text)
	for l in screen.find_children("*", "Label", true, false):
		if l.text.contains("♛"):
			problems.append("somebody wears the crown")
	var ready_btn: Button = screen.get("_ready_btn")
	if not ready_btn.visible or ready_btn.disabled:
		problems.append("READY cannot be pressed")
	if not problems.is_empty():
		_log("FAIL: lobby without a host: %s" % ", ".join(problems))
		_finish(1)
		return
	_log("lobby without a host: %d players, no host controls, no crown" % gs.players().size())
	if rematch == "second":
		_log("ready for the next game")
		ready_btn.pressed.emit()


func _lobby(screen: Node, gs: Node) -> void:
	if results > 0 and not rematch.is_empty():
		_lobby_again(screen, gs)
		return
	# The host changing an option clears READY for everybody: then press it again.
	if gs.is_queued() or (ready_at_msec > 0 and Time.get_ticks_msec() < ready_at_msec + 2000):
		return
	if fill and Protocol.room_options(gs.room).get("fill_with_bots") != true:
		var box: CheckBox = screen.get("_option_controls")["fill_with_bots"]
		if not box.button_pressed:
			_log("turn on fill with bots")
			box.button_pressed = true
		return
	if role == "host" and not options.is_empty():
		var now := Protocol.room_options(gs.room)
		if not options_sent:
			options_sent = true
			_log("set options %s" % options)
			root.get_node("Network").send(Protocol.set_options(options))
		if errors > 0:
			_finish(1)
			return
		if options.keys().any(func(k: String) -> bool: return now.get(k) != options[k]):
			return
	var me: Dictionary = gs.player_info(gs.player_id)
	if me.is_empty() or Protocol.player_ready(me):
		return
	# Adding a bot clears the ready flags: add them all before getting ready.
	if role == "host" and ai_sent < ai:
		if gs.players().size() >= players - ai + ai_sent:
			ai_sent += 1
			_log("add bot %d" % ai_sent)
			screen.get("_add_bot_btn").pressed.emit()
		return
	if role == "host" and not fill and gs.players().size() < players:
		return
	ready_at_msec = Time.get_ticks_msec()
	_log("ready (%d players)" % gs.players().size())
	screen.call("_toggle_ready")


func _game(screen: Node, gs: Node) -> void:
	if results > 0 and not rematch.is_empty():
		if not lobby_checked:
			_log("FAIL: the next game started before the lobby was seen")
			_finish(1)
			return
		_log("REMATCH ok: Ready started game %d at a table without a host" % (Protocol.room_games_played(gs.room) + 1))
		_finish(0)
		return
	if gs.version == acted_version or not str(screen.get("_pending_rid")).is_empty():
		return
	var game: Dictionary = gs.game
	var phase := Protocol.phase(game)
	var hand_view = screen.get("_hand")
	if phase == Protocol.PHASE_SELECTING:
		if Protocol.hand_selection_done(gs.hand_of(gs.player_id)) or screen.get("_selection_sent"):
			return
		var cards: Array = hand_view.cards()
		if cards.size() < 2:
			return
		if not act_pending:
			act_pending = true
			act_at_msec = Time.get_ticks_msec() + int(act_delay * 1000.0)
			return
		if Time.get_ticks_msec() < act_at_msec:
			return
		act_pending = false
		acted_version = gs.version
		_log("select 2 cards")
		screen.call("_on_hand_card_clicked", cards[0])
		screen.call("_on_hand_card_clicked", cards[1])
		return
	if phase != Protocol.PHASE_PLAYING or not gs.is_my_turn():
		act_pending = false
		return
	# Let the previous animation / banner play before acting.
	if not act_pending:
		act_pending = true
		act_at_msec = Time.get_ticks_msec() + int(act_delay * 1000.0)
		return
	if Time.get_ticks_msec() < act_at_msec:
		return
	# The drawn card turns over when it lands. A busy machine can be slower than
	# act_delay, so wait for it, but not forever: a stuck card must fail below.
	if screen.get("_drawn_flying") == true and Time.get_ticks_msec() < act_at_msec + 3000:
		return
	act_pending = false
	acted_version = gs.version
	var step := Protocol.step(game)
	match step:
		Protocol.STEP_DRAW:
			draws += 1
			if (actions_seen.has(until_action) if not until_action.is_empty() else queens_after > 0 and draws >= queens_after) \
					and Protocol.can_call_queens(game) and Protocol.queens_called_by(game).is_empty():
				_log("call QUEENS (press twice)")
				screen.call("_on_queens_pressed")
				screen.call("_on_queens_pressed")
			else:
				_log("draw")
				screen.call("_on_deck_pressed")
		Protocol.STEP_DECIDE:
			decisions += 1
			var drawn: Control = screen.get("_drawn_card")
			if drawn == null:
				_log("FAIL: no drawn card node in the slot")
				_finish(1)
				return
			if not drawn.face_up:
				_log("FAIL: my drawn card is not face up")
				_finish(1)
				return
			var pile: Control = screen.get("_pile")
			if decisions % 3 == 0 and hand_view.count() > 0:
				var target: Control = hand_view.cards()[0]
				_log("swap drawn %s for hand card %s" % [_cname(drawn), target.card_id])
				screen.call("_on_drawn_dropped", drawn, target.global_position + target.size / 2.0)
			else:
				_log("discard drawn %s" % _cname(drawn))
				screen.call("_on_drawn_dropped", drawn, pile.get_drop_rect().get_center())
		Protocol.STEP_KING_PEEK:
			_log("king peek")
			screen.call("_on_hand_card_clicked", hand_view.cards()[0])
		Protocol.STEP_JACK_SWAP:
			var seats: Dictionary = screen.get("_seats")
			if seats.is_empty() or hand_view.count() == 0:
				_log("FAIL: nothing to jack-swap")
				_finish(1)
				return
			screen.call("_on_hand_card_clicked", hand_view.cards()[0])
			# Never the locked hand of the QUEENS caller, nor an empty one.
			var open: Array = seats.values().filter(func(s: Control) -> bool: return s.is_target())
			if open.is_empty():
				_log("FAIL: no rival to choose for the Jack")
				_finish(1)
				return
			_log("jack swap with %s" % open[0].player_id)
			screen.call("_on_seat_card_clicked", open[0], open[0].hand_view.cards()[0])
		Protocol.STEP_QUEEN_PICK:
			var choice = screen.get("_choice")
			if choice.cards().is_empty() or choice.cards().any(func(c: Control) -> bool: return not c.clickable or c.rank == 0):
				_log("FAIL: the Queen's two cards cannot be chosen")
				_finish(1)
				return
			_log("queen pick: keep %s" % _cname(choice.cards()[0]))
			choice.card_clicked.emit(choice.cards()[0])
		Protocol.STEP_QUEEN_SWAP:
			for i in 2:
				var open: Array = (screen.get("_seats") as Dictionary).values().filter(func(s: Control) -> bool: return s.is_target())
				if open.is_empty():
					_log("FAIL: no rival to choose for the Queen swap")
					_finish(1)
					return
				_log("queen swap: a card of %s" % open[0].player_id)
				open[0].hand_view.card_clicked.emit(open[0].hand_view.cards()[0])


## "first" plays again at once and waits in the lobby; "second" follows when it
## sees that, without marking ready, so both stand in the lobby before the game.
func _result_again(screen: Node, gs: Node) -> void:
	if again_sent:
		return
	if rematch == "first":
		again_sent = true
		_log("play again")
		screen.call("_on_again")
	elif gs.players().any(func(p: Dictionary) -> bool:
			return not Protocol.player_is_bot(p) and Protocol.player_id_of(p) != gs.player_id and Protocol.player_ready(p)):
		again_sent = true
		_log("the other player is ready: back to the lobby")
		gs.acknowledge_result()


func _result(screen: Node, gs: Node) -> void:
	if results > 0:
		_result_again(screen, gs)
		return
	results += 1
	var res := Protocol.result(gs.game)
	var scores: Array = []
	for pr in Protocol.result_players(res):
		scores.append("%s=%d" % [gs.player_name(Protocol.result_player_id(pr)), Protocol.result_score(pr)])
	_log("RESULT %s winners=%s scores=%s effects_seen=%s" % [Protocol.result_reason(res),
		Protocol.result_winners(res).map(func(id: String) -> String: return gs.player_name(id)),
		", ".join(scores), seen_effects.keys()])
	if shots:
		_shot("result")
	if not until_action.is_empty() and not actions_seen.has(until_action):
		_log("FAIL: nobody played %s" % until_action)
		_finish(1)
		return
	if not Protocol.room_match(gs.room).is_empty():
		var line := screen.find_child("MatchTotals", true, false) as Label
		if line == null or not line.is_visible_in_tree():
			_log("FAIL: the match totals are not shown")
			_finish(1)
			return
		_log("match: %s" % line.text)
	if not rematch.is_empty() and Protocol.result_reason(res) != Protocol.REASON_ABANDONED:
		return
	gs.leave_room()
	if Protocol.result_reason(res) == Protocol.REASON_ABANDONED:
		_log("FAIL: the game was abandoned")
		_finish(1)
		return
	_finish(0)


func _cname(card: Control) -> String:
	return Protocol.card_name({"suit": card.suit, "rank": card.rank})


func _log(text: String) -> void:
	print("[bot %s %5.1fs] %s" % [role, (Time.get_ticks_msec() - started) / 1000.0, text])


func _finish(code: int) -> void:
	finishing = true
	if errors > 0 and code == 0:
		code = 1
	_log("exit %d (errors=%d draws=%d)" % [code, errors, draws])
	create_timer(0.5).timeout.connect(func() -> void: quit(code))
