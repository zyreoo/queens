extends Control
## The table. Renders GameState.game (the server's view for this player) and
## turns mouse input into intents for the server (protocol v2). It never
## changes game state itself: after an intent it marks the affected card as
## pending until the server's next state (or an error) arrives.
##
## A turn (RULES.md):
##   step draw       click the deck to draw, or press QUEENS (twice, to confirm)
##   step decide     drag the drawn card to the center (discard, with its effect)
##                   or onto one of your hand cards (swap); or click a hand card
##                   twice (select, confirm) to swap; the Discard button discards
##   step king_peek  click one of your cards to look at it
##   step jack_swap  click one of your cards, then a card of an opponent
##
## Seats: the local player is at the bottom; opponents go around the table in
## turn order: 2 players -> top; 3 -> left, right; 4 -> left, top, right.
##
## Signals for the visual layer are listed in UI-HOOKS.md.

const Protocol = preload("res://scripts/protocol.gd")
const UI = preload("res://scripts/ui/ui.gd")
const HandView = preload("res://scripts/ui/hand_view.gd")
const OpponentSeat = preload("res://scripts/ui/opponent_seat.gd")
const CARD_SCENE := preload("res://scenes/card.tscn")

## An intent went to the server. type: a Protocol.C_* name; data: the message.
signal intent_sent(type: String, data: Dictionary)
## The server refused our last intent (the state did not change).
signal intent_rejected(code: String, text: String)
## While dragging the drawn card: what it would do if dropped now.
## target: "center" (discard), "hand" (swap with card_id) or "" (nothing).
signal drop_target_changed(target: String, card_id: String)

const LOCAL_CARD_SIZE := Vector2(120, 180)
const CENTER_CARD_SIZE := Vector2(140, 210)
const DROP_MARGIN := 60.0
## Re-render this long after showing a peeked face, so it turns back down.
const PEEK_REFRESH_SECONDS := 4.1

var _hand  # HandView, local player
var _seats: Dictionary = {}  # player_id -> OpponentSeat
var _center_slot: Panel
var _center_card  # card node or null
var _deck_card  # card node; clickable to draw
var _drawn_slot: Panel
var _drawn_card  # card node for game.drawn_card, or null
var _deck_label: Label
var _status: Label
var _action_label: Label
var _final_label: Label
var _room_label: Label
var _me_label: Label
var _queens_btn: Button
var _discard_btn: Button
## QUEENS needs a second click to confirm.
var _queens_armed := false

## Card ids picked locally during the selecting phase (UI-only, sent once 2 are picked).
var _selection: Array = []
var _selection_sent := false
## Jack swap: my card picked first (then an opponent's card is clicked).
var _jack_own := ""
## Step decide: hand card clicked once; a second click on it confirms the swap.
var _swap_pick := ""
## The intent we are waiting for: {"type", "card_id", "phase", "step", "turn", ...}.
## Cleared when the server answered: the phase, step or turn changed, or an error.
var _pending: Dictionary = {}
var _drop_target := ""
var _drop_card := ""
## Last known global position of every visible card, by id (for fly-in starts).
var _last_pos: Dictionary = {}
var _prev_drawn_id := ""
var _peek_timer: Timer
var _tick: Timer


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(UI.background())
	_build()
	GameState.game_changed.connect(_on_game_changed)
	GameState.room_changed.connect(_refresh)
	GameState.peeked.connect(_on_peeked)
	GameState.server_error.connect(_on_server_error)
	Network.joined.connect(_on_rejoined)
	_peek_timer = Timer.new()
	_peek_timer.one_shot = true
	_peek_timer.timeout.connect(_refresh)
	add_child(_peek_timer)
	# Once a second while someone is disconnected (reconnect countdown).
	_tick = Timer.new()
	_tick.wait_time = 1.0
	_tick.timeout.connect(_on_tick)
	add_child(_tick)
	_tick.start()
	_refresh()


