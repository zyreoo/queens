extends Control
## TableBackground: the living, swirling table behind every screen.
##
## A full-rect Control (mouse_filter IGNORE) holding one ColorRect with
## res://shaders/table_background.gdshader: liquid-paint marbling in the Pixel
## Classic palette (docs/STYLE-PIXEL-CLASSIC.md), slowly drifting on a loop of
## `period` seconds, plus vignette and faint grain. Every screen creates one
## and calls apply_preset(<screen>). Procedural, canvas_item only: safe on
## gl_compatibility (~0.6 ms a frame at 1920x1080 on an M2 with the painted tiles; see
## docs/screenshots/backgrounds/README.md).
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
##       "table"  PRESET_TABLE   crimson / navy marble, near-black veins (the reference)
##       "menu"   PRESET_MENU    same family, navy dominant, a touch lighter
##       "lobby"  PRESET_LOBBY   navy marble with teal-ink threads
##       "result" PRESET_RESULT  crimson marble with gold veins
##       "default" PRESET_DEFAULT the original dark swirl (style 0)
##   e.g.  var bg := TableBackground.create(); add_child(bg); bg.apply_preset("menu", 0.0)
##
## Look: each marble preset uses a painted seamless tile (assets/backgrounds/
## marble_<preset>.png, Canva art from assets/raw/backgrounds/ processed by
## tools/make_bg_tiles.py) as its colour and vein source (tex_mix 1); the shader
## drifts and domain-warps its UVs (tex_scale, tex_warp, drift, period) and grades
## it (tex_gain, tex_sat). Switching presets cross-fades the tiles. With tex_mix 0
## the procedural marble below is used instead (same palette, no texture).
## Shader uniforms worth tuning (procedural marble, style 1, tex_mix 0): col_a / col_b (the two paints),
## col_c (accent threads), ink (pools), vein_color (seams), balance (share of
## col_b), pools, period (s per drift loop), drift, marble_scale, flow_angle,
## flow_stretch, warp, paint_gain, paint_light, vein_px, streak_count,
## quant_levels, quant_mix, paper, max_lightness, vignette_strength, grain.
## Swirl (style 0): speed, spin, twist, noise_scale, weight_b, weight_c.
## The clock runs at speed_scale * Effects.motion_scale * Effects.speed: reduce
## motion (0.3) slows the drift, motion_scale 0 freezes it (grain included),
## game speed 2x / 4x speeds it up. Mood and pulse still play when frozen.

const SHADER := preload("res://shaders/table_background.gdshader")
## Painted marble tiles (Canva, see tools/make_bg_tiles.py), one per preset.
const TEX_TABLE := preload("res://assets/backgrounds/marble_table.png")
const TEX_MENU := preload("res://assets/backgrounds/marble_menu.png")
const TEX_LOBBY := preload("res://assets/backgrounds/marble_lobby.png")
const TEX_RESULT := preload("res://assets/backgrounds/marble_result.png")
const MOOD_DURATION := 0.6
const PULSE_IN := 0.08
const PULSE_OUT := 0.32
const PALETTE_DURATION := 0.8
## lcm(44, 50, 56) = 15400 s (~4.3 h): the clock wraps here without a visible jump
## in the marble (the old swirl, style 0, still jumps once per wrap).
const WRAP_SECONDS := 15400.0

