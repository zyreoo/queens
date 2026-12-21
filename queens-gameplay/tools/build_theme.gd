extends SceneTree
## Generates res://theme/queens_theme.tres: the "Pixel Classic" Queens theme
## (docs/STYLE-PIXEL-CLASSIC.md, reference docs/concept/pixel-classic-table.png).
## Run headless from the project folder:
##   Godot --headless --path . --script res://tools/build_theme.gd
## Self-contained on purpose: no preloads of game scripts (they need autoloads).
##
## Every slab (button, plaque, field) is painted here pixel by pixel into a small
## image at "art" resolution, scaled PX times with nearest filtering and used as
## a 9-slice StyleBoxTexture, so corners are notched pixel steps, the bevel and
## lip are crisp 1-art-px lines and shadows are hard. 1 art px = PX screen px.
## Keep the colours in step with COLOR_* in scripts/ui/ui.gd.

const OUT_PATH := "res://theme/queens_theme.tres"
const FONT_PATH := "res://assets/font/m6x11.ttf"

const PX := 2                    # screen px per art px

# Palette (STYLE-PIXEL-CLASSIC.md).
const CREAM := Color("#F3EAD3")
const MUTED := Color("#A89F8A")
const GOLD := Color("#D9A441")
const GOLD_LIGHT := Color("#F2C96B")
const GOLD_DARK := Color("#8C5E1A")
const RED := Color("#B5231F")
const RED_LIGHT := Color("#E0483A")
const RED_DARK := Color("#6E1210")
const FELT := Color("#1F4B35")
const FELT_LIGHT := Color("#2C6449")
const FELT_DARK := Color("#123022")
const GREEN := Color("#3E9A5E")
const NAVY := Color("#1C2A5A")
const NAVY_LIGHT := Color("#3A4D8F")
const NAVY_DARK := Color("#111A3A")
const BLUE := Color("#3F68C4")
const INK := Color("#0A080E")

const FONT_SIZE := 33
const LIP := 2          # art px of button lip (the slab's dark base)
const OUTLINE := 3      # ink outline on button text, screen px
const SHADOW := 3       # ink drop shadow on labels, screen px

var _cache := {}        # identical slabs share one resource (keeps the .tres small)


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


# --- pixel painter -------------------------------------------------------------

func _canvas(w: int, h: int) -> Image:
	var img := Image.create(w, h, false, Image.FORMAT_RGBA8)
	img.fill(Color(0, 0, 0, 0))
	return img


## Filled rect with stepped ("notched") corners: `notch` px cut on each corner.
func _box(img: Image, x: int, y: int, w: int, h: int, col: Color, notch := 0) -> void:
	for yy in h:
		for xx in w:
			var dy := mini(yy, h - 1 - yy)
			var dx := mini(xx, w - 1 - xx)
			if dx + dy < notch:
				continue
			img.set_pixel(x + xx, y + yy, col)


func _hline(img: Image, x: int, y: int, w: int, col: Color) -> void:
	for xx in w:
		img.set_pixel(x + xx, y, col)


func _vline(img: Image, x: int, y: int, h: int, col: Color) -> void:
	for yy in h:
		img.set_pixel(x, y + yy, col)


func _tex(img: Image) -> ImageTexture:
	img.resize(img.get_width() * PX, img.get_height() * PX, Image.INTERPOLATE_NEAREST)
	return ImageTexture.create_from_image(img)


## StyleBoxTexture from an art-px image; margins in art px, content in screen px.
## `ex_r`/`ex_b`: art px of hard shadow that hangs outside the control rect.
func _nine(img: Image, m_l: int, m_t: int, m_r: int, m_b: int,
		c_h: int, c_t: int, c_b: int, ex_r := 0, ex_b := 0) -> StyleBoxTexture:
	var sb := StyleBoxTexture.new()
	sb.texture = _tex(img)
	sb.texture_margin_left = m_l * PX
	sb.texture_margin_top = m_t * PX
	sb.texture_margin_right = m_r * PX
	sb.texture_margin_bottom = m_b * PX
	sb.expand_margin_right = ex_r * PX
	sb.expand_margin_bottom = ex_b * PX
	sb.content_margin_left = c_h
	sb.content_margin_right = c_h
	sb.content_margin_top = c_t
	sb.content_margin_bottom = c_b
	return sb


