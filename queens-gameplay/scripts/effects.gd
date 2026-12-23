extends Node
## Autoload "Effects": juice helpers shared by every screen.
##   Effects.add_button_effects(btn)        hover/press scale + sounds (UI.button does this)
##   Effects.shake(ctrl, 8, 0.3)             sine-decay x shake (invalid action)
##   Effects.punch_scale(node, 1.2, 0.25)    scale punch, TRANS_BACK settle
##   Effects.flash(node, Color.RED, 0.2)     modulate flash back to normal
##   Effects.screen_shake(root, 8, 0.4)      random offset + tiny rotation, exponential decay
##   Effects.burst(global_pos, color, 16)    one-shot pixel sparks
##   Effects.confetti(global_pos, 60)        multicolour confetti fountain
##   Effects.float_text(global_pos, "+10", color)  rising, fading label
## Tweens are created on the animated node, so they die with it. A new effect of
## the same kind kills the previous one and restarts from the stored base value.
##
## Feel layer (docs/BALATRO-BRIEF.md sections 1.1, 2, 3, 4, 8):
##   Effects.install_crt(root)               CRT post-process over everything (CanvasLayer 100,
##                                           never blocks input). app.gd calls it once.
##   Effects.juice_up(node, 0.3, 0.1, 0.4)   universal pop (brief 2.3): extra scale/rotation on
##                                           top of the node's own, removed cleanly at the end.
##                                           hover 0.05, trigger 0.3, big event 0.5+
##   Effects.spring_follow(node, pos, 300, 22)  node.position chases pos on a damped spring
##                                           (fixed 60 Hz substeps, interpolated for display)
##   Effects.spring_stop(node) / spring_velocity(node) -> Vector2
##   Effects.Spring.new(initial)             standalone spring (float / Vector2), see spring.gd
##   Effects.velocity_tilt(vel_x, 0.35)      velocity -> rotation (brief 2.2)
##   Effects.queue() -> EventQueue           sequenced events: add(delay, fn), add_wait(s),
##                                           then(fn), skip_all(), signal finished (event_queue.gd)
##   Effects.delay(seconds) -> Signal        await Effects.delay(0.2)   (divided by game speed)
##   Effects.scaled(seconds) -> float        seconds / speed, for your own tweens
##   Effects.play_chain("score_tick", i)     pitch rises one semitone per step
##   Effects.escalation(value, target) -> float  clamp(log10(value/target + 1), 0, 1)
##   Effects.slab_press(button, 3)           pressable slab (brief 1.4): face drops 3 px for ~80 ms,
##                                           springs back with a small overshoot
##   Effects.wire_button(button)             hover juice_up(0.05) + slab press for scene-built buttons
##   Effects.light_sweep(panel, color)       a flat light bar crosses the panel every 4-6 s
##                                           (vividness mandate: nothing static for 3 s)
##   Effects.sparkles(parent, [colors])      slow drifting pixel squares behind the UI
##   Effects.slide_in_from_below(ctrl, 520)  screen entry (brief 7): rises from below on a
##                                           spring while fading in. Call after the first layout.
##
## Settings (persisted in user://settings.cfg, section [fx], via AppConfig):
##   Effects.setting("game_speed")           read
##   Effects.set_setting("game_speed", 2.0)  apply live + save (pass false as 3rd arg to not save)
##   Effects.settings_changed(name, value)   signal for settings UIs
##     crt_enabled   bool   true   CRT post-process on/off
##     crt_curvature float  0.03   barrel distortion (0 = flat)
##     crt_scanlines float  0.12   scanline strength (0 = none)
##     screen_shake  bool   true   screen_shake() does nothing when off
##     reduce_motion bool   false  no shake, no CRT flicker/noise, motion_scale 0.3
##     game_speed    float  1.0    1 / 2 / 8 (instant): every delay helper and EventQueue divides by it
##     sfx_volume    float  1.0    0..1 linear, sent to AudioManager.set_volume_db
##     master_volume float  1.0    0..1 linear, audio bus "Master"
##     music_volume  float  0.8    0..1 linear, audio bus "Music" (nothing plays there yet)
##     fullscreen    bool   true   desktop only; toggle_fullscreen() for the shortcut
##     quality       String "auto" "auto" (mobile on phones and tablets, else high), "high" or
##                                "mobile". Read the result in Effects.lite. Mobile: CRT off unless
##                                the player chose it, background drawn small and 12 times a second,
##                                shared card materials (no tilt, foil or sweep), half the
##                                particles, 60 fps in a room and 30 in the menu (AppLifecycle)
##   Effects.speed         float  current game speed (read-only use)
##   Effects.motion_scale  float  1.0, or 0.3 with reduce_motion: multiply idle bob/sway/tilt
##                                amplitudes by it. juice_up and springs already respect it.
## Env overrides for testing (not saved): QUEENS_CRT=0|1, QUEENS_GAME_SPEED=2,
## QUEENS_REDUCE_MOTION=1, QUEENS_QUALITY=high|mobile.

signal settings_changed(setting_name: String, value: Variant)

