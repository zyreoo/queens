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
##
## Shader uniforms worth tuning: speed, spin, twist, noise_scale, weight_b,
## weight_c, vignette_strength (0.6), vignette_radius, grain (0.025).

const SHADER := preload("res://shaders/table_background.gdshader")
const MOOD_DURATION := 0.6
const PULSE_IN := 0.08
const PULSE_OUT := 0.32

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
	resized.connect(_on_resized)
	_on_resized()


func _process(delta: float) -> void:
	# Advance the shared clock once per frame, however many instances exist.
	var frame := Engine.get_process_frames()
	if frame != _shared_frame:
		_shared_frame = frame
		_shared_time += delta * speed_scale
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


func set_shader_param(param: StringName, value: Variant) -> void:
	_mat.set_shader_parameter(param, value)
