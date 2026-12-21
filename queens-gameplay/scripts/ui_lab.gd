extends Control
## UI lab: every themed control and juice component on one screen.
## Keys: C count score, B "YOUR TURN" banner, Q "QUEENS!" banner + shake,
## F float text, S shake the panel, W wobble, click anywhere: burst, V confetti, M mute.
## Feel layer: K toggle CRT, J juice_up the title, E 6-step event queue (rising
## pitch + float texts), G spring the marker to the mouse, 1-4 background presets
## (menu / lobby / table / result), 0 original swirl. Lab toggles are not saved.
## QUEENS_LAB_FEEL=1 (with QUEENS_AUTOSHOT_STAY=1) runs the feel review: shots per
## preset with and without CRT, a synthetic click through the CRT, an FPS
## measurement (use QUEENS_NO_VSYNC=1), then quits. With QUEENS_LAB_OPEN it
## clicks the opened scene's "Retry now" / "Refresh" button through the CRT instead.

const UI = preload("res://scripts/ui/ui.gd")
const JuicyLabelScript = preload("res://scripts/ui/juicy_label.gd")
const ScoreCounterScript = preload("res://scripts/ui/score_counter.gd")
const BannerScript = preload("res://scripts/ui/banner.gd")
const TableBackground = preload("res://scripts/ui/table_background.gd")
const EventQueue = preload("res://scripts/ui/event_queue.gd")
const PRESET_KEYS := {KEY_1: "menu", KEY_2: "lobby", KEY_3: "table", KEY_4: "result", KEY_0: "default"}

var _stage: Control
var _juicy: JuicyLabelScript
var _counter: ScoreCounterScript
var _banner: BannerScript
var _info_panel: PanelContainer
var _tick := 0
var _bg: Control
var _title: Control
var _marker: ColorRect
var _frames := 0


func _ready() -> void:
	# Dev preview at a design resolution, independent of the monitor / Retina scale:
	#   QUEENS_LAB_SIZE=1280x800  -> root content scale (canvas_items, keep aspect)
	#   QUEENS_LAB_OPEN=res://scenes/main.tscn -> then open that scene instead of the lab
	var lab_size := OS.get_environment("QUEENS_LAB_SIZE")
	if not lab_size.is_empty():
		var parts := lab_size.split("x")
		var root := get_tree().root
		root.content_scale_size = Vector2i(int(parts[0]), int(parts[1]))
		root.content_scale_mode = Window.CONTENT_SCALE_MODE_CANVAS_ITEMS
		root.content_scale_aspect = Window.CONTENT_SCALE_ASPECT_KEEP
	# QUEENS_LAB_WAV_DIR=/some/dir dumps the AudioManager placeholder blips as .wav.
	var wav_dir := OS.get_environment("QUEENS_LAB_WAV_DIR")
	if not wav_dir.is_empty():
		DirAccess.make_dir_recursive_absolute(wav_dir)
		for e in AudioManager.streams:
			var st: Variant = AudioManager.streams[e]
			if st is AudioStreamWAV:
				(st as AudioStreamWAV).save_to_wav("%s/%s.wav" % [wav_dir, e])
	var open := OS.get_environment("QUEENS_LAB_OPEN")
	if not open.is_empty():
		var packed: PackedScene = load(open)
		if packed != null:
			add_child(packed.instantiate())
			get_tree().create_timer(1.5).timeout.connect(_report_overflow)
		Effects.install_crt(self)  # no-op when the opened scene installed it
		if not OS.get_environment("QUEENS_LAB_FEEL").is_empty():
			_feel_click_open_scene()
		return
	theme = UI.make_theme()
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_bg = TableBackground.create()
	add_child(_bg)
	_bg.apply_preset("menu", 0.0)

	_stage = Control.new()
	_stage.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_stage.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_stage)

	var margin := MarginContainer.new()
	margin.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	for side in ["left", "right", "top", "bottom"]:
		margin.add_theme_constant_override("margin_" + side, 40)
	margin.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_stage.add_child(margin)

	var cols := UI.hbox(40)
	margin.add_child(cols)

	cols.add_child(_build_controls())
	cols.add_child(_build_juice())

	_banner = UI.banner(self, _stage)
	# Fired in the same frame the banner is created (tests the pre-layout path).
	_banner.show_banner("UI LAB", UI.COLOR_INFO, 0.3)

	var timer := Timer.new()
	timer.wait_time = 1.0
	timer.autostart = true
	timer.timeout.connect(_on_tick)
	add_child(timer)

	_marker = ColorRect.new()
	_marker.color = UI.COLOR_GOLD
	_marker.size = Vector2(28, 28)
	_marker.position = Vector2(60, 60)
	_marker.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_stage.add_child(_marker)

	Effects.install_crt(self)

	if not OS.get_environment("QUEENS_LAB_FEEL").is_empty():
		_feel_sequence()
	elif not OS.get_environment("QUEENS_AUTOSHOT").is_empty():
		_autoshot_sequence()


