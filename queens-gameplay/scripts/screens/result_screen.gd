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
##   - The whole reveal is one Effects.queue() (event_queue.gd): every beat is
##     an event with a delay, delays are divided by the game-speed setting, and
##     Skip is queue.skip_all(): each event runs its instant path, in order.
##
## Scores and winners come only from `game.result` (PROTOCOL.md): nothing is
## computed client-side. The "+N" per card is the printed value of that
## card's points; the score box counts to the server's score.

signal reveal_finished

const Protocol = preload("res://scripts/protocol.gd")
const Device = preload("res://scripts/device.gd")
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
# Pixel Classic semantic colours (scripts/ui/ui.gd), kept distinct per value kind.
const C_BASE := UI.COLOR_INFO        # plain card value: light court blue
const C_MULT := UI.COLOR_RED_LIGHT   # J / K (10)
const C_RARE := UI.COLOR_CREAM       # Q (0)
const C_GOLD := UI.COLOR_GOLD
const C_ORANGE := UI.COLOR_RED_LIGHT     # escalation pulse

var _bg: Control
var _slide: Control                 # everything that slides in from below
var _col: VBoxContainer
var _title_box: HBoxContainer
var _letters: Array = []            # per-letter Labels
var _reason: Label
var _plaques_box: Container
var _buttons: HBoxContainer
var _again_btn: Button
var _menu_btn: Button
var _status: Label
var _skip_hint: Label

var _plaques: Array = []            # [{panel, hand, counter, flame, cards, score, winner, style, done, phase}]
var _revealing := false
var _skipped := false
var _q = null                     # the reveal EventQueue (Effects.queue())
var _best_score := 0               # lowest score in the result (lowest wins)
var _worst_score := 0
var _layout_card_size := CARD_SIZE_FULL
var _time := 0.0
var _title_abandoned := false


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	_bg = TableBackground.create()
	add_child(_bg)
	_bg.apply_preset("result", 0.0)   # crimson marble with gold veins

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
	var match_text: String = GameState.match_text()
	if not match_text.is_empty():
		var line := UI.label(match_text, UI.FS_SMALL + 4, UI.COLOR_GOLD_LIGHT)
		line.name = "MatchTotals"
		line.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		line.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		_col.add_child(line)

	if _two_columns():
		var grid := GridContainer.new()
		grid.columns = 2
		grid.add_theme_constant_override("h_separation", 12)
		grid.add_theme_constant_override("v_separation", 10)
		_plaques_box = grid
	else:
		var rows := UI.vbox(12)
		rows.alignment = BoxContainer.ALIGNMENT_CENTER
		_plaques_box = rows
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

	_skip_hint = UI.label(Device.hint("Space / click to skip", "Tap to skip"), UI.FS_SMALL, Color(UI.COLOR_TEXT, 0.6))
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


## Three or four hands do not fit under each other on a phone.
func _two_columns() -> bool:
	return Device.is_phone() and Protocol.result_players(Protocol.result(GameState.game)).size() > 2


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

	if reason == Protocol.REASON_ABANDONED and winners.is_empty():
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
		_reason.text = "%s left the game.%s" % [GameState.player_name(Protocol.result_left_player(res)),
			" Nobody wins." if winners.is_empty() else ""]
	elif reason == Protocol.REASON_TURN_LIMIT:
		_reason.text = "The game reached its turn limit. Lowest score wins."
	else:
		_reason.text = reason

	var first := true
	for pr in Protocol.result_players(res):
		if not (pr is Dictionary):
			continue
		var sc := Protocol.result_score(pr)
		_best_score = sc if first else mini(_best_score, sc)
		_worst_score = sc if first else maxi(_worst_score, sc)
		first = false
		var id := Protocol.result_player_id(pr)
		var is_winner := winners.has(id)
		var shown_name: String = GameState.player_name(id)
		if Protocol.result_forfeited(res).has(id):
			shown_name += " (left)"
		var adjustment := Protocol.result_adjustment(pr)
		if adjustment != 0:
			_reason.text += "  %s: %+d for the call." % [GameState.player_name(id), adjustment]
		var entry := _make_plaque(shown_name, id == me, is_winner, Protocol.result_hand(pr), Protocol.result_score(pr))
		_plaques.append(entry)
		_plaques_box.add_child(entry["panel"])


