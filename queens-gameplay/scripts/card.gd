extends Control
## One card on screen: visuals and mouse input only. No game rules, no
## networking. The owner (HandView) decides what clicks and drops mean.
##
## Movement: the root glides toward `home_position` every frame (_process).
## All "juice" (idle bob and sway, hover lift and tilt, scale, flip, shake,
## fly spin) is applied to the child `Visual`, so the root's rect (the hit
## area) stays still and owners may still scale/rotate the root themselves.
##
## Layers (back to front, inside Visual): Shadow (ink, offset grows with
## lift), Face (card_tilt shader: fake-3D tilt, specular, edge glow, flash,
## desaturate), Foil (foil shader, J/Q/K face up only).
##
## Edge glow precedence: set_glow() colour > selected (gold, pulsing) >
## highlighted (soft gold) > J/Q/K accent (face up).

signal clicked(card: Control)
signal drag_moved(card: Control, global_pos: Vector2)
signal dropped(card: Control, global_pos: Vector2)

const BACK_TEXTURE_PATH := "res://assets/card_back-export.png"
const TILT_SHADER := preload("res://shaders/card_tilt.gdshader")
const FOIL_SHADER := preload("res://shaders/foil.gdshader")
const Device = preload("res://scripts/device.gd")

const FOLLOW_SPEED := 14.0
const DRAG_FOLLOW := 22.0
const BOB_SPEED := 2.0
const BOB_AMPLITUDE := 5.0
const SWAY_RAD := 0.02618  # 1.5 deg
const HOVER_LIFT := 18.0
const HOVER_SCALE := 1.08
const DRAG_SCALE := 1.12
const DRAG_ROT_FACTOR := 0.000349  # 0.02 deg per px/s, in radians
const MAX_DRAG_ROT := 0.261799  # 15 deg
const SHADOW_MIN := 4.0  # 2 art px at the 160x240 deck scale
const SHADOW_MAX := 12.0
const FLIP_BUMP := 10.0
const SHAKE_PX := 8.0
const SHAKE_HZ := 40.0
const FLY_TIME := 0.3
const GHOSTS := 3

const COLOR_GOLD := Color("#D9A441")      # Pixel Classic (UI.COLOR_GOLD)
const COLOR_RED := Color("#E0483A")       # UI.COLOR_RED_LIGHT
const COLOR_INK := Color("#0A080E")       # UI.COLOR_INK
# Court edge-glow accents in the deck palette (docs/CARD-ART-STUDY.md): J blue, Q gold, K crimson.
const COLOR_COURT_J := Color("#2E4FA3")
const COLOR_COURT_Q := Color("#D9A441")
const COLOR_COURT_K := Color("#C41E2A")
const NO_GLOW := Color(0, 0, 0, 0)

const U_TILT := &"tilt"
const U_SPEC := &"spec_strength"
const U_SWEEP := &"sweep"
const U_GLOW := &"glow_color"
const U_GLOW_W := &"glow_width"
const U_PULSE := &"glow_pulse"
const U_DESAT := &"desaturate"
const U_FLASH := &"flash_color"
const U_RECT := &"card_rect"
const U_ASPECT := &"aspect"
const U_INTENSITY := &"intensity"

static var _texture_cache: Dictionary = {}
static var _rect_cache: Dictionary = {}  # Texture2D -> Vector4 (opaque bbox in UV)
## Mobile quality (Effects.lite): cards that look the same share one material, so
## they can be drawn together. Key: every uniform that is not per-frame.
static var _shared_mats: Dictionary = {}

var card_id := ""
var suit := ""
var rank := 0
var face_up := false

## Can be dragged (to play it).
var draggable := false
## Emits `clicked` on a short click (initial selection, King reveal).
var clickable := false
## Lifted and glowing gold to show it is selected.
var selected := false:
	set(v):
		selected = v
		_refresh_state()
## Greyed out while an action on it waits for the server.
var pending := false:
	set(v):
		pending = v
		_refresh_state()
## Soft gold outline (e.g. the card drawn this turn, drop targets).
var highlighted := false:
	set(v):
		highlighted = v
		_refresh_state()

var home_position := Vector2.ZERO
var bob_enabled := false
var bob_phase := 0.0

var _pressing := false
var _dragging := false
var _press_pos := Vector2.ZERO
var _drag_offset := Vector2.ZERO
var _drag_target := Vector2.ZERO
var _hovered := false
var _mouse_local := Vector2.ZERO  # last mouse position seen by _gui_input
var _time := 0.0
var _snapped := false
var _phase_assigned := false
var _flying := false