func _build_controls() -> Control:
	var col := UI.vbox(18)
	col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_title = UI.heading("QUEENS UI LAB", UI.FS_LOGO)
	col.add_child(_title)

	col.add_child(UI.label("Buttons", UI.FS_SMALL, UI.COLOR_MUTED))
	var row := UI.hbox(18)
	for v in ["gold", "red", "blue", "green", "ghost"]:
		row.add_child(UI.button(v.to_upper(), func() -> void: _on_button(v), UI.FS_BODY, v))
	col.add_child(row)

	# Static state previews: hover / pressed / disabled for each variant.
	col.add_child(UI.label("States: hover / pressed / disabled", UI.FS_SMALL, UI.COLOR_MUTED))
	var states := HFlowContainer.new()
	states.add_theme_constant_override("h_separation", 12)
	states.add_theme_constant_override("v_separation", 12)
	for v in ["gold", "red", "blue", "green", "ghost"]:
		var type: StringName = UI.BUTTON_VARIANTS[v]
		var hov := UI.button("Hov", Callable(), UI.FS_SMALL, v)
		hov.add_theme_stylebox_override("normal", theme.get_stylebox("hover", type))
		states.add_child(hov)
		var prs := UI.button("Prs", Callable(), UI.FS_SMALL, v)
		prs.add_theme_stylebox_override("normal", theme.get_stylebox("pressed", type))
		states.add_child(prs)
		var dis := UI.button("Off", Callable(), UI.FS_SMALL, v)
		dis.disabled = true
		states.add_child(dis)
	col.add_child(states)

	col.add_child(UI.label("Plaques: felt / glow / alert / navy", UI.FS_SMALL, UI.COLOR_MUTED))
	var plaques := UI.hbox(18)
	for pv: StringName in [&"PanelPlaque", &"PanelGlow", &"PanelAlert", &"PanelNavy"]:
		var pl := UI.panel(pv)
		pl.add_child(UI.label(str(pv).trim_prefix("Panel").to_upper(), UI.FS_SMALL))
		plaques.add_child(pl)
	col.add_child(plaques)

	col.add_child(HSeparator.new())

	var name_row := UI.hbox()
	name_row.add_child(UI.label("Your name"))
	var edit := LineEdit.new()
	edit.placeholder_text = "Player"
	edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	name_row.add_child(edit)
	col.add_child(name_row)

	var opt_row := UI.hbox()
	var check := CheckBox.new()
	check.text = "Public"
	check.button_pressed = true
	opt_row.add_child(check)
	var check2 := CheckBox.new()
	check2.text = "Hints"
	opt_row.add_child(check2)
	opt_row.add_child(UI.label("Players"))
	var opt := OptionButton.new()
	for n in range(2, 5):
		opt.add_item(str(n), n)
	opt.select(2)
	opt_row.add_child(opt)
	var code := LineEdit.new()
	code.text = "QX7K"
	code.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	opt_row.add_child(code)
	col.add_child(opt_row)

	var list := ItemList.new()
	list.custom_minimum_size = Vector2(0, 150)
	list.add_item("Simone's table   2/4")
	list.add_item("Friday night     3/4")
	list.add_item("Queens only      1/2")
	list.select(1)
	list.tooltip_text = "Double-click a room to join."
	col.add_child(list)
	return col


