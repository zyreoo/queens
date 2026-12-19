extends RefCounted
## Protocol VERSION 2 turn messages for the table (queens-server-go PROTOCOL.md,
## "Changes since version 1"). TEMPORARY: scripts/protocol.gd on this branch
## still describes version 1 (play_card / king_reveal / turn_card_id). The
## client session is moving protocol.gd to version 2; once that lands, the
## table should call Protocol.* directly and this file goes away. Nothing here
## is new wire knowledge beyond PROTOCOL.md; every builder sends exactly the
## fields the server accepts (unknown fields are rejected).
##
## The server's hello announces protocol 2, so Protocol.VERSION was bumped to 2
## in protocol.gd (one line) or the client would refuse to connect.
##
## Usage: const Intents = preload("res://scripts/ui/table_intents.gd")

# --- client -> server (phase playing, your turn) ---------------------------------
const C_DRAW_CARD := "draw_card"            # step draw
const C_CALL_QUEENS := "call_queens"        # step draw, instead of drawing
const C_DISCARD_DRAWN := "discard_drawn"    # step decide
const C_SWAP_DRAWN := "swap_drawn"          # step decide, {card_id}
const C_KING_PEEK := "king_peek"            # step king_peek, {card_id}
const C_JACK_SWAP := "jack_swap"            # step jack_swap, {card_id, target_player_id, target_card_id}

# --- game.step values -----------------------------------------------------------------
const STEP_DRAW := "draw"
const STEP_DECIDE := "decide"
const STEP_KING_PEEK := "king_peek"
const STEP_JACK_SWAP := "jack_swap"

# --- last_action.type values ------------------------------------------------------------
const ACTION_DRAW := "draw"
const ACTION_CALL_QUEENS := "call_queens"
const ACTION_DISCARD := "discard"
const ACTION_SWAP := "swap"
const ACTION_KING_PEEK := "king_peek"
const ACTION_JACK_SWAP := "jack_swap"

const EFFECT_NONE := "none"
const EFFECT_KING := "king"
const EFFECT_JACK := "jack"
const EFFECT_QUEEN := "queen"

const ERR_INVALID_TARGET := "invalid_target"
const ERR_QUEENS_ALREADY_CALLED := "queens_already_called"

## Player-facing text for the codes protocol.gd (v1) does not know or words wrongly.
const ERROR_TEXT := {
	"wrong_step": "Not now: finish your current step first.",
	"invalid_target": "Pick a card of another player.",
	"queens_already_called": "Someone already called QUEENS this game.",
}


# --- builders (exact fields from PROTOCOL.md) ---------------------------------------
static func draw_card() -> Dictionary:
	return {"type": C_DRAW_CARD}


static func call_queens() -> Dictionary:
	return {"type": C_CALL_QUEENS}


static func discard_drawn() -> Dictionary:
	return {"type": C_DISCARD_DRAWN}


static func swap_drawn(card_id: String) -> Dictionary:
	return {"type": C_SWAP_DRAWN, "card_id": card_id}


static func king_peek(card_id: String) -> Dictionary:
	return {"type": C_KING_PEEK, "card_id": card_id}


static func jack_swap(card_id: String, target_player_id: String, target_card_id: String) -> Dictionary:
	return {"type": C_JACK_SWAP, "card_id": card_id, "target_player_id": target_player_id,
		"target_card_id": target_card_id}


# --- game accessors new in v2 -----------------------------------------------------------
## The card the current player drew and holds apart from the hand ({} when none).
static func drawn_card(game: Dictionary) -> Dictionary:
	var v: Variant = game.get("drawn_card", null)
	return v if v is Dictionary else {}


static func queens_called_by(game: Dictionary) -> String:
	var v: Variant = game.get("queens_called_by", "")
	return "" if v == null else str(v)


## Turns left in the final round after QUEENS; -1 when no final round is running.
static func final_turns_left(game: Dictionary) -> int:
	var v: Variant = game.get("final_turns_left", null)
	if v is int or v is float:
		return int(v)
	return -1


static func discard_count(game: Dictionary) -> int:
	var v: Variant = game.get("discard_count", 0)
	return int(v) if (v is int or v is float) else 0


## last_action.card_id (draw / swap / king_peek / jack_swap).
static func action_card_id(a: Dictionary) -> String:
	var v: Variant = a.get("card_id", "")
	return "" if v == null else str(v)


## last_action.target_card_id (jack_swap).
static func action_target_card_id(a: Dictionary) -> String:
	var v: Variant = a.get("target_card_id", "")
	return "" if v == null else str(v)


static func error_text(code: String, fallback: String) -> String:
	return str(ERROR_TEXT.get(code, fallback))
