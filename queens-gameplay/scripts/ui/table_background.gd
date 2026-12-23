extends Control
## TableBackground: the living, swirling table behind every screen.
##
## A full-rect Control (mouse_filter IGNORE) holding one ColorRect with
## res://shaders/table_background.gdshader: a slow vortex of bg_deep / bg_green /
## bg_warm blended by domain-warped value noise, a strong vignette and faint
## film grain. Procedural, canvas_item only: safe on gl_compatibility.
##
## Usage (no class_name, follow the project's preload pattern):
##   const TableBackground = preload("res://scripts/ui/table_background.gd")
##   add_child(TableBackground.create())   # add it first, it fills the parent
##
## API
##   static create() -> Control         new full-rect background
##   set_mood(color, strength)          tween a persistent tint (0 = off), 0.6 s
##   clear_mood()                       same as set_mood(current, 0)
##   pulse(color)                       0.4 s flash on top of the mood, then back
##   set_shader_param(name, value)      direct access to any uniform
##   var speed_scale: float             multiplies animation time (1 = default)
##   set_palette(a, b, c)               tween the three hues (dark -> bright), 0.8 s
##   apply_preset(name_or_dict)         tween palette + style + tuning, 0.8 s:
##       "menu"   PRESET_MENU    purple / magenta over aurora dark, lava lamp
##       "lobby"  PRESET_LOBBY   teal / cyan / lime over dark, lava lamp
##       "table"  PRESET_TABLE   felt green / teal / a little gold, lava lamp
##       "result" PRESET_RESULT  magenta / orange / gold burst, lava lamp
##       "default" PRESET_DEFAULT the original dark swirl (style 0)
##   e.g.  var bg := TableBackground.create(); add_child(bg); bg.apply_preset("menu", 0.0)
##
## Shader uniforms worth tuning: style (0 swirl .. 1 lava lamp), speed, spin,
## twist, noise_scale, weight_b, weight_c, lava_speed, lava_q, lava_dark,
## lava_intensity, max_lightness, vignette_strength (0.6), vignette_radius,
## grain (0.025). With Effects.motion_scale < 1 (reduce motion) the clock slows.

const SHADER := preload("res://shaders/table_background.gdshader")
const MOOD_DURATION := 0.6
const PULSE_IN := 0.08
const PULSE_OUT := 0.32
const PALETTE_DURATION := 0.8

## Shader defaults: the original dark swirl.
const PRESET_DEFAULT := {
	"col_a": Color("#0B1A20"), "col_b": Color("#0F3A2E"), "col_c": Color("#2A1A2E"),
	"ink": Color("#06100F"), "style": 0.0, "max_lightness": 0.35,
	"vignette_strength": 0.6, "lava_q": Vector2(0.55, 0.85), "lava_dark": 0.3,
	"lava_intensity": 0.85, "lava_speed": 0.35,
}
## Menu: electric purple -> magenta aurora on a deep violet ground.
const PRESET_MENU := {
	"col_a": Color("#15082E"), "col_b": Color("#7B2FFF"), "col_c": Color("#FF2E97"),
	"ink": Color("#0A0418"), "style": 1.0, "max_lightness": 0.55,
	"vignette_strength": 0.45, "lava_q": Vector2(0.62, 0.86), "lava_dark": 0.3,
	"lava_intensity": 0.9, "lava_speed": 0.35,
}
## Lobby: teal / cyan / lime waves over dark.
const PRESET_LOBBY := {
	"col_a": Color("#14E0C8"), "col_b": Color("#3BD6FF"), "col_c": Color("#B4FF3C"),
	"ink": Color("#04161C"), "style": 1.0, "max_lightness": 0.46,
	"vignette_strength": 0.45, "lava_q": Vector2(0.6, 0.86), "lava_dark": 0.32,
	"lava_intensity": 0.58, "lava_speed": 0.35,
}
## Table: deep felt green, teal light, a little gold (cards must stay readable).
const PRESET_TABLE := {
	"col_a": Color("#0F3A2E"), "col_b": Color("#14E0C8"), "col_c": Color("#FFC53D"),
	"ink": Color("#06100F"), "style": 1.0, "max_lightness": 0.42,
	"vignette_strength": 0.5, "lava_q": Vector2(0.7, 0.93), "lava_dark": 0.3,
	"lava_intensity": 0.6, "lava_speed": 0.3,
}
## Result: magenta / orange / gold burst.
const PRESET_RESULT := {
	"col_a": Color("#E05BFF"), "col_b": Color("#FF8A1F"), "col_c": Color("#FFC53D"),
	"ink": Color("#1A0820"), "style": 1.0, "max_lightness": 0.5,
	"vignette_strength": 0.45, "lava_q": Vector2(0.58, 0.84), "lava_dark": 0.3,
	"lava_intensity": 0.68, "lava_speed": 0.45,
}
const PRESETS := {
	"default": PRESET_DEFAULT, "menu": PRESET_MENU, "lobby": PRESET_LOBBY,
	"table": PRESET_TABLE, "result": PRESET_RESULT,
}

## Multiplies the shared animation clock (0 pauses the swirl). With several
## live instances the one processed first in a frame decides the step.
var speed_scale := 1.0

## One clock shared by every TableBackground, so switching screens (each adds
## its own background) continues the same swirl instead of jumping.
static var _shared_time := 0.0
static var _shared_frame := -1

