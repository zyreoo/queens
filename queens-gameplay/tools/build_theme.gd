extends SceneTree
## Generates res://theme/queens_theme.tres (the Balatro-style Queens theme).
## Run headless from the project folder:
##   Godot --headless --path . --script res://tools/build_theme.gd
## Self-contained on purpose: no preloads of game scripts (they need autoloads).

const OUT_PATH := "res://theme/queens_theme.tres"
const FONT_PATH := "res://assets/font/m6x11.ttf"

const TEXT := Color("#F3EFE4")
const MUTED := Color("#8FA39B")
const GOLD := Color("#FFC53D")
const RED := Color("#FF4B5C")
const CYAN := Color("#3BD6FF")
const GREEN := Color("#5CF59B")
const FELT := Color("#12332B")
const INK := Color("#06100F")
const BG_DEEP := Color("#0B1A20")

const FONT_SIZE := 33
const LIP := 5          # hard bottom shadow of buttons, px
const RADIUS := 10
const OUTLINE := 3      # ink outline on button text
const SHADOW := 3       # ink drop shadow on labels, px

var FELT_LIGHT := FELT.lightened(0.28)   # 2px panel borders
var FELT_DARK := FELT.darkened(0.45)     # field backgrounds
var GHOST_FACE := Color("#1E5446")
# Dark aurora variants for fields sitting on the purple menu panel.
const AURORA_DARK := Color("#15082E")
const PURPLE := Color("#7B2FFF")


func _init() -> void:
	var t := Theme.new()
	var font: Font = load(FONT_PATH)
	t.default_font = font
	t.default_font_size = FONT_SIZE

	_labels(t)
	_buttons(t)
	_fields(t)
	_panels(t)
	_lists(t)
	_check(t)
	_popup(t)
	_scroll(t)
	_dark_variants(t)

	var err := ResourceSaver.save(t, OUT_PATH)
	print("build_theme: saved %s (err %d)" % [OUT_PATH, err])
	quit(err)


# --- helpers -------------------------------------------------------------------

func _flat(bg: Color, radius := RADIUS) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = bg
	sb.set_corner_radius_all(radius)
	sb.corner_detail = 5
	sb.anti_aliasing = false
	return sb


func _empty(h := 0, v := 0) -> StyleBoxEmpty:
	var sb := StyleBoxEmpty.new()
	sb.content_margin_left = h
	sb.content_margin_right = h
	sb.content_margin_top = v
	sb.content_margin_bottom = v
	return sb


## Chunky button face: accent face, hard lip in `lip` colour below it.
## Pressed: the face drops into the lip (negative top expand + margin shift).
func _chunky(face: Color, lip: Color, pressed := false, h_margin := 22) -> StyleBoxFlat:
	var sb := _flat(face)
	sb.content_margin_left = h_margin
	sb.content_margin_right = h_margin
	if pressed:
		sb.expand_margin_top = -LIP
		sb.border_width_bottom = 0
		sb.content_margin_top = 6 + LIP
		sb.content_margin_bottom = 6
	else:
		sb.border_color = lip
		sb.border_width_bottom = LIP
		sb.content_margin_top = 6
		sb.content_margin_bottom = 6 + LIP
	return sb


func _disabled(c: Color) -> Color:
	var d := Color.from_hsv(c.h, c.s * 0.5, c.v * 0.85, 0.5)
	return d


func _button_type(t: Theme, type: String, face: Color, lip: Color, font_col: Color, hover_face: Color) -> void:
	t.set_stylebox("normal", type, _chunky(face, lip))
	t.set_stylebox("hover", type, _chunky(hover_face, lip))
	t.set_stylebox("pressed", type, _chunky(face.darkened(0.08), lip, true))
	t.set_stylebox("hover_pressed", type, _chunky(hover_face.darkened(0.04), lip, true))
	t.set_stylebox("disabled", type, _chunky(_disabled(face), _disabled(lip)))
	t.set_stylebox("focus", type, StyleBoxEmpty.new())
	for c in ["font_color", "font_hover_color", "font_pressed_color", "font_hover_pressed_color", "font_focus_color"]:
		t.set_color(c, type, font_col)
	t.set_color("font_disabled_color", type, Color(font_col, 0.55))
	t.set_color("font_outline_color", type, INK)
	t.set_constant("outline_size", type, OUTLINE)
	t.set_constant("h_separation", type, 10)


