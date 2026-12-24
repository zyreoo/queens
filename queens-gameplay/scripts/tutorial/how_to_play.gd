extends Control
## "How to play": the rules on a few pages, each with a picture made from the
## game's own cards (rule_picture.gd). An overlay: the menu or the table stays
## behind it, and an online game goes on. tutorial.gd owns it; from anywhere:
##   get_tree().call_group("app", "open_how_to_play")
##
## Left / right (arrows, D-pad, stick) turn the page, up / down walk the
## buttons, Enter or A presses one (Next at first), Esc, B or the Android back
## button close it. The buttons do the same for a mouse or a finger. All text is
## in tutorial_text.gd.

signal practice_requested

const UI = preload("res://scripts/ui/ui.gd")
const Device = preload("res://scripts/device.gd")
const InputDevice = preload("res://scripts/input_device.gd")
const T = preload("res://scripts/tutorial/tutorial_text.gd")
const RulePicture = preload("res://scripts/tutorial/rule_picture.gd")

const PAGES := ["goal", "start", "turn", "specials", "snap", "queens", "clock"]
const TEXT_WIDTH := 540.0        # on a phone; bigger screens show it all at 1.5
const BIG_SCREEN := 1.5
const FADE_SECONDS := 0.14
const STICK_ON := 0.5            # one tilt of the stick is one page: it must
const STICK_OFF := 0.3           # come back this far before the next

var page := 0
var _title: Label
var _counter: Label
var _picture_slot: Control
var _picture: Control
var _lead: Label
var _lines: VBoxContainer
var _back_btn: Button
var _next_btn: Button
var _close_btn: Button
var _practice_btn: Button
var _body: Control
var _zoom := 1.0
var _stick_held := false


static func create() -> Control:
	var h: Control = (load("res://scripts/tutorial/how_to_play.gd") as GDScript).new()
	h.name = "HowToPlay"
	return h


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	add_to_group("back_handler")
	var dim := ColorRect.new()
	dim.color = Color(UI.COLOR_INK, 0.8)
	dim.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(dim)
	dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_zoom = 1.0 if Device.is_phone() else BIG_SCREEN
	var col := UI.centered_column(self, 0.0)
	col.add_theme_constant_override("separation", 12)

	var head := UI.hbox(20)
	_title = UI.heading("")
	_title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(_title)
	_counter = UI.label("", UI.FS_SMALL, UI.COLOR_MUTED)
	_counter.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	head.add_child(_counter)
	col.add_child(head)

	_body = UI.hbox(int(28 * _zoom))
	_picture_slot = Control.new()
	_picture_slot.custom_minimum_size = RulePicture.SIZE * _zoom
	_picture_slot.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_body.add_child(_picture_slot)
	var text := UI.vbox(12)
	text.custom_minimum_size = Vector2(TEXT_WIDTH, RulePicture.SIZE.y) * _zoom
	text.alignment = BoxContainer.ALIGNMENT_CENTER
	_lead = UI.label("", UI.FS_BODY if Device.is_phone() else UI.FS_HEADING, UI.COLOR_GOLD_LIGHT)
	_lead.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	text.add_child(_lead)
	_lines = UI.vbox(10)
	text.add_child(_lines)
	_body.add_child(text)
	col.add_child(_body)

	var foot := UI.hbox(16)
	_back_btn = UI.button(T.t("nav.back"), func() -> void: turn(-1), UI.FS_BODY, "ghost")
	_back_btn.name = "BackBtn"
	_next_btn = UI.button(T.t("nav.next"), _on_next, UI.FS_BODY, "gold")
	_next_btn.name = "NextBtn"
	_next_btn.custom_minimum_size.x = 170.0
	_practice_btn = UI.button(T.t("nav.practice"), _on_practice, UI.FS_BODY, "red")
	_practice_btn.name = "PracticeBtn"
	_practice_btn.visible = not GameState.in_room()  # it needs a room of its own
	_close_btn = UI.button(T.t("nav.close"), close, UI.FS_BODY, "ghost")
	_close_btn.name = "CloseBtn"
	var gap := Control.new()
	gap.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	gap.mouse_filter = Control.MOUSE_FILTER_IGNORE
	for c in [_back_btn, _next_btn, gap, _practice_btn, _close_btn]:
		foot.add_child(c)
	col.add_child(foot)
	show_page(page, false)
	if InputDevice.kind != InputDevice.Kind.MOUSE:
		_next_btn.grab_focus()


