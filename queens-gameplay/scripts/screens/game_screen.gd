extends Control
## The table (scenes/screens/game_screen.tscn), protocol v2, Balatro-style.
##
## WHAT WE TOOK FROM BALATRO (studied from screenshots/videos and community
## breakdowns; no assets, fonts, shaders or hexes were copied):
## - Table hierarchy: the hand lives at the bottom, cards overlapping in a
##   slight fan (edge cards rotated outward, the row bending into a shallow
##   arc), each card bobbing on its own phase; a hovered card lifts, grows and
##   tilts toward the cursor, and selection lifts it and keeps it there.
## - The deck is a thick stack with a count label; played cards collect in a
##   messy pile at the centre, the newest on top; the round/score panel is a
##   dark felt plaque at the left with the one number that matters set huge in
##   gold, every change punching (scale 1.3 -> 1 with overshoot).
## - Playing a card throws it: a 0.3 s cubic flight with one rotation, three
##   fading ghosts as a trail, then a landing scale punch and a dust puff.
##   Numbers and labels never just change; they pop, flash or wobble.
## - Everything sits on a slow, swirling background whose tint shifts with
##   the mood (gold on your turn, red once QUEENS is called), with a vignette
##   pulling the eye to the centre. Banners slam in from above with overshoot.
## - Colour is used as light: dark panels, saturated accents only on edges,
##   glows and numbers (gold = what you want, cyan = information / other
##   player, red = danger / Jack / last round, magenta = Queen).
##
## Architecture: everything renders from GameState.game after every
## game_changed. Transitions (draw, discard, swap, Queen, Jack, QUEENS, turn
## change) are detected by diffing the previous snapshot against the new one
## in _diff_and_animate(), so animations can never disagree with the server.
## Intents go out as the exact PROTOCOL.md messages built by scripts/protocol.gd;
## the hooks in UI-HOOKS.md (intent_sent / intent_rejected / drop_target_changed)
## are kept for the visual layer.

## I just sent an intent (Protocol.C_*); the state has not changed yet.
signal intent_sent(type: String, data: Dictionary)
## The server refused my last intent; nothing changed.
signal intent_rejected(code: String, text: String)
## While dragging the drawn card: "center", "hand" + card_id, or "".
signal drop_target_changed(target: String, card_id: String)

const Protocol = preload("res://scripts/protocol.gd")
const UI = preload("res://scripts/ui/ui.gd")
const OpponentSeat = preload("res://scripts/ui/opponent_seat.gd")
const SeatLayout = preload("res://scripts/ui/seat_layout.gd")
const TableBackground = preload("res://scripts/ui/table_background.gd")
const DeckStack = preload("res://scripts/ui/deck_stack.gd")
const DiscardPile = preload("res://scripts/ui/discard_pile.gd")
const CardSlot = preload("res://scripts/ui/card_slot.gd")
const HandView = preload("res://scripts/ui/hand_view.gd")
const CARD_SCENE := preload("res://scenes/card.tscn")
const Device = preload("res://scripts/device.gd")
const TouchTable = preload("res://scripts/ui/touch_table.gd")
const Coach = preload("res://scripts/tutorial/coach.gd")
const TutorialText = preload("res://scripts/tutorial/tutorial_text.gd")

const HAND_CARD := Vector2(150, 225)
const HAND_CARD_COMPACT := Vector2(124, 186)
const CENTER_CARD := Vector2(136, 204)
const HAND_SPACING := -26.0
## Re-render this long after a peek so the face turns back down (GameState.PEEK_SECONDS + margin).
const PEEK_REFRESH_SECONDS := 4.1
const QUEENS_CONFIRM_SECONDS := 2.0
## No answer to a move for this long: unlock the table.
const PENDING_TIMEOUT_MSEC := 5000
const InputDevice = preload("res://scripts/input_device.gd")
## The server takes one emote every 2 s.
const EMOTE_COOLDOWN_MSEC := 2100
const EMOTE_BUTTONS := ["hi", "nice", "good_game", "oops", "hurry", "thinking"]
const EMOTE_TEXT := {
	"hi": "Hi!", "nice": "Nice!", "good_game": "Good game", "oops": "Oops!", "hurry": "Hurry up!",
	"thinking": "Hmm…", "laugh": "Ha ha!", "cry": "Oh no…", "angry": "Grrr!", "queens": "QUEENS!",
}
const DROP_MARGIN := 40.0
## My name ends in "…" beyond this, so the plaque stays left of a big hand.
const MY_NAME_MAX_W := 170.0
## The outer cards lean out of the row by about this much.
const FAN_MARGIN := 30.0
const HAND_HALF_W := 560.0
## Up to here the opponents sit in Seats/Left, Top and Right; more sit around the
## table in holders of their own (seat_layout.gd).
const SMALL_TABLE := 3
const SNAP_HINT := "Throw in a card with the same rank as the centre card (S). Wrong: a penalty card."
## SNAP while the window is open for the others but not for me: the reason on
## the button; its hint is the error text of that code.
const SNAP_BLOCKED := {Protocol.ERR_HAND_FULL: "FULL", Protocol.ERR_SNAP_USED: "MISSED", Protocol.ERR_HAND_LOCKED: "LOCKED"}
const SNAP_LOCKED_HINT := "Your hand is locked since you called QUEENS: no snapping."
## Floating "+N"/"-N" texts use the brief's semantic colours.
const COLOR_VALUE := UI.COLOR_INFO

@onready var _seat_slots: Dictionary = {"left": $Seats/Left, "top": $Seats/Top, "right": $Seats/Right}
@onready var _left_panel: PanelContainer = $LeftPanel
@onready var _room_row: HBoxContainer = $LeftPanel/VBox/RoomRow
@onready var _room_name: Label = $LeftPanel/VBox/RoomName
@onready var _deck_label: JuicyLabel = $LeftPanel/VBox/DeckLabel
@onready var _chip_row: HBoxContainer = $LeftPanel/VBox/ChipRow
@onready var _center_row: HBoxContainer = $Center/Row
@onready var _status: JuicyLabel = $StatusLabel
@onready var _action: Label = $ActionLabel
@onready var _hand: Control = $Hand
@onready var _me_plaque: PanelContainer = $MePlaque
@onready var _me_row: HBoxContainer = $MePlaque/HBox
@onready var _me_name: Label = $MePlaque/HBox/Name
@onready var _queens_btn: Button = $Buttons/QueensButton
@onready var _leave_btn: Button = $Buttons/LeaveButton

var _bg: Control
var _touch: Control = null  # TouchTable: on phones and tablets, and at big tables for its zoom
var _center_card := CENTER_CARD
var _deck: Control  # DeckStack
var _slot: Control  # CardSlot
var _slot_column: VBoxContainer
var _slot_holder: Control  # free-positioned parent of the slot, so it can spring
var _discard_btn: Button
var _pile: Control  # DiscardPile
var _banner: Banner
var _room_chip: PanelContainer
var _last_round_chip: PanelContainer
var _me_turn_chip: PanelContainer
var _me_timer: PanelContainer  # countdown_chip.gd
var _resume_btn: Button
var _me_style: StyleBoxFlat

var _seats: Dictionary = {}  # player_id -> OpponentSeat
var _opponent_count := 0
## Big tables: one holder per opponent, in turn order. The holder has the scale;
## the plaque in it stays free for the springs and pops of Effects.
var _ring: Array[Control] = []
var _ring_plan: Array = []  # what seat_layout.gd said, one entry per holder
## The card held apart in the drawn slot (or flying there); null when none.
var _drawn_card: Control = null
var _drawn_flying := false
## Cards that landed on the discard pile this game, oldest first (max 4 kept).
var _discards: Array = []
var _pile_flights := 0
var _prev: Dictionary = {}

var _selection: Array = []
var _selection_sent := false
## Request waiting for the server: its request_id, the card involved, and the
## step it was sent in. Cleared by the state that echoes the id, by an error,
## or when the turn/step moves on.
var _pending_rid := ""
var _pending_card := ""
var _pending_step := ""
var _pending_turn := ""
var _pending_since_msec := 0
var _last_state_rid := ""
var _jack_pick := ""
var _swap_pick := ""
## Queen swap (queen_mode double_swap): the rival and card I chose first.
var _queen_player := ""
var _queen_card := ""
var _choice: Control                    # HandView: the two cards of step queen_pick
var _queens_armed := false
var _arm_timer: Timer
## SNAP pressed: the next hand card I click is thrown in on this centre card.
var _snap_armed := false
var _snap_shown := false
var _snap_blocked := ""                 # why SNAP is off during an open window ("" = it is not)
var _snap_btn: Button
var _emote_btn: Button
var _emote_popup: PanelContainer
var _taken_left := 0.0                  # width of my plaque / of the buttons at the
var _taken_right := 0.0                 # bottom edge, the widest seen (see _fit_hand)
var _decision := ""                    # what I am asked to do; the cursor moves when it changes
var _emote_ready_msec := 0
var _leave_timer: Timer                 # runs while "Leave" waits for the second press
var _peek_timer: Timer
var _peek_glow: Dictionary = {}  # card_id -> Color while a peek shows
var _hover_target := ""
var _hover_kind := ""
var _me_turn_shown := false
var _time := 0.0


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_bg = TableBackground.create()
	add_child(_bg)
	move_child(_bg, 0)
	_bg.apply_preset("table", 0.0)  # Pixel Classic marble: crimson / navy, near-black veins
	if Device.is_phone():
		_center_card = TouchTable.CENTER_CARD
	_build_center()
	_build_panels()
	if Device.is_touch():
		_add_touch_table()

	_hand.card_size = HAND_CARD
	_hand.spacing = HAND_SPACING
	_hand.bob = true
	_hand.fan_degrees = 5.0
	_hand.arc_px = 10.0
	_hand.empty_text = "No cards left"
	_me_name.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_hand.card_clicked.connect(_on_hand_card_clicked)

	Effects.add_button_effects(_queens_btn)
	Effects.add_button_effects(_leave_btn)
	_queens_btn.pressed.connect(_on_queens_pressed)
	_leave_btn.pressed.connect(_on_leave_pressed)
	_queens_btn.tooltip_text = "Call QUEENS instead of drawing: everyone else gets one more turn, then the lowest hand wins. Press twice."

	_arm_timer = Timer.new()
	_arm_timer.one_shot = true
	_arm_timer.wait_time = QUEENS_CONFIRM_SECONDS
	_arm_timer.timeout.connect(func() -> void:
		_queens_armed = false
		_render())
	add_child(_arm_timer)
	_leave_timer = Timer.new()
	_leave_timer.one_shot = true
	_leave_timer.wait_time = QUEENS_CONFIRM_SECONDS
	_leave_timer.timeout.connect(_render)
	add_child(_leave_timer)
	_build_snap_and_emotes()
	add_to_group(InputDevice.GROUP)
	_peek_timer = Timer.new()
	_peek_timer.one_shot = true
	_peek_timer.timeout.connect(func() -> void:
		_peek_glow.clear()
		_render())
	add_child(_peek_timer)

	_banner = UI.banner(self, self)
	_banner.rest_fraction = 0.29  # the band between the top plaque and the centre row
	# The banner bar shares that band with the status line: fade the line out
	# while a banner is up so the two never read through each other.
	_banner.banner_started.connect(func(_t: String) -> void: _fade_status(0.0))
	_banner.banner_finished.connect(func(_t: String) -> void:
		# Deferred: the banner decides whether another one follows right after
		# emitting, so is_busy() is only meaningful on the next idle frame.
		_restore_status_if_idle.call_deferred())
	Effects.wire_button(_queens_btn)
	Effects.wire_button(_leave_btn)
	Effects.wire_button(_discard_btn)

	Network.message_received.connect(_on_message)
	Network.joined.connect(_on_rejoined)
	Network.session_lost.connect(_on_session_lost)
	GameState.game_changed.connect(_on_game_changed)
	GameState.room_changed.connect(_render)
	GameState.peeked.connect(_on_peeked)
	Network.server_error.connect(_on_server_error)
	resized.connect(_apply_layout)
	_apply_layout()
	_on_game_changed()


