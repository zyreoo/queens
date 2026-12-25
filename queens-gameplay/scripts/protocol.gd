extends RefCounted
## Wire protocol between the Godot client and the Go server
## (queens-server-go, PROTOCOL.md, protocol version 3; version 2 still works).
##
## This is the ONLY file that knows message type names and field names on the
## wire. Everything else uses these constants and helpers.
##
## The server rejects unknown fields, so builders send exactly the fields
## PROTOCOL.md lists. JSON numbers arrive as floats: accessors convert with int().
##
## Usage: const Protocol = preload("res://scripts/protocol.gd")

## Newest protocol this client speaks, and the oldest server it can play on.
const VERSION := 3
const MIN_VERSION := 2

# Optional server abilities (Network.supports()).
const FEATURE_BOTS := "bots"
const FEATURE_RESUME := "resume"
const FEATURE_QUICK_PLAY := "quick_play"
const FEATURE_CLIENT_HELLO := "client_hello"
const FEATURE_KICK := "kick"
const FEATURE_STEAM_AUTH := "steam_auth"
const FEATURE_SNAP := "snap"
const FEATURE_EMOTES := "emotes"
## Up to MAX_PLAYERS players, room options decks and excluded_ranks.
const FEATURE_CUSTOM_GAMES := "custom_games"
## Protocol version that brought each feature. Features not in this table must be
## in the `features` list of the server's hello.
const FEATURE_SINCE := {FEATURE_BOTS: 3, FEATURE_RESUME: 3, FEATURE_QUICK_PLAY: 3}

# --- client -> server -------------------------------------------------------
const C_LIST_ROOMS := "list_rooms"
const C_CREATE_ROOM := "create_room"
const C_JOIN_ROOM := "join_room"
const C_REJOIN := "rejoin"
const C_LEAVE_ROOM := "leave_room"
const C_SET_READY := "set_ready"
const C_SELECT_INITIAL := "select_initial"
const C_DRAW_CARD := "draw_card"
const C_CALL_QUEENS := "call_queens"
const C_DISCARD_DRAWN := "discard_drawn"
const C_SWAP_DRAWN := "swap_drawn"
const C_KING_PEEK := "king_peek"
const C_JACK_SWAP := "jack_swap"
const C_QUEEN_PICK := "queen_pick"
const C_QUEEN_SWAP := "queen_swap"
const C_PING := "ping"
const C_ADD_BOT := "add_bot"
const C_REMOVE_BOT := "remove_bot"
const C_RESUME := "resume"
const C_HELLO := "hello"
const C_KICK := "kick"
const C_SNAP := "snap"
const C_EMOTE := "emote"
const C_SET_OPTIONS := "set_options"
const C_QUICK_PLAY := "quick_play"
const C_CANCEL_QUICK_PLAY := "cancel_quick_play"
## Sent by the client on its own, not by the player.
const BACKGROUND_REQUESTS := [C_LIST_ROOMS, C_PING, C_HELLO, C_EMOTE]

# --- server -> client -------------------------------------------------------
const S_HELLO := "hello"
const S_ERROR := "error"
const S_JOINED := "joined"
const S_ROOM_LIST := "room_list"
const S_LEFT := "left"
const S_PEEK := "peek"
const S_PONG := "pong"
const S_STATE := "state"
const S_CLOSING := "closing"
const S_QUEUED := "queued"
const S_HELLO_OK := "hello_ok"
const S_EMOTE := "emote"
const S_SERVER_RESTARTING := "server_restarting"
const S_UPDATE_REQUIRED := "update_required"

## Server message type -> Network signal name.
const SIGNAL_FOR_TYPE := {
	S_HELLO: "hello",
	S_ERROR: "server_error",
	S_JOINED: "joined",
	S_ROOM_LIST: "room_list",
	S_LEFT: "left",
	S_PEEK: "peek",
	S_PONG: "pong",
	S_STATE: "state",
	S_CLOSING: "closing",
	S_QUEUED: "queued",
	S_HELLO_OK: "hello_ok",
	S_EMOTE: "emote",
	S_SERVER_RESTARTING: "server_restarting",
	S_UPDATE_REQUIRED: "update_required",
}

