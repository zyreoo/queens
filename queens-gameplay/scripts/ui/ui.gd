extends RefCounted
## Small helpers to build UI in code. Usage: const UI = preload("res://scripts/ui/ui.gd")
## Look & feel lives in res://theme/queens_theme.tres (built by tools/build_theme.gd);
## these helpers only pick variants, sizes and colours from the palette.

const FONT_PATH := "res://assets/font/m6x11.ttf"
const THEME_PATH := "res://theme/queens_theme.tres"

const JuicyLabelScript = preload("res://scripts/ui/juicy_label.gd")
const ScoreCounterScript = preload("res://scripts/ui/score_counter.gd")
const BannerScript = preload("res://scripts/ui/banner.gd")
const CountdownChipScript = preload("res://scripts/ui/countdown_chip.gd")

# Palette (docs/ART-DIRECTION.md §2).
const COLOR_BG_DEEP := Color("#0B1A20")
const COLOR_BG_GREEN := Color("#0F3A2E")
const COLOR_BG_WARM := Color("#2A1A2E")
const COLOR_FELT := Color("#12332B")
const COLOR_FELT_LIGHT := Color(0.3308, 0.424, 0.4014)   # FELT.lightened(0.28): 2px borders
const COLOR_INK := Color("#06100F")
const COLOR_GOLD := Color("#FFC53D")
const COLOR_RED := Color("#FF4B5C")
const COLOR_CYAN := Color("#3BD6FF")
const COLOR_MAGENTA := Color("#E05BFF")
const COLOR_GREEN := Color("#5CF59B")
# Vividness mandate (docs/ART-DIRECTION.md §0): per-screen background palettes.
const COLOR_PURPLE := Color("#7B2FFF")
const COLOR_PINK := Color("#FF2E97")
const COLOR_TEAL := Color("#14E0C8")
const COLOR_LIME := Color("#B4FF3C")
const COLOR_ORANGE := Color("#FF8A1F")
const COLOR_AURORA_DARK := Color("#15082E")

# Legacy names used by the screens (kept, retuned to the palette).
const COLOR_BG := COLOR_BG_DEEP
const COLOR_PANEL := Color(0.0706, 0.2, 0.1686, 0.9)   # felt @ 0.9
const COLOR_ACCENT := COLOR_GOLD
const COLOR_TEXT := Color("#F3EFE4")
const COLOR_MUTED := Color("#8FA39B")
const COLOR_ERROR := COLOR_RED
const COLOR_OK := COLOR_GREEN

# Font sizes (multiples of 11, §3).
const FS_SMALL := 22
const FS_BODY := 33
const FS_HEADING := 44
const FS_BANNER := 66
const FS_LOGO := 88

const BUTTON_VARIANTS := {
	"gold": &"ButtonGold", "red": &"ButtonRed", "cyan": &"ButtonCyan", "ghost": &"ButtonGhost",
}

static var _theme: Theme


static func make_theme() -> Theme:
	if _theme == null:
		_theme = load(THEME_PATH)
	if _theme == null:   # theme missing: fall back to font only
		_theme = Theme.new()
		_theme.default_font = load(FONT_PATH)
		_theme.default_font_size = FS_BODY
	return _theme


## Label with the theme's ink drop shadow.
static func label(text: String, font_size: int = FS_BODY, color: Color = COLOR_TEXT) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", font_size)
	l.add_theme_color_override("font_color", color)
	return l


## Gold heading (44 by default).
static func heading(text: String, font_size: int = FS_HEADING, color: Color = COLOR_GOLD) -> Label:
	var l := label(text, font_size, color)
	l.theme_type_variation = &"HeadingLabel"
	return l


## A Label that punches when set_text_juicy() changes it (see juicy_label.gd).
static func juicy_label(text: String = "", font_size: int = FS_BODY, color: Color = COLOR_TEXT) -> JuicyLabelScript:
	var l := JuicyLabelScript.new()
	l.text = text
	l.add_theme_font_size_override("font_size", font_size)
	l.add_theme_color_override("font_color", color)
	return l


## A number label that counts with count_to() (see score_counter.gd).
static func score_counter(value: int = 0, font_size: int = FS_HEADING, color: Color = COLOR_GOLD) -> ScoreCounterScript:
	var s := ScoreCounterScript.new()
	s.value = value
	s.text = str(value)
	s.add_theme_font_size_override("font_size", font_size)
	s.add_theme_color_override("font_color", color)
	return s