func _add_touch_table() -> void:
	_touch = TouchTable.create(self)
	_touch.card_picked.connect(_on_seat_card_clicked)


func _build_center() -> void:
	_deck = DeckStack.new()
	_deck.name = "Deck"
	_center_row.add_child(_deck)
	_deck.setup(_center_card)
	_deck.set_count(0)
	_deck.pressed.connect(_on_deck_pressed)
	_deck.size_flags_vertical = Control.SIZE_SHRINK_CENTER

	_slot = CardSlot.new()
	_slot.name = "DrawnSlot"
	_slot_column = UI.vbox(10)
	_slot_column.alignment = BoxContainer.ALIGNMENT_CENTER
	_slot_column.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_center_row.add_child(_slot_column)
	_slot_holder = Control.new()
	_slot_holder.name = "DrawnSlotHolder"
	_slot_holder.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_slot_column.add_child(_slot_holder)
	_slot_holder.add_child(_slot)
	_slot.setup(_center_card)
	_slot_holder.custom_minimum_size = _slot.custom_minimum_size
	_slot.size = _slot.custom_minimum_size
	_discard_btn = UI.button("Discard", _on_discard_pressed, 22, "ghost")
	_discard_btn.visible = false
	_discard_btn.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	_discard_btn.tooltip_text = "Put the drawn card on the pile (its effect applies)."
	_slot_column.add_child(_discard_btn)

	_choice = HandView.new()
	_choice.name = "QueenChoice"
	_choice.card_size = _center_card
	_choice.spacing = 12.0
	_choice.custom_minimum_size = Vector2(_center_card.x * 2.0 + 12.0, _center_card.y)
	_choice.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_choice.visible = false
	_choice.card_clicked.connect(_on_choice_clicked)
	_center_row.add_child(_choice)

	_pile = DiscardPile.new()
	_pile.name = "Discard"
	_center_row.add_child(_pile)
	_pile.setup(_center_card)
	_pile.size_flags_vertical = Control.SIZE_SHRINK_CENTER


func _build_panels() -> void:
	# The left panel is the theme's felt plaque (scene default, no override).
	_room_chip = UI.chip("------", UI.COLOR_GOLD, 22)
	_room_row.add_child(_room_chip)
	var rules_btn := UI.button(TutorialText.t("table.button"), func() -> void: get_tree().call_group("app", "open_how_to_play"), 22, "ghost")
	rules_btn.name = "RulesBtn"
	rules_btn.tooltip_text = TutorialText.t("table.button.tip")
	rules_btn.size_flags_horizontal = Control.SIZE_EXPAND | Control.SIZE_SHRINK_END
	_room_row.add_child(rules_btn)
	_last_round_chip = UI.chip("LAST ROUND", UI.COLOR_RED, 22)
	_last_round_chip.visible = false
	_chip_row.add_child(_last_round_chip)

	_me_style = UI.panel_style()   # StyleBoxFlat: its frame pulses on my turn
	_me_style.set_content_margin_all(12)
	_me_plaque.add_theme_stylebox_override("panel", _me_style)
	_me_turn_chip = UI.chip("YOUR TURN", UI.COLOR_GOLD, 22)
	_me_turn_chip.visible = false
	_me_row.add_child(_me_turn_chip)
	_me_timer = UI.countdown_chip(UI.COLOR_GOLD, 22)
	_me_timer.ticks = true
	_me_row.add_child(_me_timer)
	# The server plays for a player who missed two turns: let them take over.
	_resume_btn = UI.button("I'm back", func() -> void: GameState.resume(), 22, "cyan")
	_resume_btn.visible = false
	_me_row.add_child(_resume_btn)


## Compact spacing when the logical viewport is short (QUEENS_VIEW_SIZE=1280x800).
func _apply_layout() -> void:
	if Device.is_phone():
		_touch.apply_phone_layout()
		return
	var compact := size.y > 0.0 and size.y < 900.0
	var card := HAND_CARD_COMPACT if compact else HAND_CARD
	if _hand.card_size != card:
		_hand.set_card_size(card)
	_hand.offset_top = -244.0 if compact else -290.0
	_status.offset_top = -174.0 if compact else -240.0
	_status.offset_bottom = _status.offset_top + 48.0
	_action.offset_top = 118.0 if compact else 132.0
	_action.offset_bottom = _action.offset_top + 32.0
	for key in _seat_slots:
		var s: Control = _seat_slots[key]
		if key == "top":
			# Shrink the top plaque so the status line clears it on short screens.
			s.pivot_offset = Vector2(s.size.x * 0.5, 0.0)
			s.scale = Vector2.ONE * (0.8 if compact else 1.0)
			continue
		s.offset_top = -200.0 if compact else -158.0
		s.offset_bottom = s.offset_top + OpponentSeat.SEAT_SIZE.y
	if Device.is_touch():
		_touch.apply_tablet_insets()
	if is_big_table():
		var inset := Device.safe_insets()
		var corner: float = _touch.corner_height() if Device.is_touch() else 0.0
		place_ring(SeatLayout.around(_opponent_count, size, size.y / 2.0 + _status.offset_top, inset.top + corner, inset.bottom))
	_taken_left = 0.0
	_taken_right = 0.0
	_fit_hand()


## More opponents than the three places of a small table.
func is_big_table() -> bool:
	return _opponent_count > SMALL_TABLE


## Puts the holders of a big table where seat_layout.gd says.
func place_ring(plan: Array) -> void:
	_ring_plan = plan
	while _ring.size() < plan.size():
		var holder := Control.new()
		holder.name = "Ring%d" % _ring.size()
		holder.mouse_filter = Control.MOUSE_FILTER_IGNORE
		$Seats.add_child(holder)
		_ring.append(holder)
	for i in plan.size():
		var holder := _ring[i]
		holder.position = plan[i].position
		holder.scale = Vector2.ONE * float(plan[i].scale)
		holder.size = plan[i].size
		holder.set_meta(&"side", plan[i].side)
		for seat in holder.get_children():
			seat.set_shape(plan[i].shape, plan[i].size)


## Desktop and tablet: my plaque, my hand and the buttons share the bottom edge.
## The hand stays centred while it fits between the two and overlaps its cards
## more when it does not. The widest plaque and buttons seen at this window size
## count, so the hand does not move with every label.
func _fit_hand() -> void:
	if Device.is_phone() or size.x <= 0.0:
		return
	var row := _queens_btn.get_parent() as Control
	_taken_left = maxf(_taken_left, _me_plaque.offset_left + maxf(320.0, _me_plaque.get_combined_minimum_size().x))
	_taken_right = maxf(_taken_right, 24.0 + row.get_combined_minimum_size().x)
	var half := size.x / 2.0
	var left := maxf(half - HAND_HALF_W, _taken_left + FAN_MARGIN)
	var right := minf(half + HAND_HALF_W, size.x - _taken_right - FAN_MARGIN)
	_hand.offset_left = left - half
	_hand.offset_right = right - half
	_hand.centre_x = half - left


func _process(delta: float) -> void:
	_time += delta
	if GameState.snap_open() != _snap_shown or GameState.snap_blocked() != _snap_blocked:
		_render()  # the window closes by itself, no state comes
	if not _pending_rid.is_empty() and Time.get_ticks_msec() - _pending_since_msec > PENDING_TIMEOUT_MSEC:
		_retry_pending()
	if _me_turn_shown:
		var p := 0.5 + 0.5 * sin(_time * 4.2)
		_me_style.border_color = UI.COLOR_GOLD.lerp(UI.COLOR_CREAM, p)
		_me_plaque.queue_redraw()


func _unhandled_input(event: InputEvent) -> void:
	if focus_mode_blocked():
		return
	var used := true
	if event.is_action_pressed("draw") and _can_draw():
		_on_deck_pressed()
	elif event.is_action_pressed("discard") and _discard_btn.visible:
		_on_discard_pressed()
	elif event.is_action_pressed("snap") and GameState.snap_open():
		_on_snap_pressed()
	elif event.is_action_pressed("queens") and _can_draw():
		_on_queens_pressed()
	elif event.is_action_pressed("emote") and _emote_btn.visible:
		_open_emotes()
	elif event.is_action_pressed("ui_cancel"):
		used = _step_back()
	else:
		used = false
	if used:
		accept_event()