# --- values -----------------------------------------------------------------------
const ROOM_LOBBY := "lobby"
const ROOM_IN_GAME := "in_game"
const PHASE_SELECTING := "selecting"
const PHASE_PLAYING := "playing"
const PHASE_FINISHED := "finished"
const STEP_DRAW := "draw"
const STEP_DECIDE := "decide"
const STEP_KING_PEEK := "king_peek"
const STEP_JACK_SWAP := "jack_swap"
const STEP_QUEEN_PICK := "queen_pick"   # room option queen_mode: draw2
const STEP_QUEEN_SWAP := "queen_swap"   # room option queen_mode: double_swap
const REASON_QUEENS := "queens"
const REASON_DECK_EMPTY := "deck_empty"
const REASON_ABANDONED := "abandoned"
const REASON_TURN_LIMIT := "turn_limit"
const PEEK_INITIAL := "initial"
const PEEK_KING := "king"
const ACTION_DRAW := "draw"
const ACTION_CALL_QUEENS := "call_queens"
const ACTION_DISCARD := "discard"
const ACTION_SWAP := "swap"
const ACTION_SNAP := "snap"
const ACTION_KING_PEEK := "king_peek"
const ACTION_JACK_SWAP := "jack_swap"
const ACTION_QUEEN_PICK := "queen_pick"
const ACTION_QUEEN_SWAP := "queen_swap"
const EFFECT_NONE := "none"
const EFFECT_KING := "king"
const EFFECT_JACK := "jack"
const EFFECT_QUEEN := "queen"
const LEFT_LEFT := "left"
const LEFT_TIMEOUT := "timeout"
const LEFT_ROOM_CLOSED := "room_closed"
const LEFT_REPLACED := "replaced"
const LEFT_CANCELLED := "cancelled"
const LEFT_KICKED := "kicked"
const LEFT_DELETED := "deleted"

const ERR_INVALID_SESSION_TOKEN := "invalid_session_token"
const ERR_ALREADY_IN_ROOM := "already_in_room"
const ERR_NOT_QUEUED := "not_queued"
const ERR_HAND_FULL := "hand_full"
const ERR_HAND_LOCKED := "hand_locked"
const ERR_SNAP_USED := "snap_used"
const ERR_NOT_ENOUGH_CARDS := "not_enough_cards"

## WebSocket close code: we were in no room and idle. Do not auto-reconnect.
const CLOSE_IDLE := 4001
const CLOSE_UPDATE_REQUIRED := 4002

const BOT_LEVELS := ["easy", "medium", "hard"]
const DEFAULT_BOT_LEVEL := "medium"

## Room options the lobby can edit, in display order. An option is shown only
## when the server lists it in room.options, so an entry may be added before the
## server has it. No `values` = an on/off option.
## `ranks`: a list of card ranks.
## `default`: read only here, and shown only when the room has another value, so
## that nobody is surprised by a rule the lobby cannot set.
const ROOM_OPTIONS := [
	{"key": "turn_seconds", "label": "Turn", "values": [10, 15, 20, 30, 45, 60, 90, 120], "format": "%d s"},
	{"key": "fill_with_bots", "label": "Fill with bots"},
	{"key": "bot_level", "label": "Bot level", "values": BOT_LEVELS},
	{"key": "snap", "label": "Snap"},
	{"key": "hand_size", "label": "Cards", "values": [4, 6]},
	{"key": "failed_call_penalty", "label": "Failed QUEENS", "values": [0, 5, 10, 20], "format": "+%d"},
	{"key": "no_queens_first_lap", "label": "No QUEENS on lap 1"},
	{"key": "queen_mode", "label": "Queen", "default": "classic",
		"names": {"draw2": "next player keeps 1 of 2 cards", "double_swap": "swaps two rivals' cards"}},
	{"key": "decks", "label": "Decks", "values": [1, 2, 3]},
	{"key": "excluded_ranks", "label": "Cards left out", "ranks": true},
	{"key": "target_score", "label": "Match to", "default": 0, "format": "%d points"},
]