# Animated values, combined in _process onto Visual.
var _hover_scale := 1.0
var _scale_target := 1.0
var _punch := 1.0
var _flip_x := 1.0
var _flip_bump := 0.0
var _flip_midpoint_pending := false
var _shake := 0.0
var _shake_time := 0.0
var _drag_rot := 0.0
var _spin := 0.0
var _lift := 0.0
var _bob_w := 0.0
var _idle_strength := 1.0
var _tilt := Vector2.ZERO
var _vel := Vector2.ZERO
var _prev_gpos := Vector2.ZERO

# What the shaders currently have (to skip redundant uniform writes).
var _tilt_sent := Vector2(99, 99)
var _spec_sent := -1.0
var _glow_sent := Color(-1, -1, -1, -1)
var _glow_override := NO_GLOW
var _shown_face := -1  # -1 nothing yet, 0 back, 1 face
var _has_card := false  # set_card() ran at least once (arms the auto-flip)
var _is_foil := false
var _mod_sent := Color(-1, -1, -1, -1)

var _scale_tw: Tween
var _flip_tw: Tween
var _punch_tw: Tween
var _shake_tw: Tween
var _rot_tw: Tween
var _sweep_tw: Tween
var _fly_tw: Tween

var _face_mat: ShaderMaterial
var _foil_mat: ShaderMaterial
var _ghosts: Array[TextureRect] = []

@onready var _visual: Control = $Visual
@onready var _shadow: TextureRect = $Visual/Shadow
@onready var _face: TextureRect = $Visual/Face
@onready var _foil: TextureRect = $Visual/Foil


func _ready() -> void:
	# card.tscn carries editor defaults; size comes from the owner via setup().
	custom_minimum_size = Vector2.ZERO
	focus_mode = Control.FOCUS_NONE
	for n: Control in [_visual, _shadow, _face, _foil]:
		n.mouse_filter = Control.MOUSE_FILTER_IGNORE
	# One material per card (uniforms are per card).
	_face_mat = ShaderMaterial.new()
	_face_mat.shader = TILT_SHADER
	_face.material = _face_mat
	_foil_mat = ShaderMaterial.new()
	_foil_mat.shader = FOIL_SHADER
	# Low on purpose: the Pixel Classic courts sit on cream stock and a strong
	# rainbow washes their red/gold/blue costumes out.
	_foil_mat.set_shader_parameter(U_INTENSITY, 0.1)
	_foil.material = _foil_mat
	# Hard black shadow, down-right (the sprites carry no shadow of their own).
	_shadow.self_modulate = Color(0, 0, 0, 0.9)
	for i in GHOSTS:
		var g := TextureRect.new()
		g.top_level = true
		g.visible = false
		g.mouse_filter = Control.MOUSE_FILTER_IGNORE
		g.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		g.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		# Top-level items hang off the canvas root, so use an absolute z just
		# under a flying card (z 100).
		g.z_as_relative = false
		g.z_index = 99
		add_child(g)
		_ghosts.append(g)
	mouse_entered.connect(_on_mouse_entered)
	mouse_exited.connect(func() -> void:
		_hovered = false
		_retarget_scale())
	Effects.settings_changed.connect(_on_setting_changed)
	resized.connect(_layout_layers)
	_layout_layers()
	_apply_texture()
	_refresh_interaction()
	_refresh_state()
	_prev_gpos = global_position


func setup(card_size: Vector2) -> void:
	# Clear any minimum size first, or `size` is clamped to it.
	custom_minimum_size = Vector2.ZERO
	scale = Vector2.ONE
	size = card_size
	pivot_offset = card_size / 2.0
	if is_node_ready():
		_layout_layers()


## data: {id, suit?, rank?}. A card without suit/rank is shown face down.
## If the card is already on screen and its face_up state changes, it flips.
func set_card(data: Dictionary) -> void:
	card_id = str(data.get("id", ""))
	var s: Variant = data.get("suit", "")
	var r: Variant = data.get("rank", 0)
	suit = "" if s == null else str(s)
	rank = 0 if r == null else int(r)
	face_up = rank > 0 and not suit.is_empty()
	if not _phase_assigned and bob_phase == 0.0 and not card_id.is_empty():
		_phase_assigned = true
		bob_phase = float(absi(card_id.hash()) % 6283) / 1000.0
	var armed := _has_card
	_has_card = true
	if not is_node_ready():
		return
	if _flip_midpoint_pending:
		return  # the running flip swaps to the current face at its midpoint
	var want := 1 if face_up else 0
	if armed and _shown_face != -1 and want != _shown_face and is_visible_in_tree():
		play_flip()
	else:
		_apply_texture()


