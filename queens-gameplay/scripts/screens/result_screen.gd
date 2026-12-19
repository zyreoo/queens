extends Control
## Game over: scores and hands exactly as the server computed them, revealed
## one player at a time in the Balatro "cash out" manner.
##
## Staging notes (from studying Balatro's round-end "Cash Out" and game-over
## screens; design write-up: https://blakecrosley.com/guides/design/balatro):
##   - Nothing is shown at once. The title slams in first, then every reward
##     row appears on its own beat (~0.3-0.5 s apart), each one punching in
##     with overshoot before the next starts. The eye is led top to bottom.
##   - Numbers never jump: they count up, with a tick per visible step whose
##     pitch rises as the count progresses, then a final punch + small shake
##     when the value lands. Our ScoreCounter does exactly that.
##   - Feedback is layered (motion + sound + particles + shake) and the
##     strongest layer is reserved for the headline: here the winner plaque(s)
##     get the gold border glow, confetti and the "win" sting; everyone else
##     stays quiet so the hierarchy reads at a glance.
##   - The whole thing sits over the dimmed, still-moving table so it reads
##     as an overlay on the game, not a separate screen.
##   - Anyone impatient can skip: a click or Space ends the whole sequence
##     instantly and leaves the final state (no partial animation left over).
##
## Scores and winners come only from `game.result` (PROTOCOL.md): nothing is
## computed client-side.

signal reveal_finished

const Protocol = preload("res://scripts/protocol.gd")
const UI = preload("res://scripts/ui/ui.gd")
const HandView = preload("res://scripts/ui/hand_view.gd")
const TableBackground = preload("res://scripts/ui/table_background.gd")

const PLAQUE_GAP := 0.5          # seconds between plaques
const FLIP_GAP := 0.08           # seconds between card flips in a plaque
const SLIDE_IN := 0.35           # plaque slide duration
const COUNT_TIME := 0.6          # score count duration
const CARD_SIZE_FULL := Vector2(80, 120)
const CARD_SIZE_SMALL := Vector2(60, 90)
const GOLD_GLOW := Color("#FFC53D")

var _bg: Control
var _title: Label
var _reason: Label
var _plaques_box: VBoxContainer
var _buttons: HBoxContainer
var _again_btn: Button
var _menu_btn: Button
var _status: Label
var _skip_hint: Label
var _col: VBoxContainer

var _plaques: Array = []          # [{panel, hand, counter, cards, score, winner, style, done}]
var _revealing := false
var _skipped := false
var _layout_card_size := CARD_SIZE_FULL


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	_bg = TableBackground.create()
	add_child(_bg)
	_bg.set_mood(UI.COLOR_INK, 0.55)   # dark mood: the table is dimmed behind the plaques

	var margin := MarginContainer.new()
	margin.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	for side in ["left", "right"]:
		margin.add_theme_constant_override("margin_" + side, 40)
	margin.add_theme_constant_override("margin_top", 20)
	margin.add_theme_constant_override("margin_bottom", 20)
	margin.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(margin)

	_col = UI.vbox(10)
	var col := _col
	col.alignment = BoxContainer.ALIGNMENT_CENTER
	col.mouse_filter = Control.MOUSE_FILTER_IGNORE
	margin.add_child(col)

	_title = UI.label("", UI.FS_LOGO, UI.COLOR_GOLD)
	_title.theme_type_variation = &"BannerLabel"
	_title.add_theme_font_size_override("font_size", UI.FS_LOGO)
	_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_title.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	_title.resized.connect(func() -> void: _title.pivot_offset = _title.size / 2.0)
	_title.modulate.a = 0.0
	col.add_child(_title)

	_reason = UI.label("", UI.FS_SMALL + 4, UI.COLOR_MUTED)
	_reason.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_reason.modulate.a = 0.0
	col.add_child(_reason)

	_plaques_box = UI.vbox(12)
	_plaques_box.alignment = BoxContainer.ALIGNMENT_CENTER
	_plaques_box.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	_plaques_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	col.add_child(_plaques_box)

	_buttons = UI.hbox(20)
	_buttons.alignment = BoxContainer.ALIGNMENT_CENTER
	_buttons.resized.connect(func() -> void: _buttons.pivot_offset = _buttons.size / 2.0)
	_again_btn = UI.button("Play again", _on_again, UI.FS_BODY, "gold")
	_again_btn.custom_minimum_size = Vector2(320, 0)
	_buttons.add_child(_again_btn)
	_menu_btn = UI.button("Back to menu", func() -> void: GameState.leave_room(), UI.FS_BODY, "ghost")
	_menu_btn.custom_minimum_size = Vector2(320, 0)
	_buttons.add_child(_menu_btn)
	_buttons.modulate.a = 0.0
	col.add_child(_buttons)

	_status = UI.label("", UI.FS_SMALL, UI.COLOR_MUTED)
	_status.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_status.visible = false
	col.add_child(_status)

	_skip_hint = UI.label("Space / click to skip", UI.FS_SMALL, Color(UI.COLOR_MUTED, 0.7))
	_skip_hint.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_RIGHT)
	_skip_hint.offset_left = -360
	_skip_hint.offset_top = -50
	_skip_hint.offset_right = -24
	_skip_hint.offset_bottom = -16
	_skip_hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_skip_hint.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_skip_hint)

	GameState.server_error.connect(_on_server_error)
	resized.connect(_on_resized)
	_build()
	_on_resized()
	_reveal()


