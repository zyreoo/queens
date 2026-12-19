extends Control
## Game over: scores and hands exactly as the server computed them, revealed
## as the brief's "scoring sequence" (docs/BALATRO-BRIEF.md §3, ART-DIRECTION §0/§7).
##
## Staging notes (from studying Balatro's round-end "Cash Out" and game-over
## screens; design write-up: https://blakecrosley.com/guides/design/balatro):
##   - Nothing is shown at once. The title's letters pop in one by one, then
##     every row appears on its own beat, each one springing in with
##     overshoot before the next starts. The eye is led top to bottom.
##   - Per item: juice + a floating "+N" in the semantic colour + a flick
##     sound whose pitch rises one semitone per step; the value box then
##     rolls up (ticks, final punch). Numbers never jump.
##   - Escalation by magnitude: the winner's reveal gets the biggest shake,
##     the most particles, a flame behind the number and the "win" sting;
##     everyone else stays quieter so the hierarchy reads at a glance.
##   - The whole thing sits over a hot, moving gold → orange → magenta burst
##     with confetti always falling; the screen itself slides in from below.
##   - Anyone impatient can skip: a click or Space ends the whole sequence
##     instantly and leaves the final state (no partial animation left over).
##   - Every delay is divided by the game-speed setting (Effects.game_speed
##     when Effects exposes it; 1x otherwise).
##
## Scores and winners come only from `game.result` (PROTOCOL.md): nothing is
## computed client-side. The "+N" per card is the printed value of that
## card's rank (Q=0, J/K=10, A=1); the score box counts to the server's score.

signal reveal_finished

const Protocol = preload("res://scripts/protocol.gd")
const UI = preload("res://scripts/ui/ui.gd")
const HandView = preload("res://scripts/ui/hand_view.gd")
const TableBackground = preload("res://scripts/ui/table_background.gd")
const FLAME_SHADER := preload("res://shaders/flame.gdshader")

const PLAQUE_GAP := 0.45         # seconds between plaques
const FLIP_GAP := 0.16           # seconds between card flips (flip + "+N" + flick)
const SLIDE_IN := 0.4            # plaque spring-in duration
const COUNT_TIME := 0.6          # score count duration
const LETTER_GAP := 0.045
const CARD_SIZE_FULL := Vector2(80, 120)
const CARD_SIZE_SMALL := Vector2(60, 90)
const SEMITONE := 1.0594631

# Brief §1.3 semantic colours.
const C_BASE := Color("#009DFF")     # plain card value
const C_MULT := Color("#FE5F55")     # J / K (10)
const C_RARE := Color("#8867A5")     # Q (0)
const C_GOLD := Color("#F3B958")
const C_ORANGE := Color("#FF8A1F")
const C_MAGENTA := Color("#E05BFF")
const MOODS := [C_GOLD, C_ORANGE, C_MAGENTA]

var _bg: Control
var _slide: Control                 # everything that slides in from below
var _col: VBoxContainer
var _title_box: HBoxContainer
var _letters: Array = []            # per-letter Labels
var _reason: Label
var _plaques_box: VBoxContainer
var _buttons: HBoxContainer
var _again_btn: Button
var _menu_btn: Button
var _status: Label
var _skip_hint: Label

var _plaques: Array = []            # [{panel, hand, counter, flame, cards, score, winner, style, done, phase}]
var _revealing := false
var _skipped := false
var _layout_card_size := CARD_SIZE_FULL
var _time := 0.0
var _mood_i := 0
var _title_abandoned := false


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	_bg = TableBackground.create()
	add_child(_bg)
	_bg.set_mood(C_GOLD, 1.0)
	_bg.set("speed_scale", 1.6)
	_bg.set_shader_param("vignette_strength", 0.35)
	# Result burst palette (ART-DIRECTION §0): warm orange / magenta swirl under the moods.
	_bg.set_shader_param("col_b", Color("#6A2E10"))
	_bg.set_shader_param("col_c", Color("#4E1452"))
	_bg.set_shader_param("weight_b", 1.0)
	_bg.set_shader_param("weight_c", 0.9)

	_slide = Control.new()
	_slide.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_slide.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_slide)

	var margin := MarginContainer.new()
	margin.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	for side in ["left", "right"]:
		margin.add_theme_constant_override("margin_" + side, 40)
	margin.add_theme_constant_override("margin_top", 20)
	margin.add_theme_constant_override("margin_bottom", 20)
	margin.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_slide.add_child(margin)

	_col = UI.vbox(10)
	_col.alignment = BoxContainer.ALIGNMENT_CENTER
	_col.mouse_filter = Control.MOUSE_FILTER_IGNORE
	margin.add_child(_col)

	_title_box = UI.hbox(0)
	_title_box.alignment = BoxContainer.ALIGNMENT_CENTER
	_title_box.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	_title_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_col.add_child(_title_box)

	_reason = UI.label("", UI.FS_SMALL + 4, UI.COLOR_TEXT)
	_reason.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_reason.modulate.a = 0.0
	_col.add_child(_reason)

	_plaques_box = UI.vbox(12)
	_plaques_box.alignment = BoxContainer.ALIGNMENT_CENTER
	_plaques_box.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	_plaques_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_col.add_child(_plaques_box)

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
	_col.add_child(_buttons)

	_status = UI.label("", UI.FS_SMALL, UI.COLOR_MUTED)
	_status.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_status.visible = false
	_col.add_child(_status)

	_skip_hint = UI.label("Space / click to skip", UI.FS_SMALL, Color(UI.COLOR_TEXT, 0.6))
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
	_start_ambience()
	_reveal()


