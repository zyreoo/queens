extends Node
## Everything a finger needs that is not specific to one screen. app.gd adds one
## of these; on a desktop it removes itself, so mouse players see no change.
##
## - Scales the canvas from the real size of a point (see device.gd).
## - Gives every button, field and drop-down row a height and width of 44 pt,
##   also the ones created later.
## - Keeps screens inside the safe area and rearranges the menu, lobby and
##   result for the 360 pt height of a phone. The table is touch_table.gd.
## - Moves the screen up when the keyboard would cover the field being typed in.
## - Drops the hover state when the finger leaves, and shows tooltips on a long
##   press (which then does not press the button).

const Device = preload("res://scripts/device.gd")
const UI = preload("res://scripts/ui/ui.gd")
const PrivacyDialog = preload("res://scripts/ui/privacy_dialog.gd")
const TouchSheet = preload("res://scripts/ui/touch_sheet.gd")
const LONG_PRESS_SECONDS := 0.5
const OFFSCREEN := Vector2(-10000, -10000)
const DESIGN := Vector2(1920, 1080)
## What the sheet around the lobby options takes: frame, heading, Done, air.
const OPTIONS_SHEET_FRAME := 170.0
const MARGIN_META := &"_touch_margins"
const HELD_META := &"_touch_held"

var host: Control                # the node that holds the current screen
var show_toast := Callable()     # func(text)

var _press_pos := Vector2.ZERO
var _press_time := -1.0          # seconds since the finger went down, -1 = up
var _long_pressed := false
var _held: BaseButton            # the button under the finger while it is down
var _own_event := false
var _screen: Control
var _screen_name := ""


static func create(screen_host: Control, toast: Callable) -> Node:
	var n: Node = (load("res://scripts/ui/touch_layout.gd") as GDScript).new()
	n.name = "TouchLayout"
	n.set("host", screen_host)
	n.set("show_toast", toast)
	return n


func _ready() -> void:
	if not Device.is_touch():
		set_process(false)
		set_process_input(false)
		return
	if not Device.forced().is_empty():
		Input.emulate_touch_from_mouse = true
	get_tree().node_added.connect(_on_node_added)
	get_tree().root.size_changed.connect(_rescale)
	_rescale()


## app.gd: a new screen is on. Runs after its _ready().
func screen_added(screen_name: String, screen: Control) -> void:
	_screen_name = screen_name
	_screen = screen
	if not Device.is_touch():
		return
	if screen_name == "menu":
		# Phones close apps themselves. The place goes to what the stores ask for.
		(screen.get_node("Body/Column/Footer/QuitBtn") as Control).visible = false
		var privacy := UI.button("Privacy", func() -> void: PrivacyDialog.open(screen), UI.FS_SMALL, "ghost")
		privacy.name = "PrivacyBtn"
		screen.get_node("Body/Column/Footer").add_child(privacy)
	if Device.is_phone():
		match screen_name:
			"menu":
				_phone_menu(screen)
			"lobby":
				_phone_lobby(screen)
	_apply_safe_area()


# --- scale and safe area ---------------------------------------------------------

func _rescale() -> void:
	var root := get_tree().root
	var fit := minf(root.size.x / DESIGN.x, root.size.y / DESIGN.y)
	var want := Device.pixels_per_point() * Device.PT_PER_UNIT
	var factor := maxf(1.0, want / maxf(fit, 0.01))
	if not is_equal_approx(root.content_scale_factor, factor):
		root.content_scale_factor = factor
	_after_rescale.call_deferred()


func _after_rescale() -> void:
	_enlarge_tree(get_tree().root)
	_apply_safe_area()


## Outer margins of the current screen: its own, or the safe area if larger.
func _apply_safe_area() -> void:
	if not is_instance_valid(_screen) or _screen_name == "game":  # touch_table.gd
		return
	var box := _screen.find_children("*", "MarginContainer", true, false)
	if box.is_empty():
		return
	var m := box[0] as MarginContainer
	if not m.has_meta(MARGIN_META):
		var own := {}
		for side in ["left", "top", "right", "bottom"]:
			own[side] = float(m.get_theme_constant("margin_" + side))
		if Device.is_phone():
			own = {"left": 20.0, "top": 10.0, "right": 20.0, "bottom": 10.0}
		m.set_meta(MARGIN_META, own)
	var insets := Device.safe_insets()
	for side in m.get_meta(MARGIN_META):
		m.add_theme_constant_override("margin_" + side, ceili(maxf(m.get_meta(MARGIN_META)[side], insets[side] + 6.0)))


# --- 44 pt targets ---------------------------------------------------------------

func _on_node_added(n: Node) -> void:
	if n is BaseButton or n is LineEdit or n is Slider:
		_enlarge(n as Control)
	if n is BaseButton and not n.has_meta(HELD_META):
		n.set_meta(HELD_META, true)
		(n as BaseButton).button_down.connect(func() -> void: _held = n)
		(n as BaseButton).button_up.connect(func() -> void: _held = null)