# --- build --------------------------------------------------------------------------

func _build() -> void:
	var res := Protocol.result(GameState.game)
	if res.is_empty():
		_title.text = "Game over"
		return
	var me: String = GameState.player_id
	var winners := Protocol.result_winners(res)
	var reason := Protocol.result_reason(res)

	if reason == Protocol.REASON_ABANDONED:
		_title.text = "Game abandoned"
		_title.add_theme_color_override("font_color", UI.COLOR_RED)
	elif winners.has(me):
		_title.text = "You win!" if winners.size() == 1 else "Shared win!"
	elif winners.size() == 1:
		_title.text = "%s wins" % GameState.player_name(str(winners[0]))
	else:
		_title.text = "Game over"

	if reason == Protocol.REASON_QUEENS:
		_reason.text = "%s called QUEENS. Lowest score wins; the caller loses ties." % GameState.player_name(Protocol.result_called_by(res))
	elif reason == Protocol.REASON_DECK_EMPTY:
		_reason.text = "No cards left to draw. Lowest score wins."
	elif reason == Protocol.REASON_ABANDONED:
		_reason.text = "%s left the game. Nobody wins." % GameState.player_name(Protocol.result_left_player(res))
	else:
		_reason.text = reason

	for pr in Protocol.result_players(res):
		if not (pr is Dictionary):
			continue
		var id := Protocol.result_player_id(pr)
		var is_winner := winners.has(id)
		var entry := _make_plaque(GameState.player_name(id), id == me, is_winner, Protocol.result_hand(pr), Protocol.result_score(pr))
		_plaques.append(entry)
		_plaques_box.add_child(entry["panel"])


func _make_plaque(display_name: String, is_me: bool, is_winner: bool, hand: Array, score: int) -> Dictionary:
	var panel := PanelContainer.new()
	var style := UI.panel_style(UI.COLOR_PANEL, UI.COLOR_FELT_LIGHT, 2)
	style.set_content_margin_all(14)
	panel.add_theme_stylebox_override("panel", style)
	panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	panel.modulate.a = 0.0  # hidden until revealed (keeps its layout slot)
	panel.resized.connect(func() -> void: panel.pivot_offset = panel.size / 2.0)

	var row := UI.hbox(22)
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	panel.add_child(row)

	# Left: name chip + "(you)" + score.
	var left := UI.vbox(6)
	left.custom_minimum_size = Vector2(280, 0)
	left.alignment = BoxContainer.ALIGNMENT_CENTER
	left.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(left)
	var name_row := UI.hbox(8)
	name_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	left.add_child(name_row)
	var chip := UI.chip(display_name, UI.COLOR_GOLD if is_winner else UI.COLOR_CYAN, UI.FS_SMALL)
	name_row.add_child(chip)
	if is_me:
		var you := UI.label("(you)", UI.FS_SMALL, UI.COLOR_MUTED)
		you.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		name_row.add_child(you)
	var counter := UI.score_counter(0, UI.FS_HEADING, UI.COLOR_GOLD if is_winner else UI.COLOR_TEXT)
	counter.format = "%d pts"
	counter.modulate.a = 0.0
	left.add_child(counter)

	# Right: the hand, dealt face down first ({id} only; faces come later).
	var hand_view = HandView.new()
	hand_view.card_size = _layout_card_size
	hand_view.spacing = 10.0
	hand_view.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_size_hand(hand_view, hand.size())
	row.add_child(hand_view)
	var backs: Array = []
	for c in hand:
		if c is Dictionary:
			backs.append({"id": c.get("id", "")})
	hand_view.set_cards(backs)
	for card in hand_view.cards():
		card.modulate.a = 0.0
		card.set_interaction(false, false)
		card.set_idle_strength(0.4)
	# set_cards ran before the container sized the view: lay out and snap once it has a size.
	hand_view.ready.connect(func() -> void:
		await get_tree().process_frame
		hand_view.call("_layout")
		for card in hand_view.cards():
			card.snap_home(), CONNECT_ONE_SHOT)

	return {
		"panel": panel, "hand": hand_view, "counter": counter, "cards": hand,
		"score": score, "winner": is_winner, "style": style, "done": false,
	}