func _build() -> void:
	# Top-left: room + leave
	var top_left := UI.vbox(6)
	top_left.position = Vector2(24, 20)
	add_child(top_left)
	_room_label = UI.label("", 24, UI.COLOR_MUTED)
	top_left.add_child(_room_label)
	top_left.add_child(UI.button("Leave game", _on_leave, 22))

	# Center of the table: deck, drawn card, center pile (left to right).
	var table_center := Control.new()
	table_center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(table_center)
	table_center.set_anchors_and_offsets_preset(Control.PRESET_CENTER, Control.PRESET_MODE_KEEP_SIZE)
	var top := -CENTER_CARD_SIZE.y / 2.0 - 20.0
	var gap := 50.0

	_deck_card = CARD_SCENE.instantiate()
	table_center.add_child(_deck_card)
	_deck_card.setup(CENTER_CARD_SIZE)
	_deck_card.set_card({})
	_deck_card.home_position = Vector2(-CENTER_CARD_SIZE.x * 1.5 - gap, top)
	_deck_card.snap_home()
	_deck_card.tooltip_text = "Click to draw"
	_deck_card.clicked.connect(func(_c: Control) -> void: _on_deck_clicked())
	_deck_label = UI.label("", 22, UI.COLOR_MUTED)
	_deck_label.position = _deck_card.home_position + Vector2(0, CENTER_CARD_SIZE.y + 6)
	table_center.add_child(_deck_label)

	_drawn_slot = Panel.new()
	_drawn_slot.add_theme_stylebox_override("panel", UI.panel_style(Color(0, 0, 0, 0.0), Color(1, 1, 1, 0.12), 2))
	_drawn_slot.size = CENTER_CARD_SIZE + Vector2(20, 20)
	_drawn_slot.position = Vector2(-CENTER_CARD_SIZE.x / 2.0 - 10, top - 10)
	_drawn_slot.mouse_filter = Control.MOUSE_FILTER_IGNORE
	table_center.add_child(_drawn_slot)

	_center_slot = Panel.new()
	_center_slot.add_theme_stylebox_override("panel", UI.panel_style(Color(0, 0, 0, 0.25), Color(1, 1, 1, 0.25), 2))
	_center_slot.size = CENTER_CARD_SIZE + Vector2(20, 20)
	_center_slot.position = Vector2(CENTER_CARD_SIZE.x / 2.0 + gap - 10, top - 10)
	_center_slot.mouse_filter = Control.MOUSE_FILTER_IGNORE
	table_center.add_child(_center_slot)

	# Status above the center, last action and final round below it
	_status = _wide_label(34, UI.COLOR_ACCENT, -200)
	_action_label = _wide_label(24, UI.COLOR_TEXT, 110)
	_final_label = _wide_label(26, UI.COLOR_ERROR, 140)

	# Bottom: local hand, name, QUEENS, Discard
	_hand = HandView.new()
	_hand.card_size = LOCAL_CARD_SIZE
	_hand.spacing = 22.0
	_hand.bob = true
	add_child(_hand)
	_hand.anchor_left = 0.5
	_hand.anchor_right = 0.5
	_hand.anchor_top = 1.0
	_hand.anchor_bottom = 1.0
	_hand.offset_left = -520
	_hand.offset_right = 520
	_hand.offset_top = -250
	_hand.offset_bottom = -30
	_hand.card_clicked.connect(_on_card_clicked)

	_me_label = UI.label("", 28)
	_me_label.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_LEFT)
	_me_label.offset_left = 40
	_me_label.offset_right = 360
	_me_label.offset_top = -80
	_me_label.offset_bottom = -40
	add_child(_me_label)

	_queens_btn = UI.button("QUEENS", _on_queens_pressed, 40)
	_queens_btn.custom_minimum_size = Vector2(260, 70)
	_queens_btn.tooltip_text = "Instead of drawing: everyone else gets one more turn, then the game ends."
	add_child(_queens_btn)
	_queens_btn.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_RIGHT, Control.PRESET_MODE_MINSIZE, 40)
	_queens_btn.offset_top -= 60
	_queens_btn.offset_bottom -= 60

	_discard_btn = UI.button("Discard", _on_discard_pressed, 30)
	_discard_btn.custom_minimum_size = Vector2(260, 56)
	_discard_btn.tooltip_text = "Put the drawn card on the center pile (its effect applies)."
	add_child(_discard_btn)
	_discard_btn.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_RIGHT, Control.PRESET_MODE_MINSIZE, 40)
	_discard_btn.offset_top -= 150
	_discard_btn.offset_bottom -= 150