## B or Esc: undo the half-made choice. False when there is none.
func _step_back() -> bool:
	if _emote_popup.visible:
		_close_emotes()
	elif _touch != null and _touch.is_zoomed():
		_touch.handle_back()
	elif _snap_armed or not _jack_pick.is_empty() or not _queen_player.is_empty() or not _swap_pick.is_empty() \
			or _queens_armed or not _leave_timer.is_stopped():
		_snap_armed = false
		_clear_picks()
		_swap_pick = ""
		_queens_armed = false
		_arm_timer.stop()
		_leave_timer.stop()
		_render()
		_guide_focus(true)
	else:
		return false
	return true


func refresh_prompts() -> void:
	_render()
	_guide_focus(false)


## What to do now, for keys and pads: the first thing a click would work on.
func default_focus() -> Control:
	if _touch != null and _touch.is_zoomed():
		return _touch.zoom_focus()
	if _can_draw() and not _snap_armed:
		return _deck
	if not _snap_armed:
		for card in _choice.cards():
			if card.clickable:
				return card
	for card in _hand.cards():
		if card.clickable:
			return card
	if _discard_btn.is_visible_in_tree() and not _discard_btn.disabled:
		return _discard_btn  # an empty hand: nothing to swap
	for id in GameState.opponents():
		var seat = _seats.get(id)
		if seat != null:
			for card in seat.hand_view.cards():
				if card.clickable and card.is_visible_in_tree():
					return card
			if _touch != null and _touch.focusable_hit(id) != null:
				return _touch.focusable_hit(id)
	return _emote_btn if _emote_btn.visible else _leave_btn


## Moves the cursor to the next decision when one comes up (force), or when the
## focused card is gone. The mouse needs no cursor.
func _guide_focus(force: bool) -> void:
	if InputDevice.kind == InputDevice.Kind.MOUSE or not Network.is_connected_to_server():
		return
	if _emote_popup.visible or focus_mode_blocked():
		return
	if force or get_viewport().gui_get_focus_owner() == null:
		default_focus().grab_focus()


## Another panel (settings, connection) is on top.
func focus_mode_blocked() -> bool:
	return _leave_btn.get_focus_mode_with_override() == Control.FOCUS_NONE


# --- snapshot + diff -------------------------------------------------------------
func _snapshot(game: Dictionary) -> Dictionary:
	var hands: Dictionary = {}
	for h in Protocol.hands(game):
		if h is Dictionary:
			var ids: Array = []
			for c in Protocol.hand_cards(h):
				if c is Dictionary:
					ids.append(Protocol.card_id(c))
			hands[Protocol.hand_player(h)] = ids
	var center := Protocol.center_card(game)
	var drawn := Protocol.drawn_card(game)
	return {
		"phase": Protocol.phase(game),
		"step": Protocol.step(game),
		"turn": Protocol.turn_player(game),
		"center_id": Protocol.card_id(center),
		"center": center,
		"drawn_id": Protocol.card_id(drawn),
		"drawn": drawn,
		"queens_by": Protocol.queens_called_by(game),
		"final_turns": Protocol.final_turns_left(game),
		"deck_count": Protocol.deck_count(game),
		"hands": hands,
		"action": Protocol.last_action(game),
	}


## After a rejoin the next snapshot is a fresh start: no diff animation, no pending.
func _on_rejoined(_msg: Dictionary) -> void:
	_prev = {}
	_reset_input()


## Forget everything half-done: picks, the armed QUEENS, a drag, the request in
## flight. After a drop nobody knows whether it arrived; the next state tells.
func _reset_input() -> void:
	_clear_pending()
	_selection.clear()
	_selection_sent = false
	_clear_picks()
	_swap_pick = ""
	_snap_armed = false
	_queens_armed = false
	_arm_timer.stop()
	if _drawn_card != null and is_instance_valid(_drawn_card):
		_drawn_card.cancel_drag()


func _on_session_lost() -> void:
	_reset_input()
	_render()


func _on_message(type: String, msg: Dictionary) -> void:
	# Runs before GameState handles the state (Network emits message_received first),
	# so _on_game_changed knows which request this snapshot answers.
	if type == Protocol.S_STATE:
		_last_state_rid = Protocol.request_id(msg)


func _on_game_changed() -> void:
	var game: Dictionary = GameState.game
	var next := _snapshot(game)
	_reconcile_pending(next)
	var dealt: bool = next.phase == Protocol.PHASE_SELECTING and _prev.get("phase", "") != Protocol.PHASE_SELECTING
	if dealt:
		_new_game()
	if _prev.is_empty() or game.is_empty():
		# First render (or a rejoin): no animation, just the facts.
		_discards = [next.center] if not next.center.is_empty() else []
		_sync_drawn(next, false)
	else:
		_diff_and_animate(_prev, next)
	_prev = next
	if not GameState.is_my_turn():
		_queens_armed = false
		_clear_picks()
		_banner.cancel("YOUR TURN")  # queued or already playing: the turn has passed
	if Protocol.step(game) != Protocol.STEP_DECIDE:
		_swap_pick = ""
	if Protocol.step(game) != Protocol.STEP_DRAW:
		_queens_armed = false  # the server may have moved for us
	_drop_stale_picks(next)
	if next.phase != Protocol.PHASE_SELECTING and not _selection.is_empty():
		_selection.clear()  # the initial picks must not stay raised all game
	_render()
	if dealt:
		_deal_in()


## The card I chose for a Jack, or the rival's for a Queen.
func _clear_picks() -> void:
	_jack_pick = ""
	_queen_player = ""
	_queen_card = ""


## A pick outlives neither its step nor its card: a snap may take it meanwhile.
func _drop_stale_picks(next: Dictionary) -> void:
	if next.step != Protocol.STEP_JACK_SWAP or not next.hands.get(GameState.player_id, []).has(_jack_pick):
		_jack_pick = ""
	if next.step != Protocol.STEP_QUEEN_SWAP or not next.hands.get(_queen_player, []).has(_queen_card):
		_queen_player = ""
		_queen_card = ""
	if not next.hands.get(GameState.player_id, []).has(_swap_pick):
		_swap_pick = ""


func _new_game() -> void:
	_discards.clear()
	_selection.clear()
	_selection_sent = false
	_clear_picks()
	_peek_glow.clear()
	_pile.set_cards([])
	if _drawn_card != null:
		_drawn_card.queue_free()
		_drawn_card = null


func _reconcile_pending(next: Dictionary) -> void:
	if _pending_rid.is_empty():
		return
	var answered := _last_state_rid == _pending_rid
	var moved_on: bool = next.step != _pending_step or next.turn != _pending_turn
	if answered or moved_on:
		_clear_pending()


## Nobody answered our move (or we cannot tell): unlock the table, picks kept.
## If the move did arrive after all, the next state shows it.
func _retry_pending() -> void:
	_clear_pending()
	if _selection_sent and not Protocol.hand_selection_done(GameState.hand_of(GameState.player_id)):
		_selection_sent = false
		_selection.pop_back()  # picking the last card again sends the selection
	_render()


func _clear_pending() -> void:
	_pending_rid = ""
	_pending_card = ""
	_pending_step = ""
	_pending_turn = ""


func _diff_and_animate(prev: Dictionary, next: Dictionary) -> void:
	var me: String = GameState.player_id
	var action: Dictionary = next.action
	var action_changed: bool = action != prev.action

	# A card was drawn: pop the deck, fly a back from it into the slot, flip.
	if prev.drawn_id.is_empty() and not next.drawn_id.is_empty():
		_deck.play_draw()
		_sync_drawn(next, true)
	# The drawn card was decided on.
	elif not prev.drawn_id.is_empty() and next.drawn_id.is_empty():
		_animate_decision(prev, next, action if action_changed else {})
	elif not next.drawn_id.is_empty() and next.drawn_id != prev.drawn_id:
		_sync_drawn(next, false)

	if action_changed and Protocol.action_type(action) == Protocol.ACTION_SNAP:
		_animate_snap(action)
	if action_changed and Protocol.action_type(action) == Protocol.ACTION_JACK_SWAP:
		_animate_card_swap(Protocol.action_player(action), Protocol.action_card_id(action),
			Protocol.action_to_player(action), Protocol.action_target_card_id(action), UI.COLOR_RED)
	if action_changed and Protocol.action_type(action) == Protocol.ACTION_QUEEN_SWAP:
		_animate_card_swap(Protocol.action_to_player(action), Protocol.action_target_card_id(action),
			Protocol.action_second_player(action), Protocol.action_second_card_id(action), UI.COLOR_GOLD)
	if action_changed and Protocol.action_type(action) == Protocol.ACTION_QUEEN_PICK:
		_animate_queen_pick(action)

	if prev.queens_by.is_empty() and not next.queens_by.is_empty():
		_queue_queens_called(next.queens_by != me, GameState.player_name(next.queens_by), next.queens_by)

	# Turn passed to me (phase playing, at its first step): banner -> pop the
	# things I can click -> sound, sequenced so they read as one beat.
	if next.phase == Protocol.PHASE_PLAYING and next.turn == me and prev.turn != me \
			and next.step in [Protocol.STEP_DRAW, Protocol.STEP_QUEEN_PICK]:
		var turn_version: int = GameState.version
		var still_my_turn := func() -> bool:
			return GameState.is_my_turn() and GameState.step() in [Protocol.STEP_DRAW, Protocol.STEP_QUEEN_PICK]
		var q := Effects.queue()
		q.then(func() -> void:
			# Announce only while it is still true: the banner queue may be busy
			# with QUEENS! / KING and the turn can pass meanwhile.
			if GameState.version != turn_version and not still_my_turn.call():
				return
			_banner.show_banner("YOUR TURN", UI.COLOR_GOLD, 0.9, 0.0, still_my_turn)
			AudioManager.play("your_turn"))
		q.add(0.18, func() -> void:
			Effects.juice_up(_deck, 0.25, 0.06, 0.5)
			Effects.juice_up(_me_plaque, 0.08, 0.0, 0.4))
		q.add(0.1, func() -> void: Effects.juice_up(_queens_btn, 0.3, 0.05, 0.5))
	if prev.phase != Protocol.PHASE_PLAYING and next.phase == Protocol.PHASE_PLAYING:
		AudioManager.play("shuffle")

	# Step changes that need a cue of their own.
	if next.step != prev.step and next.turn == me:
		if next.step == Protocol.STEP_KING_PEEK:
			_wiggle_hand()
		elif next.step == Protocol.STEP_JACK_SWAP:
			_jack_pick = ""

	if next.final_turns != prev.final_turns and next.final_turns >= 0 and not prev.queens_by.is_empty():
		Effects.juice_up(_last_round_chip, 0.3, 0.06, 0.4)
		_bg.pulse(UI.COLOR_RED)