## Shader defaults: the original dark swirl (style 0).
const PRESET_DEFAULT := {
	"col_a": Color("#0B1A20"), "col_b": Color("#0F3A2E"), "col_c": Color("#2A1A2E"),
	"ink": Color("#06100F"), "vein_color": Color("#07070D"), "style": 0.0,
	"max_lightness": 0.35, "vignette_strength": 0.6, "balance": 0.5, "pools": 0.22,
	"paint_gain": 1.0, "paint_light": 0.75, "streak_strength": 0.7, "vein_strength": 0.9,
	"vein_px": 1.6, "period": 50.0,
	"tex_mix": 0.0,
}
## Pixel Classic marble (docs/concept/pixel-classic-table.png): crimson #8E1022 and
## navy #152040 paints, near-black seams and pools, thin crimson threads in the navy.
## Every marble preset sets the same keys so tweening between them is complete.
const PRESET_TABLE := {
	"col_a": Color("#152040"), "col_b": Color("#8E1022"), "col_c": Color("#C8142A"),
	"ink": Color("#0A0A14"), "vein_color": Color("#07070D"), "style": 1.0,
	"max_lightness": 0.42, "vignette_strength": 0.38, "balance": 0.56, "pools": 0.22,
	"paint_gain": 1.0, "paint_light": 0.95, "streak_strength": 0.7, "vein_strength": 0.9,
	"vein_px": 1.6, "period": 50.0,
	"paint_tex": TEX_TABLE, "tex_mix": 1.0, "tex_gain": 1.05, "tex_sat": 0.95,
}
## Menu: same family, navy dominant and a touch lighter.
const PRESET_MENU := {
	"col_a": Color("#1B2C5C"), "col_b": Color("#8E1022"), "col_c": Color("#C8142A"),
	"ink": Color("#0B0E1C"), "vein_color": Color("#07070D"), "style": 1.0,
	"max_lightness": 0.44, "vignette_strength": 0.4, "balance": 0.3, "pools": 0.16,
	"paint_gain": 1.06, "paint_light": 0.8, "streak_strength": 0.75, "vein_strength": 0.85,
	"vein_px": 1.6, "period": 56.0,
	"paint_tex": TEX_MENU, "tex_mix": 1.0, "tex_gain": 1.0, "tex_sat": 0.95,
}
## Lobby: navy with a teal-ink accent (no crimson).
const PRESET_LOBBY := {
	"col_a": Color("#152040"), "col_b": Color("#0F3F4A"), "col_c": Color("#2A9A92"),
	"ink": Color("#060B14"), "vein_color": Color("#05070C"), "style": 1.0,
	"max_lightness": 0.4, "vignette_strength": 0.45, "balance": 0.35, "pools": 0.2,
	"paint_gain": 1.05, "paint_light": 0.8, "streak_strength": 0.6, "vein_strength": 0.9,
	"vein_px": 1.6, "period": 56.0,
	"paint_tex": TEX_LOBBY, "tex_mix": 1.0, "tex_gain": 1.0, "tex_sat": 1.0,
}
## Result: crimson with gold veins.
const PRESET_RESULT := {
	"col_a": Color("#4E0A16"), "col_b": Color("#8E1022"), "col_c": Color("#D9A441"),
	"ink": Color("#12060A"), "vein_color": Color("#D9A441"), "style": 1.0,
	"max_lightness": 0.5, "vignette_strength": 0.45, "balance": 0.6, "pools": 0.18,
	"paint_gain": 1.05, "paint_light": 0.8, "streak_strength": 0.55, "vein_strength": 0.8,
	"vein_px": 1.8, "period": 44.0,
	"paint_tex": TEX_RESULT, "tex_mix": 1.0, "tex_gain": 0.85, "tex_sat": 1.0,
}
const PRESETS := {
	"default": PRESET_DEFAULT, "menu": PRESET_MENU, "lobby": PRESET_LOBBY,
	"table": PRESET_TABLE, "result": PRESET_RESULT,
}

## Multiplies the shared animation clock (0 pauses the drift). With several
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
	# Start on the table marble; screens apply their own preset right after.
	for k in PRESET_TABLE:
		_mat.set_shader_parameter(k, PRESET_TABLE[k])
	_rect = ColorRect.new()
	_rect.name = "Swirl"
	_rect.color = Color("#152040")  # navy, shown if the shader fails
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
		var rate := speed_scale
		if fx != null:
			rate *= maxf(0.0, float(fx.get("motion_scale"))) * maxf(0.0, float(fx.get("speed")))
		_shared_time += delta * rate
		# Keep float precision on the GPU. The marble loops every `period` s, so
		# wrap on a multiple of every preset's period (44, 50, 56 s): no jump.
		if _shared_time > WRAP_SECONDS:
			_shared_time -= WRAP_SECONDS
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
	values = values.duplicate()
	# A new paint tile cross-fades from the current one (textures cannot tween).
	var new_tex: Variant = values.get("paint_tex")
	values.erase("paint_tex")
	var cur_tex: Variant = _mat.get_shader_parameter("paint_tex")
	var fade: bool = new_tex != null and new_tex != cur_tex and cur_tex != null \
		and duration > 0.0 and is_inside_tree()
	if new_tex != null:
		if fade:
			_mat.set_shader_parameter("paint_tex_prev", cur_tex)
			_mat.set_shader_parameter("tex_fade", 0.0)
		_mat.set_shader_parameter("paint_tex", new_tex)
	if duration <= 0.0 or not is_inside_tree():
		_mat.set_shader_parameter("tex_fade", 1.0)
		for k in values:
			_mat.set_shader_parameter(k, values[k])
		return
	_palette_tween = create_tween().set_parallel(true)
	if fade:
		_palette_tween.tween_method(func(v: float) -> void: _mat.set_shader_parameter("tex_fade", v),
			0.0, 1.0, duration).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	else:
		_mat.set_shader_parameter("tex_fade", 1.0)
	for k in values:
		var from: Variant = _mat.get_shader_parameter(k)
		if from == null:
			from = values[k]
		var key: StringName = k
		_palette_tween.tween_method(func(v: Variant) -> void: _mat.set_shader_parameter(key, v),
			from, values[k], duration).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)


func set_shader_param(param: StringName, value: Variant) -> void:
	_mat.set_shader_parameter(param, value)