const Particles = preload("res://scripts/ui/particles.gd")
const AppConfig = preload("res://scripts/app_config.gd")
const Spring = preload("res://scripts/ui/spring.gd")
const EventQueue = preload("res://scripts/ui/event_queue.gd")
const CRT_SHADER := preload("res://shaders/crt.gdshader")
const CRT_LAYER_NAME := "QueensCrtLayer"
const CRT_LAYER := 100
const SETTINGS_SECTION := "fx"
const SETTING_DEFAULTS := {
	"crt_enabled": true,
	"crt_curvature": 0.03,
	"crt_scanlines": 0.12,
	"screen_shake": true,
	"reduce_motion": false,
	"game_speed": 1.0,
	"sfx_volume": 1.0,
	"master_volume": 1.0,
	"music_volume": 0.8,
	"fullscreen": true,
	"quality": "auto",
}
const QUALITY_LEVELS := ["auto", "high", "mobile"]
const REDUCED_MOTION_SCALE := 0.3
const SPRING_STEP := 1.0 / 60.0
const SPRING_MAX_SUBSTEPS := 8
const THEME_PATH := "res://theme/queens_theme.tres"
const FX_LAYER_NAME := "QueensFxLayer"
const FX_LAYER := 90

const BUTTON_HOVER_SCALE := 1.06
const BUTTON_HOVER_DURATION := 0.15
const BUTTON_PRESS_SCALE := 0.94
const BUTTON_PRESS_DURATION := 0.06
const BUTTON_RELEASE_DURATION := 0.4
const CARD_MOVE_DURATION := 0.3
const TEXT_FADE_DURATION := 0.5

var _theme: Theme

## Live settings (see header). Change them with set_setting().
var settings: Dictionary = SETTING_DEFAULTS.duplicate()
## Game speed multiplier (1, 2, 4): delays are divided by it.
var speed := 1.0
## 1.0 normally, REDUCED_MOTION_SCALE with reduce_motion. Read by idle animations.
var motion_scale := 1.0
## The mobile quality preset is on (see "quality" above). Read-only.
var lite := false
## The player set crt_enabled: the quality preset then leaves it alone.
var _crt_chosen := false

var _crt_layer: CanvasLayer
var _crt_mat: ShaderMaterial
var _juices: Dictionary = {}   # instance id -> juice state
var _springs: Dictionary = {}  # instance id -> spring state
var _spring_accum := 0.0
var _queues: Array = []


# --- buttons ---------------------------------------------------------------------

func add_button_effects(button: Control) -> void:
	if button.get("is_center_card"):
		return
	if button.has_meta("_fx_button"):
		return
	button.set_meta("_fx_button", true)
	button.mouse_entered.connect(func() -> void: _on_button_hover(button, true))
	button.mouse_exited.connect(func() -> void: _on_button_hover(button, false))
	if button is BaseButton:
		button.button_down.connect(func() -> void: _on_button_down(button))
		button.button_up.connect(func() -> void: _on_button_up(button))
	elif button.has_signal("pressed"):
		var on_pressed := func() -> void:
			_on_button_down(button)
			_on_button_up(button)
		button.connect("pressed", on_pressed)


func _is_disabled(button: Control) -> bool:
	return button is BaseButton and (button as BaseButton).disabled


func _on_button_hover(button: Control, is_hover: bool) -> void:
	if not is_instance_valid(button):
		return
	if is_hover and _is_disabled(button):
		return
	button.pivot_offset = button.size / 2.0
	var target := Vector2.ONE * (BUTTON_HOVER_SCALE if is_hover else 1.0)
	var tw := _restart_tween(button, "_fx_btn_tween")
	tw.tween_property(button, "scale", target, BUTTON_HOVER_DURATION) \
		.set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	if is_hover:
		_sfx("button_hover", 0.08)


func _on_button_down(button: Control) -> void:
	if not is_instance_valid(button) or _is_disabled(button):
		return
	button.pivot_offset = button.size / 2.0
	var tw := _restart_tween(button, "_fx_btn_tween")
	tw.tween_property(button, "scale", Vector2.ONE * BUTTON_PRESS_SCALE, BUTTON_PRESS_DURATION) \
		.set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	_sfx("button_press")


func _on_button_up(button: Control) -> void:
	if not is_instance_valid(button):
		return
	var hovered := button.get_global_rect().has_point(button.get_global_mouse_position())
	var target := Vector2.ONE * (BUTTON_HOVER_SCALE if hovered and not _is_disabled(button) else 1.0)
	var tw := _restart_tween(button, "_fx_btn_tween")
	tw.tween_property(button, "scale", target, BUTTON_RELEASE_DURATION) \
		.set_trans(Tween.TRANS_ELASTIC).set_ease(Tween.EASE_OUT)


# --- generic juice -----------------------------------------------------------------

## Horizontal sine-decay shake (+-px, 40 Hz). Restores the original position.
func shake(node: CanvasItem, px := 8.0, dur := 0.3) -> void:
	if not is_instance_valid(node):
		return
	var base: Vector2 = _base_value(node, "_fx_shake", "position")
	var tw := _restart_tween(node, "_fx_shake_tween")
	var step := func(t: float) -> void:
		if is_instance_valid(node):
			node.position = base + Vector2(sin(t * dur * 40.0 * TAU) * px * (1.0 - t), 0.0)
	tw.tween_method(step, 0.0, 1.0, dur)
	tw.tween_callback(func() -> void: _end_base(node, "_fx_shake", "position"))