## Creates/updates the card node in the drawn slot. fly = it comes from the deck.
func _sync_drawn(next: Dictionary, fly: bool) -> void:
	var drawn: Dictionary = next.drawn
	if drawn.is_empty():
		if _drawn_card != null:
			_drawn_card.queue_free()
			_drawn_card = null
		return
	if _drawn_card != null and _drawn_card.card_id != next.drawn_id:
		_drawn_card.queue_free()
		_drawn_card = null
	if _drawn_card == null:
		var card: Control = CARD_SCENE.instantiate()
		card.set_card({"id": next.drawn_id})  # face down first; the flip reveals it
		add_child(card)
		card.setup(_center_card)
		card.set_interaction(false, false)
		card.drag_moved.connect(_on_drawn_drag_moved)
		card.dropped.connect(_on_drawn_dropped)
		_drawn_card = card
		if fly:
			card.global_position = _deck.top_global_position()
			card.mark_placed()
			_drawn_flying = true
			card.play_fly_to(_slot.card_global_position(), func() -> void:
				_drawn_flying = false
				_nudge_slot(Vector2(0.0, 14.0))
				if is_instance_valid(card) and _drawn_card == card:
					card.set_card(Protocol.drawn_card(GameState.game))
					if card.face_up:
						AudioManager.play("card_flip")
					_render())
			AudioManager.play("card_slide")
			return
		card.global_position = _slot.card_global_position()
		card.home_position = card.position
		card.snap_home()
	if not _drawn_flying:
		_drawn_card.set_card(drawn)


## The drawn card left the slot: discard (with effect) or swap.
func _animate_decision(prev: Dictionary, next: Dictionary, action: Dictionary) -> void:
	var type := Protocol.action_type(action)
	var card: Control = _drawn_card
	_drawn_card = null
	_drawn_flying = false
	if card == null or not is_instance_valid(card):
		_apply_center(next, false)
		return
	card.set_interaction(false, false)
	card.pending = false
	card.set_glow(Color(0, 0, 0, 0))
	match type:
		Protocol.ACTION_DISCARD:
			var effect := Protocol.action_effect(action)
			var played := Protocol.action_card(action)
			card.set_card(played if not played.is_empty() else {"id": prev.drawn_id})
			if effect == Protocol.EFFECT_QUEEN and Protocol.queen_was_passed(GameState.game):
				_animate_queen(card, Protocol.action_to_player(action))
			else:
				_fly_to_pile(card, played)
				if effect == Protocol.EFFECT_KING:
					_queue_effect_banner("KING", UI.COLOR_INFO, "king")
					_queue_float(_hand_center_of(Protocol.action_player(action)), "PEEK", UI.COLOR_INFO, 0.3)
				elif effect == Protocol.EFFECT_JACK:
					_queue_effect_banner("JACK", UI.COLOR_ERROR, "jack")
				elif next.step in [Protocol.STEP_QUEEN_PICK, Protocol.STEP_QUEEN_SWAP]:
					_queue_effect_banner("QUEEN", UI.COLOR_GOLD, "king")
				else:
					_queue_float(_pile_center(), _value_text(played, ""), COLOR_VALUE, 0.3)
		Protocol.ACTION_SWAP:
			var actor := Protocol.action_player(action)
			var out_card := Protocol.action_card(action)  # the hand card now face up in the centre
			# The outgoing hand card flies to the pile with a trail...
			var from := _card_global_position(actor, Protocol.card_id(out_card))
			var temp := _temp_card(out_card, from, _hand_card_size(actor))
			_fly_to_pile(temp, out_card)
			# ...and the drawn card glides into the freed hand slot: the hand view
			# spawns its new node where the slot is.
			var hv = _hand_view_of(actor)
			if hv != null:
				hv.spawn_global = card.global_position
			card.queue_free()
			AudioManager.play("card_slide")
			# The known value left the actor's hand; the pile shows it.
			_queue_float(_hand_center_of(actor) + Vector2(0, -40), _value_text(out_card, "-"), COLOR_VALUE, 0.1)
			_queue_float(_pile_center(), _value_text(out_card, ""), COLOR_VALUE, 0.35)
		_:
			card.queue_free()
			_apply_center(next, false)


func _animate_queen(card: Control, to_player: String) -> void:
	Effects.burst(card.global_position + card.size / 2.0, UI.COLOR_GOLD_LIGHT, 24)
	_bg.pulse(UI.COLOR_GOLD_LIGHT)
	AudioManager.play("card_flip")
	var target := _hand_center_of(to_player)
	var hv = _hand_view_of(to_player)
	if hv != null:
		hv.spawn_global = target - _hand_card_size(to_player) / 2.0
	card.set_glow(UI.COLOR_GOLD_LIGHT)
	card.play_fly_to(target - card.size / 2.0, func() -> void:
		if is_instance_valid(card):
			Effects.burst(card.global_position + card.size / 2.0, UI.COLOR_GOLD_LIGHT, 10)
			card.queue_free()
		Effects.float_text(target + Vector2(0, -60), "+Q", UI.COLOR_GOLD_LIGHT, 52)
		_render())


## Fly `card` onto the discard pile; on landing the pile shows `data` on top.
func _fly_to_pile(card: Control, data: Dictionary) -> void:
	_pile_flights += 1
	var landing: Vector2 = _pile.card_global_position() + (_pile.card_size - card.size) / 2.0
	card.play_fly_to(landing, func() -> void:
		_pile_flights = maxi(_pile_flights - 1, 0)
		if not data.is_empty():
			_push_discard(data)
		if is_instance_valid(card):
			card.queue_free()
		AudioManager.play("card_drop"))


func _push_discard(data: Dictionary) -> void:
	for d in _discards:
		if Protocol.card_id(d) == Protocol.card_id(data):
			return
	_discards.append(data)
	if _discards.size() > 4:
		_discards = _discards.slice(_discards.size() - 4)
	_pile.push_card(data)


## Make the pile match the snapshot's centre card without flying anything.
func _apply_center(next: Dictionary, animate_push: bool) -> void:
	var center: Dictionary = next.center
	if center.is_empty():
		return
	if Protocol.action_reshuffled(next.action) and _discards.size() > 1:
		_discards.clear()
	if animate_push:
		_push_discard(center)
		return
	var known := false
	for d in _discards:
		if Protocol.card_id(d) == next.center_id:
			known = true
	if not known:
		_discards.append(center)
		if _discards.size() > 4:
			_discards = _discards.slice(_discards.size() - 4)
	_pile.set_cards(_discards)


## Right: the card flies to the pile. Wrong: everyone sees it for a moment, and
## the penalty card comes from the deck.
func _animate_snap(action: Dictionary) -> void:
	var actor := Protocol.action_player(action)
	var card := Protocol.action_card(action)
	var from := _card_global_position(actor, Protocol.card_id(card))
	var temp := _temp_card(card, from, _hand_card_size(actor))
	var centre := from + _hand_card_size(actor) / 2.0
	if Protocol.action_correct(action):
		_fly_to_pile(temp, card)
		AudioManager.play("snap_hit")
		Effects.float_text(centre + Vector2(0, -40), "SNAP!", UI.COLOR_LIME, 52)
		return
	temp.set_glow(UI.COLOR_RED)
	temp.play_shake()
	Effects.float_text(centre + Vector2(0, -40), "MISS +1", UI.COLOR_RED, 44)
	if actor == GameState.player_id:
		AudioManager.play("snap_miss")
	var tw := temp.create_tween()
	tw.tween_interval(1.4)
	tw.tween_callback(temp.queue_free)


## draw2: the kept card glides into the hand, the other one flies to the pile.
func _animate_queen_pick(action: Dictionary) -> void:
	var other := Protocol.action_card(action)
	var kept: Vector2 = _choice.card_global_center(Protocol.action_card_id(action))
	var hv = _hand_view_of(Protocol.action_player(action))
	if hv != null:
		hv.spawn_global = kept - _hand_card_size(Protocol.action_player(action)) / 2.0
	AudioManager.play("card_slide")
	if not other.is_empty():
		var from: Vector2 = _choice.card_global_center(Protocol.card_id(other)) - _center_card / 2.0
		_fly_to_pile(_temp_card(other, from, _center_card), other)


## Jack: the actor's card and a rival's. Queen (double_swap): cards of two rivals.
func _animate_card_swap(actor: String, a_id: String, target: String, b_id: String, color: Color) -> void:
	# Nodes are still where the ids were before the swap (render runs after).
	var a_from := _card_global_position(actor, a_id)
	var b_from := _card_global_position(target, b_id)
	var a_size := _hand_card_size(actor)
	var b_size := _hand_card_size(target)
	var hv_a = _hand_view_of(actor)
	var hv_b = _hand_view_of(target)
	# The hand views create the swapped-in cards at the other hand's place and glide them over...
	if hv_a != null:
		hv_a.spawn_global = b_from
	if hv_b != null:
		hv_b.spawn_global = a_from
	# ...while two face-down ghosts with trails cross in the middle.
	var ta := _temp_card({"id": a_id}, a_from, a_size)
	var tb := _temp_card({"id": b_id}, b_from, b_size)
	ta.set_glow(color)
	tb.set_glow(color)
	ta.play_fly_to(b_from + (b_size - a_size) / 2.0, func() -> void:
		if is_instance_valid(ta):
			ta.queue_free())
	tb.play_fly_to(a_from + (a_size - b_size) / 2.0, func() -> void:
		if is_instance_valid(tb):
			tb.queue_free())
	var mid := (a_from + b_from) / 2.0 + a_size / 2.0
	AudioManager.play("card_slide")
	var q := Effects.queue()
	q.add(0.15, func() -> void:
		Effects.burst(mid, color, 14)
		Effects.float_text(mid + Vector2(0, -30), "SWAP", UI.COLOR_ERROR, 40))
	q.add(0.2, func() -> void:
		if hv_a != null:
			Effects.juice_up(hv_a, 0.06, 0.0, 0.35)
		if hv_b != null:
			Effects.juice_up(hv_b, 0.06, 0.0, 0.35)
		AudioManager.play("card_drop"))
	for s in _seats.values():
		s.set_target(false)


