extends Control
## "Privacy" panel: link to the privacy policy and "Delete my data". Self-contained:
##   const PrivacyDialog = preload("res://scripts/ui/privacy_dialog.gd")
##   PrivacyDialog.open(some_full_screen_control)
## The phone and tablet menu has a button for it (touch_layout.gd); a settings
## screen can open the same panel.
##
## Delete my data:
##   1. asks the server to erase what it keeps (DELETE /account in the server's
##      PROTOCOL.md) when its hello lists "delete_account". If that fails nothing
##      is erased here, so the player can try again. Steam players prove
##      who they are with a fresh ticket, guests with their session token;
##   2. leaves the room, which frees the seat and the name in it;
##   3. erases the name, the settings and the session token on this device.

const Protocol = preload("res://scripts/protocol.gd")
const AppConfig = preload("res://scripts/app_config.gd")
const UI = preload("res://scripts/ui/ui.gd")
const FEATURE := "delete_account"
const REQUEST_SECONDS := 15.0

var _text: Label
var _delete_btn: Button
var _confirming := false
var _close_btn: Button
var _focus_before: Control


static func open(parent: Control) -> Control:
	var old := parent.get_node_or_null("PrivacyDialog")
	if old != null:
		return old
	var d: Control = (load("res://scripts/ui/privacy_dialog.gd") as GDScript).new()
	d.name = "PrivacyDialog"
	parent.add_child(d)
	return d


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	add_to_group("back_handler")
	var dim := ColorRect.new()
	dim.color = Color(UI.COLOR_INK, 0.72)
	dim.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(dim)
	dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var col := UI.centered_column(self, 860.0)
	col.add_child(UI.heading("Privacy"))
	_text = UI.label("Your name and your moves are sent to the game server so that others can play with you. No ads, no tracking.",
		UI.FS_SMALL)
	_text.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_text.custom_minimum_size = Vector2(820, 90)
	col.add_child(_text)
	var buttons := UI.hbox(16)
	buttons.alignment = BoxContainer.ALIGNMENT_CENTER
	var url := AppConfig.release_url("privacy_url")
	var policy := UI.button("Privacy policy", func() -> void: OS.shell_open(url), UI.FS_BODY, "cyan")
	policy.disabled = url.is_empty()
	buttons.add_child(policy)
	_delete_btn = UI.button("Delete my data", _on_delete, UI.FS_BODY, "red")
	buttons.add_child(_delete_btn)
	_close_btn = UI.button("Close", queue_free, UI.FS_BODY, "ghost")
	buttons.add_child(_close_btn)
	col.add_child(buttons)
	# Keys and pads stay on these buttons, not on what is behind the panel.
	var row := buttons.get_children().filter(func(b: Button) -> bool: return not b.disabled)
	for i in row.size():
		var b: Button = row[i]
		var before: Button = row[i - 1]
		var after: Button = row[(i + 1) % row.size()]
		b.focus_neighbor_left = b.get_path_to(before)
		b.focus_previous = b.get_path_to(before)
		b.focus_neighbor_right = b.get_path_to(after)
		b.focus_next = b.get_path_to(after)
		b.focus_neighbor_top = NodePath(".")
		b.focus_neighbor_bottom = NodePath(".")
	_focus_before = get_viewport().gui_get_focus_owner()
	if _focus_before != null:
		_close_btn.grab_focus()


func _exit_tree() -> void:
	if is_instance_valid(_focus_before) and _focus_before.is_inside_tree() and _focus_before.is_visible_in_tree():
		_focus_before.grab_focus.call_deferred()


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("ui_cancel") or event.is_action_pressed("pause"):
		queue_free()
		get_viewport().set_input_as_handled()


func handle_back() -> bool:
	queue_free()
	return true


func _on_delete() -> void:
	if not _confirming:
		_confirming = true
		_text.text = "This erases your name, settings and saved seat on this device, and what the server keeps about you. You leave the room you are in. It cannot be undone."
		_delete_btn.text = "Yes, delete"
		return
	_delete_btn.disabled = true
	_text.text = "Deleting…"
	delete_data(get_tree(), weakref(self))


func _finished(problem: String) -> void:
	_delete_btn.disabled = false
	if not problem.is_empty():
		_text.text = "%s Nothing was deleted. Please try again." % problem
		return
	_text.text = "Done. Nothing about you is left on this device."
	_delete_btn.visible = false
	_close_btn.focus_neighbor_left = NodePath(".")
	_close_btn.focus_neighbor_right = NodePath(".")
	_close_btn.focus_next = NodePath(".")
	_close_btn.focus_previous = NodePath(".")
	if _focus_before != null:
		_close_btn.grab_focus()


## Static, with its request under the root: the server throws us out of the room
## before it answers, and that frees the screen with the dialog on it.
static func delete_data(tree: SceneTree, dialog: WeakRef) -> void:
	var problem := await _delete_on_server(tree)
	if problem.is_empty():
		if GameState.in_room():
			GameState.leave_room()
		erase_local()
		AppLifecycle.data_deleted.emit()
	var d: Variant = dialog.get_ref()
	if d != null and d.is_inside_tree():
		d._finished(problem)


## "" when the server erased the data or keeps none, else what went wrong.
static func _delete_on_server(tree: SceneTree) -> String:
	var token := _session_token()
	var steam: bool = SteamManager.is_steam_ready
	if not steam and token.is_empty():
		return ""  # a guest without a seat: the server knows nothing about them
	if not Network.is_connected_to_server():
		return "The game server cannot be reached."
	if not Network.supports(FEATURE):
		return ""  # this server keeps nothing after you leave a room
	steam = steam and Network.supports("steam_auth")
	var auth := "Bearer " + token
	if steam:
		var ticket: String = await SteamManager.web_ticket()
		if ticket.is_empty():
			return "Steam did not answer."
		auth = "Steam " + ticket
	elif token.is_empty():
		return ""
	var http := HTTPRequest.new()
	http.timeout = REQUEST_SECONDS
	tree.root.add_child(http)
	var err := http.request(account_url(Network.url), ["Authorization: " + auth], HTTPClient.METHOD_DELETE)
	if err != OK:
		http.queue_free()
		return "The request could not be sent."
	var answer: Array = await http.request_completed
	http.queue_free()
	var code: int = answer[1]
	if answer[0] != HTTPRequest.RESULT_SUCCESS:
		return "The game server cannot be reached."
	# 401 for a session token: that seat is already gone from the server.
	if code == 204 or (code == 401 and not steam):
		return ""
	return "The server is busy." if code in [429, 503] else "The server did not confirm (%d)." % code


## wss://host/ws -> https://host/account
static func account_url(ws_url: String) -> String:
	var u := ws_url.replace("wss://", "https://").replace("ws://", "http://")
	var slash := u.find("/", u.find("://") + 3)
	return (u if slash < 0 else u.left(slash)) + "/account"


static func _session_token() -> String:
	var cfg := ConfigFile.new()
	return str(cfg.get_value("session", "token", "")) if cfg.load(AppConfig.session_path()) == OK else ""


## Name, settings, server override and rejoin token, then back to the defaults.
static func erase_local() -> void:
	Network.clear_session()
	for path in [AppConfig.session_path(), AppConfig.SETTINGS_PATH]:
		if FileAccess.file_exists(path):
			DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
	Network.set_player_name("Player")
	Effects.load_settings()
	for key in Effects.settings:
		Effects.settings_changed.emit(key, Effects.settings[key])
