extends RefCounted
## Small helpers to build UI in code. Usage: const UI = preload("res://scripts/ui/ui.gd")

const FONT_PATH := "res://assets/font/m6x11.ttf"

const COLOR_BG := Color(0.07, 0.24, 0.16)
const COLOR_PANEL := Color(0.05, 0.12, 0.09, 0.92)
const COLOR_ACCENT := Color(1.0, 0.82, 0.3)
const COLOR_TEXT := Color(0.95, 0.95, 0.92)
const COLOR_MUTED := Color(0.7, 0.75, 0.7)
const COLOR_ERROR := Color(1.0, 0.45, 0.4)
const COLOR_OK := Color(0.55, 0.95, 0.55)


static func make_theme() -> Theme:
	var theme := Theme.new()
	var font: Font = load(FONT_PATH)
	if font != null:
		theme.default_font = font
	theme.default_font_size = 28
	return theme


static func label(text: String, font_size: int = 28, color: Color = COLOR_TEXT) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", font_size)
	l.add_theme_color_override("font_color", color)
	return l


static func button(text: String, on_pressed: Callable, font_size: int = 30) -> Button:
	var b := Button.new()
	b.text = text
	b.add_theme_font_size_override("font_size", font_size)
	b.custom_minimum_size = Vector2(0, 52)
	b.pressed.connect(on_pressed)
	b.pivot_offset = Vector2.ZERO
	b.resized.connect(func() -> void: b.pivot_offset = b.size / 2.0)
	Effects.add_button_effects(b)
	return b


static func panel_style(color: Color = COLOR_PANEL, border: Color = Color(0, 0, 0, 0), border_width: int = 0) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = color
	sb.set_corner_radius_all(12)
	sb.set_content_margin_all(18)
	sb.border_color = border
	sb.set_border_width_all(border_width)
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
	var p := panel()
	p.custom_minimum_size = Vector2(width, 0)
	center.add_child(p)
	var v := vbox()
	p.add_child(v)
	return v