func _temp_card(data: Dictionary, global_pos: Vector2, card_size: Vector2) -> Control:
	var c: Control = CARD_SCENE.instantiate()
	c.set_card(data)
	add_child(c)
	c.setup(card_size)
	c.set_interaction(false, false)
	c.global_position = global_pos
	c.mark_placed()
	c.z_index = 100
	return c


## QUEENS!: banner + sound, then the button and plaque pop, then the caller's
## name, then confetti. Sequenced on the event queue (brief 3 / 8).
func _queue_queens_called(by_other: bool, caller_name: String, caller_id: String) -> void:
	var q := Effects.queue()
	q.then(func() -> void:
		_banner.show_banner("QUEENS!", UI.COLOR_GOLD, 1.4, 6.0)
		AudioManager.play("queens")
		_bg.pulse(UI.COLOR_RED))
	q.add(0.15, func() -> void:
		Effects.float_text(_plaque_center_of(caller_id) + Vector2(0, -50), "QUEENS!", UI.COLOR_GOLD, 56))
	q.add(0.25, func() -> void:
		Effects.juice_up(_queens_btn, 0.5, 0.1, 0.6)
		Effects.juice_up(_last_round_chip, 0.5, 0.08, 0.6)
		Effects.screen_shake(self, 6.0, 0.35))
	if by_other:
		q.add(0.5, func() -> void:
			_banner.show_banner("%s CALLED IT" % caller_name.to_upper(), UI.COLOR_ERROR, 0.8)
			for seat in _seats.values():
				Effects.juice_up(seat, 0.2, 0.03, 0.5))
	q.add(0.3, func() -> void:
		Effects.confetti(_queens_btn.global_position + _queens_btn.size / 2.0, 30))


func _restore_status_if_idle() -> void:
	if not _banner.is_busy():
		_fade_status(1.0)


func _fade_status(alpha: float) -> void:
	var tw: Tween = _status.create_tween()
	tw.tween_property(_status, "modulate:a", alpha, 0.08)


## Floating value text after `delay` seconds (on the event queue).
func _queue_float(global_pos: Vector2, text: String, color: Color, delay: float, font_size := 44) -> void:
	if text.is_empty():
		return
	Effects.queue().add(delay, func() -> void: Effects.float_text(global_pos, text, color, font_size))


## "+7" / "-7" / "7" for a face-up card; "" for a face-down one. Queens scores by rank.
func _value_text(card: Dictionary, sign: String) -> String:
	if not Protocol.card_has_face(card):
		return ""
	var points := Protocol.card_points(card)
	return "%s%d" % [sign, points] if points >= 0 else ""  # an old server does not say


func _pile_center() -> Vector2:
	return _pile.card_global_position() + _pile.card_size / 2.0


func _plaque_center_of(player: String) -> Vector2:
	if player == GameState.player_id:
		return _me_plaque.global_position + _me_plaque.size / 2.0
	var seat = _seats.get(player)
	if seat != null:
		return seat.get_global_transform() * (seat.size / 2.0)
	return _hand_center_of(player)


## The drawn-card slot sits in a free holder: kick it and let the spring settle.
func _nudge_slot(kick: Vector2) -> void:
	Effects.spring_stop(_slot)
	_slot.position = kick
	Effects.spring_follow(_slot, Vector2.ZERO, 260.0, 14.0)


## KING / JACK: the card lands on the pile first, then the word slams in.
func _queue_effect_banner(text: String, color: Color, sound: String) -> void:
	var q := Effects.queue()
	q.add(0.22, func() -> void:
		_banner.show_banner(text, color, 0.8)
		AudioManager.play(sound)
		Effects.juice_up(_pile, 0.3, 0.08, 0.5)
		Effects.screen_shake(self, 4.0, 0.25))


## Round start: the hand cards are already in place; reveal them one by one,
## 80 ms apart, each with a pop and a rising flip note (brief 1.3 "dealing").
func _deal_in() -> void:
	var nodes: Array = _hand.cards()
	for node in nodes:
		node.modulate.a = 0.0
	var q := Effects.queue()
	for i in nodes.size():
		var node: Control = nodes[i]
		q.add(0.08 if i > 0 else 0.15, func() -> void:
			if not is_instance_valid(node):
				return
			node.modulate.a = 1.0
			Effects.juice_up(node, 0.35, 0.1, 0.45)
			Effects.play_chain("card_flip", i))
	q.add(0.25, func() -> void:
		for seat in _seats.values():
			Effects.juice_up(seat, 0.12, 0.02, 0.45))


## A plaque slides into its holder from off the table edge on a damped spring
## (brief 2.1) instead of appearing.
func _spring_seat_in(seat: Control, holder: Control) -> void:
	var away := Vector2.ZERO
	match str(holder.get_meta(&"side", str(holder.name).to_lower())):
		"left":
			away = Vector2(-(holder.size.x + 60.0), 0.0)
		"right":
			away = Vector2(holder.size.x + 60.0, 0.0)
		_:
			away = Vector2(0.0, -(holder.size.y + 60.0))
	Effects.spring_stop(seat)
	seat.position = away
	Effects.spring_follow(seat, Vector2.ZERO, 220.0, 18.0)


func _wiggle_hand() -> void:
	var i := 0
	for node in _hand.cards():
		var base: float = node.rotation
		var tw: Tween = node.create_tween()
		tw.tween_interval(0.04 * i)
		tw.tween_property(node, "rotation", base + 0.12, 0.07).set_trans(Tween.TRANS_SINE)
		tw.tween_property(node, "rotation", base - 0.12, 0.1).set_trans(Tween.TRANS_SINE)
		tw.tween_property(node, "rotation", base + 0.06, 0.08).set_trans(Tween.TRANS_SINE)
		tw.tween_property(node, "rotation", base, 0.1).set_trans(Tween.TRANS_SINE)
		i += 1


# --- positions ---------------------------------------------------------------------
func _hand_view_of(player: String):
	if player == GameState.player_id:
		return _hand
	var seat = _seats.get(player)
	return seat.hand_view if seat != null else null


func _hand_card_size(player: String) -> Vector2:
	if player == GameState.player_id:
		return _hand.card_size
	var seat = _seats.get(player)
	return seat.hand_view.global_card_size() if seat != null else OpponentSeat.OPP_CARD_SIZE


func _card_global_position(player: String, card_id: String) -> Vector2:
	var hand = _hand if player == GameState.player_id else _seats.get(player)  # a plaque may show no cards
	if hand == null:
		return _slot.card_global_position()
	return hand.card_global_center(card_id) - _hand_card_size(player) / 2.0


func _hand_center_of(player: String) -> Vector2:
	if player == GameState.player_id:
		var n: int = _hand.count()
		return _hand.slot_global_position(n, n + 1) + _hand.card_size / 2.0
	var seat = _seats.get(player)
	if seat != null:
		return seat.hand_global_center()
	return _slot.card_global_position() + _center_card / 2.0


# --- rendering ---------------------------------------------------------------------
func _render() -> void:
	var game: Dictionary = GameState.game
	var room: Dictionary = GameState.room
	var me: String = GameState.player_id
	_room_name.text = Protocol.room_name(room)
	_set_chip(_room_chip, Protocol.room_code(room))
	_me_name.text = GameState.player_name(me)
	if not Device.is_phone():  # there the name gets the room that is left
		var wide := _me_name.get_theme_font("font").get_string_size(_me_name.text, HORIZONTAL_ALIGNMENT_LEFT, -1,
			_me_name.get_theme_font_size("font_size")).x
		_me_name.custom_minimum_size.x = minf(ceilf(wide) + 1.0, MY_NAME_MAX_W)
	if game.is_empty():
		_status.set_text_juicy("Waiting for the game to start…")
		return
	var phase := Protocol.phase(game)
	var step := Protocol.step(game)
	var turn := Protocol.turn_player(game)
	var my_turn: bool = GameState.is_my_turn()
	var pending := not _pending_rid.is_empty()

	_deck_label.set_text_juicy("Deck %d" % Protocol.deck_count(game))
	_deck.set_count(Protocol.deck_count(game))
	var can_draw := _can_draw()
	_deck.set_glow(can_draw)
	_deck.interactive = can_draw

	var queens_by := Protocol.queens_called_by(game)
	var final_turns := Protocol.final_turns_left(game)
	_last_round_chip.visible = not queens_by.is_empty() and phase == Protocol.PHASE_PLAYING
	if _last_round_chip.visible:
		var turns_text := "LAST ROUND"
		if final_turns >= 0:
			turns_text = "LAST ROUND · %d %s" % [final_turns, "turn" if final_turns == 1 else "turns"]
		_set_chip(_last_round_chip, turns_text)

	_layout_seats(game, turn, phase, step, my_turn)
	_render_center(game, phase, step, my_turn, pending)
	_render_hand(game, phase, step, my_turn, pending)
	_render_status(phase, step, turn, my_turn, pending)
	_action.text = _describe_action(Protocol.last_action(game))

	# Me plaque + QUEENS button.
	var show_turn := my_turn and phase == Protocol.PHASE_PLAYING
	if show_turn != _me_turn_shown:
		_me_turn_shown = show_turn
		if show_turn:
			Effects.juice_up(_me_turn_chip, 0.3, 0.05, 0.4)
		else:
			_me_style.border_color = UI.COLOR_GOLD
		_me_plaque.queue_redraw()
	_me_timer.active = show_turn or (phase == Protocol.PHASE_SELECTING \
		and not Protocol.hand_selection_done(GameState.hand_of(me)))
	_resume_btn.visible = GameState.am_auto() and phase == Protocol.PHASE_PLAYING
	_me_turn_chip.visible = show_turn and not _resume_btn.visible  # the server plays my turn
	_queens_btn.visible = phase == Protocol.PHASE_PLAYING
	_snap_shown = GameState.snap_open()
	_snap_blocked = GameState.snap_blocked()
	if not _snap_shown:
		_snap_armed = false
	# Always there when the room has the rule, so the row does not jump.
	_snap_btn.visible = phase == Protocol.PHASE_PLAYING and Protocol.room_options(room).get("snap") == true
	_snap_btn.disabled = not _snap_shown or pending
	_snap_btn.text = "WHICH?" if _snap_armed else InputDevice.labelled("SNAP", "snap")
	_snap_btn.tooltip_text = SNAP_HINT
	if SNAP_BLOCKED.has(_snap_blocked):
		_snap_btn.text = SNAP_BLOCKED[_snap_blocked]
		_snap_btn.tooltip_text = SNAP_LOCKED_HINT if _snap_blocked == Protocol.ERR_HAND_LOCKED \
			else Protocol.ERROR_TEXT[_snap_blocked]
	_discard_btn.text = InputDevice.labelled("Discard", "discard")
	# On a phone it stands next to the first plaque, without room for more text.
	_emote_btn.text = "Emote" if Device.is_phone() else InputDevice.labelled("Emote", "emote")
	_snap_btn.theme_type_variation = &"ButtonRed" if _snap_armed else &"ButtonCyan"
	_emote_btn.visible = not Network.emotes.is_empty()
	_leave_btn.text = "Leave" if _leave_timer.is_stopped() else "Give up?"
	_leave_btn.tooltip_text = "Leaving now loses the game. Press twice."
	var called := not queens_by.is_empty()
	_queens_btn.disabled = not (can_draw and not called and Protocol.can_call_queens(game))
	_queens_btn.tooltip_text = "" if called or not can_draw or Protocol.can_call_queens(game) else Protocol.ERROR_TEXT["queens_too_early"]
	_queens_btn.text = "SURE?" if _queens_armed else ("CALLED" if called else InputDevice.labelled("QUEENS", "queens"))
	_queens_btn.theme_type_variation = &"ButtonRed" if (_queens_armed or called) else &"ButtonGold"

	_fit_hand()

	# Mood: gold while it is my turn, red once QUEENS is called.
	if called and phase == Protocol.PHASE_PLAYING:
		_bg.set_mood(UI.COLOR_RED, 0.35)
	elif show_turn:
		_bg.set_mood(UI.COLOR_GOLD, 0.22)
	else:
		_bg.clear_mood()
	_follow_decision.call_deferred()