func _empty(h := 0, v := 0) -> StyleBoxEmpty:
	var sb := StyleBoxEmpty.new()
	sb.content_margin_left = h
	sb.content_margin_right = h
	sb.content_margin_top = v
	sb.content_margin_bottom = v
	return sb


func _icon(rows: Array, palette: Dictionary, px: int) -> ImageTexture:
	var h := rows.size()
	var w: int = rows[0].length()
	var img := _canvas(w, h)
	for y in h:
		for x in w:
			var ch: String = rows[y][x]
			if palette.has(ch):
				img.set_pixel(x, y, palette[ch])
	img.resize(w * px, h * px, Image.INTERPOLATE_NEAREST)
	return ImageTexture.create_from_image(img)


# --- slabs ---------------------------------------------------------------------

## Chunky pixel button slab (art px): ink outline with notched corners, a face
## sitting on a darker lip, 1 px cream bevel top/left, a shade line bottom/right,
## optional 1 px `ring` (ghost buttons: gold), hard ink shadow down-right.
## Pressed: the face drops LIP px onto the base, the lip disappears.
func _slab(face: Color, lip: Color, ring: Color, pressed: bool) -> StyleBoxTexture:
	var key := "slab%s%s%s%s" % [face, lip, ring, pressed]
	if not _cache.has(key):
		_cache[key] = _paint_slab(face, lip, ring, pressed)
	return _cache[key]


func _paint_slab(face: Color, lip: Color, ring: Color, pressed: bool) -> StyleBoxTexture:
	const W := 16
	const H := 16
	var img := _canvas(W + 1, H + 1)
	var top := LIP if pressed else 0
	var bh := H - top                                    # box height (outline incl.)
	_box(img, 1, top + 1, W, bh, Color(INK, 0.75), 2)   # hard shadow (+1, +1)
	_box(img, 0, top, W, bh, INK, 2)                     # outline
	var face_h := bh - 2 - (0 if pressed else LIP)
	if not pressed:
		_box(img, 1, top + 1, W - 2, bh - 2, lip, 1)    # lip (shows below the face)
	var fx := 1
	var fy := top + 1
	var fw := W - 2
	if ring.a > 0.0:
		_box(img, fx, fy, fw, face_h, ring, 1)
		fx += 1
		fy += 1
		fw -= 2
		face_h -= 2
	_box(img, fx, fy, fw, face_h, face, 1)
	var bevel := face.lerp(CREAM, 0.55)
	var shade := face.darkened(0.18)
	_hline(img, fx + 1, fy, fw - 2, bevel)               # top bevel
	_vline(img, fx, fy + 1, face_h - 2, bevel)           # left bevel
	_hline(img, fx + 1, fy + face_h - 1, fw - 2, shade)  # bottom shade
	_vline(img, fx + fw - 1, fy + 1, face_h - 2, shade)  # right shade
	var inset := 3 + (1 if ring.a > 0.0 else 0)
	var m_top := top + inset
	var m_bot := (H + 1) - (fy + face_h - 1) + 1         # from the shade row down, shadow incl.
	# Content: the text drops with the face when pressed.
	var c_t := 6 + (LIP * PX if pressed else 0)
	var c_b := 6 + (0 if pressed else LIP * PX)
	return _nine(img, inset, m_top, inset + 1, m_bot, 22, c_t, c_b, 1, 1)


## Felt plaque (art px): ink outline, 2 px gold frame (light top, dark bottom),
## an ink line, felt fill with a 1 px lighter felt highlight, hard shadow (+2, +2).
func _plaque(fill: Color, frame: Color, fill_hi: Color, margin := 18) -> StyleBoxTexture:
	const W := 20
	const H := 20
	var img := _canvas(W + 2, H + 2)
	_box(img, 2, 2, W, H, Color(INK, 0.85), 2)
	_box(img, 0, 0, W, H, INK, 2)
	_box(img, 1, 1, W - 2, H - 2, frame, 1)
	_hline(img, 2, 1, W - 4, frame.lerp(CREAM, 0.35))    # frame catches the light on top
	_hline(img, 2, H - 2, W - 4, frame.darkened(0.35))   # and is darker below
	_box(img, 3, 3, W - 6, H - 6, fill.darkened(0.55), 0)
	_box(img, 4, 4, W - 8, H - 8, fill, 0)
	_hline(img, 4, 4, W - 8, fill_hi)
	_vline(img, 4, 5, H - 9, fill_hi)
	return _nine(img, 6, 6, 8, 8, margin, margin, margin, 2, 2)