func _wide_label(font_size: int, color: Color, y: float) -> Label:
	var l := UI.label("", font_size, color)
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	l.set_anchors_and_offsets_preset(Control.PRESET_CENTER_TOP)
	l.anchor_top = 0.5
	l.anchor_bottom = 0.5
	l.offset_left = -600
	l.offset_right = 600
	l.offset_top = y
	l.offset_bottom = y + 34
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(l)
	return l


# --- state -> view -----------------------------------------------------------------
func _on_game_changed() -> void:
	var game: Dictionary = GameState.game
	if not _pending.is_empty():
		if Protocol.phase(game) != _pending["phase"] or Protocol.step(game) != _pending["step"] \
				or Protocol.turn_player(game) != _pending["turn"]:
			_pending = {}
	var my_hand: Dictionary = GameState.hand_of(GameState.player_id)
	if Protocol.hand_selection_done(my_hand) or GameState.phase() != Protocol.PHASE_SELECTING:
		_selection.clear()
		_selection_sent = false
	if not GameState.my_step_is(Protocol.STEP_DRAW):
		_queens_armed = false
	if not GameState.my_step_is(Protocol.STEP_JACK_SWAP):
		_jack_own = ""
	if not GameState.my_step_is(Protocol.STEP_DECIDE):
		_swap_pick = ""
	_refresh()


## After a reconnect + rejoin the intent we were waiting for may have been
## lost with the old socket: forget it and render the fresh state.
func _on_rejoined(_msg: Dictionary) -> void:
	_pending = {}
	_selection.clear()
	_selection_sent = false
	_jack_own = ""
	_swap_pick = ""
	_queens_armed = false
	_refresh()


func _refresh() -> void:
	var game: Dictionary = GameState.game
	if game.is_empty():
		_status.text = "Waiting for the game to start…"
		return
	_remember_positions()
	var me: String = GameState.player_id
	var phase := Protocol.phase(game)
	var step := Protocol.step(game)
	var turn := Protocol.turn_player(game)
	var my_turn: bool = GameState.is_my_turn()
	var waiting := not _pending.is_empty()

	_room_label.text = "%s [%s]" % [Protocol.room_name(GameState.room), Protocol.room_code(GameState.room)]
	_deck_label.text = "Deck: %d" % Protocol.deck_count(game)
	_me_label.text = GameState.player_name(me) + ("  ◀ your turn" if my_turn else "")
	_me_label.add_theme_color_override("font_color", UI.COLOR_ACCENT if my_turn else UI.COLOR_TEXT)

	_layout_seats(game, turn)
	_render_drawn(game, my_turn and step == Protocol.STEP_DECIDE and not waiting)
	_render_center(game)
	_render_hand(game, phase, step, my_turn and not waiting)
	_render_status(game, phase, step, turn, my_turn)
	_action_label.text = _describe_action(Protocol.last_action(game))
	_final_label.text = _describe_final_round(game)

	var can_draw := my_turn and step == Protocol.STEP_DRAW and not waiting
	_deck_card.set_interaction(false, can_draw)
	_deck_card.highlighted = can_draw
	_deck_card.pending = waiting and _pending.get("type") == Protocol.C_DRAW_CARD

	_queens_btn.visible = phase == Protocol.PHASE_PLAYING and Protocol.queens_called_by(game).is_empty()
	_queens_btn.disabled = not can_draw
	_queens_btn.text = "Confirm QUEENS?" if _queens_armed else "QUEENS"
	_queens_btn.modulate = UI.COLOR_ACCENT if _queens_armed else Color.WHITE
	_discard_btn.visible = my_turn and step == Protocol.STEP_DECIDE
	_discard_btn.disabled = waiting