## The cursor goes where the next decision is made, once per decision.
func _follow_decision() -> void:
	var game: Dictionary = GameState.game
	var now := "%s|%s|%s|%s" % [_snap_armed, not _jack_pick.is_empty(), not _queen_player.is_empty(), not _pending_rid.is_empty()]
	if GameState.is_my_turn():
		now += "|%s|%s" % [Protocol.step(game), Protocol.turn_player(game)]
	elif Protocol.phase(game) == Protocol.PHASE_SELECTING:
		now += "|selecting"
	else:
		now += "|"
	var changed := now != _decision
	_decision = now
	_guide_focus(changed and (_snap_armed or GameState.is_my_turn()) and _pending_rid.is_empty())


## Game input is accepted: connected, back in our seat, nothing in flight. Every
## intent goes through this, so keys and pads cannot act under the overlay.
func _can_act() -> bool:
	return Network.is_connected_to_server() and _pending_rid.is_empty()


func _can_draw() -> bool:
	return _can_act() and GameState.is_my_turn() and Protocol.step(GameState.game) == Protocol.STEP_DRAW \
		and Protocol.phase(GameState.game) == Protocol.PHASE_PLAYING


## Whether I may choose a card of this rival right now: the second half of a Jack
## swap, or either half of a Queen swap. Never from the locked hand of the player
## who called QUEENS (the server answers hand_locked) or from an empty one.
func _can_pick_from(id: String) -> bool:
	var hand: Dictionary = GameState.hand_of(id)
	if not _pending_rid.is_empty() or id == GameState.player_id \
			or Protocol.hand_locked(hand) or Protocol.hand_cards(hand).is_empty():
		return false
	if GameState.my_step_is(Protocol.STEP_JACK_SWAP):
		return not _jack_pick.is_empty()
	return GameState.my_step_is(Protocol.STEP_QUEEN_SWAP) and id != _queen_player


func _layout_seats(_game: Dictionary, turn: String, phase: String, _step: String, _my_turn: bool) -> void:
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
	if opponents.size() != _opponent_count:
		var was_big := is_big_table()
		_opponent_count = opponents.size()
		if is_big_table() and _touch == null:
			_add_touch_table()  # for its zoom: the cards are small here
		if is_big_table() or was_big:
			_apply_layout()
	var slots: Array = []
	match opponents.size():
		1:
			slots = ["top"]
		2:
			slots = ["left", "right"]
		_:
			slots = ["left", "top", "right"]
	var pickable: Array = opponents.filter(_can_pick_from)
	for i in opponents.size():
		var id: String = opponents[i]
		var seat = _seats.get(id)
		var holder: Control = _ring[i] if is_big_table() else _seat_slots[slots[i]]
		if seat == null:
			seat = OpponentSeat.new()
			seat.card_clicked.connect(_on_seat_card_clicked)
			holder.add_child(seat)
			_seats[id] = seat
			_fit_seat(seat, i)
			seat.pivot_offset = seat.size / 2.0
			_spring_seat_in(seat, holder)
		elif seat.get_parent() != holder:
			seat.get_parent().remove_child(seat)
			holder.add_child(seat)
			_fit_seat(seat, i)
			_spring_seat_in(seat, holder)
		var hand: Dictionary = GameState.hand_of(id)
		var status_text := ""
		if phase == Protocol.PHASE_SELECTING:
			status_text = "picked" if Protocol.hand_selection_done(hand) else "picking…"
		var hv = seat.hand_view
		if hv.spawn_global == null:
			hv.spawn_global = _deck.top_global_position()
		seat.update_seat(id, GameState.player_name(id), hand, GameState.player_info(id), id == turn, status_text)
		hv.spawn_global = _deck.top_global_position()
		if is_big_table():
			seat.set_caller(id == Protocol.queens_called_by(_game))
		if seat.is_target() != pickable.has(id):
			seat.set_target(pickable.has(id))
		for card in hv.cards():
			var first: bool = id == _queen_player and card.card_id == _queen_card
			card.selected = first
			if first:  # a click on it takes the pick back
				card.set_interaction(false, _pending_rid.is_empty())
				card.set_glow(UI.COLOR_GOLD)
			elif not pickable.has(id):
				card.set_interaction(false, false)
				card.set_glow(Color(0, 0, 0, 0))
	if _touch != null:
		_touch.seats_changed(_seats, pickable, _queen_player if _pending_rid.is_empty() else "")


## A plaque takes the shape of its place.
func _fit_seat(seat: Control, index: int) -> void:
	if is_big_table():
		seat.set_shape(_ring_plan[index].shape, _ring_plan[index].size)
	elif seat.shape != SeatLayout.Shape.FULL:  # else keep what touch_table.gd gave it on a phone
		seat.set_shape(SeatLayout.Shape.FULL, OpponentSeat.SEAT_SIZE)
	seat.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)


func _render_center(game: Dictionary, phase: String, step: String, my_turn: bool, pending: bool) -> void:
	var drawn := Protocol.drawn_card(game)
	var deciding := my_turn and step == Protocol.STEP_DECIDE and phase == Protocol.PHASE_PLAYING
	var dragging := false
	if _drawn_card != null and is_instance_valid(_drawn_card) and not _drawn_flying:
		if _drawn_card.card_id == Protocol.card_id(drawn) and not drawn.is_empty():
			_drawn_card.set_card(drawn)
		_drawn_card.set_interaction(deciding and not pending, false)
		_drawn_card.pending = pending and _pending_card == _drawn_card.card_id
		_drawn_card.highlighted = deciding and not pending
		_drawn_card.bob_enabled = deciding
		dragging = _drawn_card.is_dragging()
		if not dragging:
			_drawn_card.home_position = _slot.card_global_position() - global_position
	var slot_state := "idle"
	if deciding and not pending and dragging:
		slot_state = "target"
	elif not drawn.is_empty() and _drawn_card != null:
		slot_state = "active"
	_slot.set_state(slot_state)
	_pile.set_drop_target(deciding and not pending)
	_discard_btn.visible = deciding
	_discard_btn.disabled = pending
	if _pile_flights == 0:
		_apply_center(_snapshot(game), false)
	# Queen, draw2: two cards take the place of the drawn one. Everybody sees the
	# backs, only the player who chooses sees the faces.
	var choosing := step == Protocol.STEP_QUEEN_PICK and phase == Protocol.PHASE_PLAYING
	_choice.visible = choosing
	_slot_column.visible = not choosing
	if _choice.spawn_global == null:
		_choice.spawn_global = _deck.top_global_position()
	_choice.set_cards(Protocol.queen_cards(game) if choosing else [])
	for card in _choice.cards():
		card.set_interaction(false, my_turn and not pending)
		card.pending = pending and card.card_id == _pending_card
		card.set_glow(Color(UI.COLOR_GOLD, 0.7) if my_turn and not pending else Color(0, 0, 0, 0))


func _render_hand(game: Dictionary, phase: String, step: String, my_turn: bool, pending: bool) -> void:
	var me: String = GameState.player_id
	var hand: Dictionary = GameState.hand_of(me)
	var shown: Array = []
	var peek_pending := false
	for c in Protocol.hand_cards(hand):
		if not (c is Dictionary):
			continue
		var card: Dictionary = c
		if not Protocol.card_has_face(card):
			var peeked: Dictionary = GameState.peeked_face(Protocol.card_id(card))
			if not peeked.is_empty():
				card = peeked
				peek_pending = true
		shown.append(card)
	if _hand.spawn_global == null:
		_hand.spawn_global = _deck.top_global_position()
	_hand.set_cards(shown)
	_hand.spawn_global = _deck.top_global_position()
	for node in _hand.cards():
		node.set_idle_strength(Effects.motion_scale)
	if peek_pending and _peek_timer.is_stopped():
		_peek_timer.start(PEEK_REFRESH_SECONDS)

	var selecting := phase == Protocol.PHASE_SELECTING and not Protocol.hand_selection_done(hand) and not _selection_sent
	var deciding := my_turn and step == Protocol.STEP_DECIDE and not pending
	var king := my_turn and step == Protocol.STEP_KING_PEEK and not pending
	var jack := my_turn and step == Protocol.STEP_JACK_SWAP and not pending
	for node in _hand.cards():
		var id: String = node.card_id
		node.set_interaction(false, _snap_armed or selecting or king or deciding or (jack and _jack_pick.is_empty()))
		node.selected = _selection.has(id) or (jack and id == _jack_pick) or (deciding and id == _swap_pick)
		node.pending = pending and id == _pending_card
		node.highlighted = false
		var glow := Color(0, 0, 0, 0)
		if _peek_glow.has(id):
			glow = _peek_glow[id]
		elif _snap_armed:
			glow = Color(UI.COLOR_LIME, 0.8)
		elif deciding:
			glow = Color(UI.COLOR_GOLD, 1.0 if id == _hover_target else 0.55)
		elif king:
			glow = Color(UI.COLOR_INFO, 0.6)
		elif jack:
			glow = Color(UI.COLOR_RED, 1.0 if id == _jack_pick else 0.5)
		node.set_glow(glow)