func _enlarge_tree(n: Node) -> void:
	_on_node_added(n)
	for c in n.get_children():
		_enlarge_tree(c)


func _enlarge(c: Control) -> void:
	var side := Device.min_target()
	c.custom_minimum_size = c.custom_minimum_size.max(Vector2(side, side))
	if c is OptionButton:
		var popup := (c as OptionButton).get_popup()
		var line := popup.get_theme_font("font").get_height(popup.get_theme_font_size("font_size"))
		popup.add_theme_constant_override("v_separation", ceili(maxf(4.0, side - line)))


# --- phone versions of the menu and the lobby ------------------------------------------

## 360 pt of height: the logo, status and connection chip share one line, the
## name fields share another, and the panels get the rest.
func _phone_menu(s: Control) -> void:
	var column := s.get_node("Body/Column") as VBoxContainer
	var logo := s.get_node("Body/Column/LogoBox/Logo") as Control
	var footer := s.get_node("Body/Column/Footer") as Control
	var head := HBoxContainer.new()
	head.name = "PhoneHeader"
	head.add_theme_constant_override("separation", 18)
	column.add_child(head)
	column.move_child(head, 0)
	var logo_slot := Control.new()
	logo_slot.mouse_filter = Control.MOUSE_FILTER_IGNORE
	head.add_child(logo_slot)
	logo.reparent(logo_slot, false)
	logo.scale = Vector2.ONE * 0.55
	var fit_logo := func() -> void:
		logo.size = logo.get_combined_minimum_size()
		logo_slot.custom_minimum_size = logo.size * logo.scale
	logo.minimum_size_changed.connect(fit_logo)
	fit_logo.call()
	for part in ["Status", "ChipBox", "RulesBtn", "SettingsBtn", "PrivacyBtn"]:
		var c := footer.get_node_or_null(part) as Control
		if c == null:
			continue
		c.reparent(head, false)
		c.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	for path in ["Tagline", "LogoBox", "Footer"]:
		(column.get_node(path) as Control).visible = false
	column.add_theme_constant_override("separation", 8)

	var columns := column.get_node("Columns") as HBoxContainer
	columns.add_theme_constant_override("separation", 18)
	var slot := columns.get_node("PlaySlot") as Control
	slot.custom_minimum_size.x = 560.0
	slot.size_flags_vertical = Control.SIZE_EXPAND_FILL
	var play := slot.get_node("PlayPanel/VBox") as VBoxContainer
	(play.get_node("Heading") as Control).visible = false
	var names := HBoxContainer.new()
	names.add_theme_constant_override("separation", 12)
	play.add_child(names)
	play.move_child(names, play.get_node("NameEdit").get_index())
	for field in ["NameEdit", "RoomNameEdit"]:
		var e := play.get_node(field) as LineEdit
		e.reparent(names, false)
		e.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	(names.get_child(1) as LineEdit).placeholder_text = "Room name"
	# Whatever else lands in this panel scrolls instead of leaving the screen.
	var scroll := ScrollContainer.new()
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.scroll_deadzone = int(Device.drag_threshold())
	slot.get_node("PlayPanel").add_child(scroll)
	play.reparent(scroll, false)
	play.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	# Custom adds two rows: keep Create in sight. The new height counts a frame later.
	(play.get_node("ModeRow/CustomBtn") as Button).pressed.connect(func() -> void:
		await get_tree().process_frame
		await get_tree().process_frame
		if is_instance_valid(scroll):
			scroll.ensure_control_visible(play.get_node("CreateBtn")))


## Settings are one row each; eight rows of 44 pt need two columns on a phone.
func fit_settings(panel: Control) -> void:
	if not Device.is_phone():
		return
	var rows := panel.find_children("*", "HBoxContainer", true, false).filter(func(r: Node) -> bool:
		return r.get_child_count() == 2 and r.get_child(0) is Label)
	if rows.is_empty():
		return
	var column := (rows[0] as Node).get_parent() as Control
	var grid := GridContainer.new()
	grid.columns = 2
	grid.add_theme_constant_override("h_separation", 36)
	grid.add_theme_constant_override("v_separation", 8)
	column.add_child(grid)
	column.move_child(grid, (rows[0] as Node).get_index())
	for r in rows:
		r.reparent(grid, false)
		(r.get_child(0) as Control).custom_minimum_size.x = 230.0
		if r.get_child(1) is Slider:
			(r.get_child(1) as Control).custom_minimum_size.x = 250.0