func set_interaction(can_drag: bool, can_click: bool) -> void:
	draggable = can_drag
	clickable = can_click
	_refresh_interaction()
	# Keys and pads reach exactly the cards a click would work on.
	focus_mode = Control.FOCUS_ALL if can_click else Control.FOCUS_NONE


## Jump to home_position without gliding (for freshly created cards).
func snap_home() -> void:
	position = home_position
	_snapped = true


## The card was placed by its owner (e.g. at the deck); glide from there.
func mark_placed() -> void:
	_snapped = true


func is_dragging() -> bool:
	return _dragging


## Cancel a drag in progress (e.g. the turn ended while dragging).
func cancel_drag() -> void:
	_pressing = false
	if _dragging:
		_end_drag()


# --- juice API -------------------------------------------------------------

## Fake-3D flip: squash scale.x to 0, swap to the current face/back, unsquash
## with overshoot. Also bumps the card up 10 px.
func play_flip() -> void:
	if not is_node_ready():
		return
	if _flip_tw:
		_flip_tw.kill()
	_flip_midpoint_pending = true
	_flip_tw = create_tween()
	_flip_tw.tween_property(self, "_flip_x", 0.0, 0.12).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN)
	_flip_tw.parallel().tween_property(self, "_flip_bump", FLIP_BUMP, 0.12).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
	_flip_tw.tween_callback(func() -> void:
		_flip_midpoint_pending = false
		_apply_texture())
	_flip_tw.tween_property(self, "_flip_x", 1.0, 0.15).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	_flip_tw.parallel().tween_property(self, "_flip_bump", 0.0, 0.15).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN)


## Invalid action: ±8 px horizontal decaying shake (0.3 s) with a red flash.
func play_shake() -> void:
	if not is_node_ready():
		return
	if _shake_tw:
		_shake_tw.kill()
	_shake = 1.0
	_shake_time = 0.0
	_shake_tw = create_tween()
	_shake_tw.tween_property(self, "_shake", 0.0, 0.3)
	_shake_tw.parallel().tween_method(_set_flash, 1.0, 0.0, 0.3).set_ease(Tween.EASE_IN)


## Fly to `global_pos` (the card's new top-left global position) in 0.3 s
## with one full turn and a 3-ghost fading trail, then land with a scale
## punch. Home gliding is suspended during the flight; on landing
## home_position becomes the landing spot (so the card stays there) and
## `on_done` is called last, so the owner may reparent or free the card.
func play_fly_to(global_pos: Vector2, on_done: Callable = Callable()) -> void:
	if not is_node_ready():
		if on_done.is_valid():
			on_done.call()
		return
	cancel_drag()
	if _fly_tw:
		_fly_tw.kill()
	_flying = true
	z_index = 100
	_spin = 0.0
	_fly_tw = create_tween()
	_fly_tw.tween_property(self, "global_position", global_pos, FLY_TIME).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_IN_OUT)
	_fly_tw.parallel().tween_property(self, "_spin", TAU, FLY_TIME).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_IN_OUT)
	for i in GHOSTS:
		_fly_tw.parallel().tween_callback(_drop_ghost.bind(i)).set_delay(0.05 + 0.07 * i)
	_fly_tw.tween_callback(_on_fly_landed.bind(on_done))


## Landing scale punch 1.15 -> 1.0.
func play_land() -> void:
	if _punch_tw:
		_punch_tw.kill()
	_punch = 1.15
	_punch_tw = create_tween()
	_punch_tw.tween_property(self, "_punch", 1.0, 0.25).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)


## Edge glow colour (alpha = strength). Color(0,0,0,0) clears it, and the
## state glows (selected / highlighted / J-Q-K accent) apply again.
func set_glow(color: Color) -> void:
	_glow_override = color
	_refresh_state()


## Scales idle bob, sway and idle tilt (0 = still, 1 = default).
func set_idle_strength(f: float) -> void:
	_idle_strength = maxf(0.0, f)


# --- per frame ---------------------------------------------------------------

