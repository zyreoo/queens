extends Node
## Autoload "AppLifecycle": what happens when the app leaves the screen and
## comes back, and the Android back button.
##
##   PAUSED   (home button, call, screen lock)   -> background: Network.set_paused(true),
##            sound off, screens frozen, a few frames per second at most
##   RESUMED  (or FOCUS_IN, see below)           -> foreground: Network.set_paused(false),
##            which checks the connection or reopens it at once
##   FOCUS_OUT / FOCUS_IN alone (Control Center, another desktop window)
##                                                -> lower frame rate only; still connected
##   back button                                  -> signal back_requested (scripts/ui/back_handler.gd);
##            application/config/quit_on_go_back is off, so it never quits by itself
##
## iOS does not always deliver RESUMED, so FOCUS_IN and any touch also count as
## coming back. Every transition is safe to receive twice.
##
## This node owns Engine.max_fps: set `foreground_fps` instead of the engine value.
## app.gd reports each screen with set_screen(): with the mobile quality preset
## (Effects.lite) the menu runs at 30 fps and rooms at 60, and the screen is kept
## on only while we sit in a room.

signal entered_background
signal entered_foreground
## The player erased their data (scripts/ui/privacy_dialog.gd): forget copies on screen.
signal data_deleted
signal back_requested

const BACKGROUND_FPS := 5
const UNFOCUSED_FPS_MOBILE := 10
const UNFOCUSED_FPS_DESKTOP := 30
const LITE_FPS_MENU := 30
const LITE_FPS_ROOM := 60

## Frame cap while the app is in front (0 = only vsync).
var foreground_fps := 0:
	set(v):
		foreground_fps = maxi(v, 0)
		_apply_frame_rate()

var in_background := false
var focused := true
var _screen := "menu"

var _was_muted := false
var _frozen: Node = null
var _frozen_mode := Node.PROCESS_MODE_INHERIT


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	Effects.settings_changed.connect(func(key: String, _v: Variant) -> void:
		if key == "quality":
			set_screen(_screen))


## "menu", "lobby", "game" or "result": picks the frame cap and screen lock.
func set_screen(screen: String) -> void:
	_screen = screen
	var in_menu := screen == "menu"
	foreground_fps = (LITE_FPS_MENU if in_menu else LITE_FPS_ROOM) if Effects.lite else 0
	DisplayServer.screen_set_keep_on(not in_menu)


func _notification(what: int) -> void:
	match what:
		NOTIFICATION_APPLICATION_PAUSED:
			_enter_background()
		NOTIFICATION_APPLICATION_RESUMED:
			_enter_foreground()
		NOTIFICATION_APPLICATION_FOCUS_OUT:
			focused = false
			_apply_frame_rate()
		NOTIFICATION_APPLICATION_FOCUS_IN:
			focused = true
			_apply_frame_rate()
			_enter_foreground()
		NOTIFICATION_WM_GO_BACK_REQUEST:
			back_requested.emit()


## A touch can only reach us when we are on screen, whatever the OS told us.
func _input(event: InputEvent) -> void:
	if in_background and (event is InputEventScreenTouch or event is InputEventMouseButton):
		_enter_foreground()


func _enter_background() -> void:
	if in_background:
		return
	in_background = true
	Network.set_paused(true)
	_was_muted = AudioServer.is_bus_mute(0)
	AudioServer.set_bus_mute(0, true)
	# Tweens, timers and shaders' clocks stop with the scene; the state stays.
	_frozen = get_tree().current_scene
	if _frozen != null:
		_frozen_mode = _frozen.process_mode
		_frozen.process_mode = Node.PROCESS_MODE_DISABLED
	_apply_frame_rate()
	entered_background.emit()


func _enter_foreground() -> void:
	if not in_background:
		return
	in_background = false
	AudioServer.set_bus_mute(0, _was_muted)
	if is_instance_valid(_frozen):
		_frozen.process_mode = _frozen_mode
	_frozen = null
	_apply_frame_rate()
	Network.set_paused(false)
	entered_foreground.emit()


func _apply_frame_rate() -> void:
	var fps := foreground_fps
	if in_background:
		fps = BACKGROUND_FPS
	elif not focused:
		var cap := UNFOCUSED_FPS_MOBILE if OS.has_feature("mobile") else UNFOCUSED_FPS_DESKTOP
		fps = cap if fps == 0 else mini(fps, cap)
	Engine.max_fps = fps
	OS.low_processor_usage_mode = in_background