func _icon(rows: Array, palette: Dictionary, px: int) -> ImageTexture:
	var h := rows.size()
	var w: int = rows[0].length()
	var img := Image.create(w, h, false, Image.FORMAT_RGBA8)
	img.fill(Color(0, 0, 0, 0))
	for y in h:
		for x in w:
			var ch: String = rows[y][x]
			if palette.has(ch):
				img.set_pixel(x, y, palette[ch])
	img.resize(w * px, h * px, Image.INTERPOLATE_NEAREST)
	return ImageTexture.create_from_image(img)


# --- sections ------------------------------------------------------------------

func _labels(t: Theme) -> void:
	for type in ["Label", "TooltipLabel"]:
		t.set_color("font_color", type, TEXT)
		t.set_color("font_shadow_color", type, INK)
		t.set_constant("shadow_offset_x", type, SHADOW)
		t.set_constant("shadow_offset_y", type, SHADOW)
		t.set_constant("shadow_outline_size", type, 0)
		t.set_constant("outline_size", type, 0)
		t.set_constant("line_spacing", type, 2)
	t.set_font_size("font_size", "TooltipLabel", 22)

	t.set_color("default_color", "RichTextLabel", TEXT)
	t.set_color("font_shadow_color", "RichTextLabel", INK)
	t.set_constant("shadow_offset_x", "RichTextLabel", SHADOW)
	t.set_constant("shadow_offset_y", "RichTextLabel", SHADOW)
	t.set_constant("shadow_outline_size", "RichTextLabel", 0)

	# Variations used by UI.heading / banners.
	t.set_type_variation("HeadingLabel", "Label")
	t.set_color("font_color", "HeadingLabel", GOLD)
	t.set_font_size("font_size", "HeadingLabel", 44)
	t.set_type_variation("BannerLabel", "Label")
	t.set_font_size("font_size", "BannerLabel", 88)
	t.set_color("font_shadow_color", "BannerLabel", Color(0, 0, 0, 0))
	t.set_color("font_outline_color", "BannerLabel", INK)
	t.set_constant("outline_size", "BannerLabel", 20)
	t.set_type_variation("ChipLabel", "Label")
	t.set_font_size("font_size", "ChipLabel", 22)
	t.set_color("font_color", "ChipLabel", INK)
	t.set_color("font_shadow_color", "ChipLabel", Color(0, 0, 0, 0))


func _buttons(t: Theme) -> void:
	_button_type(t, "Button", GOLD, GOLD.darkened(0.45), TEXT, GOLD.lightened(0.18))
	for v in ["ButtonGold", "ButtonRed", "ButtonCyan", "ButtonGhost"]:
		t.set_type_variation(v, "Button")
	_button_type(t, "ButtonGold", GOLD, GOLD.darkened(0.45), TEXT, GOLD.lightened(0.18))
	_button_type(t, "ButtonRed", RED, RED.darkened(0.45), TEXT, RED.lightened(0.18))
	_button_type(t, "ButtonCyan", CYAN, CYAN.darkened(0.45), TEXT, CYAN.lightened(0.18))
	_button_type(t, "ButtonGhost", GHOST_FACE, FELT_DARK, TEXT, GHOST_FACE.lightened(0.12))

	# OptionButton / MenuButton: ghost chunky face, room for the arrow.
	for type in ["OptionButton", "MenuButton"]:
		_button_type(t, type, GHOST_FACE, FELT_DARK, TEXT, GHOST_FACE.lightened(0.12))
	var arrow := _icon([
		"#######",
		".#####.",
		"..###..",
		"...#...",
	], {"#": TEXT}, 3)
	t.set_icon("arrow", "OptionButton", arrow)
	t.set_constant("arrow_margin", "OptionButton", 14)
	t.set_constant("modulate_arrow", "OptionButton", 0)

	# LinkButton: plain coloured text.
	t.set_color("font_color", "LinkButton", CYAN)
	t.set_color("font_hover_color", "LinkButton", CYAN.lightened(0.3))
	t.set_color("font_pressed_color", "LinkButton", GOLD)
	t.set_stylebox("focus", "LinkButton", StyleBoxEmpty.new())