func _process(delta: float) -> void:
	_time += delta
	if not _snapped:
		snap_home()
	var interactive := draggable or clickable

	# Root position: drag follow with lag, else glide home.
	if _dragging:
		global_position = global_position.lerp(_drag_target, 1.0 - exp(-DRAG_FOLLOW * delta))
	elif not _flying:
		position = position.lerp(home_position, 1.0 - exp(-FOLLOW_SPEED * delta))
	if delta > 0.0:
		var v := (global_position - _prev_gpos) / delta
		_vel = _vel.lerp(v, 1.0 - exp(-16.0 * delta))
	_prev_gpos = global_position

	var hover := _hovered and interactive and not _dragging

	# Idle bob weight fades in/out so toggling never pops.
	var bob_on := bob_enabled and not pending and not _dragging and not _flying
	_bob_w = move_toward(_bob_w, 1.0 if bob_on else 0.0, delta * 3.0)
	var idle := _bob_w * _idle_strength
	var bob_y := sin(_time * BOB_SPEED + bob_phase) * BOB_AMPLITUDE * idle
	var sway := sin(_time * BOB_SPEED * 0.73 + bob_phase * 1.7) * SWAY_RAD * idle

	# Lift (hover / selected / drag).
	var lift_target := HOVER_LIFT if (selected or hover or _dragging) else 0.0
	_lift = lerpf(_lift, lift_target, 1.0 - exp(-18.0 * delta))

	# Drag rotation follows horizontal velocity.
	if _dragging:
		var rot_target := clampf(_vel.x * DRAG_ROT_FACTOR, -MAX_DRAG_ROT, MAX_DRAG_ROT)
		_drag_rot = lerpf(_drag_rot, rot_target, 1.0 - exp(-20.0 * delta))

	# Shake.
	var shake_x := 0.0
	if _shake > 0.0:
		_shake_time += delta
		shake_x = sin(_shake_time * TAU * SHAKE_HZ) * SHAKE_PX * _shake

	var s := _hover_scale * _punch
	_visual.position = Vector2(shake_x, bob_y - _lift - _flip_bump)
	_visual.scale = Vector2(s * _flip_x, s)
	_visual.rotation = _drag_rot + sway + _spin

	var lift_t := clampf(_lift / HOVER_LIFT, 0.0, 1.0)
	var off := lerpf(SHADOW_MIN, SHADOW_MAX, lift_t)
	_shadow.position = Vector2(off, off)

	# Tilt toward the cursor (hover), with velocity (drag), or a slow idle drift.
	var tilt_target := Vector2.ZERO
	if _dragging:
		tilt_target = (-_vel * 0.0008).clamp(Vector2(-0.7, -0.7), Vector2(0.7, 0.7))
	elif hover:
		var half := size * 0.5
		tilt_target = ((_mouse_local - half) / half).clamp(-Vector2.ONE, Vector2.ONE)
	elif idle > 0.0:
		tilt_target = Vector2(sin(_time * 1.1 + bob_phase), cos(_time * 0.83 + bob_phase * 0.7)) * 0.12 * idle
	_tilt = _tilt.lerp(tilt_target, 1.0 - exp(-14.0 * delta))
	if _tilt.distance_squared_to(_tilt_sent) > 0.00008 and not Effects.lite:
		_tilt_sent = _tilt
		_face_mat.set_shader_parameter(U_TILT, _tilt)
		if _is_foil:
			_foil_mat.set_shader_parameter(U_TILT, _tilt)

	var spec := 0.32 if (hover or _dragging) else 0.1
	if spec != _spec_sent:
		_spec_sent = spec
		_face_mat.set_shader_parameter(U_SPEC, spec)

	# Root self_modulate (used by owners, e.g. discard shading) + pending fade.
	var m := self_modulate
	if pending:
		m.a *= 0.7
	if m != _mod_sent:
		_mod_sent = m
		_visual.modulate = m


# --- input -------------------------------------------------------------------

func _gui_input(event: InputEvent) -> void:
	if clickable and event.is_action_pressed("ui_accept"):
		clicked.emit(self)
		accept_event()
		return
	if event is InputEventMouseMotion:
		_mouse_local = (event as InputEventMouseMotion).position
	if not (draggable or clickable):
		return
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		var mb := event as InputEventMouseButton
		if mb.pressed:
			_pressing = true
			_press_pos = mb.global_position
			_drag_offset = global_position - mb.global_position
		elif _pressing:
			_pressing = false
			if _dragging:
				_end_drag()
				dropped.emit(self, mb.global_position)
			elif clickable and _is_click(mb):
				clicked.emit(self)
		accept_event()
	elif event is InputEventMouseMotion and _pressing:
		var mm := event as InputEventMouseMotion
		if not _dragging and draggable and _press_pos.distance_to(mm.global_position) > Device.drag_threshold():
			_start_drag()
		if _dragging:
			_drag_target = mm.global_position + _drag_offset
			drag_moved.emit(self, mm.global_position)
		accept_event()


