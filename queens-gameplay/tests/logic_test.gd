extends SceneTree
## Headless checks of client logic that need no server:
##   Godot --headless --path queens-gameplay -s res://tests/logic_test.gd
## Exits 0 when every check passes, 1 otherwise. Uses its own user:// settings
## keys and restores them; run it with a scratch HOME to be safe.

const AppConfig = preload("res://scripts/app_config.gd")
const Protocol = preload("res://scripts/protocol.gd")

var failures := 0
var checks := 0


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	_test_config()
	await _test_advanced_menu()
	print("[logic] %d checks, %d failed" % [checks, failures])
	quit(1 if failures > 0 else 0)


func check(ok: bool, what: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		printerr("[logic] FAIL: " + what)


func eq(got: Variant, want: Variant, what: String) -> void:
	check(got == want, "%s: got %s, want %s" % [what, got, want])


func _test_config() -> void:
	eq(AppConfig.normalize_url("localhost:9000"), "ws://localhost:9000/ws", "bare host")
	eq(AppConfig.normalize_url("wss://q.example"), "wss://q.example/ws", "adds the path")
	eq(AppConfig.normalize_url("wss://q.example/x"), "wss://q.example/x", "keeps the path")
	eq(AppConfig.url_problem("wss://q.example"), "", "valid url")
	for bad in ["", "http://q.example", "wss://", "ws://:80", "ws://a b"]:
		check(not AppConfig.url_problem(bad).is_empty(), "rejects '%s'" % bad)
	check(str(ProjectSettings.get_setting("application/config/server_url.release")).begins_with("wss://"),
		"release server URL is wss")


func _test_advanced_menu() -> void:
	var before := AppConfig.custom_server_url()
	var net := root.get_node("Network")
	var menu: Control = load("res://scenes/screens/menu_screen.tscn").instantiate()
	root.add_child(menu)
	await process_frame
	var click := InputEventMouseButton.new()
	click.button_index = MOUSE_BUTTON_LEFT
	click.pressed = true
	for i in 4:
		menu.call("_on_version_input", click)
	check(menu.get("_advanced") == null, "4 clicks do not open Advanced")
	menu.call("_on_version_input", click)
	var adv: Control = menu.get("_advanced")
	check(adv != null, "5 clicks open Advanced")
	if adv != null:
		var edit: LineEdit = adv.find_child("ServerEdit", true, false)
		edit.text = "http://nope"
		edit.text_submitted.emit(edit.text)
		check(menu.get("_advanced") != null, "a bad address keeps the panel open")
		edit.text = "ws://127.0.0.1:1"
		edit.text_submitted.emit(edit.text)
		eq(AppConfig.custom_server_url(), "ws://127.0.0.1:1", "address saved")
		eq(net.url, "ws://127.0.0.1:1/ws", "Network switched server")
	AppConfig.save_custom_server_url(before)
	net.disconnect_from_server()
	menu.queue_free()