## Scale up to `to` quickly, then settle to the base scale with TRANS_BACK.
func punch_scale(node: CanvasItem, to := 1.2, dur := 0.25) -> void:
	if not is_instance_valid(node):
		return
	if node is Control:
		node.pivot_offset = node.size / 2.0
	var base: Vector2 = _base_value(node, "_fx_punch", "scale")
	var tw := _restart_tween(node, "_fx_punch_tween")
	tw.tween_property(node, "scale", base * to, dur * 0.25).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	tw.tween_property(node, "scale", base, dur * 0.75).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	tw.tween_callback(func() -> void: _end_base(node, "_fx_punch", "scale"))


## Modulate to `color`, then back to the node's normal modulate.
func flash(node: CanvasItem, color: Color, dur := 0.2) -> void:
	if not is_instance_valid(node):
		return
	var base: Color = _base_value(node, "_fx_flash", "modulate")
	var tw := _restart_tween(node, "_fx_flash_tween")
	node.modulate = color
	tw.tween_property(node, "modulate", base, dur).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	tw.tween_callback(func() -> void: _end_base(node, "_fx_flash", "modulate"))


## Screen shake (brief 4): random offset + tiny rotation, decaying
## exponentially over `dur` (clamped to 0.15-0.3 s). Amplitude capped at 1 % of
## the viewport width. CanvasLayer -> offset/rotation about the screen centre,
## Control -> position/rotation about its centre, Node2D -> position/rotation.
## Skipped when the screen_shake setting is off, with reduce_motion, or < 50 fps.
func screen_shake(root: Node, px := 8.0, dur := 0.4) -> void:
	if not is_instance_valid(root):
		return
	if not (root is CanvasLayer or root is CanvasItem):
		return
	if not bool(settings.screen_shake) or bool(settings.reduce_motion):
		return
	# Art direction: no screen shake when the game is already struggling.
	var fps := Engine.get_frames_per_second()
	if fps > 0.0 and fps < 50.0:
		return
	var vp_w := 1920.0
	if root.is_inside_tree():
		vp_w = root.get_viewport().get_visible_rect().size.x
	px = minf(px, vp_w * 0.01) * motion_scale
	dur = clampf(dur, 0.15, 0.3)
	var prop := "offset" if root is CanvasLayer else "position"
	var base: Vector2 = _base_value(root, "_fx_sshake", prop)
	var base_rot: float = _base_value(root, "_fx_sshake_rot", "rotation")
	if root is Control:
		var c := root as Control
		if c.scale == Vector2.ONE and is_zero_approx(base_rot):
			c.pivot_offset = c.size / 2.0
	var centre := Vector2.ZERO
	if root is CanvasLayer and root.is_inside_tree():
		centre = root.get_viewport().get_visible_rect().size / 2.0
	var max_rot := px * 0.0004  # 10 px -> 0.23 deg
	var tw := _restart_tween(root, "_fx_sshake_tween")
	var step := func(t: float) -> void:
		if not is_instance_valid(root):
			return
		var k := exp(-5.0 * t) * (1.0 - t)  # exponential decay, exactly 0 at the end
		var rot := randf_range(-max_rot, max_rot) * k
		var off := Vector2(randf_range(-px, px), randf_range(-px, px)) * k
		if root is CanvasLayer:
			# Rotate about the screen centre instead of the top-left corner.
			off += centre - centre.rotated(rot)
		root.set(prop, base + off)
		root.set("rotation", base_rot + rot)
	tw.tween_method(step, 0.0, 1.0, dur)
	tw.tween_callback(func() -> void:
		_end_base(root, "_fx_sshake", prop)
		_end_base(root, "_fx_sshake_rot", "rotation"))


## 0..1 intensity for a result of `value` against `target` (brief 3):
## clamp(log10(value / target + 1), 0, 1). Equal to target -> 0.30, 9x -> 1.
func escalation(value: float, target: float) -> float:
	if target <= 0.0:
		return 1.0 if value > 0.0 else 0.0
	return clampf(log(maxf(value / target, 0.0) + 1.0) / log(10.0), 0.0, 1.0)


# --- juice_up (brief 2.3) -------------------------------------------------------------

## The universal pop: wobbling extra scale and rotation that decay over `dur`.
##   k = elapsed / dur; decay = (1 - k)^2
##   scale *= 1 + amount * decay * sin(k*PI*4); rotation += rot_amount * decay * sin(k*PI*5)
## Applied on top of the node's own scale/rotation every frame (if something else,
## e.g. a hover tween, changes them meanwhile, that becomes the new base) and
## removed cleanly at the end. A new call restarts it. Pivot is centred.
## Sizes: hover 0.05, trigger 0.3, big event 0.5+. Scaled by motion_scale.
func juice_up(node: CanvasItem, amount := 0.3, rot_amount := 0.1, dur := 0.4) -> void:
	if not is_instance_valid(node) or dur <= 0.0:
		return
	amount *= motion_scale
	rot_amount *= motion_scale
	if is_zero_approx(amount) and is_zero_approx(rot_amount):
		return
	if node is Control:
		(node as Control).pivot_offset = (node as Control).size / 2.0
	var id := node.get_instance_id()
	var j: Dictionary = _juices.get(id, {})
	if j.is_empty():
		j = {"node": node, "base_scale": node.get("scale"), "base_rot": node.get("rotation")}
		j.applied_scale = j.base_scale
		j.applied_rot = j.base_rot
		_juices[id] = j
	j.t = 0.0
	j.amount = amount
	j.rot = rot_amount
	j.dur = dur
	# Random direction for the rotation so repeated pops do not look identical.
	j.rot_sign = 1.0 if randf() < 0.5 else -1.0