func _render_status(phase: String, step: String, turn: String, my_turn: bool, pending: bool) -> void:
	var text := ""
	var color := UI.COLOR_MUTED
	if phase == Protocol.PHASE_SELECTING:
		var hand: Dictionary = GameState.hand_of(GameState.player_id)
		if Protocol.hand_selection_done(hand) or _selection_sent:
			text = "Remember them! Waiting for the others…"
		else:
			text = "Pick %d cards to peek at (%d/%d)" % [Protocol.INITIAL_PEEKS, _selection.size(), Protocol.INITIAL_PEEKS]
			color = UI.COLOR_GOLD
	elif phase == Protocol.PHASE_PLAYING:
		var who := GameState.player_name(turn)
		if my_turn:
			color = UI.COLOR_GOLD
			match step:
				Protocol.STEP_DRAW:
					text = "QUEENS armed: press again to call it" if _queens_armed \
						else "Your turn: draw a card%s or call QUEENS" % Device.hint(" (%s)" % InputDevice.prompt("draw"), "")
				Protocol.STEP_DECIDE:
					text = "Swap it into your hand or discard it" if _hand.count() > 0 else "Your hand is empty: discard the drawn card"
				Protocol.STEP_KING_PEEK:
					text = "King! Peek at one of your cards"
					color = UI.COLOR_INFO
				Protocol.STEP_JACK_SWAP:
					text = "Jack! Pick one of your cards to swap" if _jack_pick.is_empty() else "Now pick a rival's card"
					color = UI.COLOR_ERROR
				Protocol.STEP_QUEEN_PICK:
					text = "Queen! Keep one of these two cards" if _choice.count() > 1 else "Queen! Take this card"
				Protocol.STEP_QUEEN_SWAP:
					text = "Queen! Pick a card of one rival" if _queen_player.is_empty() \
						else "Now pick a card of another rival to swap it with"
				_:
					text = "This version does not know this step. The server plays it when the time is up."
		else:
			match step:
				Protocol.STEP_DRAW:
					text = "%s is drawing…" % who
				Protocol.STEP_DECIDE:
					text = "%s is deciding…" % who
				Protocol.STEP_KING_PEEK:
					text = "%s peeks at a card (King)…" % who
					color = UI.COLOR_INFO
				Protocol.STEP_JACK_SWAP:
					text = "%s is swapping a card (Jack)…" % who
					color = UI.COLOR_ERROR
				Protocol.STEP_QUEEN_PICK:
					text = "%s keeps one of two cards (Queen)…" % who
				Protocol.STEP_QUEEN_SWAP:
					text = "%s is swapping two rivals' cards (Queen)…" % who
				_:
					text = "%s is playing…" % who
	elif phase == Protocol.PHASE_FINISHED:
		text = "Game over"
	text = Coach.line(text, _selection.size(), _swap_pick, _jack_pick, _queens_armed)
	if _snap_armed:
		text = Device.hint("Snap: click your card with the same rank as the centre card", "Snap: tap your card that matches the centre card")
		color = UI.COLOR_LIME
	if pending:
		text = "Sending…"
	_status.add_theme_color_override("font_color", color)
	_status.set_text_juicy(text)


func _describe_action(a: Dictionary) -> String:
	if a.is_empty():
		return ""
	var actor := Protocol.action_player(a)
	var who: String = "You" if actor == GameState.player_id else GameState.player_name(actor)
	var text := ""
	match Protocol.action_type(a):
		Protocol.ACTION_DRAW:
			text = "%s drew a card" % who
		Protocol.ACTION_CALL_QUEENS:
			text = "%s called QUEENS!" % who
		Protocol.ACTION_DISCARD:
			var card_text := Protocol.card_name(Protocol.action_card(a))
			match Protocol.action_effect(a):
				Protocol.EFFECT_QUEEN:
					var to := Protocol.action_to_player(a)
					var whom: String = "you" if to == GameState.player_id else GameState.player_name(to)
					if Protocol.queen_was_passed(GameState.game):
						text = "%s passed the %s to %s" % [who, card_text, whom]
					elif not to.is_empty():
						text = "%s discarded the %s: two cards for %s" % [who, card_text, whom]
					elif GameState.step() == Protocol.STEP_QUEEN_SWAP:
						text = "%s discarded the %s: a blind swap between two rivals" % [who, card_text]
					else:
						text = "%s discarded the %s: no effect" % [who, card_text]
				Protocol.EFFECT_KING:
					text = "%s discarded the %s: a peek" % [who, card_text]
				Protocol.EFFECT_JACK:
					text = "%s discarded the %s: a blind swap" % [who, card_text]
				_:
					text = "%s discarded the %s" % [who, card_text]
		Protocol.ACTION_SWAP:
			text = "%s swapped the drawn card for the %s" % [who, Protocol.card_name(Protocol.action_card(a))]
		Protocol.ACTION_SNAP:
			var thrown := Protocol.card_name(Protocol.action_card(a))
			text = "%s snapped the %s" % [who, thrown] if Protocol.action_correct(a) \
				else "%s tried to snap the %s and got a penalty card" % [who, thrown]
		Protocol.ACTION_KING_PEEK:
			text = "%s peeked at one of %s cards" % [who, "your" if actor == GameState.player_id else "their"]
		Protocol.ACTION_JACK_SWAP:
			var to := Protocol.action_to_player(a)
			text = "%s swapped a card with %s" % [who, "you" if to == GameState.player_id else GameState.player_name(to)]
		Protocol.ACTION_QUEEN_PICK:
			var refused := Protocol.action_card(a)
			text = "%s kept a card" % who if refused.is_empty() \
				else "%s kept a card and refused the %s" % [who, Protocol.card_name(refused)]
		Protocol.ACTION_QUEEN_SWAP:
			var pair := [Protocol.action_to_player(a), Protocol.action_second_player(a)].map(func(id: String) -> String:
				return "you" if id == GameState.player_id else GameState.player_name(id))
			text = "%s swapped a card between %s and %s" % [who, pair[0], pair[1]]
	if Protocol.action_reshuffled(a):
		text += "  (deck reshuffled)"
	return text


func _set_chip(chip: PanelContainer, text: String) -> void:
	var l := chip.get_node_or_null("Text") as Label
	if l != null and l.text != text:
		l.text = text
		if chip.is_visible_in_tree():
			Effects.juice_up(chip, 0.25, 0.05, 0.35)


# --- input -> intents ------------------------------------------------------------------
func _send(msg: Dictionary, card_id: String = "") -> void:
	var rid := Network.send(msg)
	if rid.is_empty():
		_reset_input()  # not sent: the connection just dropped
		_render()
		return
	_pending_rid = rid
	_pending_since_msec = Time.get_ticks_msec()
	_pending_card = card_id
	_pending_step = Protocol.step(GameState.game)
	_pending_turn = Protocol.turn_player(GameState.game)
	intent_sent.emit(Protocol.msg_type(msg), msg)
	_render()


func _on_discard_pressed() -> void:
	if not (GameState.is_my_turn() and Protocol.step(GameState.game) == Protocol.STEP_DECIDE and _can_act()):
		return
	AudioManager.play("card_drop")
	Effects.juice_up(_discard_btn, 0.3, 0.05)
	_send(Protocol.discard_drawn(), Protocol.card_id(Protocol.drawn_card(GameState.game)))


func _on_deck_pressed() -> void:
	if not _can_draw():
		return
	_queens_armed = false
	_arm_timer.stop()
	AudioManager.play("card_pick")
	Effects.juice_up(_deck, 0.3, 0.08)
	Effects.slab_press(_deck, 4.0)
	_send(Protocol.draw_card())


func _build_snap_and_emotes() -> void:
	_snap_btn = UI.button("SNAP", _on_snap_pressed, 33, "cyan")
	_snap_btn.name = "SnapButton"
	_snap_btn.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_snap_btn.custom_minimum_size = Vector2(150, 0)
	_snap_btn.tooltip_text = SNAP_HINT
	_queens_btn.add_sibling(_snap_btn)
	_queens_btn.get_parent().move_child(_snap_btn, _queens_btn.get_index())
	_emote_btn = UI.button("Emote", _open_emotes, 22, "ghost")
	_emote_btn.name = "EmoteButton"
	_emote_btn.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	# One above the other: next to each other the row reaches a hand of 6 cards.
	var stack := UI.vbox(8)
	stack.alignment = BoxContainer.ALIGNMENT_CENTER
	stack.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_leave_btn.add_sibling(stack)
	_leave_btn.reparent(stack, false)
	stack.add_child(_emote_btn)
	_emote_popup = UI.panel()
	_emote_popup.visible = false
	_emote_popup.z_index = 150
	var row := UI.hbox(8)
	for id in EMOTE_BUTTONS:
		row.add_child(UI.button(EMOTE_TEXT[id], _send_emote.bind(id), 22, "ghost"))
	_emote_popup.add_child(row)
	add_child(_emote_popup)
	Network.emote.connect(_on_emote)


## First SNAP, then the card: a wrong card costs a penalty, so no single click
## on the hand may do it.
func _on_snap_pressed() -> void:
	if not GameState.snap_open() or not _can_act():
		return
	_snap_armed = not _snap_armed
	AudioManager.play("card_pick")
	_render()