func _size_hand(hand_view: Control, n: int) -> void:
	var cs: Vector2 = hand_view.card_size
	var sp: float = hand_view.spacing
	var w: float = cs.x * maxi(n, 4) + sp * maxi(n - 1, 3) + 8.0
	hand_view.custom_minimum_size = Vector2(w, cs.y + (8.0 if cs == CARD_SIZE_SMALL else 16.0))


## Compact mode on small viewports (1280x800 with 3-4 players): smaller cards,
## tighter margins and a smaller title so every plaque and the buttons fit.
func _on_resized() -> void:
	var vp := get_viewport_rect().size
	if vp.y <= 0.0:
		return
	var n := maxi(_plaques.size(), 2)
	# title + reason + buttons + margins + column gaps, then one plaque row each.
	var needed := 110.0 + 36.0 + 70.0 + 40.0 + 10.0 * 4 + n * (CARD_SIZE_FULL.y + 16.0 + 28.0 + 12.0)
	var want := CARD_SIZE_SMALL if needed > vp.y else CARD_SIZE_FULL
	if want == _layout_card_size:
		return
	_layout_card_size = want
	var compact := want == CARD_SIZE_SMALL
	_title.add_theme_font_size_override("font_size", UI.FS_BANNER if compact else UI.FS_LOGO)
	_plaques_box.add_theme_constant_override("separation", 8 if compact else 12)
	_col.add_theme_constant_override("separation", 6 if compact else 10)
	for e in _plaques:
		var style: StyleBoxFlat = e["style"]
		style.set_content_margin_all(8 if compact else 14)
		var hv: Control = e["hand"]
		hv.card_size = want
		_size_hand(hv, e["cards"].size())
		for card in hv.cards():
			card.setup(want)
		hv.call("_layout")
		for card in hv.cards():
			card.snap_home()


# --- reveal ---------------------------------------------------------------------------

func _reveal() -> void:
	_revealing = true
	_skipped = false
	# Let containers lay out once so slide offsets are relative to final slots.
	await get_tree().process_frame
	if _skipped or not is_inside_tree():
		return
	# Title slams in (TRANS_BACK from 2.2x), then the reason fades.
	_title.pivot_offset = _title.size / 2.0
	_title.scale = Vector2.ONE * 2.2
	var tt := create_tween().set_parallel(true)
	tt.tween_property(_title, "scale", Vector2.ONE, 0.45).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	tt.tween_property(_title, "modulate:a", 1.0, 0.15)
	tt.chain().tween_callback(func() -> void:
		Effects.screen_shake(_plaques_box, 6.0, 0.3)
		AudioManager.play("card_drop"))
	tt.chain().tween_property(_reason, "modulate:a", 1.0, 0.3)
	await tt.finished
	if _skipped:
		return

	for i in _plaques.size():
		await _reveal_plaque(_plaques[i])
		if _skipped:
			return
		if i < _plaques.size() - 1:
			await get_tree().create_timer(PLAQUE_GAP).timeout
			if _skipped:
				return
	_revealing = false
	_show_buttons()
	reveal_finished.emit()