## Inset text field (art px): ink outline, 1 px `border` ring, dark fill with an
## inner shadow along the top. `focus` = only the ring, in gold, over the field.
func _field(fill: Color, border: Color, focus := false) -> StyleBoxTexture:
	var key := "field%s%s%s" % [fill, border, focus]
	if not _cache.has(key):
		_cache[key] = _paint_field(fill, border, focus)
	return _cache[key]


func _paint_field(fill: Color, border: Color, focus := false) -> StyleBoxTexture:
	const W := 12
	const H := 12
	var img := _canvas(W, H)
	_box(img, 0, 0, W, H, INK, 1)
	if focus:
		_box(img, 1, 1, W - 2, H - 2, GOLD, 1)
		_box(img, 2, 2, W - 4, H - 4, Color(0, 0, 0, 0), 0)
	else:
		_box(img, 1, 1, W - 2, H - 2, border, 1)
		_box(img, 2, 2, W - 4, H - 4, fill, 0)
		_hline(img, 2, 2, W - 4, fill.darkened(0.4))
	return _nine(img, 3, 3, 3, 3, 14, 4, 4)


# --- sections ------------------------------------------------------------------

func _labels(t: Theme) -> void:
	for type in ["Label", "TooltipLabel"]:
		t.set_color("font_color", type, CREAM)
		t.set_color("font_shadow_color", type, INK)
		t.set_constant("shadow_offset_x", type, SHADOW)
		t.set_constant("shadow_offset_y", type, SHADOW)
		t.set_constant("shadow_outline_size", type, 0)
		t.set_constant("outline_size", type, 0)
		t.set_constant("line_spacing", type, 2)
	t.set_font_size("font_size", "TooltipLabel", 22)

	t.set_color("default_color", "RichTextLabel", CREAM)
	t.set_color("font_shadow_color", "RichTextLabel", INK)
	t.set_constant("shadow_offset_x", "RichTextLabel", SHADOW)
	t.set_constant("shadow_offset_y", "RichTextLabel", SHADOW)
	t.set_constant("shadow_outline_size", "RichTextLabel", 0)

	# Variations used by UI.heading / banners / chips / hints.
	t.set_type_variation("HeadingLabel", "Label")
	t.set_color("font_color", "HeadingLabel", GOLD)
	t.set_font_size("font_size", "HeadingLabel", 44)
	t.set_type_variation("MutedLabel", "Label")
	t.set_color("font_color", "MutedLabel", MUTED)
	t.set_font_size("font_size", "MutedLabel", 22)
	t.set_type_variation("BannerLabel", "Label")
	t.set_font_size("font_size", "BannerLabel", 88)
	t.set_color("font_shadow_color", "BannerLabel", Color(0, 0, 0, 0))
	t.set_color("font_outline_color", "BannerLabel", INK)
	t.set_constant("outline_size", "BannerLabel", 20)
	t.set_type_variation("ChipLabel", "Label")
	t.set_font_size("font_size", "ChipLabel", 22)
	t.set_color("font_color", "ChipLabel", INK)
	t.set_color("font_shadow_color", "ChipLabel", Color(0, 0, 0, 0))


## Disabled slab colour: a dark, desaturated version of the slab's own colour
## (red -> dark maroon, blue -> dark slate). Yellows lean into the felt so a
## disabled gold reads dark green-grey, not beige.
func _disabled(c: Color) -> Color:
	var d := Color.from_hsv(c.h, c.s * 0.5, c.v * 0.42, c.a)
	if c.s > 0.3 and c.h > 0.07 and c.h < 0.2:
		d = d.lerp(FELT, 0.45)
	return d