func _open_emotes() -> void:
	var row := _emote_popup.get_child(0)
	for i in EMOTE_BUTTONS.size():
		row.get_child(i).visible = Network.emotes.has(EMOTE_BUTTONS[i])
	if _emote_popup.visible:
		_close_emotes()
		return
	_emote_popup.visible = true
	_emote_popup.reset_size()
	var want := _emote_btn.global_position - Vector2(0, _emote_popup.size.y + 40)
	if want.y < 0.0:  # touch layouts have the button at the top
		want.y = _emote_btn.global_position.y + _emote_btn.size.y + 8.0
	_emote_popup.global_position = want.min(size - _emote_popup.size - Vector2(24, 24)).max(Vector2.ZERO)
	if InputDevice.kind != InputDevice.Kind.MOUSE:
		var first := _emote_popup.find_next_valid_focus()
		if first != null:
			first.grab_focus()


func _close_emotes() -> void:
	_emote_popup.visible = false
	_guide_focus(true)


## A click anywhere else closes the emotes.
func _input(event: InputEvent) -> void:
	if _emote_popup.visible and event is InputEventMouseButton and event.pressed \
			and not _emote_popup.get_global_rect().has_point(event.global_position) \
			and not _emote_btn.get_global_rect().has_point(event.global_position):
		_emote_popup.visible = false


func _send_emote(id: String) -> void:
	_close_emotes()
	if Time.get_ticks_msec() < _emote_ready_msec or not Network.is_connected_to_server():
		return
	_emote_ready_msec = Time.get_ticks_msec() + EMOTE_COOLDOWN_MSEC
	Network.send(Protocol.emote(id))


func _on_emote(msg: Dictionary) -> void:
	var text: String = EMOTE_TEXT.get(str(msg.get("id", "")), "")
	if not text.is_empty():
		Effects.float_text(_plaque_center_of(str(msg.get("player_id", ""))), text, UI.COLOR_GOLD, 40)
		AudioManager.play("emote")


## Leaving a running game forfeits it, so it takes two presses like QUEENS.
func _on_leave_pressed() -> void:
	var running: bool = [Protocol.PHASE_SELECTING, Protocol.PHASE_PLAYING].has(GameState.phase())
	if running and _leave_timer.is_stopped():
		_leave_timer.start()
		Effects.juice_up(_leave_btn, 0.3, 0.06)
		_render()
		return
	_leave_timer.stop()
	GameState.leave_room()


func _on_queens_pressed() -> void:
	if not _can_draw() or not Protocol.can_call_queens(GameState.game) \
			or not Protocol.queens_called_by(GameState.game).is_empty():
		return
	if not _queens_armed:
		_queens_armed = true
		_arm_timer.start()
		Effects.juice_up(_queens_btn, 0.3, 0.06)
		_render()
		return
	_queens_armed = false
	_arm_timer.stop()
	Effects.juice_up(_queens_btn, 0.5, 0.1, 0.5)
	_send(Protocol.call_queens())


func _on_hand_card_clicked(card: Control) -> void:
	Effects.juice_up(card, 0.25, 0.06, 0.35)
	var game: Dictionary = GameState.game
	var id: String = card.card_id
	if _snap_armed:
		_snap_armed = false
		if GameState.snap_open() and _can_act():
			_send(Protocol.snap(id, Protocol.card_id(Protocol.center_card(game))), id)
		else:
			_render()
		return
	if Protocol.phase(game) == Protocol.PHASE_SELECTING:
		if _selection_sent or _selection.has(id) or not _can_act():
			return
		_selection.append(id)
		AudioManager.play("card_pick")
		if _selection.size() >= Protocol.INITIAL_PEEKS:
			_selection_sent = true
			_send(Protocol.select_initial(_selection.duplicate()))
		else:
			_render()
		return
	if not GameState.is_my_turn() or not _can_act():
		return
	match Protocol.step(game):
		Protocol.STEP_DECIDE:
			# Keyboard/click path next to drag & drop: click a hand card to pick
			# it, click it again to swap the drawn card in.
			if _swap_pick == id:
				_swap_pick = ""
				AudioManager.play("card_drop")
				_send(Protocol.swap_drawn(id), id)
			else:
				_swap_pick = id
				AudioManager.play("card_pick")
				_render()
		Protocol.STEP_KING_PEEK:
			_send(Protocol.king_peek(id), id)
		Protocol.STEP_JACK_SWAP:
			_jack_pick = id
			AudioManager.play("card_pick")
			_render()


## Step queen_pick: this one stays with me.
func _on_choice_clicked(card: Control) -> void:
	if not GameState.my_step_is(Protocol.STEP_QUEEN_PICK) or not _can_act():
		return
	Effects.juice_up(card, 0.25, 0.06, 0.35)
	AudioManager.play("card_pick")
	_send(Protocol.queen_pick(card.card_id), card.card_id)


func _on_seat_card_clicked(seat: PanelContainer, card: Control) -> void:
	Effects.juice_up(card, 0.3, 0.08, 0.35)
	if not _can_act():
		return
	if seat.player_id == _queen_player and card.card_id == _queen_card:
		_clear_picks()  # the first card of a Queen swap, clicked again
		_render()
		return
	if not _can_pick_from(seat.player_id):
		return
	if GameState.my_step_is(Protocol.STEP_QUEEN_SWAP) and _queen_player.is_empty():
		_queen_player = seat.player_id
		_queen_card = card.card_id
		AudioManager.play("card_pick")
		_render()
		return
	for s in _seats.values():
		s.set_target(false)
	if GameState.my_step_is(Protocol.STEP_QUEEN_SWAP):
		_send(Protocol.queen_swap(_queen_player, _queen_card, seat.player_id, card.card_id), _queen_card)
	else:
		_send(Protocol.jack_swap(_jack_pick, seat.player_id, card.card_id), _jack_pick)


func _on_drawn_drag_moved(_card: Control, global_pos: Vector2) -> void:
	var over_pile: bool = _pile.get_drop_rect().grow(DROP_MARGIN).has_point(global_pos)
	_pile.set_drop_hover(over_pile)
	var target := "" if over_pile else _hand_card_at(global_pos)
	var kind := "center" if over_pile else ("hand" if not target.is_empty() else "")
	if kind != _hover_kind or target != _hover_target:
		_hover_kind = kind
		drop_target_changed.emit(kind, target)
	if target != _hover_target:
		_hover_target = target
		_render_hand(GameState.game, Protocol.phase(GameState.game), Protocol.step(GameState.game),
			GameState.is_my_turn(), not _pending_rid.is_empty())
	_slot.set_state("target")
	var pull := (global_pos - _slot_holder.global_position - _slot_holder.size / 2.0).limit_length(10.0)
	Effects.spring_follow(_slot, pull, 180.0, 14.0)


func _on_drawn_dropped(card: Control, global_pos: Vector2) -> void:
	_pile.set_drop_hover(false)
	Effects.spring_follow(_slot, Vector2.ZERO, 260.0, 14.0)
	_hover_target = ""
	if not _hover_kind.is_empty():
		_hover_kind = ""
		drop_target_changed.emit("", "")
	var deciding: bool = GameState.is_my_turn() and Protocol.step(GameState.game) == Protocol.STEP_DECIDE and _can_act()
	if not deciding:
		_render()
		return
	if _pile.get_drop_rect().grow(DROP_MARGIN).has_point(global_pos):
		AudioManager.play("card_drop")
		_send(Protocol.discard_drawn(), card.card_id)
		return
	var target := _hand_card_at(global_pos)
	if not target.is_empty():
		AudioManager.play("card_drop")
		_send(Protocol.swap_drawn(target), target)
		return
	_render()  # glides back into the slot by itself


func _hand_card_at(global_pos: Vector2) -> String:
	# The card one sees there: a later one lies on top of the ones before it.
	var nodes: Array = _hand.cards()
	for i in range(nodes.size() - 1, -1, -1):
		var local: Vector2 = nodes[i].get_global_transform().affine_inverse() * global_pos
		if Rect2(Vector2.ZERO, nodes[i].size).has_point(local):
			return nodes[i].card_id
	# Just beside the hand: the nearest one.
	var best := ""
	var best_d := INF
	for node in nodes:
		var r: Rect2 = Rect2(node.global_position, node.size).grow(10.0)
		if r.has_point(global_pos):
			var d := r.get_center().distance_to(global_pos)
			if d < best_d:
				best_d = d
				best = node.card_id
	return best


func _on_peeked(reason: String, cards: Array) -> void:
	var color := UI.COLOR_INFO if reason == Protocol.PEEK_KING else UI.COLOR_GOLD
	for c in cards:
		if c is Dictionary:
			_peek_glow[Protocol.card_id(c)] = color
	AudioManager.play("card_flip")
	_peek_timer.start(PEEK_REFRESH_SECONDS)
	_render()
	if reason == Protocol.PEEK_KING and not cards.is_empty() and cards[0] is Dictionary:
		_action.text = "You peeked: %s" % Protocol.card_name(cards[0])


## Only the answer to our own move touches the table. app.gd shows the text.
func _on_server_error(msg: Dictionary) -> void:
	if _pending_rid.is_empty():
		return
	var rid := Protocol.request_id(msg)
	if rid.is_empty():
		# The rate limiter answers without an id, so this may or may not be our
		# move: let the player act again, but keep what they picked.
		_retry_pending()
		return
	if rid != _pending_rid:
		return
	var card_id := _pending_card
	intent_rejected.emit(Protocol.error_code(msg), Protocol.error_text(msg))
	_clear_pending()
	if _selection_sent:
		_selection.clear()
		_selection_sent = false
	_clear_picks()
	_queens_armed = false
	for s in _seats.values():
		s.set_target(false)
	var node: Control = null
	if _drawn_card != null and is_instance_valid(_drawn_card) and (_drawn_card.card_id == card_id or card_id.is_empty()):
		node = _drawn_card
	else:
		node = _hand.get_card(card_id)
	if node != null:
		node.play_shake()
	else:
		Effects.shake(_status, 8.0, 0.3)
	AudioManager.play("error")
	_render()
	_status.add_theme_color_override("font_color", UI.COLOR_ERROR)
	_status.set_text_juicy(Protocol.error_text(msg), UI.COLOR_ERROR)