const MIN_PLAYERS := 2
const MAX_PLAYERS := 16
## What a room holds unless somebody asks for more, and the most a server
## without FEATURE_CUSTOM_GAMES accepts.
const CLASSIC_MAX_PLAYERS := 4
const MAX_DECKS := 3
const RANKS := 13
const SUITS := 4
const DEFAULT_HAND_SIZE := 4
const INITIAL_PEEKS := 2
## From this many cards on the server refuses a snap (hand_full). Only used to
## say why SNAP is off: whether it is off comes from game.snap.can_snap.
const MAX_SNAP_HAND := 12
const MAX_PLAYER_NAME := 20
const MAX_ROOM_NAME := 32
const MAX_STEAM_TICKET := 5120   # hex characters
const ROOM_CODE_LENGTH := 6

## Player-facing text for stable error codes (PROTOCOL.md "Error codes").
const ERROR_TEXT := {
	"bad_message": "The server did not understand the client (bad message).",
	"unknown_type": "The server does not know this request.",
	"rate_limited": "Slow down: too many actions at once.",
	"already_in_room": "You are already in a room.",
	"not_in_room": "You are not in a room.",
	"room_not_found": "No room with that code.",
	"room_full": "That room is full.",
	"game_in_progress": "A game is running in that room.",
	"no_game": "No game is running.",
	"invalid_player_name": "Pick a name of 1–20 characters.",
	"name_taken": "Someone in that room already has this name.",
	"invalid_room_name": "Pick a room name of 1–32 characters.",
	"invalid_max_players": "This server does not allow that many players in a room.",
	"not_enough_cards": "Too few cards for a full table: add a deck, put ranks back or deal fewer cards.",
	"invalid_room_code": "That is not a valid room code.",
	"invalid_session_token": "Your previous session has expired.",
	"too_many_rooms": "The server is full. Try again later.",
	"wrong_phase": "You cannot do that right now.",
	"not_your_turn": "It is not your turn.",
	"wrong_step": "You cannot do that at this point of your turn.",
	"invalid_target": "Pick a card of another player.",
	"queens_already_called": "QUEENS has already been called this game.",
	"card_not_in_hand": "That card is not in your hand.",
	"invalid_selection": "Pick exactly 2 different cards.",
	"already_selected": "You already picked your cards.",
	"invalid_turn_seconds": "Turns last 10 to 120 seconds.",
	"not_host": "Only the host can do that.",
	"invalid_bot_level": "The server does not know that bot level.",
	"invalid_options": "The server does not accept that option.",
	"in_queue": "Wait until Quick Play has found a table.",
	"not_queued": "The game has already started.",
	"kicked": "The host removed you from this room.",
	"server_restarting": "The server is about to restart. Try again in a few minutes.",
	"queens_too_early": "Everyone must have a turn before QUEENS can be called.",
	"hand_locked": "That hand is locked: its owner called QUEENS.",
	"snap_closed": "Too late to snap.",
	"snap_used": "You already missed on this card.",
	"hand_full": "Your hand is full: with 12 cards or more you cannot snap.",
	"invalid_emote": "The server does not know that emote.",
	"invalid_config": "The server could not start a game with these room options.",
	"unknown_move": "The server does not know that move.",
	"unknown_player": "You are not a player in this game.",
	"player_not_found": "That player is not here any more.",
	"bot_not_found": "That bot has already left.",
	"too_many_rooms_from_ip": "Too many open rooms from your network.",
	"name_not_allowed": "Please pick another name.",
	"internal_error": "The server hit a bug. Please report it.",
}


# --- message builders (exact fields from PROTOCOL.md) -----------------------------
static func list_rooms() -> Dictionary:
	return {"type": C_LIST_ROOMS}


## options: room options that differ from the defaults; {} = do not send any.
static func create_room(player_name: String, room_name: String, is_public: bool, max_players: int,
		options: Dictionary = {}) -> Dictionary:
	var msg := {"type": C_CREATE_ROOM, "player_name": player_name, "room_name": room_name,
		"public": is_public, "max_players": max_players}
	if not options.is_empty():
		msg["room_options"] = options
	return msg