func _reveal_plaque(e: Dictionary) -> void:
	var panel: PanelContainer = e["panel"]
	var hv = e["hand"]
	var counter = e["counter"]
	# Slide in from the left with overshoot (position is container-managed, so
	# we animate the pivot-less `position` back to the slot; the container will
	# only re-sort if something resizes).
	panel.pivot_offset = panel.size / 2.0
	var home := panel.position
	panel.position = home + Vector2(-240.0, 0.0)
	panel.modulate.a = 1.0
	AudioManager.play("card_slide")
	var tw := create_tween()
	tw.tween_property(panel, "position", home, SLIDE_IN).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	# Deal the backs during the slide, one per 0.05 s.
	var cards: Array = hv.cards()
	for i in cards.size():
		var c = cards[i]
		tw.parallel().tween_callback(func() -> void:
			c.modulate.a = 1.0
			c.play_land()).set_delay(0.1 + 0.05 * i)
	await tw.finished
	if _skipped:
		return
	# Flip the cards one by one: set_card with the full face flips automatically.
	var faces: Array = e["cards"]
	for i in cards.size():
		if _skipped:
			return
		var face: Dictionary = faces[i] if faces[i] is Dictionary else {}
		cards[i].set_card(face)
		AudioManager.play("card_flip", 0.03, 0.95 + 0.05 * i)
		await get_tree().create_timer(FLIP_GAP).timeout
	if _skipped:
		return
	# Count the score up (ticks accelerate under the cubic ease); ScoreCounter adds the final punch.
	counter.modulate.a = 1.0
	counter.count_to(e["score"], COUNT_TIME)
	await counter.finished
	if _skipped:
		return
	_finish_plaque(e, true)


## Final state of a plaque (also used by skip): glow for winners, score shown.
func _finish_plaque(e: Dictionary, animate: bool) -> void:
	if e["done"]:
		return
	e["done"] = true
	var panel: PanelContainer = e["panel"]
	if e["winner"]:
		var style: StyleBoxFlat = e["style"]
		style.border_color = GOLD_GLOW
		style.set_border_width_all(4)
		style.shadow_color = Color(GOLD_GLOW, 0.45)
		style.shadow_size = 14
		style.shadow_offset = Vector2(0, 0)
		for card in e["hand"].cards():
			card.set_glow(Color(GOLD_GLOW, 0.9))
		_pulse_border(e)
		if animate:
			Effects.punch_scale(panel, 1.05, 0.3)
			Effects.confetti(panel.get_global_rect().get_center(), 70)
			AudioManager.play("win")
			_bg.pulse(UI.COLOR_GOLD)


## Slow gold breathing on the winner border (the tween dies with the panel).
func _pulse_border(e: Dictionary) -> void:
	var style: StyleBoxFlat = e["style"]
	var panel: Control = e["panel"]
	var set_a := func(a: float) -> void: style.shadow_color = Color(GOLD_GLOW, a)
	var tw := panel.create_tween().set_loops()
	tw.tween_method(set_a, 0.45, 0.15, 1.2).set_trans(Tween.TRANS_SINE)
	tw.tween_method(set_a, 0.15, 0.45, 1.2).set_trans(Tween.TRANS_SINE)


func _show_buttons() -> void:
	_skip_hint.visible = false
	_buttons.pivot_offset = _buttons.size / 2.0
	_buttons.scale = Vector2.ONE * 0.8
	var tw := create_tween().set_parallel(true)
	tw.tween_property(_buttons, "modulate:a", 1.0, 0.2)
	tw.tween_property(_buttons, "scale", Vector2.ONE, 0.3).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)


## Jump to the final state: everything visible, no pending animation.
func skip() -> void:
	if not _revealing or _skipped:
		return
	_skipped = true
	_revealing = false
	_title.scale = Vector2.ONE
	_title.modulate.a = 1.0
	_reason.modulate.a = 1.0
	for e in _plaques:
		var panel: PanelContainer = e["panel"]
		panel.modulate.a = 1.0
		panel.scale = Vector2.ONE
		var hv = e["hand"]
		var faces: Array = e["cards"]
		var cards: Array = hv.cards()
		for i in cards.size():
			cards[i].modulate.a = 1.0
			if faces[i] is Dictionary:
				cards[i].set_card(faces[i])
		var counter = e["counter"]
		counter.modulate.a = 1.0
		counter.set_immediate(e["score"])
		_finish_plaque(e, false)
	_plaques_box.queue_sort()   # snaps any mid-slide plaque back to its slot
	_show_buttons()
	reveal_finished.emit()


func _unhandled_input(event: InputEvent) -> void:
	if not _revealing:
		return
	if event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_SPACE:
		skip()
		get_viewport().set_input_as_handled()


func _gui_input(event: InputEvent) -> void:
	if _revealing and event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		skip()
		accept_event()


# --- server --------------------------------------------------------------------------

func _on_server_error(_code: String, text: String, _request_type: String) -> void:
	_status.text = text
	_status.visible = not text.is_empty()
	_again_btn.disabled = false
	_again_btn.text = "Play again"


func _on_again() -> void:
	# Rematch = everyone marks ready again (PROTOCOL.md "Rematch").
	Network.send(Protocol.set_ready(true))
	_again_btn.disabled = true
	_again_btn.text = "Waiting for others…"
	GameState.acknowledge_result()