func _button_type(t: Theme, type: String, face: Color, lip: Color, font_col: Color, ring := Color(0, 0, 0, 0)) -> void:
	var hover := face.lightened(0.14)
	var hover_ring := ring.lightened(0.3) if ring.a > 0.0 else ring
	t.set_stylebox("normal", type, _slab(face, lip, ring, false))
	t.set_stylebox("hover", type, _slab(hover, lip, hover_ring, false))
	t.set_stylebox("pressed", type, _slab(face.darkened(0.06), lip, ring, true))
	t.set_stylebox("hover_pressed", type, _slab(hover.darkened(0.04), lip, hover_ring, true))
	var dring := Color(_disabled(ring), ring.a)
	t.set_stylebox("disabled", type, _slab(_disabled(face), _disabled(face).darkened(0.45), dring, false))
	t.set_stylebox("focus", type, StyleBoxEmpty.new())
	for c in ["font_color", "font_hover_color", "font_pressed_color", "font_hover_pressed_color", "font_focus_color"]:
		t.set_color(c, type, font_col)
	var dark_text := font_col.get_luminance() < 0.3
	t.set_color("font_disabled_color", type, Color(CREAM, 0.5))   # dimmed cream on every variant
	t.set_color("font_outline_color", type, INK)
	# Ink text on gold (as in the concept) needs no outline; cream text gets one.
	t.set_constant("outline_size", type, 0 if dark_text else OUTLINE)
	t.set_constant("h_separation", type, 10)


func _buttons(t: Theme) -> void:
	_button_type(t, "Button", GOLD, GOLD_DARK, INK)
	for v in ["ButtonGold", "ButtonRed", "ButtonCyan", "ButtonBlue", "ButtonGreen", "ButtonGhost"]:
		t.set_type_variation(v, "Button")
	_button_type(t, "ButtonGold", GOLD, GOLD_DARK, INK)
	_button_type(t, "ButtonRed", RED, RED_DARK, CREAM)
	# The secondary action is court-card blue in Pixel Classic. ButtonCyan is
	# kept as an alias of ButtonBlue so older scenes and code keep working.
	_button_type(t, "ButtonBlue", BLUE, NAVY_DARK, CREAM)
	_button_type(t, "ButtonCyan", BLUE, NAVY_DARK, CREAM)
	_button_type(t, "ButtonGreen", GREEN, FELT_DARK, CREAM)
	_button_type(t, "ButtonGhost", NAVY, NAVY_DARK, CREAM, GOLD)

	# OptionButton / MenuButton: navy slab with a gold ring, room for the arrow.
	for type in ["OptionButton", "MenuButton"]:
		_button_type(t, type, NAVY, NAVY_DARK, CREAM, GOLD)
	var arrow := _icon([
		"#######",
		".#####.",
		"..###..",
		"...#...",
	], {"#": GOLD}, 3)
	t.set_icon("arrow", "OptionButton", arrow)
	t.set_constant("arrow_margin", "OptionButton", 14)
	t.set_constant("modulate_arrow", "OptionButton", 0)

	# LinkButton: plain coloured text.
	t.set_color("font_color", "LinkButton", GOLD)
	t.set_color("font_hover_color", "LinkButton", GOLD_LIGHT)
	t.set_color("font_pressed_color", "LinkButton", CREAM)
	t.set_stylebox("focus", "LinkButton", StyleBoxEmpty.new())


func _fields(t: Theme) -> void:
	_field_types(t, ["LineEdit", "TextEdit"])
	t.set_color("clear_button_color", "LineEdit", MUTED)
	t.set_color("clear_button_color_pressed", "LineEdit", GOLD)


## Dark navy inset fields with a gold focus ring.
func _field_types(t: Theme, types: Array) -> void:
	var normal := _field(NAVY_DARK, NAVY_LIGHT)
	var focus := _field(NAVY_DARK, NAVY_LIGHT, true)
	var ro := _field(NAVY_DARK.darkened(0.3), NAVY_LIGHT.darkened(0.4))
	for type in types:
		t.set_stylebox("normal", type, normal)
		t.set_stylebox("focus", type, focus)
		t.set_stylebox("read_only", type, ro)
		t.set_color("font_color", type, CREAM)
		t.set_color("font_placeholder_color", type, Color(MUTED, 0.65))
		t.set_color("font_selected_color", type, INK)
		t.set_color("selection_color", type, Color(GOLD, 0.85))
		t.set_color("caret_color", type, GOLD)
		t.set_color("font_uneditable_color", type, Color(MUTED, 0.7))
		t.set_color("font_outline_color", type, INK)
		t.set_constant("outline_size", type, 0)
		t.set_constant("caret_width", type, 3)