## One Label per letter so each can pop in and bob on its own phase (brief §1.2).
func _set_title(text: String) -> void:
	for l in _letters:
		l.queue_free()
	_letters.clear()
	for ch in text:
		# Cream letters, thick ink outline (BannerLabel), hard gold extrusion
		# below (red for "Game abandoned"): readable on the crimson/gold paint.
		var l := UI.label(ch, UI.FS_LOGO, UI.COLOR_CREAM)
		l.theme_type_variation = &"BannerLabel"
		l.add_theme_font_size_override("font_size", UI.FS_LOGO)
		l.add_theme_color_override("font_shadow_color", UI.COLOR_RED_LIGHT if _title_abandoned else C_GOLD)
		l.add_theme_constant_override("shadow_offset_x", 0)
		l.add_theme_constant_override("shadow_offset_y", 8)
		l.add_theme_constant_override("shadow_outline_size", 20)
		l.mouse_filter = Control.MOUSE_FILTER_IGNORE
		l.scale = Vector2.ZERO
		l.resized.connect(func() -> void: l.pivot_offset = l.size / 2.0)
		_title_box.add_child(l)
		_letters.append(l)


func _make_plaque(display_name: String, is_me: bool, is_winner: bool, hand: Array, score: int) -> Dictionary:
	var panel := PanelContainer.new()
	var style := UI.panel_style()   # felt/gold plaque, frame lit for the winner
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
	left.custom_minimum_size = Vector2(240 if _two_columns() else 280, 0)
	left.alignment = BoxContainer.ALIGNMENT_CENTER
	left.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(left)
	var name_row := UI.hbox(8)
	name_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	left.add_child(name_row)
	if Device.is_phone() and display_name.length() > 14:
		display_name = display_name.left(13) + "…"
	var chip := UI.chip(display_name, C_GOLD if is_winner else UI.COLOR_BLUE, UI.FS_SMALL)
	name_row.add_child(chip)
	if is_me:
		var you := UI.label("(you)", UI.FS_SMALL, UI.COLOR_TEXT)
		you.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		name_row.add_child(you)
	var score_box := Control.new()
	score_box.custom_minimum_size = Vector2(200, 54)
	score_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	score_box.clip_contents = true   # the flame never leaves the score box
	left.add_child(score_box)
	# The flame is added before the counter, so it draws behind the label; its
	# width is set to the digits only in _fit_flame() once the score is known.
	var flame := ColorRect.new()
	flame.set_anchors_and_offsets_preset(Control.PRESET_LEFT_WIDE)
	flame.offset_top = 0
	flame.offset_left = -10
	flame.offset_right = 60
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
	hand_view.empty_text = "no cards left"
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
	var slots := 4 if _two_columns() else maxi(n, 4)  # more cards overlap
	var w: float = cs.x * slots + sp * (slots - 1) + 8.0
	if not _two_columns():  # next to the 280 px of the score, inside the margins
		w = minf(w, get_viewport_rect().size.x - 80.0 - 280.0 - 22.0 - 40.0)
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
	# Per-letter bob with a phase offset (brief §1.2); a light gold glint runs
	# along the cream letters every few seconds (the title stays cream).
	var glint := fmod(_time * 0.6, 4.0) * float(maxi(_letters.size(), 1)) / 2.0 - 2.0
	for i in _letters.size():
		var l: Label = _letters[i]
		l.position.y = sin(_time * 3.0 + i * 0.6) * 2.0 * Effects.motion_scale
		var k := clampf(1.0 - absf(float(i) - glint) / 1.5, 0.0, 1.0) * 0.6 * Effects.motion_scale
		l.add_theme_color_override("font_color", UI.COLOR_CREAM.lerp(UI.COLOR_GOLD_LIGHT, k))
	# Revealed plaques breathe.
	for e in _plaques:
		if e["done"]:
			var p: Control = e["panel"]
			p.scale = Vector2.ONE * (1.0 + 0.006 * Effects.motion_scale * sin(_time * 1.3 + e["phase"]))


# --- reveal: one event queue -----------------------------------------------------------