func _build_juice() -> Control:
	_info_panel = UI.panel()
	_info_panel.custom_minimum_size = Vector2(440, 0)
	_info_panel.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	var v := UI.vbox(16)
	_info_panel.add_child(v)

	v.add_child(UI.heading("Juice"))
	var chips := UI.hbox(10)
	chips.add_child(UI.chip("READY", UI.COLOR_GREEN))
	chips.add_child(UI.chip("HOST", UI.COLOR_GOLD))
	chips.add_child(UI.chip("LAST ROUND", UI.COLOR_RED))
	chips.add_child(UI.chip("KING", UI.COLOR_BLUE))
	v.add_child(chips)

	var jrow := UI.hbox()
	jrow.add_child(UI.label("Deck", UI.FS_BODY, UI.COLOR_MUTED))
	_juicy = UI.juicy_label("52", UI.FS_HEADING, UI.COLOR_TEXT)
	jrow.add_child(_juicy)
	v.add_child(jrow)

	var srow := UI.hbox()
	srow.add_child(UI.label("Score", UI.FS_BODY, UI.COLOR_MUTED))
	_counter = UI.score_counter(0, UI.FS_BANNER, UI.COLOR_GOLD)
	srow.add_child(_counter)
	v.add_child(srow)

	v.add_child(HSeparator.new())
	var help := UI.label(
		"C count   B your turn   Q queens!\nF float text   V confetti\nS shake   W wobble   M mute\nK crt   J juice   E queue   G spring\n1-4 backgrounds   click: burst",
		UI.FS_SMALL, UI.COLOR_MUTED)
	v.add_child(help)
	v.add_child(UI.label("Body 33, ink shadow", UI.FS_BODY))
	return _info_panel


func _on_button(v: String) -> void:
	match v:
		"red":
			Effects.shake(_info_panel, 8.0, 0.3)
			Effects.flash(_info_panel, UI.COLOR_RED, 0.25)
			AudioManager.play("error")
		"blue":
			_banner.show_banner("KING", UI.COLOR_INFO, 0.8)
			AudioManager.play("king")
		"ghost":
			_juicy.wobble()
		_:
			_counter.count_to(_counter.value + randi_range(5, 40))


func _on_tick() -> void:
	_tick += 1
	var n := maxi(0, 52 - _tick)
	_juicy.set_text_juicy(str(n), UI.COLOR_GOLD if n % 5 == 0 else Color(0, 0, 0, 0))
	AudioManager.play("card_slide")


func _input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		Effects.burst(event.global_position, UI.COLOR_GOLD, 16)
		AudioManager.play("card_drop")


func _unhandled_key_input(event: InputEvent) -> void:
	if not (event is InputEventKey and event.pressed and not event.echo):
		return
	var mouse := get_global_mouse_position()
	match (event as InputEventKey).keycode:
		KEY_C:
			_counter.count_to(randi_range(0, 250))
		KEY_B:
			_banner.show_banner("YOUR TURN", UI.COLOR_GOLD)
			AudioManager.play("your_turn")
		KEY_Q:
			_banner.show_banner("QUEENS!", UI.COLOR_GOLD, 1.4, 8.0)
			AudioManager.play("queens")
		KEY_F:
			Effects.float_text(mouse, "+%d" % randi_range(1, 20), UI.COLOR_GREEN)
			AudioManager.play("score_tick")
		KEY_V:
			Effects.confetti(mouse, 60)
			AudioManager.play("win")
		KEY_S:
			Effects.shake(_info_panel)
			AudioManager.play("error")
		KEY_W:
			_juicy.wobble()
			_juicy.bounce()
			AudioManager.play("card_flip")
		KEY_M:
			AudioManager.set_muted(not AudioManager.muted)
		KEY_K:
			Effects.set_setting("crt_enabled", not bool(Effects.setting("crt_enabled")), false)
		KEY_J:
			Effects.juice_up(_title, 0.3, 0.1)
			AudioManager.play("button_press")
		KEY_E:
			_demo_queue()
		KEY_G:
			Effects.spring_follow(_marker, mouse - _marker.size / 2.0)
		_:
			var k := (event as InputEventKey).keycode
			if PRESET_KEYS.has(k):
				_bg.apply_preset(PRESET_KEYS[k])


## Headless review: clean shot first, then fire effects right before the autoshot.
func _autoshot_sequence() -> void:
	var total := float(OS.get_environment("QUEENS_AUTOSHOT"))
	await get_tree().create_timer(maxf(0.3, total - 1.0)).timeout
	Effects.save_screenshot("clean")
	_counter.count_to(137, 0.3)
	_banner.show_banner("QUEENS!", UI.COLOR_GOLD, 1.4, 8.0)
	AudioManager.play("queens")
	await get_tree().create_timer(0.35).timeout
	# Exercise the rest of the API so runtime errors show up in headless runs.
	var any_button := _find_button(self)
	if any_button != null:
		any_button.mouse_entered.emit()
		any_button.button_down.emit()
		any_button.button_up.emit()
	Effects.shake(_info_panel, 8.0, 0.3)
	Effects.flash(_juicy, UI.COLOR_RED, 0.2)
	Effects.punch_scale(_juicy, 1.2, 0.25)
	Effects.screen_shake(_stage, 6.0, 0.3)
	_juicy.wobble()
	_juicy.bounce()
	AudioManager.play("card_flip")
	AudioManager.play("no_such_event")
	var c := size / 2.0
	Effects.burst(c + Vector2(-300, 220), UI.COLOR_GOLD, 24)
	Effects.confetti(c + Vector2(350, 300), 60)
	Effects.float_text(c + Vector2(0, 200), "+10", UI.COLOR_GREEN)