func _phone_lobby(s: Control) -> void:
	var column := s.get_node("Body/Column") as VBoxContainer
	column.add_theme_constant_override("separation", 8)
	for spacer in ["Spacer1", "Spacer2"]:
		(column.get_node(spacer) as Control).visible = false
	# Room name and code on one line.
	var title := column.get_node("RoomName") as Label
	title.add_theme_font_size_override("font_size", 44)
	var line := HBoxContainer.new()
	line.alignment = BoxContainer.ALIGNMENT_CENTER
	line.add_theme_constant_override("separation", 24)
	column.add_child(line)
	column.move_child(line, 0)
	title.reparent(line, false)
	column.get_node("CodeBox").reparent(line, false)
	s.call("set_plaque_gap", 14)
	(column.get_node("Buttons") as Control).add_theme_constant_override("separation", 14)
	(column.get_node("Buttons/ReadyBtn") as Control).custom_minimum_size.x = 260.0
	(column.get_node("Status") as Label).add_theme_font_size_override("font_size", 28)
	# The options at 44 pt would push everything else off the screen.
	var options := s.find_child("Options", true, false) as Control
	if options == null:
		return
	# With decks and ranks they are taller than the sheet too: scroll.
	var scroll := ScrollContainer.new()
	scroll.name = "OptionsScroll"
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.scroll_deadzone = int(Device.drag_threshold())
	s.add_child(scroll)
	options.reparent(scroll, false)
	options.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var sheet := TouchSheet.create(s, "Room options", scroll)
	var fit := func() -> void:
		var insets := Device.safe_insets()
		var most: float = s.size.y - insets.top - insets.bottom - OPTIONS_SHEET_FRAME
		scroll.custom_minimum_size.y = minf(options.get_combined_minimum_size().y, most)
	options.minimum_size_changed.connect(fit)
	options.resized.connect(fit)
	s.resized.connect(fit)
	fit.call()
	var button := UI.button("Options", func() -> void: sheet.open(), UI.FS_BODY, "ghost")
	button.name = "OptionsBtn"
	column.get_node("Buttons").add_child(button)
	var refresh := func() -> void:
		button.visible = options.visible and options.get_child_count() > 0
		if not button.visible:
			sheet.close()
	options.visibility_changed.connect(refresh)
	options.child_order_changed.connect(refresh)
	refresh.call()


# --- keyboard ----------------------------------------------------------------------

func _process(delta: float) -> void:
	if _press_time >= 0.0:
		_press_time += delta
		if not _long_pressed and _press_time > LONG_PRESS_SECONDS:
			_long_press()
	if host == null:
		return
	var shift := 0.0
	var focus := get_viewport().gui_get_focus_owner()
	var keyboard := Device.keyboard_height()
	if keyboard > 0.0 and focus is LineEdit and host.is_ancestor_of(focus):
		var visible_h := host.size.y - keyboard
		var r := (focus as Control).get_global_rect()
		var bottom := r.end.y - host.position.y
		shift = clampf(bottom + 16.0 - visible_h, 0.0, keyboard)
		shift = minf(shift, maxf(0.0, bottom - r.size.y - 16.0))  # never past the top edge
	if not is_equal_approx(host.position.y, -shift):
		host.position.y = lerpf(host.position.y, -shift, 1.0 - exp(-18.0 * delta))
		if absf(host.position.y + shift) < 0.5:
			host.position.y = -shift


# --- hover and long press --------------------------------------------------------------

func _input(event: InputEvent) -> void:
	if _own_event:
		return
	if event is InputEventScreenTouch:
		var touch := event as InputEventScreenTouch
		if touch.index != 0:
			return
		if touch.pressed:
			_press_pos = touch.position
			_press_time = 0.0
			_long_pressed = false
		else:
			_press_time = -1.0
			_drop_hover.call_deferred()
	elif event is InputEventScreenDrag:
		if (event as InputEventScreenDrag).position.distance_to(_press_pos) > Device.drag_threshold():
			_press_time = -1.0
	elif event is InputEventMouseButton and _long_pressed and not (event as InputEventMouseButton).pressed:
		# The long press showed a hint: let go of the button without pressing it.
		_long_pressed = false
		get_viewport().set_input_as_handled()
		# A button only notices that the finger is elsewhere when it moves.
		var away := InputEventMouseMotion.new()
		away.button_mask = MOUSE_BUTTON_MASK_LEFT
		away.position = OFFSCREEN
		away.global_position = OFFSCREEN
		_push(away)
		var up := InputEventMouseButton.new()
		up.button_index = MOUSE_BUTTON_LEFT
		up.position = OFFSCREEN
		up.global_position = OFFSCREEN
		_push(up)


func _long_press() -> void:
	_press_time = -1.0
	if not is_instance_valid(_held) or _held.tooltip_text.is_empty():
		return
	_long_pressed = true
	if show_toast.is_valid():
		show_toast.call(_held.tooltip_text)


## Without this the last thing touched stays lifted, as if a mouse were on it.
func _drop_hover() -> void:
	var move := InputEventMouseMotion.new()
	move.position = OFFSCREEN
	move.global_position = OFFSCREEN
	_push(move)


func _push(event: InputEvent) -> void:
	_own_event = true
	get_viewport().push_input(event, true)
	_own_event = false