static func join_room(player_name: String, code: String) -> Dictionary:
	return {"type": C_JOIN_ROOM, "player_name": player_name, "code": code.strip_edges().to_upper()}


static func rejoin(session_token: String) -> Dictionary:
	return {"type": C_REJOIN, "session_token": session_token}


static func leave_room() -> Dictionary:
	return {"type": C_LEAVE_ROOM}


static func set_ready(ready: bool) -> Dictionary:
	return {"type": C_SET_READY, "ready": ready}


static func select_initial(card_ids: Array) -> Dictionary:
	return {"type": C_SELECT_INITIAL, "card_ids": card_ids}


static func draw_card() -> Dictionary:
	return {"type": C_DRAW_CARD}


static func call_queens() -> Dictionary:
	return {"type": C_CALL_QUEENS}


static func discard_drawn() -> Dictionary:
	return {"type": C_DISCARD_DRAWN}


## Put the drawn card into the hand in place of card_id (which goes to the center).
static func swap_drawn(card_id: String) -> Dictionary:
	return {"type": C_SWAP_DRAWN, "card_id": card_id}


static func king_peek(card_id: String) -> Dictionary:
	return {"type": C_KING_PEEK, "card_id": card_id}


## Blind swap after a discarded Jack: my card_id <-> target_card_id of target_player_id.
static func jack_swap(card_id: String, target_player_id: String, target_card_id: String) -> Dictionary:
	return {"type": C_JACK_SWAP, "card_id": card_id, "target_player_id": target_player_id,
		"target_card_id": target_card_id}


## Keep card_id of the two cards dealt to me (queen_cards); the other goes to the center.
static func queen_pick(card_id: String) -> Dictionary:
	return {"type": C_QUEEN_PICK, "card_id": card_id}


## Blind swap between two different rivals after a discarded Queen.
static func queen_swap(player_a: String, card_a: String, player_b: String, card_b: String) -> Dictionary:
	return {"type": C_QUEEN_SWAP, "target_player_id": player_a, "target_card_id": card_a,
		"second_player_id": player_b, "second_card_id": card_b}


static func ping() -> Dictionary:
	return {"type": C_PING}


## Host only, in the lobby. level: one of BOT_LEVELS.
static func add_bot(level: String) -> Dictionary:
	return {"type": C_ADD_BOT, "level": level}


static func remove_bot(player_id: String) -> Dictionary:
	return {"type": C_REMOVE_BOT, "player_id": player_id}


## First message on a connection, only when the server lists client_hello.
## steam_ticket: hex, only when the server lists steam_auth; "" = guest.
static func hello(build: int, platform: String, steam_ticket: String = "") -> Dictionary:
	var msg := {"type": C_HELLO, "protocol": VERSION, "build": build, "platform": platform.left(32)}
	if not steam_ticket.is_empty() and steam_ticket.length() <= MAX_STEAM_TICKET:
		msg["steam_ticket"] = steam_ticket
	return msg


## Whether the server accepted our Steam ticket.
static func hello_ok_authenticated(msg: Dictionary) -> bool:
	return msg.get("authenticated", false) == true


## Why it did not: "" when there was no ticket.
static func hello_ok_auth_error(msg: Dictionary) -> String:
	return _str(msg, "auth_error")


## I think card_id has the same rank as the centre card center_card_id.
static func snap(card_id: String, center_card_id: String) -> Dictionary:
	return {"type": C_SNAP, "card_id": card_id, "center_card_id": center_card_id}


static func emote(id: String) -> Dictionary:
	return {"type": C_EMOTE, "id": id}


## Host only, in the lobby. The player cannot come back to this room.
static func kick(player_id: String) -> Dictionary:
	return {"type": C_KICK, "player_id": player_id}


## Host only, in the lobby. options: only the ones to change.
static func set_options(options: Dictionary) -> Dictionary:
	return {"type": C_SET_OPTIONS, "room_options": options}


static func quick_play(player_name: String) -> Dictionary:
	return {"type": C_QUICK_PLAY, "player_name": player_name}