## Six sequenced steps, left to right, each a juice + float text + a sound one
## semitone higher; then the total punches in with an escalation-sized shake.
func _demo_queue() -> EventQueue:
	var q := Effects.queue()
	var c := size / 2.0
	var values := [3, 5, 8, 10, 12, 20]
	var total := [0]
	for i in values.size():
		var step_delay := maxf(0.12, 0.3 - i * 0.03)  # shortens as the chain grows
		q.add(step_delay, func() -> void:
			total[0] += values[i]
			var pos := c + Vector2(-500 + i * 200, 120)
			Effects.float_text(pos, "+%d" % values[i], UI.COLOR_INFO)
			Effects.burst(pos, UI.COLOR_INFO, 10)
			Effects.juice_up(_title, 0.12 + i * 0.03, 0.05)
			Effects.play_chain("score_tick", i))
	q.add_wait(0.25)
	q.then(func() -> void:
		var esc := Effects.escalation(total[0], 30.0)
		_counter.count_to(_counter.value + total[0], 0.4)
		Effects.juice_up(_counter, 0.3 + 0.3 * esc, 0.12)
		Effects.screen_shake(_stage, 4.0 + 6.0 * esc, 0.25)
		Effects.float_text(c + Vector2(0, -40), "%d!" % total[0], UI.COLOR_GOLD, 72)
		AudioManager.play("win"))
	return q


## Feel review: per-preset shots (CRT on), one without CRT, a synthetic click
## through the CRT, an FPS measurement, an event-queue run; then quit.
func _feel_sequence() -> void:
	var tree := get_tree()
	await tree.create_timer(1.2).timeout
	Effects.set_setting("crt_enabled", true, false)
	for name in ["menu", "lobby", "table", "result"]:
		_bg.apply_preset(name)
		await tree.create_timer(1.2).timeout
		Effects.save_screenshot("crt_" + name)
	await tree.create_timer(2.0).timeout
	Effects.save_screenshot("crt_result_2s_later")
	Effects.set_setting("crt_enabled", false, false)
	await tree.process_frame
	await tree.process_frame
	Effects.save_screenshot("nocrt_result")
	Effects.set_setting("crt_enabled", true, false)
	_bg.apply_preset("menu", 0.0)
	# Event queue + juice + spring while the CRT is on.
	var q := _demo_queue()
	Effects.spring_follow(_marker, Vector2(size.x - 120, size.y - 120))
	await tree.create_timer(0.75).timeout
	Effects.save_screenshot("crt_queue_mid")
	await q.finished
	print("feel: queue finished, marker settled=", not Effects.is_springing(_marker), " at ", _marker.position)
	# Skip test: a queue whose remaining calls run instantly in order.
	var order: Array = []
	var q2 := Effects.queue()
	for i in 4:
		q2.add(1.0, func() -> void: order.append(i))
	q2.skip_all()
	print("feel: skip_all order=", order)
	# Synthetic click through the CRT layer on the first gold button.
	await _synthetic_click(_find_button(self))
	# FPS + GPU/CPU frame time with and without CRT. Vsync is turned off only
	# here (on macOS GL an unsynced window stops updating screenshots).
	print("feel: window ", DisplayServer.window_get_size(), " viewport ", get_viewport_rect().size)
	var vp_rid := get_viewport().get_viewport_rid()
	RenderingServer.viewport_set_measure_render_time(vp_rid, true)
	Effects.set_setting("crt_enabled", false, false)
	var vs_off: Array = await _measure_fps(3.0)
	Effects.set_setting("crt_enabled", true, false)
	var vs_on: Array = await _measure_fps(3.0)
	print("feel: vsync fps / cpu ms  CRT on %.1f / %.2f   CRT off %.1f / %.2f" % [vs_on[0], vs_on[2], vs_off[0], vs_off[2]])
	if not OS.get_environment("QUEENS_NO_VSYNC").is_empty():
		DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
		Engine.max_fps = 0
		Effects.set_setting("crt_enabled", false, false)
		var nv_off: Array = await _measure_fps(3.0)
		Effects.set_setting("crt_enabled", true, false)
		var nv_on: Array = await _measure_fps(3.0)
		print("feel: no-vsync fps (rough: macOS GL may not present) CRT on %.1f  CRT off %.1f" % [nv_on[0], nv_off[0]])
	Effects.set_setting("crt_enabled", true, false)
	tree.quit()


