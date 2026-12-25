extends Control
## Full-screen "connection lost, reconnecting…" dialog. Shown while we are in a
## room (or need an update) and the connection is down, after a short grace
## period. In the menu it stays away: the menu shows its own offline status and
## the player must still reach Advanced -> Server.
##
## Staging notes (Balatro's modal overlays and game-over screen, see
## https://blakecrosley.com/guides/design/balatro): modal panels pop in with
## a quick scale overshoot over a dimmed table instead of just appearing,
## every value that changes punches when it changes (the attempt counter here
## is a JuicyLabel), and a danger state is coded by a pulsing red border
## rather than a wall of red text. Dismissal is quicker than appearance so
## control returns at once.
##
## Behaviour: blocks input to the screen beneath, keeps the 0.6 s grace, reads
## Network.* only (plus `debug_force_disconnected` for the lab).

const UI = preload("res://scripts/ui/ui.gd")
const AppConfig = preload("res://scripts/app_config.gd")
const Device = preload("res://scripts/device.gd")

const SHOW_AFTER_SECONDS := 0.6
const DOT_PERIOD := 0.4
const PULSE_PERIOD := 1.2

## Dev only: forces the "disconnected" look regardless of Network (scenes/result_lab.tscn).
var debug_force_disconnected := false

var _dim: ColorRect
var _panel: PanelContainer
var _style: StyleBoxFlat
var _title: Label
var _attempt: Label  # JuicyLabel (scripts/ui/juicy_label.gd)
var _detail: Label
var _countdown: Label
var _retry_btn: Button
var _store_btn: Button
var _menu_btn: Button              # touch devices only: they have no Quit
var _not_connected_for := 0.0
var _ever_connected := false
var _shown := false
var _dots_time := 0.0
var _border_time := 0.0
var _last_attempt := -1
var _show_tween: Tween


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP  # block the screen underneath
	_dim = ColorRect.new()
	_dim.color = Color(UI.COLOR_INK, 0.72)
	_dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_dim.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_dim)

	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(center)
	_panel = PanelContainer.new()
	_style = UI.panel_style(UI.COLOR_FELT, UI.COLOR_RED, 4)
	_style.set_content_margin_all(28)
	_panel.add_theme_stylebox_override("panel", _style)
	_panel.custom_minimum_size = Vector2(720, 0)
	_panel.resized.connect(func() -> void: _panel.pivot_offset = _panel.size / 2.0)
	center.add_child(_panel)

	var col := UI.vbox(12)
	col.alignment = BoxContainer.ALIGNMENT_CENTER
	_panel.add_child(col)
	_title = UI.heading("", UI.FS_HEADING, UI.COLOR_TEXT)
	_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	col.add_child(_title)
	_attempt = UI.juicy_label("", UI.FS_BANNER, UI.COLOR_RED)
	_attempt.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_attempt.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	_attempt.flash_color = Color.WHITE
	col.add_child(_attempt)
	_detail = UI.label("", UI.FS_SMALL, UI.COLOR_MUTED)
	_detail.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_detail.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_detail.custom_minimum_size = Vector2(640, 0)
	col.add_child(_detail)
	_countdown = UI.label("", UI.FS_SMALL, UI.COLOR_MUTED)
	_countdown.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	col.add_child(_countdown)
	var buttons := UI.hbox(20)
	buttons.alignment = BoxContainer.ALIGNMENT_CENTER
	_retry_btn = UI.button("Retry now", func() -> void: Network.retry_now(), UI.FS_BODY, "cyan")
	buttons.add_child(_retry_btn)
	_store_btn = UI.button("Get the update", func() -> void: OS.shell_open(AppConfig.release_url("store_url")), UI.FS_BODY, "gold")
	_store_btn.visible = false
	buttons.add_child(_store_btn)
	_menu_btn = UI.button("Back to menu", func() -> void: GameState.leave_room(), UI.FS_BODY, "ghost")
	_menu_btn.visible = false
	buttons.add_child(_menu_btn)
	if not Device.is_touch():  # phones close apps themselves
		buttons.add_child(UI.button("Quit", func() -> void: get_tree().quit(), UI.FS_BODY, "ghost"))
	col.add_child(buttons)
	visible = false
	_panel.scale = Vector2.ONE * 0.9
	modulate.a = 0.0