func _fields(t: Theme) -> void:
	_field_types(t, ["LineEdit", "TextEdit"], FELT_DARK, FELT_LIGHT)
	t.set_color("clear_button_color", "LineEdit", MUTED)
	t.set_color("clear_button_color_pressed", "LineEdit", GOLD)


## Text field styles for `types` with the given fill and border colours.
func _field_types(t: Theme, types: Array, fill: Color, border: Color) -> void:
	var normal := _flat(fill, 8)
	normal.border_color = border
	normal.set_border_width_all(2)
	normal.content_margin_left = 14
	normal.content_margin_right = 14
	normal.content_margin_top = 3
	normal.content_margin_bottom = 3
	normal.shadow_color = Color(INK, 0.8)
	normal.shadow_size = 1
	normal.shadow_offset = Vector2(0, 4)
	var focus := _flat(Color(0, 0, 0, 0), 8)
	focus.draw_center = false
	focus.border_color = GOLD
	focus.set_border_width_all(2)
	var ro := normal.duplicate() as StyleBoxFlat
	ro.bg_color = Color(fill, 0.6)
	ro.border_color = Color(border, 0.5)
	for type in types:
		t.set_stylebox("normal", type, normal)
		t.set_stylebox("focus", type, focus)
		t.set_stylebox("read_only", type, ro)
		t.set_color("font_color", type, TEXT)
		t.set_color("font_placeholder_color", type, Color(MUTED, 0.7))
		t.set_color("font_selected_color", type, INK)
		t.set_color("selection_color", type, Color(GOLD, 0.85))
		t.set_color("caret_color", type, GOLD)
		t.set_color("font_uneditable_color", type, Color(MUTED, 0.7))
		t.set_color("font_outline_color", type, INK)
		t.set_constant("outline_size", type, 0)
		t.set_constant("caret_width", type, 3)


func _panel_box() -> StyleBoxFlat:
	var sb := _flat(Color(FELT, 0.9), 12)
	sb.border_color = FELT_LIGHT
	sb.set_border_width_all(2)
	sb.set_content_margin_all(18)
	sb.shadow_color = Color(INK, 0.85)
	sb.shadow_size = 1
	sb.shadow_offset = Vector2(0, 8)
	return sb


func _panels(t: Theme) -> void:
	t.set_stylebox("panel", "PanelContainer", _panel_box())
	t.set_stylebox("panel", "Panel", _panel_box())

	var tip := _flat(INK, 8)
	tip.border_color = GOLD
	tip.set_border_width_all(2)
	tip.content_margin_left = 12
	tip.content_margin_right = 12
	tip.content_margin_top = 6
	tip.content_margin_bottom = 6
	t.set_stylebox("panel", "TooltipPanel", tip)

	for type in ["HSeparator", "VSeparator"]:
		var line := StyleBoxLine.new()
		line.color = FELT_LIGHT
		line.thickness = 2
		line.vertical = type == "VSeparator"
		t.set_stylebox("separator", type, line)
		t.set_constant("separation", type, 6)