static func cancel_quick_play() -> Dictionary:
	return {"type": C_CANCEL_QUICK_PLAY}


## Take my seat back after the server played for me (player_auto).
static func resume() -> Dictionary:
	return {"type": C_RESUME}


# --- generic accessors --------------------------------------------------------------
static func msg_type(msg: Dictionary) -> String:
	return str(msg.get("type", ""))


static func request_id(msg: Dictionary) -> String:
	var r: Variant = msg.get("request_id", "")
	return "" if r == null else str(r)


static func _str(d: Dictionary, key: String) -> String:
	var v: Variant = d.get(key, "")
	return "" if v == null else str(v)


static func _int(d: Dictionary, key: String, fallback: int = 0) -> int:
	var v: Variant = d.get(key, fallback)
	if v is int or v is float:
		return int(v)
	return fallback


static func _bool(d: Dictionary, key: String, fallback: bool = false) -> bool:
	return d.get(key, fallback) == true


static func _dict(d: Dictionary, key: String) -> Dictionary:
	var v: Variant = d.get(key, null)
	return v if v is Dictionary else {}


static func _array(d: Dictionary, key: String) -> Array:
	var v: Variant = d.get(key, null)
	return v if v is Array else []


# --- hello / joined / left / error / peek -------------------------------------------
static func hello_protocol(msg: Dictionary) -> int:
	return _int(msg, "protocol", -1)


static func hello_server(msg: Dictionary) -> String:
	return _str(msg, "server")


## Optional list of abilities; null when the server does not send one.
static func hello_features(msg: Dictionary) -> Variant:
	var v: Variant = msg.get("features", null)
	return v if v is Array else null


## Emote ids the server accepts.
static func hello_emotes(msg: Dictionary) -> Array:
	return _array(msg, "emotes")


static func hello_reconnect_grace(msg: Dictionary) -> int:
	return _int(msg, "reconnect_grace_seconds")


static func joined_player_id(msg: Dictionary) -> String:
	return _str(msg, "player_id")


static func joined_token(msg: Dictionary) -> String:
	return _str(msg, "session_token")


static func joined_room_code(msg: Dictionary) -> String:
	return _str(msg, "room_code")


static func left_reason(msg: Dictionary) -> String:
	return _str(msg, "reason")


static func error_code(msg: Dictionary) -> String:
	var c := _str(msg, "code")
	return "error" if c.is_empty() else c


static func error_message(msg: Dictionary) -> String:
	return _str(msg, "message")


## Text to show a player for an error message.
static func error_text(msg: Dictionary) -> String:
	var code := error_code(msg)
	var text := str(ERROR_TEXT.get(code, error_message(msg) if not error_message(msg).is_empty() else code))
	var wait := _int(msg, "retry_after_ms")
	if wait > 0:
		text += " Try again in %d s." % ceili(wait / 1000.0)
	return text


static func peek_reason(msg: Dictionary) -> String:
	return _str(msg, "reason")


static func peek_cards(msg: Dictionary) -> Array:
	return _array(msg, "cards")


# --- room_list ------------------------------------------------------------------------
static func rooms_of(msg: Dictionary) -> Array:
	return _array(msg, "rooms")


static func listed_code(entry: Dictionary) -> String:
	return _str(entry, "code")


static func listed_name(entry: Dictionary) -> String:
	return _str(entry, "name")


static func listed_players(entry: Dictionary) -> int:
	return _int(entry, "players")


static func listed_max_players(entry: Dictionary) -> int:
	return _int(entry, "max_players", CLASSIC_MAX_PLAYERS)


static func listed_in_game(entry: Dictionary) -> bool:
	return _bool(entry, "in_game")


# --- state ------------------------------------------------------------------------------
static func state_version(msg: Dictionary) -> int:
	return _int(msg, "version", -1)


static func state_player_id(msg: Dictionary) -> String:
	return _str(msg, "player_id")


## Server clock (Unix ms) when this state was sent; 0 on a version 2 server.
static func state_server_time(msg: Dictionary) -> int:
	return _int(msg, "server_time")


