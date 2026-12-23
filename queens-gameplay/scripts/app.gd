extends Control
## Root of the client (scenes/main.tscn). Picks which screen to show from
## GameState and hosts the overlays (connection dialog, toasts).
##
##   not in a room                                   -> Menu
##   game selecting/playing                           -> Game
##   game finished and its result not dismissed yet   -> Result
##   otherwise (room.phase lobby, no game yet)        -> Lobby

const Protocol = preload("res://scripts/protocol.gd")
const UI = preload("res://scripts/ui/ui.gd")
const ConnectionOverlay = preload("res://scripts/ui/connection_overlay.gd")
const SettingsPanel = preload("res://scripts/ui/settings_panel.gd")

const SCREENS := {
	"menu": preload("res://scenes/screens/menu_screen.tscn"),
	"lobby": preload("res://scenes/screens/lobby_screen.tscn"),
	"game": preload("res://scenes/screens/game_screen.tscn"),
	"result": preload("res://scenes/screens/result_screen.tscn"),
}

var _screen_host: Control
var _current_name := ""
var _current: Node = null
var _toast: Label
var _settings: SettingsPanel
var _toast_tween: Tween
var _presence := ""
var _invite_code := ""                  # accepted Steam invite, not joined yet
var _invite_dialog: ConfirmationDialog


func _ready() -> void:
	add_to_group("app")
	theme = UI.make_theme()
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

	_screen_host = Control.new()
	_screen_host.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(_screen_host)

	_toast = UI.label("", 28, UI.COLOR_TEXT)
	_toast.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_toast.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_toast.set_anchors_and_offsets_preset(Control.PRESET_CENTER_TOP)
	_toast.offset_left = -500
	_toast.offset_right = 500
	_toast.offset_top = 16
	_toast.offset_bottom = 90
	var toast_bg := UI.panel_style(Color(0.35, 0.05, 0.05, 0.9))
	toast_bg.set_content_margin_all(10)
	_toast.add_theme_stylebox_override("normal", toast_bg)
	_toast.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_toast.visible = false
	add_child(_toast)

	add_child(ConnectionOverlay.new())
	_settings = SettingsPanel.new()
	add_child(_settings)
	_settings.visibility_changed.connect(_update_input_block)

	GameState.room_changed.connect(_route)
	GameState.game_changed.connect(_route)
	GameState.left_room.connect(_on_left_room)
	GameState.server_error.connect(func(_code: String, text: String, _request_type: String) -> void: show_toast(text))
	Network.connection_error.connect(_on_connection_error)
	Network.server_restarting.connect(func(msg: Dictionary) -> void:
		var minutes := maxi(1, ceili(float(msg.get("eta_seconds", 60)) / 60.0))
		show_toast("The server restarts within %d min. Running games are kept; new ones have to wait." % minutes, 12.0))
	Network.session_lost.connect(_update_input_block)
	Network.session_ready.connect(func(_in_room: bool) -> void: _update_input_block())
	GameState.room_changed.connect(_update_input_block)

	GameState.room_changed.connect(_update_presence)
	GameState.game_changed.connect(_update_presence)
	_invite_dialog = ConfirmationDialog.new()
	_invite_dialog.title = "Steam invite"
	_invite_dialog.ok_button_text = "Leave and join"
	_invite_dialog.confirmed.connect(func() -> void: GameState.leave_room())
	_invite_dialog.canceled.connect(func() -> void: _invite_code = "")
	add_child(_invite_dialog)
	SteamManager.room_join_requested.connect(_on_invite)
	Network.session_ready.connect(func(_in_room: bool) -> void: _follow_invite.call_deferred())

	_route()
	_on_invite(SteamManager.take_pending_room_code())
	Network.connect_to_server()
	# CRT post-process over everything (settings are loaded by the Effects autoload).
	Effects.install_crt(self)


func _route() -> void:
	var target := "menu"
	if GameState.in_room():
		var phase: String = GameState.phase()
		if phase == Protocol.PHASE_SELECTING or phase == Protocol.PHASE_PLAYING:
			target = "game"
		elif phase == Protocol.PHASE_FINISHED and not GameState.result_acknowledged and _played_in_last_game():
			target = "result"
		else:
			target = "lobby"
	if target == _current_name:
		return
	if _current != null:
		_current.queue_free()
	_current_name = target
	_current = SCREENS[target].instantiate()
	_screen_host.add_child(_current)


