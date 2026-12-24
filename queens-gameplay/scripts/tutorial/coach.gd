extends RefCounted
## The coach of the practice game: one short line for the step the player is in
## and for what just happened to them. It only reads GameState and returns text;
## game_screen.gd puts it in its status line:
##   text = Coach.line(text, _selection.size(), _swap_pick, _jack_pick, _queens_armed)
## Outside the practice room it returns the text it was given.
##
## The sentences are in tutorial_text.gd ("coach.*").

const Protocol = preload("res://scripts/protocol.gd")
const Device = preload("res://scripts/device.gd")
const InputDevice = preload("res://scripts/input_device.gd")
const T = preload("res://scripts/tutorial/tutorial_text.gd")

const LOW_POINTS := 4      # up to here: worth keeping
const MID_POINTS := 6      # up to here: depends on the hand
## What happened to me stays readable this long, even when a bot moves at once.
const EVENT_MSEC := 3500

## Code of the room tutorial.gd made, "" when there is none.
static var room_code := ""
static var _event := ""
static var _event_version := -1
static var _event_until := 0


static func start(code: String) -> void:
	room_code = code
	_event = ""
	_event_version = -1
	_event_until = 0


static func stop() -> void:
	start("")


static func active() -> bool:
	return not room_code.is_empty() and GameState.in_room() and Protocol.room_code(GameState.room) == room_code


## `fallback`: what the table would say by itself. `picked`: cards chosen in the
## initial selection. `swap_pick`, `jack_pick`: my card chosen for the drawn card
## or for a Jack swap, "" = none yet. `armed`: QUEENS was pressed once and waits
## for the second press.
static func line(fallback: String, picked: int, swap_pick: String, jack_pick: String, armed: bool) -> String:
	if not active() or armed:
		return fallback
	var game: Dictionary = GameState.game
	var me: String = GameState.player_id
	match GameState.phase():
		Protocol.PHASE_SELECTING:
			if Protocol.hand_selection_done(GameState.hand_of(me)) or picked >= Protocol.INITIAL_PEEKS:
				return T.t("coach.selected")
			return T.t("coach.select", [picked, Protocol.INITIAL_PEEKS])
		Protocol.PHASE_PLAYING:
			if GameState.am_auto():
				return T.t("coach.auto")
			var text := _my_step(game, me, swap_pick, jack_pick) if GameState.is_my_turn() else _while_waiting(game, me)
			return text if not text.is_empty() else fallback
	return fallback


static func _my_step(game: Dictionary, me: String, swap_pick: String, jack_pick: String) -> String:
	var a := Protocol.last_action(game)
	match GameState.step():
		Protocol.STEP_DRAW:
			var caller := Protocol.queens_called_by(game)
			if not caller.is_empty() and caller != me:
				return T.t("coach.draw.final")
			if a.is_empty():
				return T.t("coach.draw.opening")
			if _queen_came_to(a, me):
				return T.t("coach.draw.got_queen")
			if _was_swapped(a, me):
				return T.t("coach.draw.was_swapped")
			if not Protocol.can_call_queens(game):
				return _by_device("coach.draw.first", "draw")
			return T.t("coach.draw.snap" if GameState.snap_open() else "coach.draw")
		Protocol.STEP_DECIDE:
			if not swap_pick.is_empty():
				return _by_device("coach.decide.again", "ui_accept")
			return _decide(Protocol.drawn_card(game))
		Protocol.STEP_KING_PEEK:
			return T.t("coach.king")
		Protocol.STEP_JACK_SWAP:
			return T.t("coach.jack.mine" if jack_pick.is_empty() else "coach.jack.theirs")
	return ""


## `key` in the words of the device in use; `action` names the button.
static func _by_device(key: String, action: String) -> String:
	if Device.is_touch():
		return T.t(key + ".touch")
	if InputDevice.kind != InputDevice.Kind.MOUSE and not InputDevice.prompt(action).is_empty():
		return T.t(key + ".keys", [InputDevice.prompt(action)])
	return T.t(key)


## What to do with the card just drawn. Points come from the server only.
static func _decide(card: Dictionary) -> String:
	if not Protocol.card_has_face(card):
		return T.t("coach.decide")
	var points := Protocol.card_points(card)
	var worth := ""
	if points == 1:
		worth = T.t("coach.points.one")
	elif points >= 0:
		worth = T.t("coach.points", [points])
	match Protocol.card_rank(card):
		13:
			return T.t("coach.decide.king", [worth])
		11:
			return T.t("coach.decide.jack", [worth])
		12:
			return T.t("coach.decide.queen", [worth])
	if points < 0:
		return T.t("coach.decide")
	if points <= LOW_POINTS:
		return T.t("coach.decide.low", [worth])
	if points <= MID_POINTS:
		return T.t("coach.decide.mid", [worth])
	return T.t("coach.decide.high", [worth])


## Not my turn: what just happened to me, else the chance to snap.
static func _while_waiting(game: Dictionary, me: String) -> String:
	var now := Time.get_ticks_msec()
	if GameState.version != _event_version:
		_event_version = GameState.version
		var fresh := _event_line(Protocol.last_action(game), me)
		if not fresh.is_empty():
			_event = fresh
			_event_until = now + EVENT_MSEC
	if now < _event_until:
		return _event
	return T.t("coach.snap") if GameState.snap_open() else ""


static func _event_line(a: Dictionary, me: String) -> String:
	if a.is_empty():
		return T.t("coach.selected")
	if Protocol.action_player(a) == me:
		match Protocol.action_type(a):
			Protocol.ACTION_SWAP:
				return T.t("coach.after.swap")
			Protocol.ACTION_KING_PEEK:
				return T.t("coach.after.peek")
			Protocol.ACTION_JACK_SWAP:
				return T.t("coach.after.jack")
			Protocol.ACTION_CALL_QUEENS:
				return T.t("coach.after.queens")
			Protocol.ACTION_SNAP:
				return T.t("coach.after.snap" if Protocol.action_correct(a) else "coach.after.miss")
			Protocol.ACTION_DISCARD:
				if Protocol.action_effect(a) == Protocol.EFFECT_QUEEN:
					return T.t("coach.after.queen")
		return ""
	if _queen_came_to(a, me):
		return T.t("coach.got_queen")
	if _was_swapped(a, me):
		return T.t("coach.was_swapped")
	if Protocol.action_type(a) == Protocol.ACTION_CALL_QUEENS:
		return T.t("coach.queens_called")
	return ""


static func _queen_came_to(a: Dictionary, me: String) -> bool:
	return Protocol.action_type(a) == Protocol.ACTION_DISCARD and Protocol.action_effect(a) == Protocol.EFFECT_QUEEN \
		and Protocol.action_to_player(a) == me and Protocol.action_player(a) != me


static func _was_swapped(a: Dictionary, me: String) -> bool:
	return Protocol.action_type(a) == Protocol.ACTION_JACK_SWAP and Protocol.action_to_player(a) == me
