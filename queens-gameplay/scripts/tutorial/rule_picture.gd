extends Control
## The picture of one "How to play" page, made from the game's own card widget
## (scenes/card.tscn), chips and a few arrows. Fixed size, no input.
##
##   const RulePicture = preload("res://scripts/tutorial/rule_picture.gd")
##   var pic := RulePicture.create("snap", 1.5)   # a page id of how_to_play.gd
##
## The pages below are written in px of the phone size (SIZE); the helpers
## multiply every place, size and font by `zoom`, so the pixel font stays sharp.
## Only the start page moves (two cards turn over and back); with "Reduce
## motion" it stands still.

const UI = preload("res://scripts/ui/ui.gd")
const T = preload("res://scripts/tutorial/tutorial_text.gd")
const CARD_SCENE := preload("res://scenes/card.tscn")

const SIZE := Vector2(500, 330)
const CARD := Vector2(90, 135)
const CARD_BIG := Vector2(110, 165)
const CARD_SMALL := Vector2(60, 90)
const ARROW_WIDTH := 5.0
const ARROW_HEAD := 16.0
const LOOK_SECONDS := 2.4

var page := ""
var zoom := 1.0
var _arrows: Array = []          # [from, to]
var _ink: Control
var _look_cards: Array = []      # [card node, face] of the start page
var _look_chip: PanelContainer
var _looking := true


static func create(page_id: String, times: float) -> Control:
	var p: Control = (load("res://scripts/tutorial/rule_picture.gd") as GDScript).new()
	p.set("page", page_id)
	p.set("zoom", times)
	p.name = "Picture"
	return p


func _ready() -> void:
	custom_minimum_size = SIZE * zoom
	size = SIZE * zoom
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	match page:
		"goal":
			_goal()
		"start":
			_start()
		"turn":
			_turn()
		"specials":
			_specials()
		"snap":
			_snap()
		"queens":
			_queens()
		"clock":
			_clock()
	# Arrows lie over the table, under nothing: drawn last.
	_ink = Control.new()
	_ink.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_ink.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_ink.draw.connect(_draw_arrows)
	add_child(_ink)


# --- the pages -----------------------------------------------------------------

func _goal() -> void:
	var faces := [["Hearts", 12, "0", UI.COLOR_GREEN], ["Spades", 1, "1", UI.COLOR_GOLD], ["Diamonds", 7, "7", UI.COLOR_GOLD],
		["Clubs", 11, "10", UI.COLOR_RED], ["Hearts", 13, "10", UI.COLOR_RED]]
	_tag(T.t("pic.goal.caption"), UI.COLOR_MUTED, Vector2(SIZE.x / 2.0, 34))
	for i in faces.size():
		var x := 9.0 + i * (CARD.x + 8.0)
		_card(Vector2(x, 70), faces[i][0], faces[i][1], CARD)
		_tag(faces[i][2], faces[i][3], Vector2(x + CARD.x / 2.0, 240), UI.FS_BODY)


func _start() -> void:
	var faces := [["Spades", 9], ["Hearts", 3], ["Clubs", 13], ["Diamonds", 5]]
	for i in faces.size():
		var c := _card(Vector2(13.0 + i * (CARD_BIG.x + 11.0), 62), "", 0, CARD_BIG)
		if i == 1 or i == 2:
			_look_cards.append([c, faces[i]])
	_look_chip = _tag(T.t("pic.start.look"), UI.COLOR_BLUE, Vector2(SIZE.x / 2.0, 276))
	_show_look(true)
	if bool(Effects.setting("reduce_motion")):
		return
	var timer := Timer.new()
	timer.wait_time = LOOK_SECONDS
	timer.autostart = true
	timer.timeout.connect(func() -> void: _show_look(not _looking))
	add_child(timer)