## Fingers wobble: on a touch screen a press on a card that cannot be dragged
## counts as long as it ends on the card.
func _is_click(mb: InputEventMouseButton) -> bool:
	if Device.is_tap(_press_pos, mb.global_position):
		return true
	return Device.is_touch() and not draggable and Rect2(Vector2.ZERO, size).has_point(mb.position)


func _start_drag() -> void:
	_dragging = true
	z_index = 100
	if _rot_tw:
		_rot_tw.kill()
	_retarget_scale()


func _end_drag() -> void:
	_dragging = false
	if not _flying:
		z_index = 0
	_retarget_scale()
	if _rot_tw:
		_rot_tw.kill()
	_rot_tw = create_tween()
	_rot_tw.tween_property(self, "_drag_rot", 0.0, 0.45).set_trans(Tween.TRANS_ELASTIC).set_ease(Tween.EASE_OUT)


func _on_mouse_entered() -> void:
	_hovered = true
	_mouse_local = get_local_mouse_position()
	if not (draggable or clickable):
		return
	_retarget_scale()
	# One specular sweep across the card.
	if _sweep_tw:
		_sweep_tw.kill()
	_sweep_tw = create_tween()
	_sweep_tw.tween_method(_set_sweep, -1.6, 1.6, 0.45).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)


func _retarget_scale() -> void:
	var target := 1.0
	if _dragging:
		target = DRAG_SCALE
	elif _hovered and (draggable or clickable):
		target = HOVER_SCALE
	if is_equal_approx(target, _scale_target):
		return
	_scale_target = target
	if not is_node_ready():
		_hover_scale = target
		return
	if _scale_tw:
		_scale_tw.kill()
	_scale_tw = create_tween()
	_scale_tw.tween_property(self, "_hover_scale", target, 0.2).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)


func _refresh_interaction() -> void:
	if draggable or clickable:
		mouse_filter = Control.MOUSE_FILTER_STOP
		mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	else:
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		mouse_default_cursor_shape = Control.CURSOR_ARROW
		_hovered = false
		cancel_drag()
	_retarget_scale()


# --- visuals -----------------------------------------------------------------

func _layout_layers() -> void:
	if not is_node_ready():
		return
	pivot_offset = size / 2.0
	_visual.size = size
	_visual.pivot_offset = size / 2.0
	for n: Control in [_shadow, _face, _foil]:
		n.size = size
	_shadow.position = Vector2(SHADOW_MIN, SHADOW_MIN)


func _refresh_state() -> void:
	if not is_node_ready():
		return
	var glow := NO_GLOW
	var width := 0.07
	var pulse := 0.0
	if _glow_override.a > 0.0:
		glow = _glow_override
		width = 0.08
	elif selected:
		glow = COLOR_GOLD
		width = 0.09
		pulse = 1.0
	elif highlighted:
		glow = Color(COLOR_GOLD, 0.6)
		width = 0.05
	elif _is_foil:
		glow = Color(_accent_for(rank), 0.7)
		width = 0.06
	if glow != _glow_sent:
		_glow_sent = glow
		_face_mat.set_shader_parameter(U_GLOW, glow)
		_face_mat.set_shader_parameter(U_GLOW_W, width)
		_face_mat.set_shader_parameter(U_PULSE, pulse)
	_face_mat.set_shader_parameter(U_DESAT, 0.6 if pending else 0.0)
	_face.material = _shared_material(glow, width, pulse) if Effects.lite else _face_mat
	_foil.visible = _is_foil and not Effects.lite


func _on_setting_changed(setting_name: String, _value: Variant) -> void:
	if setting_name == "quality":
		_set_flash(0.0)
		_face.self_modulate = Color.WHITE
		_refresh_state()