func _process(delta: float) -> void:
	if debug_force_disconnected:
		_ever_connected = true  # the lab shows the "lost connection" wording
	var connected: bool = Network.is_connected_to_server() and not debug_force_disconnected
	var needed: bool = GameState.in_room() or Network.incompatible or debug_force_disconnected
	if connected or not needed:
		_ever_connected = _ever_connected or connected
		_not_connected_for = 0.0
		if _shown:
			_hide()
		return
	_not_connected_for += delta
	if _not_connected_for < SHOW_AFTER_SECONDS:
		return
	if not _shown:
		_show()
	_border_time += delta
	_dots_time += delta
	# Nothing is static: the panel breathes and the title bobs (brief §0).
	if _show_tween == null or not _show_tween.is_running():
		_panel.scale = Vector2.ONE * (1.0 + 0.008 * sin(_border_time * 2.0))
	_title.position.y = sin(_border_time * 3.0) * 2.0

	_menu_btn.visible = Device.is_touch() and GameState.in_room() and not Network.incompatible
	if Network.incompatible:
		_title.text = "Update required"
		_title.add_theme_color_override("font_color", UI.COLOR_GOLD)
		_style.set_border_width_all(4)
		_style.border_color = UI.COLOR_GOLD
		_style.shadow_color = Color(UI.COLOR_GOLD, 0.3)
		_style.shadow_size = 10
		_style.shadow_offset = Vector2(0, 4)
		_attempt.visible = false
		_detail.text = Network.last_error
		_countdown.text = ""
		var in_store := not AppConfig.release_url("store_url").is_empty()
		_store_btn.visible = in_store
		_retry_btn.visible = not in_store
		_retry_btn.disabled = true
		return

	# Pulsing red border: 2 ↔ 5 px with a soft red halo.
	var k := 0.5 + 0.5 * sin(_border_time * TAU / PULSE_PERIOD)
	_style.set_border_width_all(2 + roundi(3.0 * k))
	_style.border_color = UI.COLOR_RED.lerp(Color.WHITE, 0.25 * k)
	_style.shadow_color = Color(UI.COLOR_RED, 0.2 + 0.3 * k)
	_style.shadow_size = 6 + roundi(8.0 * k)
	_style.shadow_offset = Vector2(0, 4)

	_store_btn.visible = false
	_retry_btn.visible = true
	_retry_btn.disabled = false
	_title.add_theme_color_override("font_color", UI.COLOR_TEXT)
	var dots := int(_dots_time / DOT_PERIOD) % 4
	var base := "Reconnecting" if _ever_connected else "Connecting"
	_title.text = base + ".".repeat(dots)
	_attempt.visible = true
	var attempt: int = Network.attempt
	if attempt != _last_attempt:
		_last_attempt = attempt
		_attempt.set_text_juicy("Attempt %d" % maxi(attempt, 1))
		_attempt.wobble(4.0, 0.3)
	var server := AppConfig.server_label(Network.url)
	_detail.text = Network.last_error if not Network.last_error.is_empty() else "Looking for %s" % server
	var wait: float = Network.seconds_until_retry()
	if wait > 0.0:
		_countdown.text = "Next try in %.0f s" % ceilf(wait)
	else:
		_countdown.text = "Trying %s…" % server


func default_focus() -> Control:
	return _retry_btn if visible and not _retry_btn.disabled else null


func _show() -> void:
	_shown = true
	visible = true
	_dots_time = 0.0
	_border_time = 0.0
	_last_attempt = -1
	if _show_tween != null:
		_show_tween.kill()
	_panel.pivot_offset = _panel.size / 2.0
	_panel.scale = Vector2.ONE * 0.9
	modulate.a = 0.0
	_show_tween = create_tween().set_parallel(true)
	_show_tween.tween_property(self, "modulate:a", 1.0, 0.25)
	_show_tween.tween_property(_panel, "scale", Vector2.ONE, 0.25).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)


func _hide() -> void:
	_shown = false
	if _show_tween != null:
		_show_tween.kill()
	_show_tween = create_tween().set_parallel(true)
	_show_tween.tween_property(_panel, "scale", Vector2.ONE * 0.85, 0.12).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	_show_tween.tween_property(self, "modulate:a", 0.0, 0.12)
	_show_tween.chain().tween_callback(func() -> void:
		if not _shown:
			visible = false)