func _lists(t: Theme) -> void:
	var panel := _flat(FELT_DARK, 8)
	panel.border_color = FELT_LIGHT
	panel.set_border_width_all(2)
	panel.set_content_margin_all(8)
	panel.shadow_color = Color(INK, 0.8)
	panel.shadow_size = 1
	panel.shadow_offset = Vector2(0, 4)
	t.set_stylebox("panel", "ItemList", panel)
	t.set_stylebox("focus", "ItemList", StyleBoxEmpty.new())
	var hov := _flat(Color(FELT_LIGHT, 0.35), 6)
	t.set_stylebox("hovered", "ItemList", hov)
	t.set_stylebox("hovered_selected", "ItemList", hov)
	t.set_stylebox("hovered_selected_focus", "ItemList", hov)
	var sel := _flat(Color(GOLD, 0.18), 6)
	sel.border_color = GOLD
	sel.set_border_width_all(2)
	t.set_stylebox("selected", "ItemList", sel)
	t.set_stylebox("selected_focus", "ItemList", sel)
	t.set_stylebox("cursor", "ItemList", StyleBoxEmpty.new())
	t.set_stylebox("cursor_unfocused", "ItemList", StyleBoxEmpty.new())
	t.set_color("font_color", "ItemList", TEXT)
	t.set_color("font_hovered_color", "ItemList", TEXT)
	t.set_color("font_selected_color", "ItemList", GOLD)
	t.set_color("font_hovered_selected_color", "ItemList", GOLD)
	t.set_color("font_outline_color", "ItemList", INK)
	t.set_color("guide_color", "ItemList", Color(0, 0, 0, 0))
	t.set_constant("outline_size", "ItemList", 0)
	t.set_constant("v_separation", "ItemList", 6)
	t.set_constant("h_separation", "ItemList", 10)
	t.set_constant("line_separation", "ItemList", 4)

	# Tree gets the same look (not used yet, cheap to cover).
	t.set_stylebox("panel", "Tree", panel)
	t.set_stylebox("focus", "Tree", StyleBoxEmpty.new())
	t.set_color("font_color", "Tree", TEXT)


func _check(t: Theme) -> void:
	_check_type(t, ["CheckBox", "CheckButton"], "CheckBox", FELT_LIGHT, FELT_DARK)


## Checkbox styles + icons for `types`; icons go on `icon_type`.
func _check_type(t: Theme, types: Array, icon_type: String, box_border: Color, box_fill: Color) -> void:
	var box_pal := {"B": box_border, "i": box_fill}
	var on_pal := {"B": GOLD.darkened(0.45), "G": GOLD, "K": INK}
	var off := _icon([
		"BBBBBBBB",
		"BiiiiiiB",
		"BiiiiiiB",
		"BiiiiiiB",
		"BiiiiiiB",
		"BiiiiiiB",
		"BiiiiiiB",
		"BBBBBBBB",
	], box_pal, 3)
	var on := _icon([
		"BBBBBBBB",
		"BGGGGGGB",
		"BGGGGGKB",
		"BGGGGKKB",
		"BKGGKKGB",
		"BKKKKGGB",
		"BGKKGGGB",
		"BBBBBBBB",
	], on_pal, 3)
	var off_dis := _icon([
		"BBBBBBBB", "B......B", "B......B", "B......B",
		"B......B", "B......B", "B......B", "BBBBBBBB",
	], {"B": Color(box_border, 0.5)}, 3)
	for type in types:
		for s in ["normal", "hover", "pressed", "hover_pressed", "disabled", "focus"]:
			t.set_stylebox(s, type, _empty(4, 4))
		t.set_color("font_color", type, TEXT)
		t.set_color("font_hover_color", type, GOLD)
		t.set_color("font_pressed_color", type, TEXT)
		t.set_color("font_hover_pressed_color", type, GOLD)
		t.set_color("font_focus_color", type, TEXT)
		t.set_color("font_disabled_color", type, Color(TEXT, 0.45))
		t.set_color("font_outline_color", type, INK)
		t.set_constant("outline_size", type, OUTLINE)
		t.set_constant("h_separation", type, 10)
	for n in ["checked", "radio_checked"]:
		t.set_icon(n, icon_type, on)
	for n in ["unchecked", "radio_unchecked"]:
		t.set_icon(n, icon_type, off)
	for n in ["checked_disabled", "radio_checked_disabled"]:
		t.set_icon(n, icon_type, off_dis)
	for n in ["unchecked_disabled", "radio_unchecked_disabled"]:
		t.set_icon(n, icon_type, off_dis)


