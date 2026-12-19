extends Control
## The table. Renders GameState.game (the server's view for this player) and
## turns mouse input into intents for the server. It never changes game state
## itself: a played card stays in the hand (greyed out) until the server's
## next game_state removes it.
##
## Seats: the local player is at the bottom; opponents go around the table in
## turn order: 2 players -> top; 3 -> left, right; 4 -> left, top, right.

const Protocol = preload("res://scripts/protocol.gd")
const UI = preload("res://scripts/ui/ui.gd")
const HandView = preload("res://scripts/ui/hand_view.gd")
const OpponentSeat = preload("res://scripts/ui/opponent_seat.gd")
const CARD_SCENE := preload("res://scenes/card.tscn")

const LOCAL_CARD_SIZE := Vector2(120, 180)
const CENTER_CARD_SIZE := Vector2(140, 210)
const DROP_MARGIN := 60.0
## Re-render this long after showing a peeked face, so it turns back down.
const PEEK_REFRESH_SECONDS := 4.1

var _hand  # HandView, local player
var _seats: Dictionary = {}  # player_id -> OpponentSeat
var _center_slot: Panel
var _center_card  # card node or null
var _deck_card  # card node
var _deck_label: Label
var _status: Label
var _action_label: Label
var _room_label: Label
var _me_label: Label
var _queens_btn: Button
var _queens_armed := false

## Card ids picked locally during the selecting phase (UI-only, sent once 2 are picked).
var _selection: Array = []
var _selection_sent := false
## Card id we asked the server to play / reveal; greyed out until the next game_state.
var _pending_id := ""
var _pending_step := ""
var _peek_timer: Timer


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(UI.background())
	_build()
	GameState.game_changed.connect(_on_game_changed)
	GameState.room_changed.connect(_refresh)
	GameState.peeked.connect(_on_peeked)
	GameState.server_error.connect(_on_server_error)
	_peek_timer = Timer.new()
	_peek_timer.one_shot = true
	_peek_timer.timeout.connect(_refresh)
	add_child(_peek_timer)
	_refresh()


func _build() -> void:
	# Top-left: room + leave
	var top_left := UI.vbox(6)
	top_left.position = Vector2(24, 20)
	add_child(top_left)
	_room_label = UI.label("", 24, UI.COLOR_MUTED)
	top_left.add_child(_room_label)
	top_left.add_child(UI.button("Leave game", _on_leave, 22))

	# Center of the table: deck on the left, played card on the right.
	var table_center := Control.new()
	table_center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(table_center)
	table_center.set_anchors_and_offsets_preset(Control.PRESET_CENTER, Control.PRESET_MODE_KEEP_SIZE)
	var top := -CENTER_CARD_SIZE.y / 2.0 - 20.0

	_center_slot = Panel.new()
	_center_slot.add_theme_stylebox_override("panel", UI.panel_style(Color(0, 0, 0, 0.25), Color(1, 1, 1, 0.25), 2))
	_center_slot.size = CENTER_CARD_SIZE + Vector2(20, 20)
	_center_slot.position = Vector2(30, top - 10)
	_center_slot.mouse_filter = Control.MOUSE_FILTER_IGNORE
	table_center.add_child(_center_slot)

	_deck_card = CARD_SCENE.instantiate()
	table_center.add_child(_deck_card)
	_deck_card.setup(CENTER_CARD_SIZE)
	_deck_card.set_card({})
	_deck_card.home_position = Vector2(-40 - CENTER_CARD_SIZE.x, top)
	_deck_card.snap_home()
	_deck_label = UI.label("", 22, UI.COLOR_MUTED)
	_deck_label.position = _deck_card.home_position + Vector2(0, CENTER_CARD_SIZE.y + 6)
	table_center.add_child(_deck_label)

	# Status above the center, last action below it
	_status = UI.label("", 34, UI.COLOR_ACCENT)
	_status.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_status.set_anchors_and_offsets_preset(Control.PRESET_CENTER_TOP)
	_status.anchor_top = 0.5
	_status.anchor_bottom = 0.5
	_status.offset_left = -600
	_status.offset_right = 600
	_status.offset_top = -200
	_status.offset_bottom = -160
	add_child(_status)
	_action_label = UI.label("", 24, UI.COLOR_TEXT)
	_action_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_action_label.set_anchors_and_offsets_preset(Control.PRESET_CENTER_TOP)
	_action_label.anchor_top = 0.5
	_action_label.anchor_bottom = 0.5
	_action_label.offset_left = -600
	_action_label.offset_right = 600
	_action_label.offset_top = 110
	_action_label.offset_bottom = 140
	add_child(_action_label)

	# Bottom: local hand, name, QUEENS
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
	_hand.card_drag_moved.connect(_on_card_drag_moved)
	_hand.card_dropped.connect(_on_card_dropped)

	_me_label = UI.label("", 28)
	_me_label.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_LEFT)
	_me_label.offset_left = 40
	_me_label.offset_right = 360
	_me_label.offset_top = -80
	_me_label.offset_bottom = -40
	add_child(_me_label)

	_queens_btn = UI.button("QUEENS", _on_queens_pressed, 40)
	_queens_btn.custom_minimum_size = Vector2(240, 70)
	_queens_btn.tooltip_text = "Arm QUEENS, then play a card: the game ends right after that card."
	add_child(_queens_btn)
	_queens_btn.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_RIGHT, Control.PRESET_MODE_MINSIZE, 40)
	_queens_btn.offset_top -= 60
	_queens_btn.offset_bottom -= 60


