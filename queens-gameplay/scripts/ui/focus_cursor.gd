extends Control
## Frame around whatever has the focus while keys or a pad are in use. One node
## in app.gd serves every button, card and row, so none draws its own.

const UI = preload("res://scripts/ui/ui.gd")
const InputDevice = preload("res://scripts/input_device.gd")
const GAP := 5.0
const WIDTH := 5.0

var _target: Control = null


func _ready() -> void:
	name = "FocusCursor"
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	z_index = 200  # above a card in flight


func target() -> Control:
	return _target


func _process(_delta: float) -> void:
	_target = get_viewport().gui_get_focus_owner() if InputDevice.kind != InputDevice.Kind.MOUSE else null
	queue_redraw()  # the target may be moving


func _draw() -> void:
	if _target == null or not is_instance_valid(_target) or not _target.is_visible_in_tree():
		return
	draw_set_transform_matrix(get_global_transform().affine_inverse() * _target.get_global_transform())
	var rect := Rect2(Vector2.ZERO, _target.size).grow(GAP)
	draw_rect(rect.grow(2.0), Color(UI.COLOR_INK, 0.9), false, WIDTH + 4.0)
	draw_rect(rect, Color.WHITE, false, WIDTH)