## When the server moves for the current player (Unix ms); 0 when no timer runs.
static func state_turn_deadline(msg: Dictionary) -> int:
	return _int(msg, "turn_deadline")


static func state_room(msg: Dictionary) -> Dictionary:
	return _dict(msg, "room")


## game is null until the room's first game starts -> {}.
static func state_game(msg: Dictionary) -> Dictionary:
	return _dict(msg, "game")


# --- room -------------------------------------------------------------------------------
static func room_code(room: Dictionary) -> String:
	return _str(room, "code")


static func room_name(room: Dictionary) -> String:
	return _str(room, "name")


static func room_host(room: Dictionary) -> String:
	return _str(room, "host_id")


static func room_phase(room: Dictionary) -> String:
	return _str(room, "phase")


static func room_public(room: Dictionary) -> bool:
	return _bool(room, "public")


static func room_max_players(room: Dictionary) -> int:
	return _int(room, "max_players", CLASSIC_MAX_PLAYERS)


static func room_games_played(room: Dictionary) -> int:
	return _int(room, "games_played")


static func room_players(room: Dictionary) -> Array:
	return _array(room, "players")


static func room_options(room: Dictionary) -> Dictionary:
	return _dict(room, "options")


# --- decks and ranks (FEATURE_CUSTOM_GAMES) -----------------------------------------------

## Whether these room options come from a server with custom games.
static func options_custom(options: Dictionary) -> bool:
	return options.has("decks") and options.has("excluded_ranks")


static func options_decks(options: Dictionary) -> int:
	return clampi(_int(options, "decks", 1), 1, MAX_DECKS)


static func options_hand_size(options: Dictionary) -> int:
	return _int(options, "hand_size", DEFAULT_HAND_SIZE)


## The ranks left out, as sorted ints (JSON numbers are floats).
static func options_excluded(options: Dictionary) -> Array:
	return rank_list(_array(options, "excluded_ranks"))


static func rank_list(values: Array) -> Array:
	var out: Array = []
	for v in values:
		if (v is int or v is float) and int(v) >= 1 and int(v) <= RANKS and not out.has(int(v)):
			out.append(int(v))
	out.sort()
	return out


static func card_count(decks: int, excluded: Array) -> int:
	return decks * SUITS * (RANKS - excluded.size())


## What the server asks for before it accepts options: every hand, the centre
## card and one draw each.
static func cards_needed(max_players: int, hand_size: int) -> int:
	return max_players * (hand_size + 1) + 1


## The most players these rules can seat.
static func max_players_for(decks: int, excluded: Array, hand_size: int) -> int:
	return clampi(floori((card_count(decks, excluded) - 1) / float(hand_size + 1)), 0, MAX_PLAYERS)


## How many decks the server takes for a new room when nobody says: the fewest
## that leave everyone a few draws before the first reshuffle.
static func default_decks(max_players: int, hand_size: int, excluded: Array) -> int:
	var decks := 1
	while decks < MAX_DECKS and card_count(decks, excluded) <= max_players * (hand_size + 4):
		decks += 1
	return decks


## Unix ms when a waiting Quick Play table starts at the latest; 0 = not waiting.
static func room_starts_at(room: Dictionary) -> int:
	return _int(room, "starts_at")


## An option this client only shows, and whether there is something to show.
static func option_read_only(spec: Dictionary) -> bool:
	return spec.has("default")


static func option_shown(spec: Dictionary, options: Dictionary) -> bool:
	if not options.has(spec.key):
		return false
	var value: Variant = options[spec.key]
	return not option_read_only(spec) or str(int(value) if value is float else value) != str(spec.default)


## The running totals of a match (room option target_score), {} without one.
static func room_match(room: Dictionary) -> Dictionary:
	return _dict(room, "match")


static func match_target(m: Dictionary) -> int:
	return _int(m, "target_score")


## Games of this match that are finished.
static func match_rounds(m: Dictionary) -> int:
	return _int(m, "rounds")


static func match_over(m: Dictionary) -> bool:
	return _bool(m, "over")


static func match_winners(m: Dictionary) -> Array:
	return _array(m, "winners")


