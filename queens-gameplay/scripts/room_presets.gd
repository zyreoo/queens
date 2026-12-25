extends RefCounted
## Custom games: ready-made sets of room options with a difficulty label. The
## server does not know about them. A room "has" a preset when its options match
## one; anything else is "Custom".
##   const RoomPresets = preload("res://scripts/room_presets.gd")

const Protocol = preload("res://scripts/protocol.gd")

## Every option a preset decides, with the server's default. Options that are not
## here (fill_with_bots, target_score...) stay as the host has them. `decks` is
## not here: unless a preset names it, it follows from the size of the room.
const BASE := {
	"turn_seconds": 30, "bot_level": "medium", "snap": true, "hand_size": 4, "failed_call_penalty": 5,
	"no_queens_first_lap": true, "queen_mode": "classic", "excluded_ranks": [],
}
const CLASSIC := "classic"
const CUSTOM_NAME := "Custom"
## `options`: what differs from BASE. Values must be ones the lobby offers
## (Protocol.ROOM_OPTIONS).
const PRESETS := [
	{"id": CLASSIC, "name": "Classic", "difficulty": "Normal", "about": "The standard rules.", "options": {}},
	{"id": "easy", "name": "Easy", "difficulty": "Easy",
		"about": "No J, Q or K, 60 s turns, easy bots.",
		"options": {"excluded_ranks": [11, 12, 13], "turn_seconds": 60, "bot_level": "easy"}},
	{"id": "hard", "name": "Hard", "difficulty": "Hard",
		"about": "6 cards, 15 s turns, hard bots, failed QUEENS +10.",
		"options": {"hand_size": 6, "turn_seconds": 15, "bot_level": "hard", "failed_call_penalty": 10}},
	{"id": "no_sevens", "name": "No sevens", "difficulty": "Normal",
		"about": "The 7s stay in the box.", "options": {"excluded_ranks": [7]}},
	{"id": "no_numbers", "name": "No numbers", "difficulty": "Hard",
		"about": "Only 10, J, Q and K: most cards do something.",
		"options": {"excluded_ranks": [1, 2, 3, 4, 5, 6, 7, 8, 9]}},
	{"id": "chaos", "name": "Chaos", "difficulty": "Extreme",
		"about": "3 decks, 6 cards, 15 s turns, the Queen swaps two rivals' cards.",
		"options": {"decks": 3, "hand_size": 6, "turn_seconds": 15, "queen_mode": "double_swap"}},
]


static func by_id(id: String) -> Dictionary:
	for p in PRESETS:
		if p.id == id:
			return p
	return PRESETS[0]


## "Chaos · Extreme"; just "Hard" when both words are the same.
static func title(preset: Dictionary) -> String:
	return preset.name if preset.name == preset.difficulty else "%s · %s" % [preset.name, preset.difficulty]


## For create_room: only what differs from the defaults. The server picks the
## number of decks.
static func create_options(preset: Dictionary) -> Dictionary:
	return (preset.options as Dictionary).duplicate(true)


## For set_options: everything the preset decides, so that nothing of the rules
## before it stays.
static func full_options(preset: Dictionary, max_players: int) -> Dictionary:
	var out := BASE.duplicate(true)
	out.merge(create_options(preset), true)
	if not out.has("decks"):
		out["decks"] = Protocol.default_decks(max_players, out.hand_size, out.excluded_ranks)
	return out


## The most players a preset can seat.
static func seats(preset: Dictionary) -> int:
	var o := full_options(preset, Protocol.MAX_PLAYERS)
	return Protocol.max_players_for(o.decks, o.excluded_ranks, o.hand_size)


static func fits(preset: Dictionary, max_players: int) -> bool:
	return seats(preset) >= max_players


## The preset that a room with these options plays, {} for none. Options that the
## server does not send are not compared.
static func matching(options: Dictionary, max_players: int) -> Dictionary:
	for p in PRESETS:
		var want := full_options(p, max_players)
		if want.keys().all(func(k: String) -> bool: return not options.has(k) or _same(options[k], want[k])):
			return p
	return {}


## JSON numbers arrive as floats.
static func _same(got: Variant, want: Variant) -> bool:
	if want is Array:
		return got is Array and Protocol.rank_list(got) == want
	if got is float:
		return want is int and is_equal_approx(got, want)
	return typeof(got) == typeof(want) and got == want
