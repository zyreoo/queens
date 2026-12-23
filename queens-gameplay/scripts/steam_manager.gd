extends Node
## SteamManager (autoload)
##
## Thin, optional wrapper around the GodotSteam GDExtension
## (res://addons/godotsteam/). The game must keep working when:
##   * the Steam client is not running or the user is offline,
##   * the GDExtension library failed to load (unsupported platform, missing .so/.dll),
##   * the game is run from the editor without Steam.
## In all those cases `is_steam_ready` stays false and `player_name` falls back to a
## local name, so the rest of the game never has to care.
##
## IMPORTANT: this script never uses the bare `Steam` identifier. If the extension is
## missing, `Steam.foo()` would be a *parse error* and break every script that loads
## this autoload. We always go through `Engine.get_singleton("Steam")` instead.
##
## Usage from other scripts (no dependency on networking code):
##   SteamManager.player_name           -> String, always set
##   SteamManager.steam_id              -> int, 0 when Steam is unavailable
##   SteamManager.is_steam_ready        -> bool
##   SteamManager.set_room_presence("ABCD", "In room ABCD")   # when the player is in a room
##   SteamManager.clear_room_presence()       # when the player leaves the room
##   SteamManager.open_invite_dialog()        # Steam overlay "invite friends" for the room
##   SteamManager.room_join_requested.connect(func(code): ...)  # friend accepted an invite
##   SteamManager.take_pending_room_code()    # code from a cold launch via invite ("" if none)
##
## See STEAM.md (repo root) for the friend-invite / Rich Presence flow.

## Emitted when the player accepts a Steam invite or clicks "Join game" on a friend.
## `room_code` is the room code the friend published with set_room_presence().
signal room_join_requested(room_code: String)
## Emitted once after initialization, whether Steam came up or not.
signal steam_initialized(success: bool)

## The App ID lives in one place: res://steam_appid.txt (exported through the
## presets' include_filter; see STEAM.md).
const APP_ID_FILE: String = "res://steam_appid.txt"
## Valve's public test app ("Spacewar"), used until we have our own App ID.
const TEST_APP_ID: int = 480

## A release build launched outside Steam asks Steam to relaunch it
## (Steam.restartAppIfNecessary). Never done in debug builds or with TEST_APP_ID.
## Set to false for a DRM-free build.
const RELAUNCH_THROUGH_STEAM: bool = true

## Prefix used in the Rich Presence "connect" string. Steam passes the connect string to
## the game verbatim: as the `join_game_requested` signal while running, or as extra
## command-line arguments on a cold launch, e.g. `+connect_room ABCD`.
const CONNECT_PREFIX: String = "+connect_room"

const FALLBACK_NAME: String = "Player"

var app_id: int = TEST_APP_ID
var is_steam_ready: bool = false
var steam_id: int = 0
var player_name: String = FALLBACK_NAME
## Human-readable reason when Steam is not available (for logs / a debug label).
var init_error: String = ""

## What the server expects in GetAuthTicketForWebApi (its STEAM_IDENTITY).
const WEB_IDENTITY := "queens-server"
const TICKET_TIMEOUT_SECONDS := 3.0

signal _ticket_ready(hex: String)

var _ticket_handle := 0
var _steam: Object = null
var _pending_room_code: String = ""


func _ready() -> void:
	app_id = _read_app_id()
	# Not the name of the computer's user: other players see it. A number, because
	# two players in a room cannot have the same name.
	player_name = "%s%d" % [FALLBACK_NAME, randi_range(1000, 9999)]
	_pending_room_code = _room_code_from_args(OS.get_cmdline_args())
	_init_steam()
	steam_initialized.emit(is_steam_ready)


func _process(_delta: float) -> void:
	if is_steam_ready:
		_steam.run_callbacks()


func _exit_tree() -> void:
	if is_steam_ready:
		_cancel_ticket()
		_steam.clearRichPresence()
		_steam.steamShutdown()


# --- identity --------------------------------------------------------------------------

## A fresh ticket that proves our Steam account to the server, as hex; "" when
## Steam is missing, refuses, or takes longer than TICKET_TIMEOUT_SECONDS.
func web_ticket() -> String:
	if not is_steam_ready:
		return ""
	_cancel_ticket()
	_ticket_handle = int(_steam.getAuthTicketForWebApi(WEB_IDENTITY))
	if _ticket_handle == 0:
		return ""
	var handle := _ticket_handle
	get_tree().create_timer(TICKET_TIMEOUT_SECONDS).timeout.connect(func() -> void:
		if _ticket_handle == handle:
			_ticket_ready.emit(""))
	return await _ticket_ready


