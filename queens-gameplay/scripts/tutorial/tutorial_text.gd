extends RefCounted
## Every sentence of the tutorial: the "How to play" pages, the first-launch
## offer and the coach lines of the practice game. One table, so a translation
## only has to replace TEXT (or make t() ask TranslationServer first).
##
##   const T = preload("res://scripts/tutorial/tutorial_text.gd")
##   T.t("page.goal.title")
##   T.t("coach.select", [1, 2])
##
## The rules come from the server's RULES.md and its default room options
## (4 cards, look at 2, snap on for 3 s, no QUEENS on the first lap, +5 for a
## failed call, 20 s to select, 30 s per step). Change a sentence here only
## together with that file.
##
## Coach lines go into the table's one-line status (33 px, 1120 px wide), so they
## stay under about 60 characters; tests/howto_test.gd measures every one.

const TEXT := {
	# --- buttons ------------------------------------------------------------------
	"menu.button": "HOW TO PLAY",
	"table.button": "Rules",
	"table.button.tip": "How to play: the rules, without leaving the game.",
	"nav.back": "Back",
	"nav.next": "Next",
	"nav.done": "Done",
	"nav.close": "Close",
	"nav.practice": "Practice game",
	"nav.page": "%d / %d",

	# --- pages --------------------------------------------------------------------
	"page.goal.title": "The goal",
	"page.goal.lead": "Have the fewest points in your hand when the game ends.",
	"page.goal.1": "A Queen is worth 0 and an Ace 1.",
	"page.goal.2": "2 to 10 are worth their number.",
	"page.goal.3": "A Jack and a King are worth 10 each.",
	"pic.goal.caption": "POINTS",

	"page.start.title": "The start",
	"page.start.lead": "You get 4 cards, face down. Pick 2 and look at them.",
	"page.start.1": "Only you see those two.",
	"page.start.2": "Then they turn face down again, even for you.",
	"page.start.3": "Queens is a memory game: remember what you saw.",
	"pic.start.look": "LOOK AT 2",
	"pic.start.remember": "NOW REMEMBER",

	"page.turn.title": "Your turn",
	"page.turn.lead": "Draw the top card of the deck. Only you see it.",
	"page.turn.1": "Discard it: it goes face up to the centre.",
	"page.turn.2": "Or swap it: it takes the place of one of your cards, face down, and that card goes to the centre.",
	"page.turn.3": "Either way you keep the same number of cards.",
	"pic.turn.deck": "DECK",
	"pic.turn.drawn": "DRAWN",
	"pic.turn.centre": "CENTRE",
	"pic.turn.discard": "discard",
	"pic.turn.swap": "or swap",
	"pic.turn.hand": "YOUR HAND",

	"page.specials.title": "King, Jack, Queen",
	"page.specials.lead": "They act when you discard the card you just drew.",
	"page.specials.1": "King: peek at one of your own cards.",
	"page.specials.2": "Jack: swap one of your cards with a rival's. Nobody sees either card.",
	"page.specials.3": "Queen: it goes face down into the next player's hand.",
	"page.specials.4": "A card you swap out of your hand does nothing.",
	"pic.specials.king": "PEEK",
	"pic.specials.jack": "BLIND SWAP",
	"pic.specials.queen": "PASS ON",

	"page.snap.title": "Snap",
	"page.snap.lead": "A card lands in the centre: throw in one of the same rank.",
	"page.snap.1": "You have 3 seconds. It does not matter whose turn it is.",
	"page.snap.2": "Right: you are rid of that card.",
	"page.snap.3": "Wrong: you take it back, everyone has seen it, and you draw a penalty card.",
	"pic.snap.centre": "CENTRE",
	"pic.snap.yours": "YOURS",
	"pic.snap.shout": "SNAP!",

	"page.queens.title": "Calling QUEENS",
	"page.queens.lead": "Think your hand is the lowest? Call QUEENS instead of drawing.",
	"page.queens.1": "Only at the start of your turn, and not before everyone has had a turn.",
	"page.queens.2": "Everyone else gets one more turn. Then all hands are shown.",
	"page.queens.3": "The caller loses a tie, and a caller who does not win gets 5 points more.",
	"pic.queens.shout": "QUEENS!",
	"pic.queens.total": "6 POINTS",

	"page.clock.title": "The clock",
	"page.clock.lead": "When your time runs out, the server moves for you.",
	"page.clock.1": "20 seconds to pick your 2 cards, 30 for each step of a turn.",
	"page.clock.2": "The server draws and discards for you. It never calls QUEENS for you.",
	"page.clock.3": "After two missed turns in a row it plays for you until you come back.",
	"pic.clock.time": "0:00",
	"pic.clock.auto": "THE SERVER MOVES",

	# --- first launch -------------------------------------------------------------
	"first.title": "Welcome to Queens",
	"first.text": "A memory card game. New here? Read the rules, or learn them while you play two easy bots.",
	"first.rules": "Learn the rules",
	"first.practice": "Practice game",
	"first.skip": "Skip",
	"first.note": "Both stay in the menu, under How to play.",
	"practice.room": "Practice",
	"practice.starting": "Setting up a table with two easy bots…",
	"practice.cancel": "Cancel",
	"practice.offline": "The game server cannot be reached. Try again from How to play in the menu.",
	"practice.unsupported": "This server cannot seat bots, so there is no practice game.",

	# --- coach lines (practice game) ----------------------------------------------
	"coach.select": "Pick 2 cards to look at and remember them (%d/%d)",
	"coach.selected": "Remember those two! They turn face down again",
	"coach.draw.opening": "Remember your two cards, then draw one from the deck",
	"coach.draw.first": "Your turn: click the deck to draw a card",
	"coach.draw.first.touch": "Your turn: tap the deck to draw a card",
	"coach.draw.first.keys": "Your turn: press %s to draw a card from the deck",
	"coach.draw": "Your turn: draw, or call QUEENS if your hand is the lowest",
	"coach.draw.snap": "Your turn: draw, or SNAP a card like the centre one",
	"coach.draw.final": "QUEENS was called: this is your last turn, draw a card",
	"coach.draw.got_queen": "You got a Queen, face down, as your last card. Now draw",
	"coach.draw.was_swapped": "A rival swapped one of your cards blind. Now draw",
	"coach.decide": "Swap it for one of your cards, or discard it",
	"coach.decide.low": "A low card%s: swap it for one of your cards",
	"coach.decide.mid": "Middling%s: swap it for a worse card, or discard it",
	"coach.decide.high": "A high card%s: discard it unless yours are worse",
	"coach.decide.king": "A King%s: discard it to peek at one of your cards",
	"coach.decide.jack": "A Jack%s: discard it to swap blind with a rival",
	"coach.decide.queen": "A Queen%s: swap it for one of your cards",
	"coach.decide.again": "Click that card again to swap it with the drawn one",
	"coach.decide.again.touch": "Tap that card again to swap it with the drawn one",
	"coach.decide.again.keys": "Press %s again to swap that card with the drawn one",
	"coach.points": " (%d points)",
	"coach.points.one": " (1 point)",
	"coach.king": "You discarded a King: pick one of your cards to peek at",
	"coach.jack.mine": "You discarded a Jack: pick one of your cards to give away",
	"coach.jack.theirs": "Now pick a rival's card. Neither of you sees the cards",
	"coach.snap": "Have a card of that rank? Press SNAP, then your card",
	"coach.after.swap": "Swapped. Remember where you put that card",
	"coach.after.peek": "Remember it: that card is face down again",
	"coach.after.jack": "Swapped blind: you no longer know that card of yours",
	"coach.after.queen": "Your Queen went face down to the next player",
	"coach.after.queens": "You called QUEENS: the others get one more turn each",
	"coach.after.snap": "Snapped! You are rid of that card",
	"coach.after.miss": "Wrong card: you keep it and drew a penalty card",
	"coach.got_queen": "You got a Queen, face down, as your last card",
	"coach.was_swapped": "A rival swapped one of your cards: you no longer know it",
	"coach.queens_called": "QUEENS was called: one last turn each, then all hands show",
	"coach.auto": "You missed two turns: the server plays. Press I'm back",
}


## The sentence for `key`, with `args` filled in. An unknown key comes back as
## itself, so a typo shows on screen instead of an empty line.
static func t(key: String, args: Array = []) -> String:
	var s: String = TEXT.get(key, key)
	return s % args if not args.is_empty() else s


## Keys that start with `prefix`, in table order.
static func keys(prefix: String) -> Array:
	return TEXT.keys().filter(func(k: String) -> bool: return k.begins_with(prefix))


## "page.goal.1", "page.goal.2", … as long as they exist.
static func lines(page: String) -> Array:
	var out: Array = []
	var i := 1
	while TEXT.has("page.%s.%d" % [page, i]):
		out.append(TEXT["page.%s.%d" % [page, i]])
		i += 1
	return out
