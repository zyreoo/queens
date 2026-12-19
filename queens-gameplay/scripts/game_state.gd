extends Node
## Autoload "GameState": the latest snapshot the server sent us, nothing more.
##
## The client applies no rules and computes no scores. It keeps the last
## `state` message (room + game, as PROTOCOL.md describes) and remembers
## private peeks for a few seconds so the hand can show those faces
## temporarily ("remembering them is part of the game").

const Protocol = preload("res://scripts/protocol.gd")

signal room_list_changed
## A new state snapshot arrived (room and/or game may have changed).
signal room_changed
signal game_changed
signal peeked(reason: String, cards: Array)
## We are no longer in a room. reason: a `left` reason, or "session_expired".
signal left_room(reason: String)
## code: stable error code; text: player-facing text; request_type: what failed.
signal server_error(code: String, text: String, request_type: String)

## How long a peeked card stays face-up in the local hand.
const PEEK_SECONDS := 4.0

var player_id := ""
var rooms: Array = []
## state.room; empty when not in a room.
var room: Dictionary = {}
## state.game (null until the room's first game -> {}).
var game: Dictionary = {}
## state.version of the snapshot we hold (-1 = accept anything).
var version := -1
## True once the player dismissed the result screen of the current game.
var result_acknowledged := false

# card_id -> {"card": Dictionary, "until": msec}
var _peeked: Dictionary = {}


func _ready() -> void:
	player_id = Network.player_id()
	Network.joined.connect(_on_joined)
	Network.room_list.connect(_on_room_list)
	Network.state.connect(_on_state)
	Network.left.connect(_on_left)
	Network.peek.connect(_on_peek)
	Network.server_error.connect(_on_server_error)


# --- queries -------------------------------------------------------------------
func in_room() -> bool:
	return not room.is_empty()


func players() -> Array:
	return Protocol.room_players(room)


func is_host() -> bool:
	return in_room() and Protocol.room_host(room) == player_id


func player_name(id: String) -> String:
	for p in players():
		if p is Dictionary and Protocol.player_id_of(p) == id:
			return Protocol.player_name_of(p)
	return "Player " + id.right(4)


func player_info(id: String) -> Dictionary:
	for p in players():
		if p is Dictionary and Protocol.player_id_of(p) == id:
			return p
	return {}


func phase() -> String:
	return Protocol.phase(game)


func is_my_turn() -> bool:
	return Protocol.phase(game) == Protocol.PHASE_PLAYING and Protocol.turn_player(game) == player_id


## Player IDs in seat (turn) order: from the game when there is one, else the room.
func seat_order() -> Array:
	var ids: Array = []
	for h in Protocol.hands(game):
		if h is Dictionary:
			ids.append(Protocol.hand_player(h))
	if ids.is_empty():
		for p in players():
			if p is Dictionary:
				ids.append(Protocol.player_id_of(p))
	return ids


func hand_of(id: String) -> Dictionary:
	for h in Protocol.hands(game):
		if h is Dictionary and Protocol.hand_player(h) == id:
			return h
	return {}


## A peeked card face for card_id if the peek has not expired, else {}.
func peeked_face(card_id: String) -> Dictionary:
	if not _peeked.has(card_id):
		return {}
	var entry: Dictionary = _peeked[card_id]
	if Time.get_ticks_msec() > int(entry["until"]):
		_peeked.erase(card_id)
		return {}
	return entry["card"]


# --- intents -----------------------------------------------------------------------
func leave_room() -> void:
	# Offline, the message would only reach the server after a reconnect
	# without our token and fail with not_in_room; the seat expires anyway.
	if Network.is_connected_to_server():
		Network.send(Protocol.leave_room())
	# Leaving cannot be refused; drop the room now so the UI does not hang if
	# the server's `left` never arrives (e.g. the connection is down). The
	# token is forgotten so we do not rejoin a room we chose to leave.
	Network.clear_session()
	_clear_room()
	left_room.emit(Protocol.LEFT_LEFT)


## The player closed the result screen: show the lobby next.
func acknowledge_result() -> void:
	result_acknowledged = true
	room_changed.emit()


# --- handlers -------------------------------------------------------------------
func _on_joined(msg: Dictionary) -> void:
	player_id = Protocol.joined_player_id(msg)
	# A (re)join may come with any version; accept the next state as-is.
	version = -1


func _on_room_list(msg: Dictionary) -> void:
	rooms = Protocol.rooms_of(msg)
	room_list_changed.emit()


func _on_state(msg: Dictionary) -> void:
	var v := Protocol.state_version(msg)
	if version >= 0 and v >= 0 and v < version:
		return  # stale snapshot
	version = v
	var pid := Protocol.state_player_id(msg)
	if not pid.is_empty():
		player_id = pid

	var prev_phase := Protocol.phase(game)
	room = Protocol.state_room(msg)
	game = Protocol.state_game(msg)
	var ph := Protocol.phase(game)
	if ph != prev_phase and ph != Protocol.PHASE_FINISHED:
		result_acknowledged = false
	if ph == Protocol.PHASE_SELECTING and prev_phase != Protocol.PHASE_SELECTING:
		_peeked.clear()
	room_changed.emit()
	game_changed.emit()


func _on_left(msg: Dictionary) -> void:
	var was_in_room := in_room()
	_clear_room()
	if was_in_room:
		left_room.emit(Protocol.left_reason(msg))


func _on_peek(msg: Dictionary) -> void:
	var cards := Protocol.peek_cards(msg)
	var until := Time.get_ticks_msec() + int(PEEK_SECONDS * 1000.0)
	for c in cards:
		if c is Dictionary:
			_peeked[Protocol.card_id(c)] = {"card": c, "until": until}
	peeked.emit(Protocol.peek_reason(msg), cards)


func _on_server_error(msg: Dictionary) -> void:
	var code := Protocol.error_code(msg)
	var request_type := str(msg.get("request_type", ""))
	if code == Protocol.ERR_INVALID_SESSION_TOKEN:
		# Our seat is gone (left, timed out, room closed): back to the menu.
		var was_in_room := in_room()
		_clear_room()
		if was_in_room:
			left_room.emit("session_expired")
		if request_type == Protocol.C_REJOIN and not was_in_room:
			return  # a stale token at startup is not worth an error message
	server_error.emit(code, Protocol.error_text(msg), request_type)


func _clear_room() -> void:
	room = {}
	game = {}
	version = -1
	result_acknowledged = false
	_peeked.clear()
	room_changed.emit()
	game_changed.emit()
