extends Control
## A panel over a phone screen for controls that do not fit on it. The content is
## moved in once and stays there; open() / close() only show and hide it. A tap
## outside, Done or the back button closes it.
##   var sheet = TouchSheet.create(screen, "Room options", options_box)

const Device = preload("res://scripts/device.gd")
const UI = preload("res://scripts/ui/ui.gd")
const WIDTH := 1000.0


static func create(screen: Control, title: String, content: Control) -> Control:
	var s: Control = (load("res://scripts/ui/touch_sheet.gd") as GDScript).new()
	s.name = "TouchSheet"
	s.visible = false
	screen.add_child(s)
	s.call("_build", title, content)
	return s


func _build(title: String, content: Control) -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	add_to_group("back_handler")
	gui_input.connect(func(e: InputEvent) -> void:
		if e is InputEventMouseButton and not (e as InputEventMouseButton).pressed:
			close())
	var dim := ColorRect.new()
	dim.color = Color(UI.COLOR_INK, 0.72)
	dim.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(dim)
	dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var center := CenterContainer.new()
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(center)
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var panel := UI.panel()
	panel.mouse_filter = Control.MOUSE_FILTER_STOP
	center.add_child(panel)
	var col := UI.vbox(12)
	panel.add_child(col)
	var head := UI.hbox(24)
	var label := UI.heading(title)
	label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(label)
	head.add_child(UI.button("Done", close, UI.FS_BODY, "gold"))
	col.add_child(head)
	content.reparent(col, false)
	content.custom_minimum_size.x = WIDTH


func open() -> void:
	visible = true
	move_to_front()


func close() -> void:
	visible = false


func handle_back() -> bool:
	if not visible:
		return false
	close()
	return true
