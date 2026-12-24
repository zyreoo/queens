extends SceneTree
## Headless test of "Delete my data" (scripts/ui/privacy_dialog.gd) with a small HTTP
## server in this process. It moves the real user:// settings aside and puts them back.
##   Godot --headless --path queens-gameplay -s res://tests/privacy_test.gd -- \
##       --profile=privacytest --server=ws://127.0.0.1:18558
## Exits 0 when every check passes, 1 otherwise.

const AppConfig = preload("res://scripts/app_config.gd")

var failures := 0
var checks := 0
var http := TCPServer.new()
var client: StreamPeerTCP
var request := ""
var status := "204 No Content"


class FakeSteam extends RefCounted:
	var manager: Node
	var answer := 1
	func getAuthTicketForWebApi(_identity: String) -> int:
		manager._on_web_ticket.call_deferred(7, answer, 2, PackedByteArray([0xAB, 0xCD]))
		return 7
	func run_callbacks() -> void:
		pass
	func cancelAuthTicket(_handle: int) -> void:
		pass


func _initialize() -> void:
	_run.call_deferred()


func _process(_delta: float) -> bool:
	if http.is_listening() and http.is_connection_available():
		client = http.take_connection()
	if client != null:
		client.poll()
		if client.get_available_bytes() > 0:
			request = client.get_utf8_string(client.get_available_bytes())
			client.put_data(("HTTP/1.1 %s\r\nContent-Length: 0\r\nConnection: close\r\n\r\n" % status).to_utf8_buffer())
			client = null
	return false


func check(ok: bool, what: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		print("[privacy] FAIL: " + what)


func _run() -> void:
	var saved := FileAccess.get_file_as_string(AppConfig.SETTINGS_PATH) if FileAccess.file_exists(AppConfig.SETTINGS_PATH) else ""
	var net := root.get_node("Network")
	var dialog_script: GDScript = load("res://scripts/ui/privacy_dialog.gd")
	check(dialog_script.account_url("wss://play.example.com/ws") == "https://play.example.com/account", "account url")
	check(dialog_script.account_url("ws://localhost:8080") == "http://localhost:8080/account", "account url without a path")
	http.listen(18558, "127.0.0.1")
	net.set_process(false)  # no WebSocket here: pretend to be connected
	net.set("connection_state", net.State.CONNECTED)
	net.set("_session_ready", true)

	for server_ok in [false, true]:
		status = "204 No Content" if server_ok else "500 Internal Server Error"
		request = ""
		_fill()
		net.set("_features", ["delete_account"])
		var d: Control = dialog_script.open(root.get_child(0) if root.get_child(0) is Control else _host())
		var button: Button = d.get("_delete_btn")
		button.pressed.emit()
		await process_frame
		check(FileAccess.file_exists(AppConfig.SETTINGS_PATH) and request.is_empty(), "the first press only asks")
		button.pressed.emit()
		await create_timer(1.0).timeout
		check(request.begins_with("DELETE /account ") and request.contains("Authorization: Bearer tok123"), "asks the server: %s" % request.left(60))
		check(FileAccess.file_exists(AppConfig.session_path()) != server_ok, "session file %s" % ("erased" if server_ok else "kept after a failure"))
		check(FileAccess.file_exists(AppConfig.SETTINGS_PATH) != server_ok, "settings file %s" % ("erased" if server_ok else "kept after a failure"))
		d.free()

	_fill()
	request = ""
	net.set("_features", [])
	var last: Control = dialog_script.open(_host())
	last.get("_delete_btn").pressed.emit()
	last.get("_delete_btn").pressed.emit()
	await create_timer(0.4).timeout
	check(request.is_empty(), "no request to a server without accounts")
	check(not FileAccess.file_exists(AppConfig.session_path()) and AppConfig.player_name() == "", "still erased here")

	# The policy button: active once config/privacy_url is a real https address.
	var policy_dialog: Control = dialog_script.open(_host())
	var policy := policy_dialog.find_children("*", "Button", true, false).filter(func(b: Button) -> bool: return b.text == "Privacy policy")
	check(policy.size() == 1 and not policy[0].disabled, "the privacy policy button is active")
	check(AppConfig.release_url("privacy_url").begins_with("https://"), "the privacy policy has an https address")
	policy_dialog.free()

	# Keys and pads: the focus moves in, stays in, and Esc or B closes only this panel.
	var field := LineEdit.new()
	root.add_child(field)
	field.grab_focus()
	var keys: Control = dialog_script.open(_host())
	check(keys.is_ancestor_of(root.gui_get_focus_owner()), "the panel takes the focus")
	for action in ["ui_left", "ui_right", "ui_right", "ui_right", "ui_right", "ui_up", "ui_down", "ui_focus_next", "ui_focus_next", "ui_focus_next"]:
		var e := InputEventAction.new()
		e.action = action
		e.pressed = true
		root.push_input(e)
		check(root.gui_get_focus_owner() != null and keys.is_ancestor_of(root.gui_get_focus_owner()), "focus stays inside after " + action)
	var cancel := InputEventAction.new()
	cancel.action = "ui_cancel"
	cancel.pressed = true
	root.push_input(cancel)
	await process_frame
	await process_frame
	check(not is_instance_valid(keys) and root.gui_get_focus_owner() == field, "cancel closes it and gives the focus back")
	field.free()

	# A Steam player: the account goes by ticket, even without a seat.
	var steam := root.get_node("SteamManager")
	var fake := FakeSteam.new()
	fake.manager = steam
	var real: Variant = steam.get("_steam")
	steam.set("_steam", fake)
	steam.set("is_steam_ready", true)
	net.set("_features", ["delete_account", "steam_auth"])
	for case in [[2, "204 No Content", false], [1, "401 Unauthorized", false], [1, "204 No Content", true]]:
		AppConfig.save_player_name("Alice")
		fake.answer = case[0]
		status = case[1]
		request = ""
		var s: Control = dialog_script.open(_host())
		s.get("_delete_btn").pressed.emit()
		s.get("_delete_btn").pressed.emit()
		await create_timer(0.8).timeout
		check(request.contains("Authorization: Steam abcd") == (case[0] == 1), "Steam ticket sent: %s" % [case])
		check((AppConfig.player_name() == "") == case[2], "Steam: erased only when the server agrees: %s" % [case])
		s.free()
	steam.set("is_steam_ready", false)
	steam.set("_ticket_handle", 0)
	steam.set("_steam", real)

	if not saved.is_empty():
		var f := FileAccess.open(AppConfig.SETTINGS_PATH, FileAccess.WRITE)
		f.store_string(saved)
	print("[privacy] %d checks, %d failed" % [checks, failures])
	quit(1 if failures > 0 else 0)


func _host() -> Control:
	var c := Control.new()
	root.add_child(c)
	return c


func _fill() -> void:
	AppConfig.save_player_name("Alice")
	var cfg := ConfigFile.new()
	cfg.set_value("session", "token", "tok123")
	cfg.save(AppConfig.session_path())