func _panels(t: Theme) -> void:
	# Default panel = the felt-green plaque with the gold frame.
	var plaque := _plaque(FELT, GOLD, FELT_LIGHT)
	t.set_stylebox("panel", "PanelContainer", plaque)
	t.set_stylebox("panel", "Panel", plaque)
	# Variations (theme_type_variation on a PanelContainer):
	#   PanelPlaque  = the default felt/gold plaque, explicit
	#   PanelGlow    = felt plaque with a cream frame (ready / highlighted)
	#   PanelAlert   = felt plaque with a red frame (disconnected / danger)
	#   PanelNavy    = navy inset with a dark gold frame (list rows, inner boxes)
	#   PanelNavyHot = PanelNavy hovered: bright gold frame
	var variants := {
		"PanelPlaque": plaque,
		"PanelGlow": _plaque(FELT, CREAM, FELT_LIGHT),
		"PanelAlert": _plaque(FELT, RED_LIGHT, FELT_LIGHT),
		"PanelNavy": _plaque(NAVY, GOLD_DARK, NAVY_LIGHT, 12),
		"PanelNavyHot": _plaque(NAVY.lightened(0.06), GOLD, NAVY_LIGHT, 12),
	}
	for v: String in variants:
		t.set_type_variation(v, "PanelContainer")
		t.set_stylebox("panel", v, variants[v])

	var tip := _field(INK, GOLD).duplicate() as StyleBoxTexture
	tip.content_margin_left = 12
	tip.content_margin_right = 12
	tip.content_margin_top = 6
	tip.content_margin_bottom = 6
	t.set_stylebox("panel", "TooltipPanel", tip)

	for type in ["HSeparator", "VSeparator"]:
		var line := StyleBoxLine.new()
		line.color = GOLD_DARK
		line.thickness = 2
		line.vertical = type == "VSeparator"
		t.set_stylebox("separator", type, line)
		t.set_constant("separation", type, 6)


func _lists(t: Theme) -> void:
	var panel := _field(NAVY_DARK, NAVY_LIGHT).duplicate() as StyleBoxTexture
	panel.set_content_margin_all(8)
	t.set_stylebox("panel", "ItemList", panel)
	t.set_stylebox("focus", "ItemList", StyleBoxEmpty.new())
	var hov := StyleBoxFlat.new()
	hov.bg_color = Color(NAVY_LIGHT, 0.5)
	t.set_stylebox("hovered", "ItemList", hov)
	t.set_stylebox("hovered_selected", "ItemList", hov)
	t.set_stylebox("hovered_selected_focus", "ItemList", hov)
	var sel := StyleBoxFlat.new()
	sel.bg_color = Color(GOLD, 0.18)
	sel.border_color = GOLD
	sel.set_border_width_all(2)
	t.set_stylebox("selected", "ItemList", sel)
	t.set_stylebox("selected_focus", "ItemList", sel)
	t.set_stylebox("cursor", "ItemList", StyleBoxEmpty.new())
	t.set_stylebox("cursor_unfocused", "ItemList", StyleBoxEmpty.new())
	t.set_color("font_color", "ItemList", CREAM)
	t.set_color("font_hovered_color", "ItemList", CREAM)
	t.set_color("font_selected_color", "ItemList", GOLD)
	t.set_color("font_hovered_selected_color", "ItemList", GOLD)
	t.set_color("font_outline_color", "ItemList", INK)
	t.set_color("guide_color", "ItemList", Color(0, 0, 0, 0))
	t.set_constant("outline_size", "ItemList", 0)
	t.set_constant("v_separation", "ItemList", 6)
	t.set_constant("h_separation", "ItemList", 10)
	t.set_constant("line_separation", "ItemList", 4)

	t.set_stylebox("panel", "Tree", panel)
	t.set_stylebox("focus", "Tree", StyleBoxEmpty.new())
	t.set_color("font_color", "Tree", CREAM)


func _check(t: Theme) -> void:
	_check_type(t, ["CheckBox", "CheckButton"], "CheckBox")