## Where keys and pads start (app.gd asks).
func default_focus() -> Control:
	return _next_btn


func page_id() -> String:
	return PAGES[page]


func turn(by: int) -> void:
	var to := clampi(page + by, 0, PAGES.size() - 1)
	if to != page:
		AudioManager.play("card_slide")
		show_page(to)


func show_page(index: int, animate := true) -> void:
	page = clampi(index, 0, PAGES.size() - 1)
	var id: String = PAGES[page]
	_title.text = T.t("page.%s.title" % id)
	_counter.text = T.t("nav.page", [page + 1, PAGES.size()])
	_lead.text = T.t("page.%s.lead" % id)
	for c in _lines.get_children():
		_lines.remove_child(c)
		c.queue_free()
	for line in T.lines(id):
		var l := UI.label(line, int(UI.FS_SMALL * _zoom), UI.COLOR_TEXT)
		l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		_lines.add_child(l)
	if _picture != null:
		_picture_slot.remove_child(_picture)
		_picture.queue_free()
	_picture = RulePicture.create(id, _zoom)
	_picture_slot.add_child(_picture)

	var focus := get_viewport().gui_get_focus_owner()
	var last := page == PAGES.size() - 1
	_back_btn.disabled = page == 0
	_next_btn.text = T.t("nav.done" if last else "nav.next")
	# The cursor cannot stay on a button that no longer works.
	if focus == _back_btn and _back_btn.disabled:
		_next_btn.grab_focus()
	_link_buttons()
	if animate and not bool(Effects.setting("reduce_motion")):
		_body.modulate.a = 0.0
		_body.create_tween().tween_property(_body, "modulate:a", 1.0, FADE_SECONDS)
	else:
		_body.modulate.a = 1.0


## Up / down and Tab walk the buttons that work now, round and round.
func _link_buttons() -> void:
	link_buttons([_back_btn, _next_btn, _practice_btn, _close_btn].filter(func(b: Button) -> bool:
		return b.visible and not b.disabled), false)


## Keys and pads stay in this row. `sideways`: left and right walk it too.
static func link_buttons(row: Array, sideways: bool) -> void:
	for i in row.size():
		var b: Button = row[i]
		var before := b.get_path_to(row[i - 1])
		var after := b.get_path_to(row[(i + 1) % row.size()])
		b.focus_neighbor_top = before
		b.focus_previous = before
		b.focus_neighbor_bottom = after
		b.focus_next = after
		if sideways:
			b.focus_neighbor_left = before
			b.focus_neighbor_right = after


func close() -> void:
	if is_queued_for_deletion():
		return
	AudioManager.play("button_press")
	queue_free()


## Group "back_handler" (Android back button).
func handle_back() -> bool:
	close()
	return true


func _on_next() -> void:
	if page == PAGES.size() - 1:
		close()
	else:
		turn(1)


func _on_practice() -> void:
	practice_requested.emit()
	close()


## Before the focus system: left and right turn the page. This also runs before
## app.gd, so tell InputDevice about the event that app.gd will not see.
func _input(event: InputEvent) -> void:
	var stick := event as InputEventJoypadMotion
	var by := 0
	if stick != null:
		if stick.axis != JOY_AXIS_LEFT_X:
			return
		if absf(stick.axis_value) < STICK_OFF:
			_stick_held = false
		elif absf(stick.axis_value) > STICK_ON and not _stick_held:
			_stick_held = true
			by = int(signf(stick.axis_value))
	elif event.is_action("ui_left") or event.is_action("ui_right"):
		if event.is_action_pressed("ui_left"):
			by = -1
		elif event.is_action_pressed("ui_right"):
			by = 1
	else:
		return
	if InputDevice.feed(event):
		get_tree().call_group(InputDevice.GROUP, "refresh_prompts")
	get_viewport().set_input_as_handled()
	if by == 0:
		return
	if get_viewport().gui_get_focus_owner() == null:
		_next_btn.grab_focus()
	turn(by)


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("ui_cancel") or event.is_action_pressed("pause"):
		close()
		get_viewport().set_input_as_handled()