# --- rendering -------------------------------------------------------------------
func _on_game_changed() -> void:
	var my_hand: Dictionary = GameState.hand_of(GameState.player_id)
	# Keep the pending card greyed out until the server has handled our
	# request: the card left the hand, the turn moved on or the step changed.
	if not _pending_id.is_empty():
		var still_in_hand := false
		for c in Protocol.hand_cards(my_hand):
			if c is Dictionary and Protocol.card_id(c) == _pending_id:
				still_in_hand = true
		if not still_in_hand or not GameState.is_my_turn() or Protocol.step(GameState.game) != _pending_step:
			_pending_id = ""
	if Protocol.hand_selection_done(my_hand) or GameState.phase() != Protocol.PHASE_SELECTING:
		_selection.clear()
		_selection_sent = false
	if not GameState.is_my_turn():
		_queens_armed = false
	_refresh()


func _refresh() -> void:
	var game: Dictionary = GameState.game
	if game.is_empty():
		_status.text = "Waiting for the game to start…"
		return
	var me: String = GameState.player_id
	var phase := Protocol.phase(game)
	var step := Protocol.step(game)
	var turn := Protocol.turn_player(game)
	var my_turn: bool = GameState.is_my_turn()

	_room_label.text = "%s [%s]" % [Protocol.room_name(GameState.room), Protocol.room_code(GameState.room)]
	_deck_label.text = "Deck: %d" % Protocol.deck_count(game)
	_me_label.text = GameState.player_name(me) + ("  ◀ your turn" if my_turn else "")
	_me_label.add_theme_color_override("font_color", UI.COLOR_ACCENT if my_turn else UI.COLOR_TEXT)

	_layout_seats(game, turn)
	_render_center(game)
	_render_hand(game, phase, step, my_turn)
	_render_status(game, phase, step, turn, my_turn)
	_action_label.text = _describe_action(Protocol.last_action(game))

	_queens_btn.visible = phase == Protocol.PHASE_PLAYING
	_queens_btn.disabled = not (my_turn and step == Protocol.STEP_PLAY)
	_queens_btn.text = "QUEENS armed!" if _queens_armed else "QUEENS"
	_queens_btn.modulate = UI.COLOR_ACCENT if _queens_armed else Color.WHITE


func _layout_seats(game: Dictionary, turn: String) -> void:
	var order: Array = GameState.seat_order()
	var me: String = GameState.player_id
	var my_index := order.find(me)
	var opponents: Array = []
	for i in range(1, order.size()):
		opponents.append(order[(maxi(my_index, 0) + i) % order.size()])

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

	for i in opponents.size():
		var id: String = opponents[i]
		var seat = _seats.get(id)
		if seat == null:
			seat = OpponentSeat.new()
			add_child(seat)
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
		seat.update_seat(id, GameState.player_name(id), hand, GameState.player_info(id), id == turn, status_text)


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
		_center_card.scale = Vector2(1.15, 1.15)
		var tw: Tween = _center_card.create_tween()
		tw.tween_property(_center_card, "scale", Vector2.ONE, 0.25).set_trans(Tween.TRANS_BACK)


func _render_hand(game: Dictionary, phase: String, step: String, my_turn: bool) -> void:
	var me: String = GameState.player_id
	var hand: Dictionary = GameState.hand_of(me)
	var turn_card := Protocol.turn_card_id(game)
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
	_hand.spawn_global = _deck_card.global_position
	_hand.set_cards(shown)
	if next_expiry > 0.0:
		_peek_timer.start(next_expiry)

	var selecting := phase == Protocol.PHASE_SELECTING and not Protocol.hand_selection_done(hand) and not _selection_sent
	var can_play := my_turn and step == Protocol.STEP_PLAY and _pending_id.is_empty()
	var king := my_turn and step == Protocol.STEP_KING_REVEAL and _pending_id.is_empty()
	for node in _hand.cards():
		node.set_interaction(can_play, selecting or king)
		node.selected = _selection.has(node.card_id)
		node.pending = node.card_id == _pending_id
		node.highlighted = phase == Protocol.PHASE_PLAYING and node.card_id == turn_card and my_turn