func _popup(t: Theme) -> void:
	var panel := _flat(FELT_DARK, 8)
	panel.border_color = FELT_LIGHT
	panel.set_border_width_all(2)
	panel.set_content_margin_all(6)
	panel.shadow_color = Color(INK, 0.85)
	panel.shadow_size = 1
	panel.shadow_offset = Vector2(0, 6)
	t.set_stylebox("panel", "PopupMenu", panel)
	t.set_stylebox("panel", "PopupPanel", panel)
	var hov := _flat(GOLD, 6)
	t.set_stylebox("hover", "PopupMenu", hov)
	t.set_color("font_color", "PopupMenu", TEXT)
	t.set_color("font_hover_color", "PopupMenu", INK)
	t.set_color("font_disabled_color", "PopupMenu", Color(TEXT, 0.4))
	t.set_color("font_outline_color", "PopupMenu", INK)
	t.set_constant("outline_size", "PopupMenu", 0)
	t.set_constant("v_separation", "PopupMenu", 8)
	t.set_constant("item_start_padding", "PopupMenu", 10)
	t.set_constant("item_end_padding", "PopupMenu", 10)
	var sep := StyleBoxLine.new()
	sep.color = FELT_LIGHT
	sep.thickness = 2
	t.set_stylebox("separator", "PopupMenu", sep)
	var dot := _icon(["..##..", ".####.", "######", "######", ".####.", "..##.."], {"#": GOLD}, 2)
	var no_dot := _icon(["......"], {}, 2)
	t.set_icon("radio_checked", "PopupMenu", dot)
	t.set_icon("radio_unchecked", "PopupMenu", no_dot)


func _scroll(t: Theme) -> void:
	for type in ["VScrollBar", "HScrollBar"]:
		var track := _flat(Color(INK, 0.5), 6)
		track.set_content_margin_all(3)
		t.set_stylebox("scroll", type, track)
		t.set_stylebox("scroll_focus", type, track)
		var grab := _flat(FELT_LIGHT, 6)
		t.set_stylebox("grabber", type, grab)
		var grab_hi := _flat(GOLD.darkened(0.2), 6)
		t.set_stylebox("grabber_highlight", type, grab_hi)
		t.set_stylebox("grabber_pressed", type, _flat(GOLD, 6))


## Dark aurora variants for the purple menu panel: fill #15082E, border #7B2FFF at 40%.
## Use with theme_type_variation = "LineEditDark" / "OptionButtonDark" / "CheckBoxDark".
func _dark_variants(t: Theme) -> void:
	var border := Color(PURPLE, 0.4)
	t.set_type_variation("LineEditDark", "LineEdit")
	_field_types(t, ["LineEditDark"], AURORA_DARK, border)
	t.set_type_variation("OptionButtonDark", "OptionButton")
	_button_type(t, "OptionButtonDark", AURORA_DARK, border, TEXT, AURORA_DARK.lightened(0.10))
	for sb_name in ["normal", "hover", "disabled"]:
		var sb := t.get_stylebox(sb_name, "OptionButtonDark") as StyleBoxFlat
		sb.set_border_width_all(2)
		sb.border_width_bottom = LIP
	t.set_type_variation("CheckBoxDark", "CheckBox")
	_check_type(t, ["CheckBoxDark"], "CheckBoxDark", border, AURORA_DARK)