## Builds the whole scoring sequence as events on an Effects.queue(). Every
## callable animates normally, or (after skip) jumps to its final state, so
## `skip_all()` leaves exactly the end state with nothing half-way.
func _reveal() -> void:
	_revealing = true
	_skipped = false
	await get_tree().process_frame
	if _skipped or not is_inside_tree():
		return
	var q := Effects.queue()
	_q = q
	q.finished.connect(_on_reveal_done, CONNECT_ONE_SHOT)

	# The whole screen slides in from below on a spring (brief §7).
	q.then(func() -> void:
		if _skipped:
			return
		Effects.slide_in_from_below(_slide, get_viewport_rect().size.y)
		AudioManager.play("card_slide"))
	q.add_wait(0.45)

	# Letters pop in one by one: 0 → 1.2 → 1, each a semitone higher.
	for i in _letters.size():
		q.add(LETTER_GAP, _pop_letter.bind(i))
	q.then(func() -> void:
		if _skipped:
			return
		Effects.screen_shake(self, 6.0, 0.3)
		AudioManager.play("card_drop")
		create_tween().tween_property(_reason, "modulate:a", 1.0, Effects.scaled(0.25)))
	q.add_wait(0.3)

	for p in _plaques.size():
		var e: Dictionary = _plaques[p]
		# Spring in from the left; the backs land during the slide.
		q.then(_enter_plaque.bind(e))
		q.add_wait(SLIDE_IN)
		# Scoring sequence per card: flip + flick (pitch rising) → "+N" + juice.
		var n: int = e["hand"].cards().size()
		for i in n:
			q.add(0.0 if i == 0 else FLIP_GAP - 0.1, _flip_card.bind(e, i))
			q.add(0.1, _score_card.bind(e, i))
		# The score box rolls up to the server's score, then the plaque settles.
		q.add(FLIP_GAP - 0.1, _count_score.bind(e))
		q.add_wait(COUNT_TIME + 0.1)
		q.then(func() -> void: _finish_plaque(e, not _skipped))
		if p < _plaques.size() - 1:
			q.add_wait(PLAQUE_GAP)


func _on_reveal_done() -> void:
	_revealing = false
	_q = null
	_show_buttons()
	reveal_finished.emit()


func _pop_letter(i: int) -> void:
	var l: Label = _letters[i]
	if _skipped:
		l.scale = Vector2.ONE
		return
	l.pivot_offset = l.size / 2.0
	var lt := l.create_tween()
	lt.tween_property(l, "scale", Vector2.ONE * 1.2, Effects.scaled(0.12)).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	lt.tween_property(l, "scale", Vector2.ONE, Effects.scaled(0.08))
	if l.text != " ":
		Effects.play_chain("card_flip", i)


func _enter_plaque(e: Dictionary) -> void:
	var panel: PanelContainer = e["panel"]
	var hv = e["hand"]
	panel.modulate.a = 1.0
	var cards: Array = hv.cards()
	if _skipped:
		for c in cards:
			c.modulate.a = 1.0
		return
	panel.pivot_offset = panel.size / 2.0
	var home := panel.position
	panel.position = home + Vector2(-260.0, 0.0)
	AudioManager.play("card_slide")
	var tw := panel.create_tween()
	e["tween"] = tw
	tw.tween_property(panel, "position", home, Effects.scaled(SLIDE_IN)).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	for i in cards.size():
		var c = cards[i]
		tw.parallel().tween_callback(func() -> void:
			c.modulate.a = 1.0
			c.play_land()
			AudioManager.play("card_pick", 0.08)).set_delay(Effects.scaled(0.1 + 0.05 * i))
	tw.parallel().tween_callback(func() -> void: Effects.juice_up(panel, 0.12, 0.02, 0.3)).set_delay(Effects.scaled(SLIDE_IN * 0.6))


func _flip_card(e: Dictionary, i: int) -> void:
	var cards: Array = e["hand"].cards()
	var faces: Array = e["cards"]
	var face: Dictionary = faces[i] if faces[i] is Dictionary else {}
	cards[i].set_card(face)   # the card flips itself when its face changes
	if not _skipped:
		Effects.play_chain("card_flip", i)


func _score_card(e: Dictionary, i: int) -> void:
	if _skipped:
		return
	var card = e["hand"].cards()[i]
	var faces: Array = e["cards"]
	var face: Dictionary = faces[i] if faces[i] is Dictionary else {}
	var value := Protocol.card_points(face)
	var centre: Vector2 = card.get_global_rect().get_center()
	Effects.juice_up(card, 0.3, 0.1, 0.4)
	if value >= 0:  # an old server does not say
		Effects.float_text(centre + Vector2(0, -10), "+%d" % value, _value_color(value), 40)
		Effects.burst(centre, _value_color(value), 8)


func _count_score(e: Dictionary) -> void:
	var counter = e["counter"]
	counter.modulate.a = 1.0
	if _skipped:
		counter.set_immediate(e["score"])
		return
	Effects.juice_up(counter, 0.3, 0.05, 0.4)
	counter.count_to(e["score"], Effects.scaled(COUNT_TIME))
	counter.finished.connect(func(_v: int) -> void: Effects.juice_up(counter, 0.4, 0.06, 0.4), CONNECT_ONE_SHOT)