func _on_web_ticket(handle: int, result: int, size: int, buffer: PackedByteArray) -> void:
	if handle != _ticket_handle:
		return  # an older request
	const RESULT_OK := 1
	_ticket_ready.emit(buffer.slice(0, size).hex_encode() if result == RESULT_OK else "")


## The server has checked the previous ticket long ago.
func _cancel_ticket() -> void:
	if _ticket_handle != 0:
		_steam.cancelAuthTicket(_ticket_handle)
		_ticket_handle = 0


## The Steam keyboard over the game (Steam Deck, Big Picture). `rect` is the text
## field in window pixels; it stays visible. The keys arrive as normal key events.
## Returns false when there is none, e.g. without Steam.
func show_keyboard(rect: Rect2i) -> bool:
	if not is_steam_ready:
		return false
	const SINGLE_LINE := 0
	return bool(_steam.showFloatingGamepadTextInput(SINGLE_LINE, rect.position.x, rect.position.y, rect.size.x, rect.size.y))


# --- Rich Presence / friend invites --------------------------------------------------

## Publish the current room so friends can "Join game" from the Steam friends list.
func set_room_presence(room_code: String, status: String) -> void:
	if not is_steam_ready or room_code.is_empty():
		return
	_steam.setRichPresence("connect", "%s %s" % [CONNECT_PREFIX, room_code])
	# "status" is shown in the Steam client's "View game info"; the localized
	# "steam_display" token needs a Rich Presence localization file in Steamworks.
	_steam.setRichPresence("status", status)


func clear_room_presence() -> void:
	if is_steam_ready:
		_steam.clearRichPresence()


## Opens the Steam overlay invite dialog for the room published with set_room_presence().
## Returns false when Steam / the overlay is unavailable (show the room code instead).
func open_invite_dialog(room_code: String) -> bool:
	if not is_steam_ready or room_code.is_empty():
		return false
	_steam.activateGameOverlayInviteDialogConnectString("%s %s" % [CONNECT_PREFIX, room_code])
	return true


## Room code passed on the command line when the game was started from a Steam invite.
## Returns it once, then "" (so the lobby screen only auto-joins on the first check).
func take_pending_room_code() -> String:
	var code := _pending_room_code
	_pending_room_code = ""
	return code


# --- Internals ---------------------------------------------------------------------------

func _init_steam() -> void:
	if not Engine.has_singleton("Steam"):
		init_error = "GodotSteam extension not loaded on this platform/build"
		print("[SteamManager] %s; running without Steam." % init_error)
		return
	_steam = Engine.get_singleton("Steam")

	if RELAUNCH_THROUGH_STEAM and not OS.is_debug_build() and app_id != TEST_APP_ID:
		if _steam.restartAppIfNecessary(app_id):
			print("[SteamManager] relaunching through Steam (app %d)" % app_id)
			get_tree().quit()
			return

	# embed_callbacks=false: we call run_callbacks() ourselves in _process().
	var result: Dictionary = _steam.steamInitEx(app_id, false)
	var status: int = int(result.get("status", -1))
	if status != 0:  # 0 == Steam.STEAM_API_INIT_RESULT_OK
		init_error = "Steam init failed (status %d): %s" % [status, str(result.get("verbal", ""))]
		print("[SteamManager] %s; running without Steam." % init_error)
		return

	is_steam_ready = true
	steam_id = _steam.getSteamID()
	var persona: String = _steam.getPersonaName()
	if not persona.strip_edges().is_empty():
		player_name = persona.strip_edges().left(20)
	_steam.connect("join_game_requested", _on_join_game_requested)
	_steam.connect("get_ticket_for_web_api", _on_web_ticket)
	print("[SteamManager] Steam ready: %s (%d), app %d" % [player_name, steam_id, app_id])


func _read_app_id() -> int:
	var text := FileAccess.get_file_as_string(APP_ID_FILE).strip_edges()
	var id := text.to_int() if text.is_valid_int() else 0
	if id <= 0:
		id = TEST_APP_ID
		push_warning("[SteamManager] no App ID in %s; using the test app %d" % [APP_ID_FILE, id])
	if id == TEST_APP_ID and not OS.is_debug_build():
		push_error("[SteamManager] release build with the test App ID %d; see STEAM.md" % id)
	return id


func _on_join_game_requested(_friend_id: int, connect_string: String) -> void:
	var code := _room_code_from_args(connect_string.split(" ", false))
	if not code.is_empty():
		room_join_requested.emit(code)


func _room_code_from_args(args: PackedStringArray) -> String:
	var i := args.find(CONNECT_PREFIX)
	if i >= 0 and i + 1 < args.size():
		return args[i + 1].strip_edges()
	return ""