func _step_juices(delta: float) -> void:
	for id in _juices.keys():
		var j: Dictionary = _juices[id]
		var node: CanvasItem = j.node if is_instance_valid(j.node) else null
		if node == null:
			_juices.erase(id)
			continue
		# Someone else wrote scale/rotation since our last frame: that is the new base.
		var cur_scale: Vector2 = node.get("scale")
		var cur_rot: float = node.get("rotation")
		if not cur_scale.is_equal_approx(j.applied_scale):
			j.base_scale = cur_scale
		if not is_equal_approx(cur_rot, j.applied_rot):
			j.base_rot = cur_rot
		j.t += delta
		var k: float = j.t / j.dur
		if k >= 1.0:
			node.set("scale", j.base_scale)
			node.set("rotation", j.base_rot)
			_juices.erase(id)
			continue
		var decay := (1.0 - k) * (1.0 - k)
		var extra_scale: float = j.amount * decay * sin(k * PI * 4.0)
		var extra_rot: float = j.rot * j.rot_sign * decay * sin(k * PI * 5.0)
		j.applied_scale = j.base_scale * (1.0 + extra_scale)
		j.applied_rot = j.base_rot + extra_rot
		node.set("scale", j.applied_scale)
		node.set("rotation", j.applied_rot)


# --- springs (brief 2.1 / 2.2 / 8) ---------------------------------------------------

## node.position chases `target_pos` on a damped spring; call again any time to
## retarget (velocity is kept). Stepped at a fixed 60 Hz and interpolated for
## display, so the feel is identical at 60 / 120 Hz. Stops (snapped on target)
## when settled; spring_stop() cancels. With reduce_motion the spring is damped
## toward critical (no overshoot).
func spring_follow(node: CanvasItem, target_pos: Vector2, stiffness := 300.0, damping := 22.0) -> void:
	if not is_instance_valid(node):
		return
	var id := node.get_instance_id()
	var st: Dictionary = _springs.get(id, {})
	if st.is_empty():
		var p: Vector2 = node.get("position")
		st = {"node": node, "spring": Spring.new(p), "prev": p}
		_springs[id] = st
	var sp: Spring = st.spring
	sp.target = target_pos
	sp.stiffness = stiffness
	var critical := 2.0 * sqrt(stiffness)
	sp.damping = lerpf(maxf(damping, critical), damping, motion_scale)


func spring_stop(node: CanvasItem) -> void:
	if node != null:
		_springs.erase(node.get_instance_id())


func is_springing(node: CanvasItem) -> bool:
	return node != null and _springs.has(node.get_instance_id())


## Current spring velocity of a node driven by spring_follow (px/s), else ZERO.
func spring_velocity(node: CanvasItem) -> Vector2:
	if node == null or not _springs.has(node.get_instance_id()):
		return Vector2.ZERO
	return (_springs[node.get_instance_id()].spring as Spring).velocity


## Brief 2.2: horizontal velocity (px/s) -> lean angle in radians.
## Use as rot = lerp(rot, velocity_tilt(vel.x) + base_rot, 0.2).
func velocity_tilt(vel_x: float, max_rad := 0.35) -> float:
	return clampf(vel_x * 0.0015, -max_rad, max_rad) * motion_scale


func _step_springs(delta: float) -> void:
	if _springs.is_empty():
		_spring_accum = 0.0
		return
	_spring_accum = minf(_spring_accum + delta, SPRING_STEP * SPRING_MAX_SUBSTEPS)
	while _spring_accum >= SPRING_STEP:
		_spring_accum -= SPRING_STEP
		for id in _springs:
			var st: Dictionary = _springs[id]
			st.prev = (st.spring as Spring).value
			(st.spring as Spring).step(SPRING_STEP)
	var alpha := _spring_accum / SPRING_STEP
	for id in _springs.keys():
		var st: Dictionary = _springs[id]
		if not is_instance_valid(st.node):
			_springs.erase(id)
			continue
		var sp: Spring = st.spring
		if sp.settled(0.25):
			st.node.set("position", sp.target)
			_springs.erase(id)
			continue
		st.node.set("position", (st.prev as Vector2).lerp(sp.value, alpha))


# --- sequencing (brief 3 / 8) --------------------------------------------------------

## A new event queue, ticked by Effects (no need to keep a reference).
func queue() -> EventQueue:
	var q := EventQueue.new()
	q._on_wake = _register_queue
	return q


## Signal that fires after `seconds` / game speed:  await Effects.delay(0.25)
func delay(seconds: float) -> Signal:
	return get_tree().create_timer(scaled(seconds)).timeout


## Seconds adjusted for the game speed setting.
func scaled(seconds: float) -> float:
	return seconds / maxf(speed, 0.01)


