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

# --- game events (for animations; see UI-HOOKS.md) ---------------------------------
## The game phase changed: "selecting", "playing", "finished" ("" = no game).
signal phase_changed(phase: String)
## turn_player_id changed while playing.
signal turn_changed(player_id: String)
## game.step changed while playing (draw, decide, king_peek, jack_swap).
signal step_changed(step: String)
## A new game.last_action arrived (a move just happened). Not emitted for the
## first snapshot after joining/rejoining. See PROTOCOL.md "last_action".
signal action_applied(action: Dictionary)
## Someone called QUEENS: the final round started.
signal final_round_started(caller_id: String)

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

# Server clock: Unix ms at our tick 0 (0 = unknown, a version 2 server).
var _server_epoch_msec := 0
# Local tick when the current turn times out (0 = no timer).
var _snap_deadline_tick := 0
var _turn_deadline_tick := 0
# Names seen in this room, so players who left can still be named.
var _names: Dictionary = {}

# I left; ignore what was already on its way until the server confirms.
var _leaving := false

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
	Network.session_lost.connect(func() -> void: _leaving = false)


# --- queries -------------------------------------------------------------------
func in_room() -> bool:
	return not room.is_empty()


func players() -> Array:
	return Protocol.room_players(room)


## Waiting at a Quick Play table.
func is_queued() -> bool:
	return Protocol.room_starts_at(room) > 0 and Protocol.room_phase(room) == Protocol.ROOM_LOBBY


## Longest remaining Quick Play wait in seconds.
func queue_seconds_left() -> float:
	return maxf(0.0, (Protocol.room_starts_at(room) - server_now_msec()) / 1000.0)


## A table that Quick Play opened has no host (room.host_id is empty): nobody may
## change the rules, seat bots or kick there, and everyone just marks ready.
func has_host() -> bool:
	return in_room() and not Protocol.room_host(room).is_empty()


func is_host() -> bool:
	return has_host() and Protocol.room_host(room) == player_id


func player_name(id: String) -> String:
	for p in players():
		if p is Dictionary and Protocol.player_id_of(p) == id:
			return Protocol.player_name_of(p)
	return str(_names.get(id, "Player " + id.right(4)))


## Unix ms on the server's clock (the local clock if the server sent none).
func server_now_msec() -> int:
	if _server_epoch_msec > 0:
		return _server_epoch_msec + Time.get_ticks_msec()
	return int(Time.get_unix_time_from_system() * 1000.0)


## Seconds until the server moves for whoever must act (everyone while
## selecting, else the turn player). -1 when no timer runs.
func turn_seconds_left() -> float:
	if _turn_deadline_tick == 0:
		return -1.0
	return maxf(0.0, (_turn_deadline_tick - Time.get_ticks_msec()) / 1000.0)


## A card just landed in the centre and somebody may still throw in one of the
## same rank. Whether I may is snap_open().
func snap_window_open() -> bool:
	return Time.get_ticks_msec() < _snap_deadline_tick and Protocol.snap_window(game)


## The window is open, the server lets me use it (game.snap.can_snap) and I have
## a card to throw in.
func snap_open() -> bool:
	return snap_window_open() and Protocol.can_snap(game) and not Protocol.hand_cards(hand_of(player_id)).is_empty()


## Why I cannot snap while the window is open: an error code (hand_locked,
## hand_full, snap_used), "" when I can or when no window is open.
func snap_blocked() -> String:
	if not snap_window_open() or Protocol.can_snap(game):
		return ""
	var mine := hand_of(player_id)
	if Protocol.hand_locked(mine):
		return Protocol.ERR_HAND_LOCKED
	if Protocol.hand_cards(mine).size() >= Protocol.MAX_SNAP_HAND:
		return Protocol.ERR_HAND_FULL
	return Protocol.ERR_SNAP_USED


## The server is playing my seat because I missed two turns.
func am_auto() -> bool:
	return Protocol.player_auto(player_info(player_id))


func player_info(id: String) -> Dictionary:
	for p in players():
		if p is Dictionary and Protocol.player_id_of(p) == id:
			return p
	return {}


## The match this room plays (room option target_score) in one line, "" without
## one: "Match to 100 after 3 games: Alice 45 · Bob 30".
func match_text() -> String:
	var m := Protocol.room_match(room)
	if m.is_empty():
		return ""
	var totals := Protocol.match_totals(m).map(func(t: Array) -> String: return "%s %d" % [player_name(t[0]), t[1]])
	var rounds := Protocol.match_rounds(m)
	if Protocol.match_over(m):
		var winners := Protocol.match_winners(m).map(func(id: String) -> String: return player_name(id))
		return "Match over, won by %s: %s" % [" and ".join(winners), " · ".join(totals)]
	return "Match to %d after %d %s, lowest total wins: %s" % [
		Protocol.match_target(m), rounds, "game" if rounds == 1 else "games", " · ".join(totals)]


func phase() -> String:
	return Protocol.phase(game)


func is_my_turn() -> bool:
	return Protocol.phase(game) == Protocol.PHASE_PLAYING and Protocol.turn_player(game) == player_id


func step() -> String:
	return Protocol.step(game) if Protocol.phase(game) == Protocol.PHASE_PLAYING else ""