## Delay scaled by the game-speed setting (1x when Effects has none yet).
func _d(seconds: float) -> float:
	var v: Variant = Effects.get("game_speed")
	var speed := 1.0
	if v is float or v is int:
		speed = maxf(0.25, float(v))
	return seconds / speed


# --- build --------------------------------------------------------------------------

func _build() -> void:
	var res := Protocol.result(GameState.game)
	var title := "Game over"
	if res.is_empty():
		_set_title(title)
		return
	var me: String = GameState.player_id
	var winners := Protocol.result_winners(res)
	var reason := Protocol.result_reason(res)

	if reason == Protocol.REASON_ABANDONED:
		title = "Game abandoned"
		_title_abandoned = true
	elif winners.has(me):
		title = "You win!" if winners.size() == 1 else "Shared win!"
	elif winners.size() == 1:
		title = "%s wins" % GameState.player_name(str(winners[0]))
	_set_title(title)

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


## One Label per letter so each can pop in and bob on its own phase (brief §1.2).
func _set_title(text: String) -> void:
	for l in _letters:
		l.queue_free()
	_letters.clear()
	for ch in text:
		var l := UI.label(ch, UI.FS_LOGO, C_GOLD)
		l.theme_type_variation = &"BannerLabel"
		l.add_theme_font_size_override("font_size", UI.FS_LOGO)
		l.mouse_filter = Control.MOUSE_FILTER_IGNORE
		l.scale = Vector2.ZERO
		l.resized.connect(func() -> void: l.pivot_offset = l.size / 2.0)
		_title_box.add_child(l)
		_letters.append(l)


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

	# Left: name chip + "(you)" + score box (with a flame behind it for winners).
	var left := UI.vbox(6)
	left.custom_minimum_size = Vector2(280, 0)
	left.alignment = BoxContainer.ALIGNMENT_CENTER
	left.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(left)
	var name_row := UI.hbox(8)
	name_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	left.add_child(name_row)
	var chip := UI.chip(display_name, C_GOLD if is_winner else UI.COLOR_CYAN, UI.FS_SMALL)
	name_row.add_child(chip)
	if is_me:
		var you := UI.label("(you)", UI.FS_SMALL, UI.COLOR_TEXT)
		you.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		name_row.add_child(you)
	var score_box := Control.new()
	score_box.custom_minimum_size = Vector2(200, 54)
	score_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	left.add_child(score_box)
	var flame := ColorRect.new()
	flame.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	flame.offset_top = -26
	flame.offset_left = -6
	flame.offset_right = -30
	flame.offset_bottom = 0
	flame.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var fm := ShaderMaterial.new()
	fm.shader = FLAME_SHADER
	fm.set_shader_parameter("intensity", 0.0)
	flame.material = fm
	flame.visible = false
	score_box.add_child(flame)
	var counter := UI.score_counter(0, UI.FS_HEADING, C_GOLD if is_winner else UI.COLOR_TEXT)
	counter.format = "%d pts"
	counter.set_anchors_and_offsets_preset(Control.PRESET_LEFT_WIDE)
	counter.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	counter.modulate.a = 0.0
	score_box.add_child(counter)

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
	# set_cards ran before the container sized the view: lay out and snap once it has a size.
	hand_view.ready.connect(func() -> void:
		await get_tree().process_frame
		hand_view.call("_layout")
		for card in hand_view.cards():
			card.snap_home(), CONNECT_ONE_SHOT)

	return {
		"panel": panel, "hand": hand_view, "counter": counter, "flame": flame, "cards": hand,
		"score": score, "winner": is_winner, "style": style, "done": false, "phase": randf() * TAU,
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
	var needed := 110.0 + 36.0 + 70.0 + 40.0 + 10.0 * 4 + n * (CARD_SIZE_FULL.y + 16.0 + 28.0 + 12.0)
	var want := CARD_SIZE_SMALL if needed > vp.y else CARD_SIZE_FULL
	if want == _layout_card_size:
		return
	_layout_card_size = want
	var compact := want == CARD_SIZE_SMALL
	for l in _letters:
		l.add_theme_font_size_override("font_size", UI.FS_BANNER if compact else UI.FS_LOGO)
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


# --- ambience: nothing is static for 3 s ------------------------------------------------

func _start_ambience() -> void:
	# Background mood cycles gold → orange → magenta every 2 s.
	var mood_timer := Timer.new()
	mood_timer.wait_time = 2.0
	mood_timer.autostart = true
	mood_timer.timeout.connect(func() -> void:
		_mood_i = (_mood_i + 1) % MOODS.size()
		_bg.set_mood(MOODS[_mood_i], 1.0))
	add_child(mood_timer)
	# Confetti always falling from above the top edge.
	var confetti_timer := Timer.new()
	confetti_timer.wait_time = 0.7
	confetti_timer.autostart = true
	confetti_timer.timeout.connect(func() -> void:
		var vp := get_viewport_rect().size
		Effects.confetti(Vector2(randf_range(0.1, 0.9) * vp.x, -160.0), 10))
	add_child(confetti_timer)


func _process(delta: float) -> void:
	_time += delta
	# Per-letter bob with a phase offset (brief §1.2) + slow flat colour cycle.
	var c := UI.COLOR_RED
	if not _title_abandoned:
		var k := fmod(_time * 0.25, 3.0)
		var i := int(k)
		c = MOODS[i].lerp(MOODS[(i + 1) % 3], k - i)
	for i in _letters.size():
		var l: Label = _letters[i]
		l.position.y = sin(_time * 3.0 + i * 0.6) * 2.0
		l.add_theme_color_override("font_color", c)
	# Revealed plaques breathe.
	for e in _plaques:
		if e["done"]:
			var p: Control = e["panel"]
			p.scale = Vector2.ONE * (1.0 + 0.006 * sin(_time * 1.3 + e["phase"]))


# --- reveal ---------------------------------------------------------------------------

func _reveal() -> void:
	_revealing = true
	_skipped = false
	await get_tree().process_frame
	if _skipped or not is_inside_tree():
		return
	# The whole screen slides in from below on a spring (brief §7).
	var h := get_viewport_rect().size.y
	_slide.position.y = h
	var st := create_tween()
	st.tween_property(_slide, "position:y", 0.0, _d(0.5)).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	AudioManager.play("card_slide")
	await st.finished
	if _skipped:
		return
	# Letters pop in one by one: 0 → 1.2 → 1, with a rising flick.
	for i in _letters.size():
		var l: Label = _letters[i]
		l.pivot_offset = l.size / 2.0
		var lt := l.create_tween()
		lt.tween_property(l, "scale", Vector2.ONE * 1.2, _d(0.12)).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
		lt.tween_property(l, "scale", Vector2.ONE, _d(0.08))
		if l.text != " ":
			AudioManager.play("card_flip", 0.02, 0.8 * pow(SEMITONE, i))
		await get_tree().create_timer(_d(LETTER_GAP)).timeout
		if _skipped:
			return
	Effects.screen_shake(_slide, 6.0, 0.3)
	AudioManager.play("card_drop")
	var rt := create_tween()
	rt.tween_property(_reason, "modulate:a", 1.0, _d(0.25))
	await get_tree().create_timer(_d(0.3)).timeout
	if _skipped:
		return

	for i in _plaques.size():
		await _reveal_plaque(_plaques[i])
		if _skipped:
			return
		if i < _plaques.size() - 1:
			await get_tree().create_timer(_d(PLAQUE_GAP)).timeout
			if _skipped:
				return
	_revealing = false
	_show_buttons()
	reveal_finished.emit()


func _reveal_plaque(e: Dictionary) -> void:
	var panel: PanelContainer = e["panel"]
	var hv = e["hand"]
	var counter = e["counter"]
	# Spring in from the left with overshoot; deal the backs during the slide.
	panel.pivot_offset = panel.size / 2.0
	var home := panel.position
	panel.position = home + Vector2(-260.0, 0.0)
	panel.modulate.a = 1.0
	AudioManager.play("card_slide")
	var tw := create_tween()
	tw.tween_property(panel, "position", home, _d(SLIDE_IN)).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	var cards: Array = hv.cards()
	for i in cards.size():
		var c = cards[i]
		tw.parallel().tween_callback(func() -> void:
			c.modulate.a = 1.0
			c.play_land()
			AudioManager.play("card_pick", 0.08)).set_delay(_d(0.1 + 0.05 * i))
	await tw.finished
	if _skipped:
		return
	# Scoring sequence per card: flip → juice → "+N" in the semantic colour →
	# flick with the pitch one semitone higher each step.
	var faces: Array = e["cards"]
	for i in cards.size():
		if _skipped:
			return
		var face: Dictionary = faces[i] if faces[i] is Dictionary else {}
		var card = cards[i]
		card.set_card(face)
		AudioManager.play("card_flip", 0.03, 0.9 * pow(SEMITONE, i))
		await get_tree().create_timer(_d(0.1)).timeout
		if _skipped:
			return
		card.play_land()
		var rank := int(face.get("rank", 0))
		var value := _card_value(rank)
		var centre: Vector2 = card.get_global_rect().get_center()
		Effects.float_text(centre + Vector2(0, -10), "+%d" % value, _value_color(rank), 40)
		Effects.burst(centre, _value_color(rank), 8)
		await get_tree().create_timer(_d(FLIP_GAP - 0.1)).timeout
	if _skipped:
		return
	# The score box rolls up to the server's score (ticks accelerate under the ease).
	counter.modulate.a = 1.0
	counter.count_to(e["score"], _d(COUNT_TIME))
	await counter.finished
	if _skipped:
		return
	_finish_plaque(e, true)


## Printed value of a rank for the "+N" float (Q=0, J/K=10, A=1). Display only.
func _card_value(rank: int) -> int:
	if rank == 12:
		return 0
	if rank >= 11:
		return 10
	return rank


func _value_color(rank: int) -> Color:
	if rank == 12:
		return C_RARE
	if rank >= 11:
		return C_MULT
	return C_BASE


## Final state of a plaque (also used by skip): glow and flame for winners.
## Escalation by magnitude: the winner gets the big shake, flame, confetti and sting.
func _finish_plaque(e: Dictionary, animate: bool) -> void:
	if e["done"]:
		return
	e["done"] = true
	var panel: PanelContainer = e["panel"]
	if e["winner"]:
		var style: StyleBoxFlat = e["style"]
		style.border_color = C_GOLD
		style.set_border_width_all(4)
		style.shadow_color = Color(C_GOLD, 0.45)
		style.shadow_size = 14
		style.shadow_offset = Vector2(0, 0)
		for card in e["hand"].cards():
			card.set_glow(Color(C_GOLD, 0.9))
		var flame: ColorRect = e["flame"]
		flame.visible = true
		var fm: ShaderMaterial = flame.material
		if animate:
			var ft := flame.create_tween()
			ft.tween_method(func(v: float) -> void: fm.set_shader_parameter("intensity", v), 0.0, 1.0, _d(0.5))
			Effects.punch_scale(panel, 1.08, 0.35)
			Effects.screen_shake(_slide, 10.0, 0.4)
			Effects.confetti(panel.get_global_rect().get_center(), 120)
			Effects.burst(e["counter"].get_global_rect().get_center(), C_GOLD, 30)
			AudioManager.play("win")
			_bg.pulse(C_ORANGE)
		else:
			fm.set_shader_parameter("intensity", 1.0)
		_pulse_border(e)
	elif animate:
		Effects.shake(panel, 3.0, 0.2)
		AudioManager.play("card_drop", 0.05)


## Slow gold breathing on the winner border (the tween dies with the panel).
func _pulse_border(e: Dictionary) -> void:
	var style: StyleBoxFlat = e["style"]
	var panel: Control = e["panel"]
	var set_a := func(a: float) -> void: style.shadow_color = Color(C_GOLD, a)
	var tw := panel.create_tween().set_loops()
	tw.tween_method(set_a, 0.45, 0.15, 1.2).set_trans(Tween.TRANS_SINE)
	tw.tween_method(set_a, 0.15, 0.45, 1.2).set_trans(Tween.TRANS_SINE)


func _show_buttons() -> void:
	_skip_hint.visible = false
	_buttons.pivot_offset = _buttons.size / 2.0
	_buttons.scale = Vector2.ONE * 0.8
	var tw := create_tween().set_parallel(true)
	tw.tween_property(_buttons, "modulate:a", 1.0, _d(0.2))
	tw.tween_property(_buttons, "scale", Vector2.ONE, _d(0.3)).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)


## Jump to the final state: everything visible, no pending animation.
func skip() -> void:
	if not _revealing or _skipped:
		return
	_skipped = true
	_revealing = false
	_slide.position = Vector2.ZERO
	for l in _letters:
		l.scale = Vector2.ONE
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
