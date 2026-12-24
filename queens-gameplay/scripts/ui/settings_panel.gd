extends Control
## Settings, opened from the menu and with Esc anywhere. An online game cannot be
## paused, so the table goes on behind it. app.gd owns the one instance:
##   open() / close() / toggle(), signal visibility_changed
## Every control writes through Effects.set_setting(), which applies and saves.

const UI = preload("res://scripts/ui/ui.gd")
const PrivacyDialog = preload("res://scripts/ui/privacy_dialog.gd")
const CreditsDialog = preload("res://scripts/ui/credits_dialog.gd")
const VOLUMES := [["master_volume", "Volume"], ["sfx_volume", "Effects"], ["music_volume", "Music"]]
const SWITCHES := [["fullscreen", "Fullscreen"], ["crt_enabled", "CRT screen"], ["reduce_motion", "Reduce motion"]]
const SPEEDS := [["1x", 1.0], ["2x", 2.0], ["Instant", 8.0]]
const QUIT_CONFIRM_SECONDS := 3.0

var _title: Label
var _note: Label
var _quit_btn: Button
var _quit_timer: Timer
var _sliders: Dictionary = {}
var _checks: Dictionary = {}
var _speed: OptionButton
var _focus_before: Control = null


func _ready() -> void:
	name = "Settings"
	visible = false
	add_to_group("back_handler")  # the Android back button closes it
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	var dim := ColorRect.new()
	dim.color = Color(UI.COLOR_INK, 0.8)
	dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	dim.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(dim)
	var col := UI.centered_column(self, 760.0)
	_title = UI.heading("Settings")
	col.add_child(_title)
	_note = UI.label("The game goes on while this is open.", UI.FS_SMALL, UI.COLOR_MUTED)
	col.add_child(_note)
	for v in VOLUMES:
		var slider := HSlider.new()
		slider.max_value = 1.0
		slider.step = 0.05
		slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		slider.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		slider.custom_minimum_size = Vector2(0, 40)
		slider.value_changed.connect(func(x: float) -> void: _change(v[0], x))
		if v[0] == "sfx_volume":
			slider.drag_ended.connect(func(_changed: bool) -> void: AudioManager.play("button_press"))
		_sliders[v[0]] = slider
		col.add_child(_row(v[1], slider))
	for s in SWITCHES:
		if s[0] == "fullscreen" and not Effects.can_change_window():
			continue
		var check := CheckBox.new()
		check.toggled.connect(func(on: bool) -> void: _change(s[0], on))
		_checks[s[0]] = check
		col.add_child(_row(s[1], check))
	_speed = OptionButton.new()
	for s in SPEEDS:
		_speed.add_item(s[0])
	_speed.item_selected.connect(func(i: int) -> void: _change("game_speed", SPEEDS[i][1]))
	col.add_child(_row("Animation speed", _speed))
	var buttons := UI.hbox(20)
	buttons.alignment = BoxContainer.ALIGNMENT_CENTER
	buttons.add_child(UI.button("Close", close, UI.FS_BODY, "gold"))
	_quit_btn = UI.button("Quit game", _on_quit, UI.FS_BODY, "ghost")
	_quit_btn.visible = Effects.can_change_window()  # phones have their own way out
	buttons.add_child(UI.button("Privacy", func() -> void: PrivacyDialog.open(self), UI.FS_BODY, "ghost"))
	buttons.add_child(UI.button("Credits", func() -> void: CreditsDialog.open(self), UI.FS_BODY, "ghost"))
	buttons.add_child(_quit_btn)
	col.add_child(buttons)
	_quit_timer = Timer.new()
	_quit_timer.one_shot = true
	_quit_timer.wait_time = QUIT_CONFIRM_SECONDS
	_quit_timer.timeout.connect(func() -> void: _quit_btn.text = "Quit game")
	add_child(_quit_timer)
	Effects.settings_changed.connect(func(_n: String, _v: Variant) -> void: _refresh())


func open() -> void:
	if visible:
		return
	_note.visible = GameState.in_room()
	_refresh()
	_focus_before = get_viewport().gui_get_focus_owner()
	visible = true
	(_sliders["master_volume"] as Control).grab_focus()


func close() -> void:
	if not visible:
		return
	visible = false
	if _focus_before != null and is_instance_valid(_focus_before) and _focus_before.is_visible_in_tree():
		_focus_before.grab_focus.call_deferred()  # after app.gd unblocks the screen
	_focus_before = null


func _unhandled_input(event: InputEvent) -> void:
	if visible and event.is_action_pressed("ui_cancel"):
		close()
		get_viewport().set_input_as_handled()


func toggle() -> void:
	if visible:
		close()
	else:
		open()


## Group "back_handler".
func handle_back() -> bool:
	close()
	return true


func _row(text: String, control: Control) -> HBoxContainer:
	var row := UI.hbox(20)
	var l := UI.label(text, UI.FS_BODY)
	l.custom_minimum_size = Vector2(300, 0)
	row.add_child(l)
	row.add_child(control)
	return row


func _change(setting_name: String, value: Variant) -> void:
	if Effects.setting(setting_name) != value:
		Effects.set_setting(setting_name, value)


## Also after F11 or a change from elsewhere.
func _refresh() -> void:
	for k in _sliders:
		(_sliders[k] as HSlider).set_value_no_signal(float(Effects.setting(k)))
	for k in _checks:
		(_checks[k] as CheckBox).set_pressed_no_signal(bool(Effects.setting(k)))
	var best := 0
	for i in SPEEDS.size():
		if float(Effects.setting("game_speed")) >= SPEEDS[i][1]:
			best = i
	_speed.select(best)


## Closing the program during a game costs the seat after a while: ask once.
func _on_quit() -> void:
	if GameState.in_room() and _quit_timer.is_stopped():
		_quit_timer.start()
		_quit_btn.text = "Sure?"
		return
	get_tree().quit()