func _value_color(points: int) -> Color:
	if points == 0:
		return C_RARE
	if points >= 10:
		return C_MULT
	return C_BASE


## Final state of a plaque (also used by skip): glow and flame for winners.
## Escalation by magnitude (brief §3, Effects.escalation): the winner's shake,
## confetti and burst grow with the margin over the worst score; a loser's
## plaque rattles harder the further its score is above the best one.
func _finish_plaque(e: Dictionary, animate: bool) -> void:
	if e["done"]:
		return
	e["done"] = true
	var panel: PanelContainer = e["panel"]
	var score := int(e["score"])
	if e["winner"]:
		var style: StyleBoxFlat = e["style"]
		style.border_color = UI.COLOR_CREAM
		style.set_border_width_all(4)
		style.shadow_color = C_GOLD          # hard gold shadow, no blur (Pixel Classic)
		style.shadow_size = 1
		style.shadow_offset = Vector2(6, 6)
		for card in e["hand"].cards():
			card.set_glow(Color(C_GOLD, 0.9))
		var flame: ColorRect = e["flame"]
		_fit_flame(e)
		flame.visible = true
		var fm: ShaderMaterial = flame.material
		if animate:
			# 0.3 for a tie with the worst score .. 1.0 for a 9x margin.
			var k := Effects.escalation(float(_worst_score - score), float(maxi(score, 1)))
			var ft := flame.create_tween()
			ft.tween_method(func(v: float) -> void: fm.set_shader_parameter("intensity", v), 0.0, 1.0, Effects.scaled(0.5))
			Effects.juice_up(panel, 0.35 + 0.25 * k, 0.04, 0.5)
			Effects.screen_shake(self, 8.0 + 10.0 * k, 0.3 + 0.1 * k)
			Effects.confetti(panel.get_global_rect().get_center(), int(80 + 100 * k))
			Effects.burst(e["counter"].get_global_rect().get_center(), C_GOLD, int(20 + 30 * k))
			AudioManager.play("win" if Protocol.result_winners(Protocol.result(GameState.game)).has(GameState.player_id) else "lose")
			_bg.pulse(C_ORANGE)
		else:
			fm.set_shader_parameter("intensity", 1.0)
		_pulse_border(e)
		Effects.light_sweep(panel, Color(C_GOLD, 0.12), 1.5)
	elif animate:
		var k := Effects.escalation(float(score), float(maxi(_best_score, 1)))
		Effects.shake(panel, 2.0 + 5.0 * k, 0.2 + 0.1 * k)
		AudioManager.play("card_drop", 0.05)


## Size the flame to the digits of the score ("14" in "14 pts"), never the unit.
func _fit_flame(e: Dictionary) -> void:
	var counter: Label = e["counter"]
	var flame: Control = e["flame"]
	var font := counter.get_theme_font("font")
	var fs := counter.get_theme_font_size("font_size")
	var w := font.get_string_size("%d" % int(e["score"]), HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
	flame.offset_right = w + 10.0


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
	tw.tween_property(_buttons, "modulate:a", 1.0, Effects.scaled(0.2))
	tw.tween_property(_buttons, "scale", Vector2.ONE, Effects.scaled(0.3)).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	Effects.juice_up(_buttons, 0.15, 0.0, 0.4)


## Jump to the final state: the remaining events run instantly, in order, on
## their skip path; anything mid-flight is snapped to its resting place.
func skip() -> void:
	if not _revealing or _skipped:
		return
	_skipped = true
	Effects.spring_stop(_slide)
	_slide.position = Vector2.ZERO
	_slide.modulate.a = 1.0
	_reason.modulate.a = 1.0
	for e in _plaques:
		var tw: Variant = e.get("tween")
		if tw is Tween and (tw as Tween).is_valid():
			(tw as Tween).kill()
		(e["panel"] as Control).scale = Vector2.ONE
	if _q != null:
		_q.skip_all()          # runs the rest instantly → finished → _on_reveal_done
	else:
		_on_reveal_done()
	_plaques_box.queue_sort()   # snaps any mid-slide plaque back to its slot


func _unhandled_input(event: InputEvent) -> void:
	if not _revealing:
		return
	if event.is_action_pressed("draw") or event.is_action_pressed("ui_accept"):
		skip()
		get_viewport().set_input_as_handled()


func _gui_input(event: InputEvent) -> void:
	if _revealing and event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		skip()
		accept_event()


# --- server --------------------------------------------------------------------------

## Where keys and pads start on this screen.
func default_focus() -> Control:
	return _again_btn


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