## The two cards face up and lifted, or everything face down again.
func _show_look(on: bool) -> void:
	_looking = on
	for entry in _look_cards:
		var c: Control = entry[0]
		c.set_card({"id": c.card_id, "suit": entry[1][0], "rank": entry[1][1]} if on else {"id": c.card_id})
		c.selected = on
	(_look_chip.get_node("Text") as Label).text = T.t("pic.start.look" if on else "pic.start.remember")
	UI.set_chip_color(_look_chip, UI.COLOR_BLUE if on else UI.COLOR_GOLD)
	_center(_look_chip, Vector2(SIZE.x / 2.0, 276))


func _turn() -> void:
	var y := 34.0
	var deck := Vector2(10, y)
	var drawn := Vector2(205, y)
	var centre := Vector2(400, y)
	_card(deck + Vector2(5, -5), "", 0, CARD)   # a second back: the deck is a stack
	_card(deck, "", 0, CARD)
	var d := _card(drawn, "Diamonds", 4, CARD)
	d.highlighted = true
	_card(centre, "Clubs", 9, CARD)
	_text(T.t("pic.turn.deck"), Vector2(deck.x + CARD.x / 2.0, 14))
	_text(T.t("pic.turn.drawn"), Vector2(drawn.x + CARD.x / 2.0, 14), UI.COLOR_GOLD)
	_text(T.t("pic.turn.centre"), Vector2(centre.x + CARD.x / 2.0, 14))
	var mid := y + CARD.y / 2.0
	_arrow(Vector2(deck.x + CARD.x + 16, mid), Vector2(drawn.x - 12, mid))
	_arrow(Vector2(drawn.x + CARD.x + 12, mid), Vector2(centre.x - 12, mid))
	_text(T.t("pic.turn.discard"), Vector2((drawn.x + CARD.x + centre.x) / 2.0, mid - 26), UI.COLOR_CREAM)
	# The hand below: the drawn card may go there instead.
	var hand_y := 232.0
	var hand_x := drawn.x + CARD.x / 2.0 - (4.0 * CARD_SMALL.x + 3.0 * 8.0) / 2.0
	for i in 4:
		_card(Vector2(hand_x + i * (CARD_SMALL.x + 8.0), hand_y), "", 0, CARD_SMALL)
	_arrow(Vector2(drawn.x + CARD.x / 2.0, y + CARD.y + 10), Vector2(drawn.x + CARD.x / 2.0, hand_y - 10))
	_text(T.t("pic.turn.swap"), Vector2(drawn.x + CARD.x + 52, (y + CARD.y + hand_y) / 2.0), UI.COLOR_CREAM)
	_text(T.t("pic.turn.hand"), Vector2(hand_x - 62, hand_y + CARD_SMALL.y / 2.0))


func _specials() -> void:
	var cards := [["Spades", 13, "pic.specials.king", UI.COLOR_BLUE], ["Hearts", 11, "pic.specials.jack", UI.COLOR_RED],
		["Diamonds", 12, "pic.specials.queen", UI.COLOR_GOLD]]
	for i in cards.size():
		var x := 35.0 + i * (CARD_BIG.x + 50.0)
		_card(Vector2(x, 52), cards[i][0], cards[i][1], CARD_BIG)
		_tag(T.t(cards[i][2]), cards[i][3], Vector2(x + CARD_BIG.x / 2.0, 254))


func _snap() -> void:
	var centre := Vector2(70, 96)
	var mine := Vector2(320, 96)
	_card(centre, "Spades", 7, CARD_BIG)
	var c := _card(mine, "Diamonds", 7, CARD_BIG)
	c.rotation = deg_to_rad(-6.0)
	c.highlighted = true
	_text(T.t("pic.snap.centre"), Vector2(centre.x + CARD_BIG.x / 2.0, 76))
	_text(T.t("pic.snap.yours"), Vector2(mine.x + CARD_BIG.x / 2.0, 76), UI.COLOR_GOLD)
	var mid := centre.y + CARD_BIG.y / 2.0
	_arrow(Vector2(mine.x - 14, mid), Vector2(centre.x + CARD_BIG.x + 14, mid))
	_tag(T.t("pic.snap.shout"), UI.COLOR_GREEN, Vector2(SIZE.x / 2.0, 34), UI.FS_BODY)