## Chained trigger sound: one semitone higher per step (index 0 = normal pitch).
func play_chain(sound_name: String, index: int) -> void:
	var am := get_node_or_null("/root/AudioManager")
	if am != null:
		am.play(sound_name, 0.0, pow(2.0, float(index) / 12.0))


func _register_queue(q: EventQueue) -> void:
	if not _queues.has(q):
		_queues.append(q)


func _step_queues(delta: float) -> void:
	if _queues.is_empty():
		return
	var d := delta * speed
	for q in _queues.duplicate():
		if not (q as EventQueue).tick(d):
			_queues.erase(q)


# --- CRT post-process (brief 1.1) ----------------------------------------------------

## Adds the CRT layer (CanvasLayer 100 with a full-rect ColorRect running
## shaders/crt.gdshader over the screen texture) under `root` (or under Effects
## when null, so it survives scene changes). Idempotent. Never blocks input.
func install_crt(root: Node = null) -> CanvasLayer:
	if is_instance_valid(_crt_layer):
		return _crt_layer
	var host: Node = root if is_instance_valid(root) else self
	var existing := host.get_node_or_null(CRT_LAYER_NAME) as CanvasLayer
	if existing != null:
		_crt_layer = existing
		return existing
	_crt_layer = CanvasLayer.new()
	_crt_layer.name = CRT_LAYER_NAME
	_crt_layer.layer = CRT_LAYER
	_crt_mat = ShaderMaterial.new()
	_crt_mat.shader = CRT_SHADER
	var rect := ColorRect.new()
	rect.name = "Crt"
	rect.material = _crt_mat
	rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	rect.focus_mode = Control.FOCUS_NONE
	rect.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_crt_layer.add_child(rect)
	host.add_child(_crt_layer)
	_apply_crt()
	return _crt_layer


func crt_material() -> ShaderMaterial:
	return _crt_mat


func _apply_crt() -> void:
	if not is_instance_valid(_crt_layer) or _crt_mat == null:
		return
	var on := bool(settings.crt_enabled)
	# Hidden layer = no screen copy, no cost.
	_crt_layer.visible = on
	var calm := bool(settings.reduce_motion)
	_crt_mat.set_shader_parameter("enabled", on)
	_crt_mat.set_shader_parameter("curvature", float(settings.crt_curvature))
	_crt_mat.set_shader_parameter("scanline_strength", float(settings.crt_scanlines))
	_crt_mat.set_shader_parameter("flicker", 0.0 if calm else 0.02)
	_crt_mat.set_shader_parameter("noise", 0.0 if calm else 0.02)


# --- settings ------------------------------------------------------------------------

func setting(setting_name: String) -> Variant:
	return settings.get(setting_name, SETTING_DEFAULTS.get(setting_name))


## Applies a setting live and (by default) saves user://settings.cfg [fx].
func set_setting(setting_name: String, value: Variant, save := true) -> void:
	if not SETTING_DEFAULTS.has(setting_name):
		push_warning("Effects: unknown setting '%s'" % setting_name)
		return
	settings[setting_name] = _coerce(setting_name, value)
	if setting_name == "crt_enabled":
		_crt_chosen = true
	_apply_settings()
	if setting_name == "fullscreen":
		_apply_window()
	if save:
		AppConfig.save_section(SETTINGS_SECTION, {setting_name: settings[setting_name]})
	settings_changed.emit(setting_name, settings[setting_name])


func load_settings() -> void:
	var loaded := AppConfig.load_section(SETTINGS_SECTION, SETTING_DEFAULTS)
	for k in loaded:
		settings[k] = _coerce(k, loaded[k])
	_crt_chosen = AppConfig.has_value(SETTINGS_SECTION, "crt_enabled")
	# Test overrides (never saved).
	var env := {"QUEENS_CRT": "crt_enabled", "QUEENS_GAME_SPEED": "game_speed",
		"QUEENS_REDUCE_MOTION": "reduce_motion", "QUEENS_QUALITY": "quality"}
	for e in env:
		var v := OS.get_environment(e)
		if not v.is_empty():
			settings[env[e]] = _coerce(env[e], v)
			if env[e] == "crt_enabled":
				_crt_chosen = true
	_apply_settings()


func _coerce(setting_name: String, value: Variant) -> Variant:
	var def: Variant = SETTING_DEFAULTS[setting_name]
	if def is bool:
		if value is String:
			return (value as String).to_lower() in ["1", "true", "yes", "on"]
		return bool(value)
	if def is String:
		return str(value) if str(value) in QUALITY_LEVELS else def
	var f := float(value)
	match setting_name:
		"game_speed":
			return clampf(f, 0.25, 8.0)
		"sfx_volume", "master_volume", "music_volume":
			return clampf(f, 0.0, 1.0)
	return f


## Desktop with a window of our own: not a phone, a browser or a headless test.
func can_change_window() -> bool:
	return OS.has_feature("pc") and not OS.has_feature("web") and DisplayServer.get_name() != "headless"


func toggle_fullscreen() -> void:
	# The window itself, not the setting: macOS can change it behind our back.
	var full := get_window().mode in [Window.MODE_FULLSCREEN, Window.MODE_EXCLUSIVE_FULLSCREEN]
	set_setting("fullscreen", not full)