func _remember_positions() -> void:
	_last_pos.clear()
	for node in _hand.cards():
		_last_pos[node.card_id] = node.global_position
	for seat in _seats.values():
		for node in seat.hand_view.cards():
			_last_pos[node.card_id] = node.global_position
	_prev_drawn_id = ""
	if _drawn_card != null:
		_prev_drawn_id = _drawn_card.card_id
		_last_pos[_drawn_card.card_id] = _drawn_card.global_position


func _layout_seats(game: Dictionary, turn: String) -> void:
	var opponents: Array = GameState.opponents()
	for id in _seats.keys():
		if not opponents.has(id):
			_seats[id].queue_free()
			_seats.erase(id)

	var presets: Array = []
	match opponents.size():
		1:
			presets = [Control.PRESET_CENTER_TOP]
		2:
			presets = [Control.PRESET_CENTER_LEFT, Control.PRESET_CENTER_RIGHT]
		_:
			presets = [Control.PRESET_CENTER_LEFT, Control.PRESET_CENTER_TOP, Control.PRESET_CENTER_RIGHT]

	var picking: bool = GameState.my_step_is(Protocol.STEP_JACK_SWAP) and not _jack_own.is_empty() and _pending.is_empty()
	var target_id: String = _pending.get("target_card_id", "")
	for i in opponents.size():
		var id: String = opponents[i]
		var seat = _seats.get(id)
		if seat == null:
			seat = OpponentSeat.new()
			add_child(seat)
			seat.card_picked.connect(_on_opponent_card_picked)
			_seats[id] = seat
		var preset: int = presets[mini(i, presets.size() - 1)]
		seat.size = OpponentSeat.SEAT_SIZE
		seat.set_anchors_and_offsets_preset(preset, Control.PRESET_MODE_KEEP_SIZE, 24)
		if preset != Control.PRESET_CENTER_TOP:
			seat.position.y -= 60  # keep side seats clear of the local hand
		var hand: Dictionary = GameState.hand_of(id)
		var status_text := ""
		if Protocol.phase(game) == Protocol.PHASE_SELECTING:
			status_text = "picked" if Protocol.hand_selection_done(hand) else "picking…"
		elif Protocol.queens_called_by(game) == id:
			status_text = "called QUEENS"
		seat.update_seat(id, GameState.player_name(id), hand, GameState.player_info(id), id == turn, status_text)
		seat.set_pickable(picking, target_id)


## The card the current player drew and holds apart (step decide). Face only for me.
func _render_drawn(game: Dictionary, can_decide: bool) -> void:
	var drawn := Protocol.drawn_card(game)
	if drawn.is_empty():
		if _drawn_card != null:
			_drawn_card.queue_free()
			_drawn_card = null
		return
	if _drawn_card == null:
		_drawn_card = CARD_SCENE.instantiate()
		_drawn_slot.add_child(_drawn_card)
		_drawn_card.setup(CENTER_CARD_SIZE)
		_drawn_card.home_position = Vector2(10, 10)
		_drawn_card.global_position = _deck_card.global_position
		_drawn_card.mark_placed()
		_drawn_card.drag_moved.connect(_on_drawn_drag_moved)
		_drawn_card.dropped.connect(_on_drawn_dropped)
		_drawn_card.set_card(drawn)
	elif _drawn_card.card_id != Protocol.card_id(drawn) or _drawn_card.face_up != Protocol.card_has_face(drawn):
		_drawn_card.set_card(drawn)
	_drawn_card.set_interaction(can_decide, false)
	_drawn_card.highlighted = can_decide
	_drawn_card.pending = _pending.get("type", "") in [Protocol.C_DISCARD_DRAWN, Protocol.C_SWAP_DRAWN]