## Full-rect banner overlay added to `parent`; shake moves `parent` unless told otherwise.
static func banner(parent: Node, shake_target: Node = null) -> BannerScript:
	var b := BannerScript.new()
	parent.add_child(b)
	b.shake_target = shake_target if shake_target != null else parent
	return b


## Chunky button. variant: "gold" (default), "red", "cyan", "ghost".
static func button(text: String, on_pressed: Callable, font_size: int = FS_BODY, variant: String = "gold") -> Button:
	var b := Button.new()
	b.text = text
	b.theme_type_variation = BUTTON_VARIANTS.get(variant, &"ButtonGold")
	b.add_theme_font_size_override("font_size", font_size)
	b.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	if on_pressed.is_valid():
		b.pressed.connect(on_pressed)
	b.pivot_offset = Vector2.ZERO
	b.resized.connect(func() -> void: b.pivot_offset = b.size / 2.0)
	Effects.add_button_effects(b)
	return b


## Small rounded tag: coloured fill, ink text, darker lip ("READY", "HOST", "LAST ROUND").
static func chip(text: String, color: Color = COLOR_GOLD, font_size: int = FS_SMALL) -> PanelContainer:
	var p := PanelContainer.new()
	var sb := StyleBoxFlat.new()
	sb.bg_color = color
	sb.set_corner_radius_all(8)
	sb.corner_detail = 4
	sb.anti_aliasing = false
	sb.border_color = color.darkened(0.45)
	sb.border_width_bottom = 3
	sb.content_margin_left = 10
	sb.content_margin_right = 10
	sb.content_margin_top = 2
	sb.content_margin_bottom = 4
	p.add_theme_stylebox_override("panel", sb)
	p.mouse_filter = Control.MOUSE_FILTER_IGNORE
	p.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	var l := Label.new()
	l.name = "Text"
	l.text = text
	l.theme_type_variation = &"ChipLabel"
	l.add_theme_font_size_override("font_size", font_size)
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	p.add_child(l)
	p.resized.connect(func() -> void: p.pivot_offset = p.size / 2.0)
	return p


## Turn countdown chip; set `active` on whoever must act (see countdown_chip.gd).
static func countdown_chip(color: Color = COLOR_GOLD, font_size: int = FS_SMALL) -> CountdownChipScript:
	var p := chip("0:00", color, font_size)
	p.set_script(CountdownChipScript)
	var c := p as CountdownChipScript
	c.calm_color = color
	c.urgent_color = COLOR_RED
	return c


## Felt panel: 2px lighter border, hard ink shadow below.
static func panel_style(color: Color = COLOR_PANEL, border: Color = COLOR_FELT_LIGHT, border_width: int = 2) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = color
	sb.set_corner_radius_all(12)
	sb.corner_detail = 5
	sb.anti_aliasing = false
	sb.set_content_margin_all(18)
	sb.border_color = border
	sb.set_border_width_all(border_width)
	sb.shadow_color = Color(COLOR_INK, 0.85 * color.a)
	sb.shadow_size = 1
	sb.shadow_offset = Vector2(0, 8)
	return sb


static func panel(color: Color = COLOR_PANEL) -> PanelContainer:
	var p := PanelContainer.new()
	p.add_theme_stylebox_override("panel", panel_style(color))
	return p


static func vbox(separation: int = 14) -> VBoxContainer:
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", separation)
	return v


static func hbox(separation: int = 14) -> HBoxContainer:
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", separation)
	return h


static func background() -> ColorRect:
	var bg := ColorRect.new()
	bg.color = COLOR_BG
	bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	return bg


## A PanelContainer centered in `parent`, holding a VBox; returns the VBox.
static func centered_column(parent: Control, width: float) -> VBoxContainer:
	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	parent.add_child(center)
	var p := PanelContainer.new()
	var sb := panel_style()
	sb.set_content_margin_all(14)
	p.add_theme_stylebox_override("panel", sb)
	p.custom_minimum_size = Vector2(width, 0)
	center.add_child(p)
	var v := vbox(10)
	p.add_child(v)
	return v