func _apply_window() -> void:
	if not can_change_window() or not OS.get_environment("QUEENS_WINDOW").is_empty():
		return
	var w := get_window()
	if bool(settings.fullscreen):
		w.mode = Window.MODE_FULLSCREEN
	elif w.mode != Window.MODE_WINDOWED:
		w.mode = Window.MODE_WINDOWED
		var screen := DisplayServer.screen_get_usable_rect(w.current_screen)
		w.size = Vector2i(Vector2(screen.size) * 0.8)
		w.position = screen.position + (screen.size - w.size) / 2


func _set_bus_volume(bus: String, linear: float) -> void:
	var i := AudioServer.get_bus_index(bus)
	if i >= 0:
		AudioServer.set_bus_volume_db(i, linear_to_db(maxf(linear, 0.0001)))
		AudioServer.set_bus_mute(i, linear <= 0.001)


func _apply_settings() -> void:
	_set_bus_volume("Master", float(settings.master_volume))
	_set_bus_volume("Music", float(settings.music_volume))
	speed = float(settings.game_speed)
	motion_scale = REDUCED_MOTION_SCALE if bool(settings.reduce_motion) else 1.0
	lite = settings.quality == "mobile" or (settings.quality == "auto" and OS.has_feature("mobile"))
	if not _crt_chosen:
		settings.crt_enabled = not lite
	_apply_crt()
	var am := get_node_or_null("/root/AudioManager")
	if am != null:
		var vol := float(settings.sfx_volume)
		am.set_volume_db(-80.0 if vol <= 0.001 else linear_to_db(vol))


func _particles(amount: int) -> int:
	return maxi(1, amount / 2) if lite else amount


func burst(global_pos: Vector2, color: Color, amount := 16) -> void:
	var p := Particles.burst(color, _particles(amount))
	_emit(p, global_pos)


func confetti(global_pos: Vector2, amount := 60) -> void:
	var p := Particles.confetti(_particles(amount))
	_emit(p, global_pos)


## A label that pops in at `global_pos`, rises ~90 px and fades out (e.g. "+10").
## How far a float_text label rises, and the gap it keeps from the screen edges
## (the CRT curve bends the outermost pixels away).
const FLOAT_RISE := 90.0
const FLOAT_MARGIN := 32.0


## Where a float_text label of `size` centred on `centre` starts, so that its
## whole rise stays on a screen of `view`.
static func float_start(centre: Vector2, size: Vector2, view: Vector2) -> Vector2:
	var low := Vector2(FLOAT_MARGIN, FLOAT_MARGIN + FLOAT_RISE)
	var high := view - size - Vector2.ONE * FLOAT_MARGIN
	return (centre - size / 2.0).clamp(low, high.max(low))


func float_text(global_pos: Vector2, text: String, color: Color = Color("#D9A441"), font_size := 44) -> void:
	var layer := _fx_layer()
	if layer == null:
		return
	var l := Label.new()
	l.theme = _get_theme()
	l.text = text
	l.add_theme_font_size_override("font_size", font_size)
	l.add_theme_color_override("font_color", color)
	# Ink outline so floats read over the liquid-paint background.
	l.add_theme_color_override("font_outline_color", Color("#0A080E"))
	l.add_theme_constant_override("outline_size", 8)
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	layer.add_child(l)
	var sz := l.get_combined_minimum_size()
	l.size = sz
	l.pivot_offset = sz / 2.0
	l.position = float_start(global_pos, sz, l.get_viewport_rect().size)
	l.scale = Vector2.ONE * 0.6
	var tw := l.create_tween()
	tw.set_parallel(true)
	tw.tween_property(l, "scale", Vector2.ONE, 0.25).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	tw.tween_property(l, "position:y", l.position.y - FLOAT_RISE, 0.9).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	tw.tween_property(l, "modulate:a", 0.0, 0.35).set_delay(0.55)
	tw.chain().tween_callback(l.queue_free)


# --- screen dressing (brief 1.4, 7, vividness mandate) --------------------------------

## Pressable slab (brief 1.4): the face drops onto its base for ~80 ms, then
## springs back with a small overshoot. Independent of the button's own scale juice.
func slab_press(button: Control, drop := 3.0) -> void:
	if not is_instance_valid(button):
		return
	var base_y: float = button.get_meta("_slab_base_y") if button.has_meta("_slab_base_y") else button.position.y
	button.set_meta("_slab_base_y", base_y)
	if button.has_meta("_slab_tween"):
		var old: Variant = button.get_meta("_slab_tween")
		if old is Tween and (old as Tween).is_valid():
			(old as Tween).kill()
	var tw := button.create_tween()
	button.set_meta("_slab_tween", tw)
	tw.tween_property(button, "position:y", base_y + drop, 0.03)
	tw.tween_interval(0.05)
	tw.tween_property(button, "position:y", base_y, 0.25).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	tw.tween_callback(func() -> void:
		if is_instance_valid(button):
			button.position.y = base_y
			button.remove_meta("_slab_base_y"))


## Hover reaction + slab press for buttons built in a scene (UI.button already
## gets add_button_effects; this adds the wiggle and the 80 ms drop on top).
func wire_button(b: BaseButton) -> void:
	b.mouse_entered.connect(func() -> void:
		if not b.disabled:
			juice_up(b, 0.05, 0.03, 0.35))
	b.button_down.connect(func() -> void:
		if not b.disabled:
			slab_press(b))


