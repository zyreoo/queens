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

# Palette: "Pixel Classic" (docs/STYLE-PIXEL-CLASSIC.md). Keep in step with
# tools/build_theme.gd, which paints the theme's slabs from the same colours.
const COLOR_CREAM := Color("#F3EAD3")       # text, card stock
const COLOR_MUTED := Color("#A89F8A")       # secondary text
const COLOR_GOLD := Color("#D9A441")        # frames, primary button, headings
const COLOR_GOLD_LIGHT := Color("#F2C96B")
const COLOR_GOLD_DARK := Color("#8C5E1A")
const COLOR_RED := Color("#B5231F")         # red button / chip fill
const COLOR_RED_LIGHT := Color("#E0483A")   # red text and glows on dark ground
const COLOR_CRIMSON := Color("#8E1022")     # background paint
const COLOR_FELT := Color("#1F4B35")        # plaques
const COLOR_FELT_LIGHT := Color("#2C6449")
const COLOR_FELT_DARK := Color("#123022")
const COLOR_GREEN := Color("#3E9A5E")       # ready / ok
const COLOR_NAVY := Color("#1C2A5A")        # card back, ghost buttons, fields
const COLOR_NAVY_LIGHT := Color("#3A4D8F")
const COLOR_NAVY_DARK := Color("#111A3A")
const COLOR_BLUE := Color("#3F68C4")        # court-card blue: info, peek, secondary
const COLOR_INK := Color("#0A080E")         # outlines, hard shadows

# Semantic names used by the screens.
const COLOR_BG := COLOR_NAVY_DARK
const COLOR_PANEL := COLOR_FELT
const COLOR_ACCENT := COLOR_GOLD
const COLOR_TEXT := COLOR_CREAM
const COLOR_INFO := Color("#8FB0F0")        # light court blue: info text, peek glow
const COLOR_ERROR := Color("#FF9E8A")       # light coral: red *text* that reads on the crimson paint
const COLOR_OK := COLOR_GREEN
const COLOR_LIME := COLOR_GREEN             # alias kept for snap / bot code from main
const COLOR_CYAN := COLOR_BLUE              # alias kept for timer chips / bot chips from main

# Font sizes (multiples of 11, §3).
const FS_SMALL := 22
const FS_BODY := 33
const FS_HEADING := 44
const FS_BANNER := 66
const FS_LOGO := 88

const BUTTON_VARIANTS := {
	"gold": &"ButtonGold", "red": &"ButtonRed", "blue": &"ButtonBlue", "green": &"ButtonGreen",
	"ghost": &"ButtonGhost", "cyan": &"ButtonBlue",   # "cyan": pre-Pixel-Classic name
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


## Chunky pixel slab button. variant: "gold" (default), "red", "blue", "green", "ghost".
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


## Small pixel pill: the Canva chip sprite from the theme (Chip* variations,
## see tools/build_theme.gd), in the chip colour nearest `color`; the text is ink
## on light fills and cream on dark ones ("READY", "HOST", room codes).
static func chip(text: String, color: Color = COLOR_GOLD, font_size: int = FS_SMALL) -> PanelContainer:
	var p := PanelContainer.new()
	p.theme_type_variation = chip_variation(color)
	p.mouse_filter = Control.MOUSE_FILTER_IGNORE
	p.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	var l := Label.new()
	l.name = "Text"
	l.text = text
	l.theme_type_variation = &"ChipLabel"
	l.add_theme_font_size_override("font_size", font_size)
	l.add_theme_color_override("font_color", chip_text_color(chip_variation_color(color)))
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	p.add_child(l)
	p.resized.connect(func() -> void: p.pivot_offset = p.size / 2.0)
	return p


## Chip colours the theme has a Canva chip for; any other colour gets the nearest.
const CHIP_VARIANTS := {
	&"ChipGold": COLOR_GOLD,
	&"ChipRed": COLOR_RED,
	&"ChipGreen": COLOR_GREEN,
	&"ChipBlue": COLOR_BLUE,
	&"ChipMuted": COLOR_MUTED,
}


static func chip_variation(color: Color) -> StringName:
	var best := &"ChipGold"
	var best_d := INF
	for v: StringName in CHIP_VARIANTS:
		var c: Color = CHIP_VARIANTS[v]
		var d := Vector3(c.r - color.r, c.g - color.g, c.b - color.b).length_squared()
		if d < best_d:
			best_d = d
			best = v
	return best


## Recolour a chip made by chip(): sprite variation and text colour together.
static func set_chip_color(chip_node: PanelContainer, color: Color) -> void:
	chip_node.theme_type_variation = chip_variation(color)
	var l := chip_node.get_node_or_null("Text") as Label
	if l != null:
		l.add_theme_color_override("font_color", chip_text_color(chip_variation_color(color)))


static func chip_variation_color(color: Color) -> Color:
	return CHIP_VARIANTS[chip_variation(color)]


static func chip_text_color(fill: Color) -> Color:
	return COLOR_INK if fill.get_luminance() > 0.42 else COLOR_CREAM


## Turn countdown chip; set `active` on whoever must act (see countdown_chip.gd).
static func countdown_chip(color: Color = COLOR_GOLD, font_size: int = FS_SMALL) -> CountdownChipScript:
	var p := chip("0:00", color, font_size)
	p.set_script(CountdownChipScript)
	var c := p as CountdownChipScript
	c.calm_color = color
	c.urgent_color = COLOR_RED
	c.calm_variation = chip_variation(color)
	c.urgent_variation = chip_variation(COLOR_RED)
	c.calm_text = chip_text_color(chip_variation_color(color))
	c.urgent_text = chip_text_color(chip_variation_color(COLOR_RED))
	return c


## Felt plaque as a StyleBoxFlat, for plaques whose frame colour is animated at
## runtime (turn glow, away pulse). Static panels use the theme's PanelContainer
## (a crisper 9-slice with an ink outline) or a Panel* type variation instead.
## Pixel look: 45-degree stepped corners, 4 px frame, hard ink shadow down-right.
static func panel_style(color: Color = COLOR_PANEL, border: Color = COLOR_GOLD, border_width: int = 4) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = color
	sb.set_corner_radius_all(6)
	sb.corner_detail = 1
	sb.anti_aliasing = false
	sb.set_content_margin_all(18)
	sb.border_color = border
	sb.set_border_width_all(border_width)
	sb.shadow_color = Color(COLOR_INK, 0.85 * color.a)
	sb.shadow_size = 1
	sb.shadow_offset = Vector2(4, 4)
	return sb


## Plaque from the theme. variant: "" (felt/gold), "PanelGlow", "PanelAlert",
## "PanelNavy", "PanelNavyHot" (see tools/build_theme.gd).
static func panel(variant: StringName = &"") -> PanelContainer:
	var p := PanelContainer.new()
	if variant != &"":
		p.theme_type_variation = variant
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
	p.custom_minimum_size = Vector2(width, 0)
	center.add_child(p)
	var v := vbox(10)
	p.add_child(v)
	return v