## Checkbox styles + icons for `types`; icons go on `icon_type`.
## Off: navy inset box. On: gold box, ink tick, light top edge.
func _check_type(t: Theme, types: Array, icon_type: String) -> void:
	var off := _icon([
		"KKKKKKKKKK",
		"KBBBBBBBBK",
		"KBddddddBK",
		"KBiiiiiiBK",
		"KBiiiiiiBK",
		"KBiiiiiiBK",
		"KBiiiiiiBK",
		"KBiiiiiiBK",
		"KBBBBBBBBK",
		"KKKKKKKKKK",
	], {"K": INK, "B": NAVY_LIGHT, "i": NAVY_DARK, "d": NAVY_DARK.darkened(0.4)}, 3)
	var on := _icon([
		"KKKKKKKKKK",
		"KLLLLLLLLK",
		"KGGGGGGGKK",
		"KGGGGGGKKK",
		"KKGGGGKKGK",
		"KKKGGKKGGK",
		"KGKKKKGGGK",
		"KGGKKGGGGK",
		"KDDDDDDDDK",
		"KKKKKKKKKK",
	], {"K": INK, "G": GOLD, "L": GOLD_LIGHT, "D": GOLD_DARK}, 3)
	var off_dis := _icon([
		"KKKKKKKKKK", "KBBBBBBBBK", "KB......BK", "KB......BK", "KB......BK",
		"KB......BK", "KB......BK", "KB......BK", "KBBBBBBBBK", "KKKKKKKKKK",
	], {"K": Color(INK, 0.6), "B": Color(NAVY_LIGHT, 0.5)}, 3)
	for type in types:
		for s in ["normal", "hover", "pressed", "hover_pressed", "disabled", "focus"]:
			t.set_stylebox(s, type, _empty(4, 4))
		t.set_color("font_color", type, CREAM)
		t.set_color("font_hover_color", type, GOLD_LIGHT)
		t.set_color("font_pressed_color", type, CREAM)
		t.set_color("font_hover_pressed_color", type, GOLD_LIGHT)
		t.set_color("font_focus_color", type, CREAM)
		t.set_color("font_disabled_color", type, Color(CREAM, 0.45))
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
	var panel := _field(NAVY_DARK, GOLD_DARK).duplicate() as StyleBoxTexture
	panel.set_content_margin_all(6)
	t.set_stylebox("panel", "PopupMenu", panel)
	t.set_stylebox("panel", "PopupPanel", panel)
	var hov := StyleBoxFlat.new()
	hov.bg_color = GOLD
	t.set_stylebox("hover", "PopupMenu", hov)
	t.set_color("font_color", "PopupMenu", CREAM)
	t.set_color("font_hover_color", "PopupMenu", INK)
	t.set_color("font_disabled_color", "PopupMenu", Color(CREAM, 0.4))
	t.set_color("font_outline_color", "PopupMenu", INK)
	t.set_constant("outline_size", "PopupMenu", 0)
	t.set_constant("v_separation", "PopupMenu", 8)
	t.set_constant("item_start_padding", "PopupMenu", 10)
	t.set_constant("item_end_padding", "PopupMenu", 10)
	var sep := StyleBoxLine.new()
	sep.color = GOLD_DARK
	sep.thickness = 2
	t.set_stylebox("separator", "PopupMenu", sep)
	var dot := _icon(["..##..", ".####.", "######", "######", ".####.", "..##.."], {"#": GOLD}, 2)
	var no_dot := _icon(["......"], {}, 2)
	t.set_icon("radio_checked", "PopupMenu", dot)
	t.set_icon("radio_unchecked", "PopupMenu", no_dot)


func _scroll(t: Theme) -> void:
	for type in ["VScrollBar", "HScrollBar"]:
		var track := StyleBoxFlat.new()
		track.bg_color = Color(INK, 0.5)
		track.set_content_margin_all(3)
		t.set_stylebox("scroll", type, track)
		t.set_stylebox("scroll_focus", type, track)
		var grab := StyleBoxFlat.new()
		grab.bg_color = NAVY_LIGHT
		t.set_stylebox("grabber", type, grab)
		var grab_hi := StyleBoxFlat.new()
		grab_hi.bg_color = GOLD_DARK
		t.set_stylebox("grabber_highlight", type, grab_hi)
		var grab_p := StyleBoxFlat.new()
		grab_p.bg_color = GOLD
		t.set_stylebox("grabber_pressed", type, grab_p)


## The "Dark" field variants exist because older scenes reference them; in Pixel
## Classic every field is already dark navy, so they match the base types.
func _dark_variants(t: Theme) -> void:
	t.set_type_variation("LineEditDark", "LineEdit")
	_field_types(t, ["LineEditDark"])
	t.set_type_variation("OptionButtonDark", "OptionButton")
	_button_type(t, "OptionButtonDark", NAVY, NAVY_DARK, CREAM, GOLD)
	t.set_type_variation("CheckBoxDark", "CheckBox")
	_check_type(t, ["CheckBoxDark"], "CheckBoxDark")