## A flat light bar sweeping across `panel` every 4-6 s. Added as a clipped
## overlay child at index 0; the panel's own layout gives it the content rect.
func light_sweep(panel: Control, color := Color(1.0, 1.0, 1.0, 0.10), first_delay := -1.0) -> void:
	var overlay := Control.new()
	overlay.name = "LightSweep"
	overlay.mouse_filter = Control.MOUSE_FILTER_IGNORE
	overlay.clip_contents = true
	var bar := ColorRect.new()
	bar.color = color
	bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	bar.size = Vector2(70, 4000)
	bar.rotation = deg_to_rad(18.0)
	bar.position = Vector2(-4000, -1000)
	overlay.add_child(bar)
	panel.add_child(overlay)
	panel.move_child(overlay, 0)
	var run := func() -> void:
		var tw := overlay.create_tween().set_loops()
		tw.tween_interval(randf_range(4.0, 6.0) if first_delay < 0.0 else first_delay)
		tw.tween_method(func(k: float) -> void:
			var w := overlay.size.x
			bar.position = Vector2(lerpf(-400.0, w + 100.0, k), -1000.0),
			0.0, 1.0, 0.8).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
		tw.tween_callback(func() -> void: bar.position.x = -4000.0)
		tw.tween_interval(randf_range(3.5, 5.5))
	if panel.is_inside_tree():
		run.call()
	else:
		panel.ready.connect(run, CONNECT_ONE_SHOT)


## Slow drifting pixel squares behind the UI (30-60 on screen), sized to `parent`.
func sparkles(parent: Control, colors: Array, amount := 44) -> CPUParticles2D:
	var p := CPUParticles2D.new()
	p.name = "Sparkles"
	p.amount = _particles(amount)
	p.lifetime = 7.0
	p.preprocess = 7.0
	p.emission_shape = CPUParticles2D.EMISSION_SHAPE_RECTANGLE
	p.direction = Vector2(0, -1)
	p.spread = 25.0
	p.gravity = Vector2.ZERO
	p.initial_velocity_min = 10.0
	p.initial_velocity_max = 28.0
	p.scale_amount_min = 3.0
	p.scale_amount_max = 6.0
	var g := Gradient.new()
	g.set_color(0, Color(colors[0], 0.0))
	g.set_color(1, Color(colors[colors.size() - 1], 0.0))
	g.add_point(0.25, Color(colors[0], 0.55))
	g.add_point(0.7, Color(colors[mini(1, colors.size() - 1)], 0.45))
	p.color_ramp = g
	var img := Image.create(1, 1, false, Image.FORMAT_RGBA8)
	img.set_pixel(0, 0, Color.WHITE)
	p.texture = ImageTexture.create_from_image(img)
	parent.add_child(p)
	var fit := func() -> void:
		p.position = parent.size / 2.0
		p.emission_rect_extents = parent.size / 2.0
	parent.resized.connect(fit)
	fit.call()
	p.emitting = true
	return p


## Screen entry (brief 7): `ctrl` starts `distance` px below its current position
## and chases it on a spring while fading in. Call once the control has had its
## first layout (await process_frame after _ready), or the rest position is wrong.
func slide_in_from_below(ctrl: Control, distance := 520.0) -> void:
	if not is_instance_valid(ctrl) or not ctrl.is_inside_tree():
		return
	var rest := ctrl.position
	ctrl.position = rest + Vector2(0, distance)
	ctrl.modulate.a = 0.0
	spring_follow(ctrl, rest, 220.0, 20.0)
	ctrl.create_tween().tween_property(ctrl, "modulate:a", 1.0, 0.2)


# --- legacy helpers (kept for existing callers) -------------------------------------

func animate_card_move(card: Control, target_pos: Vector2) -> void:
	var tween := card.create_tween()
	tween.tween_property(card, "position", target_pos, CARD_MOVE_DURATION) \
		.set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_IN_OUT)


func animate_text_fade(label: Label, text: String, duration: float = TEXT_FADE_DURATION) -> void:
	label.text = text
	label.modulate.a = 0
	var tween := label.create_tween()
	tween.tween_property(label, "modulate:a", 1.0, duration)
	tween.tween_property(label, "modulate:a", 0.0, duration).set_delay(duration)


func animate_text_pop(label: Label, text: String) -> void:
	label.text = text
	label.pivot_offset = label.size / 2.0
	label.scale = Vector2(0.6, 0.6)
	var tween := label.create_tween()
	tween.tween_property(label, "scale", Vector2(1.1, 1.1), 0.15).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	tween.tween_property(label, "scale", Vector2.ONE, 0.1)


func play_win_effect(node: Node2D) -> void:
	var tween := node.create_tween()
	tween.tween_property(node, "scale", Vector2(1.5, 1.5), 0.25).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	tween.tween_property(node, "scale", Vector2(1.0, 1.0), 0.25)


# --- internals -----------------------------------------------------------------------