## The shared material for this look, created the first time it is needed. Never
## write per-card values (tilt, sweep, flash) to it.
func _shared_material(glow: Color, width: float, pulse: float) -> ShaderMaterial:
	var rect: Variant = _face_mat.get_shader_parameter(U_RECT)
	var aspect: Variant = _face_mat.get_shader_parameter(U_ASPECT)
	var key := [glow, width, pulse, pending, rect, aspect]
	var mat: ShaderMaterial = _shared_mats.get(key)
	if mat == null:
		mat = ShaderMaterial.new()
		mat.shader = TILT_SHADER
		mat.set_shader_parameter(U_GLOW, glow)
		mat.set_shader_parameter(U_GLOW_W, width)
		mat.set_shader_parameter(U_PULSE, pulse)
		mat.set_shader_parameter(U_DESAT, 0.6 if pending else 0.0)
		mat.set_shader_parameter(U_SPEC, 0.0)
		if rect != null:
			mat.set_shader_parameter(U_RECT, rect)
			mat.set_shader_parameter(U_ASPECT, aspect)
		_shared_mats[key] = mat
	return mat


func _apply_texture() -> void:
	if not is_node_ready():
		return
	var tex: Texture2D = _texture_for(suit, rank) if face_up else _load_cached(BACK_TEXTURE_PATH)
	_shown_face = 1 if face_up else 0
	if _face.texture != tex:
		_face.texture = tex
		_shadow.texture = tex
		_foil.texture = tex
		_face_mat.set_shader_parameter(U_RECT, _opaque_rect(tex))
		var aspect := 1.5
		if tex != null and tex.get_width() > 0:
			aspect = float(tex.get_height()) / float(tex.get_width())
		_face_mat.set_shader_parameter(U_ASPECT, aspect)
		_foil_mat.set_shader_parameter(U_ASPECT, aspect)
	_is_foil = face_up and rank >= 11 and rank <= 13
	if _is_foil:
		_foil_mat.set_shader_parameter(U_TILT, _tilt)
	_refresh_state()


func _set_flash(v: float) -> void:
	if Effects.lite:
		_face.self_modulate = Color.WHITE.lerp(COLOR_RED, v * 0.65)
		return
	_face_mat.set_shader_parameter(U_FLASH, Color(COLOR_RED, v))


func _set_sweep(v: float) -> void:
	_face_mat.set_shader_parameter(U_SWEEP, v)


func _drop_ghost(i: int) -> void:
	if i >= _ghosts.size():
		return
	var g := _ghosts[i]
	var xf := _visual.get_global_transform()
	var gs := xf.get_scale()
	g.texture = _face.texture
	g.size = size * gs
	g.pivot_offset = g.size * 0.5
	g.global_position = xf * (size * 0.5) - g.size * 0.5
	g.rotation = xf.get_rotation()
	g.modulate = Color(1, 1, 1, 0.4)
	g.visible = true
	var tw := g.create_tween()
	tw.tween_property(g, "modulate:a", 0.0, 0.22)
	tw.tween_callback(g.hide)


func _on_fly_landed(on_done: Callable) -> void:
	_flying = false
	_spin = 0.0
	if not _dragging:
		z_index = 0
	home_position = position
	_snapped = true
	play_land()
	if on_done.is_valid():
		on_done.call()


static func _accent_for(card_rank: int) -> Color:
	match card_rank:
		11:
			return COLOR_COURT_J
		12:
			return COLOR_COURT_Q
		13:
			return COLOR_COURT_K
	return NO_GLOW


static func face_path(card_suit: String, card_rank: int) -> String:
	# good_cards/ files are named "<Suit> <rank>.png", e.g. "Hearts 12.png".
	return "res://good_cards/%s %d.png" % [card_suit.capitalize(), card_rank]


static func _texture_for(card_suit: String, card_rank: int) -> Texture2D:
	var path := face_path(card_suit, card_rank)
	if not ResourceLoader.exists(path):
		push_warning("Missing card texture %s" % path)
		return _load_cached(BACK_TEXTURE_PATH)
	return _load_cached(path)


static func _load_cached(path: String) -> Texture2D:
	if not _texture_cache.has(path):
		_texture_cache[path] = load(path)
	return _texture_cache[path]


## Opaque bounding box of a texture in UV space (cached), used by the edge glow.
static func _opaque_rect(tex: Texture2D) -> Vector4:
	if tex == null:
		return Vector4(0, 0, 1, 1)
	if _rect_cache.has(tex):
		return _rect_cache[tex]
	var r := Vector4(0.14, 0.1033, 0.86, 0.8967)
	var img := tex.get_image()
	if img != null and not img.is_empty():
		if img.is_compressed():
			img.decompress()
		var used := img.get_used_rect()
		if used.size.x > 0 and used.size.y > 0:
			var w := float(img.get_width())
			var h := float(img.get_height())
			r = Vector4(used.position.x / w, used.position.y / h, used.end.x / w, used.end.y / h)
	_rect_cache[tex] = r
	return r