## A player who joined after the last game ended goes straight to the lobby.
func _played_in_last_game() -> bool:
	for pr in Protocol.result_players(Protocol.result(GameState.game)):
		if pr is Dictionary and Protocol.result_player_id(pr) == GameState.player_id:
			return true
	return false


## The overlay stops the mouse; this stops keyboard and gamepad focus from
## reaching the screen under it while we are in a room but offline.
func _update_input_block() -> void:
	var blocked: bool = _settings.visible or (GameState.in_room() and not Network.is_connected_to_server())
	_screen_host.focus_behavior_recursive = Control.FOCUS_BEHAVIOR_DISABLED if blocked \
		else Control.FOCUS_BEHAVIOR_INHERITED


## Friends see where we are and can join from the Steam friends list.
func _update_presence() -> void:
	var text := ""
	if GameState.in_room():
		var playing: bool = Protocol.room_phase(GameState.room) == Protocol.ROOM_IN_GAME
		text = "In game" if playing else "In room %s" % Protocol.room_code(GameState.room)
	if text == _presence:
		return
	_presence = text
	if text.is_empty():
		SteamManager.clear_room_presence()
	else:
		SteamManager.set_room_presence(Protocol.room_code(GameState.room), text)


## A friend's invite, accepted in Steam: at startup, in the menu or mid-game.
func _on_invite(code: String) -> void:
	_invite_code = code.strip_edges().to_upper()
	_follow_invite()


## Joins the invited room once we are online and in no other room. Leaving a
## room for it is the player's decision.
func _follow_invite() -> void:
	if _invite_code.is_empty() or not Network.is_connected_to_server():
		return
	if not GameState.in_room():
		var player := Network.player_name.strip_edges()
		var code := _invite_code
		_invite_code = ""
		_invite_dialog.hide()
		show_toast("Joining %s from your Steam invite…" % code)
		Network.send(Protocol.join_room(player if not player.is_empty() else SteamManager.player_name, code))
	elif Protocol.room_code(GameState.room) == _invite_code:
		_invite_code = ""
	elif not _invite_dialog.visible:
		var playing: bool = Protocol.room_phase(GameState.room) == Protocol.ROOM_IN_GAME
		_invite_dialog.dialog_text = "Leave this %s to join room %s?%s" % ["game" if playing else "room", _invite_code,
			"\nYou lose the game you are playing." if playing else ""]
		_invite_dialog.popup_centered()


func open_settings() -> void:
	_settings.open()


## Before the screens and the focused control: Alt+Enter must not press a button.
func _input(event: InputEvent) -> void:
	if not (event is InputEventKey and event.pressed and not event.echo) or not Effects.can_change_window():
		return
	if event.keycode == KEY_F11 or (event.alt_pressed and event.keycode in [KEY_ENTER, KEY_KP_ENTER]):
		Effects.toggle_fullscreen()
		get_viewport().set_input_as_handled()


func _unhandled_key_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_ESCAPE:
		_settings.toggle()
		get_viewport().set_input_as_handled()


func _on_left_room(reason: String) -> void:
	_follow_invite.call_deferred()
	match reason:
		"", Protocol.LEFT_LEFT, Protocol.LEFT_CANCELLED:
			pass
		"session_expired", "timeout":
			show_toast("You were away too long and lost your seat.")
		Protocol.LEFT_KICKED:
			show_toast(Protocol.ERROR_TEXT["kicked"])
		Protocol.LEFT_DELETED:
			show_toast("Your data was deleted.")
		"room_closed":
			show_toast("The room was closed after being idle.")
		"replaced":
			show_toast("You joined this room from another window.")
		_:
			show_toast("You left the room (%s)." % reason)


func _on_connection_error(message: String) -> void:
	# While disconnected the connection dialog shows the error; toast only otherwise.
	if Network.is_connected_to_server():
		show_toast(message)


func show_toast(text: String, seconds: float = 4.0) -> void:
	_toast.text = text
	_toast.visible = true
	_toast.modulate.a = 1.0
	if _toast_tween != null:
		_toast_tween.kill()
	_toast_tween = create_tween()
	_toast_tween.tween_interval(seconds)
	_toast_tween.tween_property(_toast, "modulate:a", 0.0, 0.6)
	_toast_tween.tween_callback(func() -> void: _toast.visible = false)


func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_CLOSE_REQUEST:
		Network.disconnect_from_server()