## [[player_id, total], ...] in seat order.
static func match_totals(m: Dictionary) -> Array:
	var out: Array = []
	for t in _array(m, "totals"):
		if t is Dictionary:
			out.append([_str(t, "player_id"), _int(t, "total")])
	return out


## "30 s", "Medium", "On": an option value for display.
static func option_text(spec: Dictionary, value: Variant) -> String:
	if spec.has("ranks"):
		var ranks := rank_list(value if value is Array else [])
		return "none" if ranks.is_empty() else ", ".join(ranks.map(rank_short))
	if spec.has("names"):
		return str(spec.names.get(value, value))
	if not spec.has("values") and not spec.has("format"):
		return "On" if value == true else "Off"
	if value is float or value is int:
		return str(spec.get("format", "%d")) % int(value)
	return str(value).capitalize()


## [{id, name}] of players who left during the finished game.
static func room_former_players(room: Dictionary) -> Array:
	return _array(room, "former_players")


static func player_id_of(player: Dictionary) -> String:
	return _str(player, "id")


static func player_name_of(player: Dictionary) -> String:
	return _str(player, "name")


static func player_ready(player: Dictionary) -> bool:
	return _bool(player, "ready")


## A missing "connected" counts as connected.
static func player_connected(player: Dictionary) -> bool:
	return player.get("connected", true) == true


static func player_is_host(player: Dictionary) -> bool:
	return _bool(player, "is_host")


static func player_is_bot(player: Dictionary) -> bool:
	return _bool(player, "is_bot")


static func player_bot_level(player: Dictionary) -> String:
	return _str(player, "bot_level")


## The server plays this seat because its player missed two turns.
static func player_auto(player: Dictionary) -> bool:
	return _bool(player, "auto")


## This player left mid-game; the server plays the seat to the end.
static func player_left(player: Dictionary) -> bool:
	return _bool(player, "left")


## Unix time (seconds) when a disconnected player loses their seat; 0 if connected.
static func player_disconnected_until(player: Dictionary) -> int:
	return _int(player, "disconnected_until")


# --- game -------------------------------------------------------------------------------
static func phase(game: Dictionary) -> String:
	return _str(game, "phase")


static func step(game: Dictionary) -> String:
	return _str(game, "step")


static func turn_player(game: Dictionary) -> String:
	return _str(game, "turn_player_id")


## The card the current player drew (step decide), {} otherwise. Face only for its owner.
static func drawn_card(game: Dictionary) -> Dictionary:
	return _dict(game, "drawn_card")


## The cards dealt to the current player in step queen_pick (usually two). Faces
## only for that player.
static func queen_cards(game: Dictionary) -> Array:
	return _array(game, "queen_cards")


## Whether the Queen just discarded went into another player's hand (queen_mode
## classic). Otherwise it lies in the center: the other modes, or nobody could
## take it.
static func queen_was_passed(game: Dictionary) -> bool:
	var a := last_action(game)
	return action_effect(a) == EFFECT_QUEEN and not action_to_player(a).is_empty() \
		and card_id(center_card(game)) != card_id(action_card(a))


static func queens_called_by(game: Dictionary) -> String:
	return _str(game, "queens_called_by")


static func final_turns_left(game: Dictionary) -> int:
	return _int(game, "final_turns_left")


static func discard_count(game: Dictionary) -> int:
	return _int(game, "discard_count")


static func deck_count(game: Dictionary) -> int:
	return _int(game, "deck_count")


static func center_card(game: Dictionary) -> Dictionary:
	return _dict(game, "center_card")


static func hands(game: Dictionary) -> Array:
	return _array(game, "hands")


static func hand_player(hand: Dictionary) -> String:
	return _str(hand, "player_id")


static func hand_cards(hand: Dictionary) -> Array:
	return _array(hand, "cards")


static func hand_selection_done(hand: Dictionary) -> bool:
	return _bool(hand, "selection_done")


## The hand of the player who called QUEENS: nothing may change it any more.
static func hand_locked(hand: Dictionary) -> bool:
	return _bool(hand, "locked")


## Unix ms when the snap window closes; 0 = no window.
static func state_snap_deadline(msg: Dictionary) -> int:
	return _int(msg, "snap_deadline")


