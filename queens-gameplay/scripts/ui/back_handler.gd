extends Control
## What the Android back button does (AppLifecycle.back_requested). First match wins:
##   1. the leave dialog is open                       -> close it
##   2. a visible node in the group "back_handler" whose handle_back() returns true
##      (an open popup or settings panel closes itself)
##   3. a text field has the keyboard                  -> put the keyboard away
##   4. we are in a room                               -> "Leave?" dialog
##   5. menu                                           -> a second press within 2 s closes the app
##
## Usage (app.gd): add_child(BackHandler.new())

const UI = preload("res://scripts/ui/ui.gd")
const GROUP := "back_handler"
const EXIT_WINDOW_MSEC := 2000

var _dialog: Control = null
var _last_back_msec := -EXIT_WINDOW_MSEC


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	AppLifecycle.back_requested.connect(go_back)
	GameState.left_room.connect(func(_reason: String) -> void: _close())


func go_back() -> void:
	if _dialog != null:
		_close()
		return
	var handlers := get_tree().get_nodes_in_group(GROUP)
	handlers.reverse()
	for h in handlers:
		if h is CanvasItem and h.is_visible_in_tree() and h.has_method("handle_back") and h.handle_back():
			return
	var focus := get_viewport().gui_get_focus_owner()
	if focus is LineEdit:
		focus.release_focus()
		return
	if GameState.in_room():
		_open()
		return
	var now := Time.get_ticks_msec()
	if now - _last_back_msec < EXIT_WINDOW_MSEC:
		get_tree().quit()
		return
	_last_back_msec = now
	var app := get_parent()
	if app != null and app.has_method("show_toast"):
		app.show_toast("Press back again to close Queens.")


func is_open() -> bool:
	return _dialog != null


func _open() -> void:
	_dialog = Control.new()
	_dialog.name = "LeaveDialog"
	_dialog.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_dialog.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(_dialog)
	var dim := ColorRect.new()
	dim.color = Color(UI.COLOR_INK, 0.72)
	dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	dim.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_dialog.add_child(dim)
	var playing: bool = not GameState.phase().is_empty() and GameState.phase() != "finished"
	var col := UI.centered_column(_dialog, 640.0)
	var title := UI.heading("Leave the game?" if playing else "Leave the room?")
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	col.add_child(title)
	var text := UI.label("You give up your seat and cannot come back to this game." if playing
		else "You can join again with the room code.", UI.FS_SMALL, UI.COLOR_MUTED)
	text.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	col.add_child(text)
	var buttons := UI.hbox(20)
	buttons.alignment = BoxContainer.ALIGNMENT_CENTER
	buttons.add_child(UI.button("Stay", _close, UI.FS_BODY, "gold"))
	buttons.add_child(UI.button("Leave", func() -> void:
		_close()
		GameState.leave_room(), UI.FS_BODY, "red"))
	col.add_child(buttons)


func _close() -> void:
	if _dialog != null:
		_dialog.queue_free()
		_dialog = null