func _render_center(game: Dictionary) -> void:
	var c := Protocol.center_card(game)
	if c.is_empty():
		if _center_card != null:
			_center_card.queue_free()
			_center_card = null
		return
	if _center_card == null:
		_center_card = CARD_SCENE.instantiate()
		_center_slot.add_child(_center_card)
		_center_card.setup(CENTER_CARD_SIZE)
		_center_card.home_position = Vector2(10, 10)
		_center_card.snap_home()
	if _center_card.card_id != Protocol.card_id(c):
		_center_card.set_card(c)
		# Fly in from wherever that card was (drawn slot or a hand), if visible.
		var from: Variant = _last_pos.get(Protocol.card_id(c))
		if from is Vector2:
			_center_card.global_position = from
		else:
			_center_card.scale = Vector2(1.15, 1.15)
			var tw: Tween = _center_card.create_tween()
			tw.tween_property(_center_card, "scale", Vector2.ONE, 0.25).set_trans(Tween.TRANS_BACK)


func _render_hand(game: Dictionary, phase: String, step: String, can_act: bool) -> void:
	var me: String = GameState.player_id
	var hand: Dictionary = GameState.hand_of(me)
	# Faces: what the server shows us, plus any card we peeked at in the last seconds.
	var shown: Array = []
	var next_expiry := 0.0
	for c in Protocol.hand_cards(hand):
		if not (c is Dictionary):
			continue
		var card: Dictionary = c
		if not Protocol.card_has_face(card):
			var peeked: Dictionary = GameState.peeked_face(Protocol.card_id(card))
			if not peeked.is_empty():
				card = peeked
				next_expiry = PEEK_REFRESH_SECONDS
		shown.append(card)
	# A swapped-in card comes from the drawn slot; anything else from the deck.
	_hand.spawn_global = _last_pos.get(_prev_drawn_id, _deck_card.global_position)
	_hand.set_cards(shown)
	if next_expiry > 0.0:
		_peek_timer.start(next_expiry)

	var selecting := phase == Protocol.PHASE_SELECTING and not Protocol.hand_selection_done(hand) and not _selection_sent
	var pick := can_act and step in [Protocol.STEP_DECIDE, Protocol.STEP_KING_PEEK, Protocol.STEP_JACK_SWAP]
	var pending_id: String = _pending.get("card_id", "")
	for node in _hand.cards():
		node.set_interaction(false, selecting or pick)
		node.selected = _selection.has(node.card_id) or node.card_id == _jack_own or node.card_id == _swap_pick
		node.pending = not pending_id.is_empty() and node.card_id == pending_id
		node.highlighted = _drop_target == "hand" and node.card_id == _drop_card


func _render_status(game: Dictionary, phase: String, step: String, turn: String, my_turn: bool) -> void:
	var text := ""
	var who: String = GameState.player_name(turn)
	if phase == Protocol.PHASE_SELECTING:
		var hand: Dictionary = GameState.hand_of(GameState.player_id)
		if Protocol.hand_selection_done(hand) or _selection_sent:
			text = "Remember your cards! Waiting for the others to pick…"
		else:
			text = "Pick %d of your cards to look at (%d/%d)" % [Protocol.INITIAL_PEEKS, _selection.size(), Protocol.INITIAL_PEEKS]
	elif phase == Protocol.PHASE_PLAYING:
		if my_turn:
			if step == Protocol.STEP_DRAW:
				text = "Your turn: click the deck to draw"
				if Protocol.queens_called_by(game).is_empty():
					text += ", or call QUEENS"
				if _queens_armed:
					text = "Click QUEENS again to call it (you will not play again)"
			elif step == Protocol.STEP_DECIDE:
				text = "Drag the card to the center to discard it, or onto one of your cards to swap"
				if not _swap_pick.is_empty():
					text = "Click that card again to swap it with the drawn card"
			elif step == Protocol.STEP_KING_PEEK:
				text = "King! Click one of your cards to look at it"
			elif step == Protocol.STEP_JACK_SWAP:
				text = "Jack! Pick one of your cards" if _jack_own.is_empty() else "Now pick an opponent's card to swap with"
		elif step == Protocol.STEP_DECIDE:
			text = "%s drew a card…" % who
		elif step == Protocol.STEP_KING_PEEK:
			text = "%s is looking at a card (King)…" % who
		elif step == Protocol.STEP_JACK_SWAP:
			text = "%s is swapping a card (Jack)…" % who
		else:
			text = "%s's turn" % who
	elif phase == Protocol.PHASE_FINISHED:
		text = "Game over"
	if not _pending.is_empty():
		text = "Sending to the server…"
	_status.text = text


