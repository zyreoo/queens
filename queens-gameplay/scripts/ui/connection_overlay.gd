extends Control
## Full-screen "connection lost, reconnecting…" dialog. Shown whenever the
## client wants to be connected but is not, after a short grace period so a
## quick first connect does not flash it.

const UI = preload("res://scripts/ui/ui.gd")

const SHOW_AFTER_SECONDS := 0.6

var _title: Label
var _detail: Label
var _countdown: Label
var _not_connected_for := 0.0
var _ever_connected := false


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP  # block the screen underneath
	var dim := ColorRect.new()
	dim.color = Color(0, 0, 0, 0.7)
	dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(dim)
	var col := UI.centered_column(self, 720)
	_title = UI.label("", 44, UI.COLOR_ACCENT)
	_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	col.add_child(_title)
	_detail = UI.label("", 24, UI.COLOR_ERROR)
	_detail.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_detail.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	col.add_child(_detail)
	_countdown = UI.label("", 24, UI.COLOR_MUTED)
	_countdown.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	col.add_child(_countdown)
	var buttons := UI.hbox()
	buttons.alignment = BoxContainer.ALIGNMENT_CENTER
	buttons.add_child(UI.button("Retry now", func() -> void: Network.retry_now()))
	buttons.add_child(UI.button("Quit", func() -> void: get_tree().quit()))
	col.add_child(buttons)
	visible = false


func _process(delta: float) -> void:
	if Network.is_connected_to_server():
		_ever_connected = true
		_not_connected_for = 0.0
		visible = false
		return
	_not_connected_for += delta
	visible = _not_connected_for >= SHOW_AFTER_SECONDS
	if not visible:
		return
	if Network.incompatible:
		_title.text = "Update required"
		_detail.text = Network.last_error
		_countdown.text = ""
		return
	if _ever_connected:
		_title.text = "Connection lost — reconnecting…"
	else:
		_title.text = "Connecting to the server…"
	_detail.text = Network.last_error if not Network.last_error.is_empty() else Network.url
	var wait: float = Network.seconds_until_retry()
	if wait > 0.0:
		_countdown.text = "Attempt %d failed · next try in %.0f s · %s" % [Network.attempt, ceilf(wait), Network.url]
	else:
		_countdown.text = "Trying %s…" % Network.url
