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
	_test_prompts()
	await _test_advanced_menu()
	await _test_settings()
	await _test_float_text()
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


func _press(key: Key) -> void:
	for down in [true, false]:
		var ev := InputEventKey.new()
		ev.keycode = key
		ev.physical_keycode = key
		ev.pressed = down
		Input.parse_input_event(ev)
	Input.flush_buffered_events()
	await process_frame


func _test_settings() -> void:
	var fx := root.get_node("Effects")
	var before: Dictionary = fx.settings.duplicate()
	# Put the file back as it was: saving the defaults would fix values that
	# the player never chose, such as CRT on for the mobile preset.
	const FILE := "user://settings.cfg"
	var had_file := FileAccess.file_exists(FILE)
	var file_before := FileAccess.get_file_as_bytes(FILE) if had_file else PackedByteArray()
	var main: Node = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	await process_frame
	var panel: Control = main.get("_settings")
	check(not panel.visible, "settings start closed")
	await _press(KEY_ESCAPE)
	check(panel.visible, "Esc opens the settings")
	check(root.gui_get_focus_owner() == panel.get("_sliders")["master_volume"], "focus is in the panel")
	eq(main.get("_screen_host").focus_behavior_recursive, Control.FOCUS_BEHAVIOR_DISABLED, "the screen behind takes no focus")
	panel.get("_sliders")["master_volume"].value = 0.5
	panel.get("_sliders")["music_volume"].value = 0.0
	panel.get("_checks")["reduce_motion"].button_pressed = true
	panel.get("_checks")["crt_enabled"].button_pressed = false
	panel.get("_speed").item_selected.emit(2)
	check(absf(AudioServer.get_bus_volume_db(0) - linear_to_db(0.5)) < 0.01, "master volume applied")
	check(AudioServer.is_bus_mute(AudioServer.get_bus_index("Music")), "music muted at 0")
	eq(fx.speed, 8.0, "instant animations")
	var saved := AppConfig.load_section("fx", {"master_volume": 1.0, "reduce_motion": false, "crt_enabled": true, "game_speed": 1.0})
	eq(saved, {"master_volume": 0.5, "reduce_motion": true, "crt_enabled": false, "game_speed": 8.0}, "saved")
	await _press(KEY_ESCAPE)
	check(not panel.visible, "Esc closes the settings")
	check(not paused, "the tree is never paused")
	for k in before:
		fx.set_setting(k, before[k], false)
	if had_file:
		FileAccess.open(FILE, FileAccess.WRITE).store_buffer(file_before)
	else:
		DirAccess.remove_absolute(ProjectSettings.globalize_path(FILE))
	root.get_node("Network").disconnect_from_server()
	main.queue_free()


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


func _test_prompts() -> void:
	const InputDevice = preload("res://scripts/input_device.gd")
	InputDevice.kind = InputDevice.Kind.KEYS
	eq([InputDevice.prompt("draw"), InputDevice.prompt("snap"), InputDevice.labelled("SNAP", "snap")], ["Space", "S", "SNAP"], "key prompts")
	InputDevice.kind = InputDevice.Kind.PAD
	for pair in [["Xbox Series Controller", "X"], ["Steam Deck", "X"], ["PS5 Controller", "Square"], ["Nintendo Switch Pro Controller", "Y"]]:
		InputDevice.pad_style = InputDevice.style_of(pair[0])
		eq(InputDevice.prompt("draw"), pair[1], "draw on a %s" % pair[0])
	InputDevice.pad_style = "xbox"
	eq(InputDevice.labelled("SNAP", "snap"), "SNAP (Y)", "labelled on a pad")
	InputDevice.kind = InputDevice.Kind.MOUSE
	# Space on a focused button must not press it: it draws a card.
	var space := InputEventKey.new()
	space.keycode = KEY_SPACE
	space.pressed = true
	check(not space.is_action_pressed("ui_accept") and space.is_action_pressed("draw"), "Space draws and presses no button")


## A label over a seat at the edge of the screen stays readable while it rises.
func _test_float_text() -> void:
	var fx := root.get_node("Effects")
	var view := root.get_visible_rect().size
	for at in [Vector2(view.x / 2.0, 20.0), Vector2(5.0, view.y / 2.0), Vector2(view.x - 5.0, view.y - 5.0)]:
		fx.float_text(at, "SNAP!", Color.WHITE, 52)
		var label: Label = fx.call("_fx_layer").get_child(-1)
		var seen := Rect2(label.position, label.size)
		while is_instance_valid(label) and not label.is_queued_for_deletion():
			seen = seen.merge(Rect2(label.position, label.size))
			await process_frame
		check(Rect2(Vector2.ZERO, view).encloses(seen), "float text at %s stays on screen: %s" % [at, seen])
	eq(fx.float_start(Vector2(960, 540), Vector2(100, 40), Vector2(1920, 1080)), Vector2(910, 520), "no shift in the middle")