## The centre card can be snapped by somebody (game.snap is there).
static func snap_window(game: Dictionary) -> bool:
	return not _dict(game, "snap").is_empty()


## The snap window is mine to use: not missed on this card yet, hand not locked,
## fewer than 12 cards.
static func can_snap(game: Dictionary) -> bool:
	return _bool(_dict(game, "snap"), "can_snap")


## Whether the player to move may call QUEENS. Older servers do not say: true.
static func can_call_queens(game: Dictionary) -> bool:
	return _bool(game, "can_call_queens", true)


static func last_action(game: Dictionary) -> Dictionary:
	return _dict(game, "last_action")


static func action_type(a: Dictionary) -> String:
	return _str(a, "type")


static func action_player(a: Dictionary) -> String:
	return _str(a, "player_id")


static func action_card(a: Dictionary) -> Dictionary:
	return _dict(a, "card")


## Snap: whether the rank matched.
static func action_correct(a: Dictionary) -> bool:
	return _bool(a, "correct")


static func action_effect(a: Dictionary) -> String:
	return _str(a, "effect")


static func action_to_player(a: Dictionary) -> String:
	return _str(a, "to_player_id")


## draw: the drawn card; swap: the drawn card now in the hand; king_peek: the
## peeked card; jack_swap: the actor's own swapped card.
static func action_card_id(a: Dictionary) -> String:
	return _str(a, "card_id")


static func action_target_card_id(a: Dictionary) -> String:
	return _str(a, "target_card_id")


## queen_swap: the other side of the swap.
static func action_second_player(a: Dictionary) -> String:
	return _str(a, "second_player_id")


static func action_second_card_id(a: Dictionary) -> String:
	return _str(a, "second_card_id")


static func action_reshuffled(a: Dictionary) -> bool:
	return _bool(a, "reshuffled")


static func result(game: Dictionary) -> Dictionary:
	return _dict(game, "result")


static func result_reason(res: Dictionary) -> String:
	return _str(res, "reason")


static func result_called_by(res: Dictionary) -> String:
	return _str(res, "called_by")


static func result_left_player(res: Dictionary) -> String:
	return _str(res, "left_player_id")


## Players who left mid-game (they never win).
static func result_forfeited(res: Dictionary) -> Array:
	return _array(res, "forfeited_player_ids")


static func result_winners(res: Dictionary) -> Array:
	return _array(res, "winners")


static func result_players(res: Dictionary) -> Array:
	return _array(res, "players")


## Points the caller got on top of (or instead of) the hand; 0 = none.
static func result_adjustment(pr: Dictionary) -> int:
	return _int(pr, "adjustment")


static func result_player_id(pr: Dictionary) -> String:
	return _str(pr, "player_id")


static func result_score(pr: Dictionary) -> int:
	return _int(pr, "score")


static func result_hand(pr: Dictionary) -> Array:
	return _array(pr, "hand")


# --- cards ------------------------------------------------------------------------------
static func card_id(card: Dictionary) -> String:
	return _str(card, "id")


## What the card counts for in this room, from the server; -1 = not told.
static func card_points(card: Dictionary) -> int:
	return _int(card, "points", -1)


static func card_suit(card: Dictionary) -> String:
	return _str(card, "suit")


static func card_rank(card: Dictionary) -> int:
	return _int(card, "rank")


## A card without suit/rank is face down for this player.
static func card_has_face(card: Dictionary) -> bool:
	return card.has("rank") and card.has("suit") and card_rank(card) > 0


static func rank_name(rank: int) -> String:
	match rank:
		1:
			return "Ace"
		11:
			return "Jack"
		12:
			return "Queen"
		13:
			return "King"
	return str(rank)


## "A", "7", "K": the corner of the card.
static func rank_short(rank: int) -> String:
	return rank_name(rank) if rank >= 2 and rank <= 10 else rank_name(rank).left(1)


static func card_name(card: Dictionary) -> String:
	if not card_has_face(card):
		return "a card"
	return "%s of %s" % [rank_name(card_rank(card)), card_suit(card)]