func _render_status(game: Dictionary, phase: String, step: String, turn: String, my_turn: bool) -> void:
	var text := ""
	if phase == Protocol.PHASE_SELECTING:
		var hand: Dictionary = GameState.hand_of(GameState.player_id)
		if Protocol.hand_selection_done(hand) or _selection_sent:
			text = "Remember your cards! Waiting for the others to pick…"
		else:
			text = "Pick %d of your cards to look at (%d/%d)" % [Protocol.INITIAL_PEEKS, _selection.size(), Protocol.INITIAL_PEEKS]
	elif phase == Protocol.PHASE_PLAYING:
		if my_turn and step == Protocol.STEP_KING_REVEAL:
			text = "King! Click one of your cards to look at it"
		elif my_turn:
			text = "Your turn: drag a card to the center"
			if _queens_armed:
				text = "QUEENS armed: the card you play now ends the game"
		elif step == Protocol.STEP_KING_REVEAL:
			text = "%s is looking at a card (King)…" % GameState.player_name(turn)
		else:
			text = "%s's turn" % GameState.player_name(turn)
	elif phase == Protocol.PHASE_FINISHED:
		text = "Game over"
	if not _pending_id.is_empty():
		text = "Sending to the server…"
	_status.text = text


func _describe_action(a: Dictionary) -> String:
	if a.is_empty():
		return ""
	var who: String = GameState.player_name(Protocol.action_player(a))
	if Protocol.action_player(a) == GameState.player_id:
		who = "You"
	var text := ""
	var type := Protocol.action_type(a)
	if type == Protocol.ACTION_PLAY:
		var card_text := Protocol.card_name(Protocol.action_card(a))
		var effect := Protocol.action_effect(a)
		if effect == Protocol.EFFECT_QUEEN:
			text = "%s gave a Queen to %s" % [who, GameState.player_name(Protocol.action_to_player(a))]
		elif effect == Protocol.EFFECT_KING:
			text = "%s played the %s" % [who, card_text]
		else:
			text = "%s played the %s" % [who, card_text]
		if Protocol.action_called_queens(a):
			text += " and called QUEENS!"
	elif type == Protocol.ACTION_KING_REVEAL:
		text = "%s looked at one of their cards (King)" % who
	if Protocol.action_reshuffled(a):
		text += "  (deck reshuffled)"
	return text


# --- input -> intents -------------------------------------------------------------
func _on_card_clicked(card: Control) -> void:
	var game: Dictionary = GameState.game
	var id: String = card.get("card_id")
	if Protocol.phase(game) == Protocol.PHASE_SELECTING:
		if _selection_sent or _selection.has(id):
			return
		_selection.append(id)
		if _selection.size() >= Protocol.INITIAL_PEEKS:
			_selection_sent = true
			Network.send(Protocol.select_initial(_selection.duplicate()))
		_refresh()
	elif GameState.is_my_turn() and Protocol.step(game) == Protocol.STEP_KING_REVEAL:
		_pending_id = id
		_pending_step = Protocol.STEP_KING_REVEAL
		Network.send(Protocol.king_reveal(id))
		_refresh()


func _on_card_drag_moved(_card: Control, global_pos: Vector2) -> void:
	var over := _over_center(global_pos)
	_center_slot.modulate = Color(1.3, 1.3, 0.8) if over else Color.WHITE


func _on_card_dropped(card: Control, global_pos: Vector2) -> void:
	_center_slot.modulate = Color.WHITE
	if not _over_center(global_pos):
		return  # the card glides back to its place by itself
	var game: Dictionary = GameState.game
	if not (GameState.is_my_turn() and Protocol.step(game) == Protocol.STEP_PLAY):
		return
	_pending_id = card.get("card_id")
	_pending_step = Protocol.STEP_PLAY
	Network.send(Protocol.play_card(_pending_id, _queens_armed))
	_refresh()


func _over_center(global_pos: Vector2) -> bool:
	return _center_slot.get_global_rect().grow(DROP_MARGIN).has_point(global_pos)


func _on_queens_pressed() -> void:
	_queens_armed = not _queens_armed
	_refresh()


func _on_peeked(reason: String, cards: Array) -> void:
	if reason == Protocol.PEEK_KING and not cards.is_empty() and cards[0] is Dictionary:
		_action_label.text = "You looked at: %s" % Protocol.card_name(cards[0])
	_refresh()


func _on_server_error(_code: String, message: String, _request_type: String) -> void:
	# The server refused an action: drop what we were waiting for and re-render
	# from the last state it sent.
	_pending_id = ""
	if _selection_sent:
		_selection.clear()
		_selection_sent = false
	_refresh()
	_status.text = message


func _on_leave() -> void:
	GameState.leave_room()