var _rect: ColorRect
var _mat: ShaderMaterial
var _mood_tween: Tween
var _pulse_tween: Tween
var _palette_tween: Tween


static func create() -> Control:
	var bg: Control = (load("res://scripts/ui/table_background.gd") as GDScript).new()
	bg.name = "TableBackground"
	return bg


func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_mat = ShaderMaterial.new()
	_mat.shader = SHADER
	# Set explicitly: get_shader_parameter() returns null for untouched uniforms.
	_mat.set_shader_parameter("mood_color", Color(1.0, 0.773, 0.239))
	_mat.set_shader_parameter("mood_strength", 0.0)
	_mat.set_shader_parameter("flash_color", Color(1.0, 0.294, 0.361))
	_mat.set_shader_parameter("flash_strength", 0.0)
	for k in PRESET_DEFAULT:
		_mat.set_shader_parameter(k, PRESET_DEFAULT[k])
	_rect = ColorRect.new()
	_rect.name = "Swirl"
	_rect.color = Color(0.043, 0.102, 0.125)  # bg_deep, shown if the shader fails
	_rect.material = _mat
	_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_rect.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(_rect)
	if _shared_frame < 0:
		_shared_time = randf() * 200.0  # random start per app launch
		_shared_frame = Engine.get_process_frames()
	_mat.set_shader_parameter("t", _shared_time)


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	preload("res://scripts/ui/background_cache.gd").attach(self, _rect)  # mobile quality
	resized.connect(_on_resized)
	_on_resized()


func _process(delta: float) -> void:
	# Advance the shared clock once per frame, however many instances exist.
	var frame := Engine.get_process_frames()
	if frame != _shared_frame:
		_shared_frame = frame
		var fx := get_node_or_null("/root/Effects")
		var calm: float = 1.0 if fx == null else 0.4 + 0.6 * float(fx.get("motion_scale"))
		_shared_time += delta * speed_scale * calm
		# Keep float precision on the GPU (one visible jump every ~2.8 h).
		if _shared_time > 10000.0:
			_shared_time -= 10000.0
	_mat.set_shader_parameter("t", _shared_time)


func _on_resized() -> void:
	_mat.set_shader_parameter("rect_size", size if size.x > 0.0 else Vector2(1920, 1080))


## Tween a persistent tint over the table, e.g. gold on your turn, red on the
## last round. strength 0..1 (0.5 is clearly visible, 1 is strong).
func set_mood(color: Color, strength: float) -> void:
	if _mood_tween != null and _mood_tween.is_valid():
		_mood_tween.kill()
	var from_color: Color = _mat.get_shader_parameter("mood_color")
	var from_strength: float = _mat.get_shader_parameter("mood_strength")
	if from_strength <= 0.001:
		from_color = color  # fade in from nothing in the new colour
	_mood_tween = create_tween().set_parallel(true)
	_mood_tween.tween_method(func(c: Color) -> void: _mat.set_shader_parameter("mood_color", c),
		from_color, color, MOOD_DURATION).set_trans(Tween.TRANS_SINE)
	_mood_tween.tween_method(func(s: float) -> void: _mat.set_shader_parameter("mood_strength", s),
		from_strength, clampf(strength, 0.0, 1.0), MOOD_DURATION).set_trans(Tween.TRANS_SINE)


func clear_mood() -> void:
	set_mood(_mat.get_shader_parameter("mood_color"), 0.0)


## Quick flash (0.4 s) of `color` over the table, then back to the mood.
func pulse(color: Color) -> void:
	if _pulse_tween != null and _pulse_tween.is_valid():
		_pulse_tween.kill()
	_mat.set_shader_parameter("flash_color", color)
	var setter := func(s: float) -> void: _mat.set_shader_parameter("flash_strength", s)
	var from: float = _mat.get_shader_parameter("flash_strength")
	_pulse_tween = create_tween()
	_pulse_tween.tween_method(setter, from, 1.0, PULSE_IN).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
	_pulse_tween.tween_method(setter, 1.0, 0.0, PULSE_OUT).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN)


## Tween the three hues (darkest / mid / brightest band) over 0.8 s.
func set_palette(a: Color, b: Color, c: Color, duration := PALETTE_DURATION) -> void:
	_tween_params({"col_a": a, "col_b": b, "col_c": c}, duration)


## Tween to a named preset ("menu", "lobby", "table", "result", "default") or a
## Dictionary of uniform -> value. duration 0 applies it instantly.
func apply_preset(preset: Variant, duration := PALETTE_DURATION) -> void:
	var d: Dictionary = preset if preset is Dictionary else PRESETS.get(str(preset), {})
	if d.is_empty():
		push_warning("TableBackground: unknown preset %s" % str(preset))
		return
	_tween_params(d, duration)


func _tween_params(values: Dictionary, duration: float) -> void:
	if _palette_tween != null and _palette_tween.is_valid():
		_palette_tween.kill()
	if duration <= 0.0 or not is_inside_tree():
		for k in values:
			_mat.set_shader_parameter(k, values[k])
		return
	_palette_tween = create_tween().set_parallel(true)
	for k in values:
		var from: Variant = _mat.get_shader_parameter(k)
		if from == null:
			from = values[k]
		var key: StringName = k
		_palette_tween.tween_method(func(v: Variant) -> void: _mat.set_shader_parameter(key, v),
			from, values[k], duration).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)


func set_shader_param(param: StringName, value: Variant) -> void:
	_mat.set_shader_parameter(param, value)