## True when it is my turn and the server waits for `step` from me.
func my_step_is(s: String) -> bool:
	return is_my_turn() and Protocol.step(game) == s


## Opponent player IDs in turn order, starting after me.
func opponents() -> Array:
	var order := seat_order()
	var mine := order.find(player_id)
	var out: Array = []
	for i in range(1, order.size()):
		out.append(order[(maxi(mine, 0) + i) % order.size()])
	return out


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


## Give me my seat back from the server's autoplay.
func resume() -> void:
	Network.send(Protocol.resume())


# --- intents -----------------------------------------------------------------------
func leave_room() -> void:
	# Offline, the message would only reach the server after a reconnect
	# without our token and fail with not_in_room; the seat expires anyway.
	if Network.is_connected_to_server():
		Network.send(Protocol.cancel_quick_play() if is_queued() else Protocol.leave_room())
		_leaving = true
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
	_leaving = false
	player_id = Protocol.joined_player_id(msg)
	# A (re)join may come with any version; accept the next state as-is.
	version = -1


func _on_room_list(msg: Dictionary) -> void:
	rooms = Protocol.rooms_of(msg)
	room_list_changed.emit()


func _on_state(msg: Dictionary) -> void:
	if _leaving:
		return
	var v := Protocol.state_version(msg)
	if version >= 0 and v >= 0 and v < version:
		return  # stale snapshot
	version = v
	var pid := Protocol.state_player_id(msg)
	if not pid.is_empty():
		player_id = pid

	_read_clock(msg)
	var prev_game := game
	var prev_phase := Protocol.phase(game)
	room = Protocol.state_room(msg)
	game = Protocol.state_game(msg)
	for p in Protocol.room_former_players(room) + players():
		if p is Dictionary:
			_names[Protocol.player_id_of(p)] = Protocol.player_name_of(p)
	var ph := Protocol.phase(game)
	if ph != prev_phase and ph != Protocol.PHASE_FINISHED:
		result_acknowledged = false
	if ph == Protocol.PHASE_SELECTING and prev_phase != Protocol.PHASE_SELECTING:
		_peeked.clear()
	room_changed.emit()
	game_changed.emit()
	_emit_game_events(prev_game)


## Deadlines are kept in local ticks, so a wrong PC clock does not matter.
func _read_clock(msg: Dictionary) -> void:
	var now := Time.get_ticks_msec()
	var server := Protocol.state_server_time(msg)
	var deadline := Protocol.state_turn_deadline(msg)
	_server_epoch_msec = server - now if server > 0 else 0
	var snap := Protocol.state_snap_deadline(msg)
	_snap_deadline_tick = now + snap - server if server > 0 and snap > 0 else 0
	_turn_deadline_tick = now + deadline - server if server > 0 and deadline > 0 else 0


## Fine-grained events derived from the change between two snapshots. Purely
## informational: everything is already rendered from `game` above.
func _emit_game_events(prev: Dictionary) -> void:
	var ph := Protocol.phase(game)
	if ph != Protocol.phase(prev):
		phase_changed.emit(ph)
	if ph != Protocol.PHASE_PLAYING and ph != Protocol.PHASE_FINISHED:
		return
	var action := Protocol.last_action(game)
	# After (re)joining `prev` is empty: do not replay the last move.
	if not prev.is_empty() and not action.is_empty() and action != Protocol.last_action(prev):
		action_applied.emit(action)
	var caller := Protocol.queens_called_by(game)
	if not caller.is_empty() and caller != Protocol.queens_called_by(prev) and not prev.is_empty():
		final_round_started.emit(caller)
	if ph == Protocol.PHASE_PLAYING:
		var turn := Protocol.turn_player(game)
		if turn != Protocol.turn_player(prev) or Protocol.phase(prev) != Protocol.PHASE_PLAYING:
			turn_changed.emit(turn)
		var st := Protocol.step(game)
		if st != Protocol.step(prev) or turn != Protocol.turn_player(prev):
			step_changed.emit(st)


func _on_left(msg: Dictionary) -> void:
	_leaving = false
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
	if _leaving and code == Protocol.ERR_NOT_QUEUED:
		# The table started before our cancel arrived: leave the game instead.
		Network.send(Protocol.leave_room())
		return
	if request_type == Protocol.C_LEAVE_ROOM:
		_leaving = false
	if code == Protocol.ERR_INVALID_SESSION_TOKEN:
		# Our seat is gone (left, timed out, room closed): back to the menu.
		var was_in_room := in_room()
		_clear_room()
		if was_in_room:
			left_room.emit("session_expired")
		if request_type == Protocol.C_REJOIN and not was_in_room:
			return  # a stale token at startup is not worth an error message
	if Protocol.BACKGROUND_REQUESTS.has(request_type):
		return  # the player did not ask for it, so an error would only confuse
	server_error.emit(code, Protocol.error_text(msg), request_type)


func _clear_room() -> void:
	room = {}
	game = {}
	version = -1
	result_acknowledged = false
	_turn_deadline_tick = 0
	_snap_deadline_tick = 0
	_names.clear()
	_peeked.clear()
	room_changed.emit()
	game_changed.emit()