func _name_or_you(id: String) -> String:
	return "You" if id == GameState.player_id else GameState.player_name(id)


func _describe_action(a: Dictionary) -> String:
	if a.is_empty():
		return ""
	var who := _name_or_you(Protocol.action_player(a))
	var type := Protocol.action_type(a)
	var card_text := Protocol.card_name(Protocol.action_card(a))
	var text := ""
	if type == Protocol.ACTION_DRAW:
		text = "%s drew a card" % who
	elif type == Protocol.ACTION_CALL_QUEENS:
		text = "%s called QUEENS!" % who
	elif type == Protocol.ACTION_DISCARD:
		var effect := Protocol.action_effect(a)
		if effect == Protocol.EFFECT_QUEEN:
			text = "%s discarded a Queen: it goes to %s" % [who, _name_or_you(Protocol.action_to_player(a))]
		elif effect == Protocol.EFFECT_KING:
			text = "%s discarded the %s and peeks at a card" % [who, card_text]
		elif effect == Protocol.EFFECT_JACK:
			text = "%s discarded the %s and swaps a card" % [who, card_text]
		else:
			text = "%s discarded the %s" % [who, card_text]
	elif type == Protocol.ACTION_SWAP:
		text = "%s swapped the drawn card in: the %s goes to the center" % [who, card_text]
	elif type == Protocol.ACTION_KING_PEEK:
		text = "%s looked at one of their cards" % who
	elif type == Protocol.ACTION_JACK_SWAP:
		text = "%s blindly swapped a card with %s" % [who, _name_or_you(Protocol.action_to_player(a))]
	if Protocol.action_reshuffled(a):
		text += "  (deck reshuffled)"
	return text


func _describe_final_round(game: Dictionary) -> String:
	var caller := Protocol.queens_called_by(game)
	if caller.is_empty() or Protocol.phase(game) != Protocol.PHASE_PLAYING:
		return ""
	var left := Protocol.final_turns_left(game)
	return "%s called QUEENS · final round: %d turn%s left" % [_name_or_you(caller), left, "" if left == 1 else "s"]


# --- input -> intents -------------------------------------------------------------
func _send(msg: Dictionary, card_id: String = "", extra: Dictionary = {}) -> void:
	var game: Dictionary = GameState.game
	_pending = {"type": Protocol.msg_type(msg), "card_id": card_id, "phase": Protocol.phase(game),
		"step": Protocol.step(game), "turn": Protocol.turn_player(game)}
	_pending.merge(extra)
	Network.send(msg)
	intent_sent.emit(Protocol.msg_type(msg), msg)
	_refresh()


func _on_deck_clicked() -> void:
	if GameState.my_step_is(Protocol.STEP_DRAW) and _pending.is_empty():
		_queens_armed = false
		_send(Protocol.draw_card())


func _on_card_clicked(card: Control) -> void:
	var game: Dictionary = GameState.game
	var id: String = card.get("card_id")
	if Protocol.phase(game) == Protocol.PHASE_SELECTING:
		if _selection_sent or _selection.has(id):
			return
		_selection.append(id)
		if _selection.size() >= Protocol.INITIAL_PEEKS:
			_selection_sent = true
			var msg := Protocol.select_initial(_selection.duplicate())
			Network.send(msg)
			intent_sent.emit(Protocol.msg_type(msg), msg)
		_refresh()
		return
	if not _pending.is_empty():
		return
	if GameState.my_step_is(Protocol.STEP_DECIDE):
		# A swap cannot be undone: the first click only selects.
		if _swap_pick != id:
			_swap_pick = id
			_refresh()
			return
		_swap_pick = ""
		_send(Protocol.swap_drawn(id), id)
	elif GameState.my_step_is(Protocol.STEP_KING_PEEK):
		_send(Protocol.king_peek(id), id)
	elif GameState.my_step_is(Protocol.STEP_JACK_SWAP):
		_jack_own = "" if _jack_own == id else id
		_refresh()