func _restart_tween(node: Node, key: String) -> Tween:
	if node.has_meta(key):
		var old: Variant = node.get_meta(key)
		if old is Tween and (old as Tween).is_valid():
			(old as Tween).kill()
	var tw := node.create_tween()
	node.set_meta(key, tw)
	return tw


## Value of `prop` before any running effect of this kind touched it.
func _base_value(node: Object, key: String, prop: String) -> Variant:
	var mk := key + "_base"
	if node.has_meta(mk):
		return node.get_meta(mk)
	var v: Variant = node.get(prop)
	node.set_meta(mk, v)
	return v


func _end_base(node: Object, key: String, prop: String) -> void:
	if not is_instance_valid(node):
		return
	var mk := key + "_base"
	if node.has_meta(mk):
		node.set(prop, node.get_meta(mk))
		node.remove_meta(mk)


func _emit(p: CPUParticles2D, global_pos: Vector2) -> void:
	var layer := _fx_layer()
	if layer == null:
		p.free()
		return
	layer.add_child(p)
	p.global_position = global_pos
	p.finished.connect(p.queue_free)
	p.emitting = true


## A CanvasLayer above the UI inside the current scene (dies with the scene).
func _fx_layer() -> CanvasLayer:
	var tree := get_tree()
	if tree == null:
		return null
	var host: Node = tree.current_scene
	if host == null:
		host = tree.root
	var layer := host.get_node_or_null(FX_LAYER_NAME) as CanvasLayer
	if layer == null:
		layer = CanvasLayer.new()
		layer.name = FX_LAYER_NAME
		layer.layer = FX_LAYER
		host.add_child(layer)
	return layer


func _get_theme() -> Theme:
	if _theme == null:
		_theme = load(THEME_PATH)
	return _theme


func _sfx(event_name: String, pitch_var := 0.05) -> void:
	var am := get_node_or_null("/root/AudioManager")
	if am != null:
		am.play(event_name, pitch_var)


# --- dev screenshots (keep: used by the UI review workflow) ----------------------
## F12 saves a PNG of the window to QUEENS_SHOT_DIR (default user://shots).
## If QUEENS_AUTOSHOT="3.5" is set, a screenshot is taken 3.5 s after start
## and the game quits (QUEENS_AUTOSHOT_STAY=1 keeps it running).
## QUEENS_WINDOW="1920x1080" forces a windowed window of that pixel size
## (project.godot asks for fullscreen) so screenshots have a known size;
## QUEENS_VIEW_SIZE="1280x800" sets the logical viewport (content scale size)
## to preview a smaller layout, e.g. Steam Deck, whatever the window is.
var _autoshot_done := false

func _ready() -> void:
	_apply_window_env()
	load_settings()
	if not bool(settings.fullscreen):  # project.godot starts fullscreen
		_apply_window()
	# AudioManager is a later autoload: apply the volume once it exists.
	_apply_settings.call_deferred()
	var auto := OS.get_environment("QUEENS_AUTOSHOT")
	if not auto.is_empty():
		get_tree().create_timer(float(auto)).timeout.connect(func() -> void:
			save_screenshot()
			if OS.get_environment("QUEENS_AUTOSHOT_STAY").is_empty():
				get_tree().quit())

func _process(delta: float) -> void:
	_step_queues(delta)
	if not _juices.is_empty():
		_step_juices(delta)
	_step_springs(delta)


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_F12:
		save_screenshot()

func save_screenshot(name_hint: String = "") -> String:
	var dir := OS.get_environment("QUEENS_SHOT_DIR")
	if dir.is_empty():
		dir = "user://shots"
	DirAccess.make_dir_recursive_absolute(dir)
	var stamp := Time.get_datetime_string_from_system(false, true).replace(":", "-").replace(" ", "_")
	var path := "%s/%s%s.png" % [dir, (name_hint + "_") if not name_hint.is_empty() else "", stamp]
	# macOS stops the main loop's drawing while the window is occluded; force a
	# frame so the readback is never stale.
	RenderingServer.force_draw()
	var img := get_viewport().get_texture().get_image()
	img.save_png(path)
	print("screenshot saved: %s (frame %d, %d fps)" % [path, Engine.get_frames_drawn(), int(Engine.get_frames_per_second())])
	return path


func _apply_window_env() -> void:
	var win := OS.get_environment("QUEENS_WINDOW")
	if win.contains("x"):
		var parts := win.split("x")
		var want := Vector2i(int(parts[0]), int(parts[1]))
		var w := get_window()
		w.mode = Window.MODE_WINDOWED
		w.size = want
		# macOS skips rendering an occluded window (stale screenshots): stay on top.
		w.always_on_top = true
		# macOS leaves fullscreen asynchronously: re-apply a few times.
		for i in 4:
			get_tree().create_timer(0.25 * (i + 1)).timeout.connect(func() -> void:
				w.mode = Window.MODE_WINDOWED
				w.size = want
				w.move_to_center())
	var view := OS.get_environment("QUEENS_VIEW_SIZE")
	if view.contains("x"):
		var p := view.split("x")
		var root := get_tree().root
		root.content_scale_mode = Window.CONTENT_SCALE_MODE_CANVAS_ITEMS
		root.content_scale_aspect = Window.CONTENT_SCALE_ASPECT_EXPAND
		root.content_scale_size = Vector2i(int(p[0]), int(p[1]))