func _queens() -> void:
	var faces := [["Hearts", 12], ["Clubs", 1], ["Spades", 2], ["Diamonds", 3]]
	var shout := UI.heading(T.t("pic.queens.shout"), int(UI.FS_HEADING * zoom), UI.COLOR_GOLD)
	add_child(shout)
	_center(shout, Vector2(SIZE.x / 2.0, 38))
	for i in faces.size():
		_card(Vector2(58.0 + i * (CARD.x + 8.0), 84), faces[i][0], faces[i][1], CARD)
	_tag(T.t("pic.queens.total"), UI.COLOR_GREEN, Vector2(SIZE.x / 2.0, 262), UI.FS_BODY)


func _clock() -> void:
	var y := 110.0
	var deck := Vector2(60, y)
	var centre := Vector2(350, y)
	_card(deck + Vector2(5, -5), "", 0, CARD)
	_card(deck, "", 0, CARD)
	_card(centre, "Hearts", 9, CARD)
	var mid := y + CARD.y / 2.0
	_arrow(Vector2(deck.x + CARD.x + 18, mid), Vector2(centre.x - 14, mid))
	_tag(T.t("pic.clock.time"), UI.COLOR_RED, Vector2(SIZE.x / 2.0, mid - 44), UI.FS_BODY)
	_tag(T.t("pic.clock.auto"), UI.COLOR_MUTED, Vector2(SIZE.x / 2.0, 286))


# --- parts ---------------------------------------------------------------------

## A card at `at` (top left). No suit: face down.
func _card(at: Vector2, suit: String, rank: int, card_size: Vector2) -> Control:
	var c: Control = CARD_SCENE.instantiate()
	add_child(c)
	c.setup(card_size * zoom)
	var data := {"id": "%s%d" % [page, get_child_count()]}
	if rank > 0:
		data["suit"] = suit
		data["rank"] = rank
	c.set_card(data)
	c.home_position = at * zoom
	c.snap_home()
	return c


func _tag(text: String, color: Color, middle: Vector2, font_size: int = UI.FS_SMALL) -> PanelContainer:
	var chip := UI.chip(text, color, int(font_size * zoom))
	add_child(chip)
	_center(chip, middle)
	return chip


func _text(text: String, middle: Vector2, color: Color = UI.COLOR_MUTED) -> Label:
	var l := UI.label(text, int(UI.FS_SMALL * zoom), color)
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(l)
	_center(l, middle)
	return l


func _center(c: Control, middle: Vector2) -> void:
	c.size = c.get_combined_minimum_size()
	c.position = (middle * zoom - c.size / 2.0).round()


func _arrow(from: Vector2, to: Vector2) -> void:
	_arrows.append([from * zoom, to * zoom])


func _draw_arrows() -> void:
	for a in _arrows:
		var from: Vector2 = a[0]
		var to: Vector2 = a[1]
		var dir := (to - from).normalized()
		var head := ARROW_HEAD * zoom
		var side := dir.orthogonal() * head * 0.6
		var neck := to - dir * head
		for pass_ in [[UI.COLOR_INK, 4.0], [UI.COLOR_GOLD_LIGHT, 0.0]]:
			var grow: float = pass_[1]
			_ink.draw_line(from - dir * grow * 0.5, neck, pass_[0], ARROW_WIDTH * zoom + grow)
			_ink.draw_colored_polygon(PackedVector2Array([to + dir * grow, neck + side * (1.0 + grow / head) - dir * grow * 0.5,
				neck - side * (1.0 + grow / head) - dir * grow * 0.5]), pass_[0])