func _on_opponent_card_picked(player_id: String, card: Control) -> void:
	if _jack_own.is_empty() or not _pending.is_empty() or not GameState.my_step_is(Protocol.STEP_JACK_SWAP):
		return
	var target_id: String = card.get("card_id")
	_send(Protocol.jack_swap(_jack_own, player_id, target_id), _jack_own, {"target_card_id": target_id})


func _on_discard_pressed() -> void:
	if GameState.my_step_is(Protocol.STEP_DECIDE) and _pending.is_empty():
		_send(Protocol.discard_drawn(), _drawn_card.card_id if _drawn_card != null else "")


func _on_drawn_drag_moved(_card: Control, global_pos: Vector2) -> void:
	_set_drop_target(global_pos)
	_center_slot.modulate = Color(1.3, 1.3, 0.8) if _drop_target == "center" else Color.WHITE
	for node in _hand.cards():
		node.highlighted = _drop_target == "hand" and node.card_id == _drop_card


func _on_drawn_dropped(card: Control, global_pos: Vector2) -> void:
	_set_drop_target(global_pos)
	var target := _drop_target
	var target_card := _drop_card
	_clear_drop_target()
	if not (GameState.my_step_is(Protocol.STEP_DECIDE) and _pending.is_empty()):
		_refresh()
		return
	if target == "center":
		_send(Protocol.discard_drawn(), card.get("card_id"))
	elif target == "hand":
		_send(Protocol.swap_drawn(target_card), target_card)
	else:
		_refresh()  # dropped elsewhere: the card glides back to its slot


func _set_drop_target(global_pos: Vector2) -> void:
	var target := ""
	var id := ""
	if _center_slot.get_global_rect().grow(DROP_MARGIN).has_point(global_pos):
		target = "center"
	else:
		for node in _hand.cards():
			if node.get_global_rect().has_point(global_pos):
				target = "hand"
				id = node.card_id
	if target != _drop_target or id != _drop_card:
		_drop_target = target
		_drop_card = id
		drop_target_changed.emit(target, id)


func _clear_drop_target() -> void:
	_center_slot.modulate = Color.WHITE
	if not _drop_target.is_empty():
		_drop_target = ""
		_drop_card = ""
		drop_target_changed.emit("", "")


func _on_queens_pressed() -> void:
	if not (GameState.my_step_is(Protocol.STEP_DRAW) and _pending.is_empty()):
		return
	if not _queens_armed:
		_queens_armed = true
		_refresh()
		return
	_queens_armed = false
	_send(Protocol.call_queens())


func _on_peeked(reason: String, cards: Array) -> void:
	if reason == Protocol.PEEK_KING and not cards.is_empty() and cards[0] is Dictionary:
		_action_label.text = "You looked at: %s" % Protocol.card_name(cards[0])
	_refresh()


func _on_server_error(code: String, message: String, _request_type: String) -> void:
	# The server refused an action: drop what we were waiting for and re-render
	# from the last state it sent.
	var failed_id: String = _pending.get("card_id", "")
	_pending = {}
	if _selection_sent:
		_selection.clear()
		_selection_sent = false
	_refresh()
	_status.text = message
	intent_rejected.emit(code, message)
	var node = _hand.get_card(failed_id) if not failed_id.is_empty() else null
	if node == null and _drawn_card != null and _drawn_card.card_id == failed_id:
		node = _drawn_card
	if node != null and node.has_method("play_shake"):
		node.play_shake()


func _on_tick() -> void:
	for p in GameState.players():
		if p is Dictionary and not Protocol.player_connected(p):
			_refresh()
			return


func _on_leave() -> void:
	GameState.leave_room()