## [fps, avg GPU ms, avg CPU ms] of the root viewport over `seconds`
## (GPU time reads 0 on gl_compatibility).
func _measure_fps(seconds: float) -> Array:
	await get_tree().create_timer(0.5).timeout  # settle
	var vp_rid := get_viewport().get_viewport_rid()
	var f0 := Engine.get_process_frames()
	var t0 := Time.get_ticks_usec()
	var gpu := 0.0
	var cpu := 0.0
	var n := 0
	while Time.get_ticks_usec() - t0 < int(seconds * 1e6):
		await get_tree().process_frame
		gpu += RenderingServer.viewport_get_measured_render_time_gpu(vp_rid)
		cpu += RenderingServer.viewport_get_measured_render_time_cpu(vp_rid)
		n += 1
	var fps := float(Engine.get_process_frames() - f0) / (float(Time.get_ticks_usec() - t0) / 1e6)
	return [fps, gpu / maxf(n, 1), cpu / maxf(n, 1)]


## Real input events (motion, press, release) at the button's centre, sent
## through the whole viewport (so the CRT layer would eat them if it could).
func _synthetic_click(btn: BaseButton) -> bool:
	if btn == null:
		print("feel: click test: no button")
		return false
	var hit := [false]
	btn.pressed.connect(func() -> void: hit[0] = true, CONNECT_ONE_SHOT)
	var pos := btn.get_viewport().get_screen_transform() * btn.get_global_rect().get_center()
	var mm := InputEventMouseMotion.new()
	mm.position = pos
	mm.global_position = pos
	Input.parse_input_event(mm)
	await get_tree().process_frame
	await get_tree().process_frame
	var hov := btn.get_viewport().gui_get_hovered_control()
	print("feel: input reaches '%s' through the CRT: %s (hovered %s, disabled=%s)" % [btn.text,
		"PASS" if hov == btn else "FAIL", hov.get_path() if hov != null else "none", btn.disabled])
	for pressed in [true, false]:
		var mb := InputEventMouseButton.new()
		mb.button_index = MOUSE_BUTTON_LEFT
		mb.pressed = pressed
		mb.position = pos
		mb.global_position = pos
		Input.parse_input_event(mb)
		await get_tree().process_frame
	await get_tree().process_frame
	print("feel: synthetic click on '%s' at %s -> pressed=%s" % [btn.text, pos, hit[0]])
	return hit[0]


func _feel_click_open_scene() -> void:
	await get_tree().create_timer(2.0).timeout
	# The connection dialog (modal) is on top when no compatible server runs.
	var btn: Button = null
	for t in ["retry now", "refresh"]:
		btn = _find_button_text(self, t)
		if btn != null:
			break
	if btn == null:
		btn = _find_button(self)
	await _synthetic_click(btn)
	print("feel: crt layer present=", get_tree().root.find_child("QueensCrtLayer", true, false) != null)


func _find_button_text(n: Node, text: String) -> Button:
	for ch in n.get_children():
		if ch is Button and (ch as Button).text.to_lower() == text and (ch as Button).is_visible_in_tree():
			return ch
		var b := _find_button_text(ch, text)
		if b != null:
			return b
	return null


## Prints visible Controls that stick out of the viewport (dev aid for 1280x800).
func _report_overflow() -> void:
	var vp := get_viewport_rect().size
	print("lab: viewport ", vp)
	var stack: Array[Node] = [self]
	while not stack.is_empty():
		var n: Node = stack.pop_back()
		for c in n.get_children():
			stack.append(c)
		var ctl := n as Control
		if ctl == null or not ctl.is_visible_in_tree():
			continue
		var r := ctl.get_global_rect()
		if r.end.y > vp.y + 1.0 or r.end.x > vp.x + 1.0 or r.position.y < -1.0:
			print("lab: overflow %s %s rect=%s" % [ctl.get_class(), ctl.name, r])


func _find_button(n: Node) -> Button:
	for ch in n.get_children():
		if ch is Button:
			return ch
		var b := _find_button(ch)
		if b != null:
			return b
	return null
