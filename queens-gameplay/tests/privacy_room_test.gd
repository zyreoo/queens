extends SceneTree
## Headless test of "Delete my data" in the real game, against a real server, from
## the lobby (the server closes the screen under the dialog) and from the menu.
## It ERASES the saved names and settings: give it its own HOME.
##   HOME=$(mktemp -d) Godot --headless --path queens-gameplay -s res://tests/privacy_room_test.gd -- \
##       --server=ws://localhost:8080 --profile=privacyroom
## Exits 0 when every check passes, 1 otherwise.

const AppConfig = preload("res://scripts/app_config.gd")

var failures := 0
var checks := 0


func _initialize() -> void:
	_run.call_deferred()


func check(ok: bool, what: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		print("[privacy room] FAIL: " + what)


func _delete(screen: Control) -> void:
	var d: Control = load("res://scripts/ui/privacy_dialog.gd").open(screen)
	d.get("_delete_btn").pressed.emit()
	d.get("_delete_btn").pressed.emit()
	await create_timer(1.5).timeout


func _run() -> void:
	var net := root.get_node("Network")
	var gs := root.get_node("GameState")
	if FileAccess.file_exists(AppConfig.SETTINGS_PATH):
		print("[privacy room] refusing to erase existing settings; run it with an empty HOME")
		quit(1)
		return
	var main: Node = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	for i in 50:
		await create_timer(0.1).timeout
		if net.is_connected_to_server():
			break
	var menu: Control = main.get("_current")
	menu.get("_name_edit").text = "Alice"
	menu.call("_on_create")
	await create_timer(1.2).timeout
	check(gs.in_room() and AppConfig.player_name() == "Alice", "in a room with a saved name")
	await _delete(main.get("_current"))
	var session := ConfigFile.new()
	session.load(AppConfig.session_path())
	check(not gs.in_room() and main.get("_current_name") == "menu", "back in the menu")
	check(AppConfig.player_name() == "", "the saved name is gone")
	check(str(session.get_value("session", "token", "")).is_empty(), "the session token is gone")
	check(main.get("_current").get("_name_edit").text == "", "the menu forgot the name")

	main.get("_current").get("_name_edit").text = "Bob"
	AppConfig.save_player_name("Bob")
	await _delete(main.get("_current"))
	check(AppConfig.player_name() == "" and main.get("_current").get("_name_edit").text == "", "deleted from the menu too")
	print("[privacy room] %d checks, %d failed" % [checks, failures])
	quit(1 if failures > 0 else 0)
