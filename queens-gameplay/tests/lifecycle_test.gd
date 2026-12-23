extends SceneTree
## Headless test of scripts/app_lifecycle.gd and scripts/ui/back_handler.gd with the
## real main scene against a small fake server in this process:
##   Godot --headless --path queens-gameplay -s res://tests/lifecycle_test.gd -- \
##       --profile=lifecycletest --server=ws://127.0.0.1:18556
## Exits 0 when every check passes, 1 otherwise.

const Protocol = preload("res://scripts/protocol.gd")
const PORT := 18556

var failures := 0
var checks := 0
var tcp := TCPServer.new()
var peers: Array[WebSocketPeer] = []
var greeted: Array[WebSocketPeer] = []
var received: Array = []
var main: Node


func _initialize() -> void:
	_run.call_deferred()


func _process(_delta: float) -> bool:
	while tcp.is_connection_available():
		var ws := WebSocketPeer.new()
		ws.accept_stream(tcp.take_connection())
		peers.append(ws)
	for ws in peers:
		ws.poll()
		if ws.get_ready_state() != WebSocketPeer.STATE_OPEN:
			continue
		if not greeted.has(ws):
			greeted.append(ws)
			_reply(ws, {"type": "hello", "protocol": Protocol.VERSION, "server": "fake"})
		while ws.get_available_packet_count() > 0:
			var msg: Dictionary = JSON.parse_string(ws.get_packet().get_string_from_utf8())
			received.append(msg.type)
			var rid: String = msg.get("request_id", "")
			match msg.type:
				"ping":
					_reply(ws, {"type": "pong", "request_id": rid})
				"list_rooms":
					_reply(ws, {"type": "room_list", "request_id": rid, "rooms": []})
				"create_room", "rejoin":
					_reply(ws, {"type": "joined", "request_id": rid, "room_code": "AAAAAA", "player_id": "p_1", "session_token": "tok"})
					_reply(ws, {"type": "state", "request_id": rid, "version": 1, "player_id": "p_1",
						"room": {"code": "AAAAAA", "phase": "lobby", "players": []}, "game": null})
	return false


func _reply(ws: WebSocketPeer, msg: Dictionary) -> void:
	ws.send_text(JSON.stringify(msg))


func check(ok: bool, what: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		printerr("[lifecycle] FAIL: " + what)


func wait_until(cond: Callable, seconds := 4.0) -> bool:
	var end := Time.get_ticks_msec() + int(seconds * 1000.0)
	while Time.get_ticks_msec() < end:
		if cond.call():
			return true
		await process_frame
	return false


func _run() -> void:
	check(tcp.listen(PORT, "127.0.0.1") == OK, "fake server listens")
	var net := root.get_node("Network")
	var life := root.get_node("AppLifecycle")
	var gs := root.get_node("GameState")
	net.clear_session()
	main = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	current_scene = main
	var up := func() -> bool: return net.is_connected_to_server()
	check(await wait_until(up), "connects")

	# Losing focus alone slows down but stays connected and awake.
	root.get_node("Effects").set_setting("quality", "mobile", false)  # 60 fps in a room
	root.propagate_notification(Node.NOTIFICATION_APPLICATION_FOCUS_OUT)
	check(Engine.max_fps == life.UNFOCUSED_FPS_DESKTOP, "focus out lowers the frame cap")
	check(not net.is_paused() and not life.in_background, "focus out does not pause the network")
	root.propagate_notification(Node.NOTIFICATION_APPLICATION_FOCUS_IN)
	check(Engine.max_fps == life.foreground_fps and Engine.max_fps > 0, "focus in restores the frame cap")

	net.send(Protocol.create_room("A", "R", true, 2))
	check(await wait_until(func() -> bool: return gs.in_room()), "in a room")

	# Background twice (some devices send it twice), socket dies meanwhile.
	root.propagate_notification(Node.NOTIFICATION_APPLICATION_PAUSED)
	root.propagate_notification(Node.NOTIFICATION_APPLICATION_PAUSED)
	check(net.is_paused() and life.in_background, "paused")
	check(AudioServer.is_bus_mute(0), "sound off in the background")
	check(not main.can_process(), "scene frozen in the background")
	check(Engine.max_fps == life.BACKGROUND_FPS and OS.low_processor_usage_mode, "a few fps in the background")
	for ws in peers:
		ws.close()
	check(await wait_until(func() -> bool: return not net.is_connected_to_server()), "drop noticed")
	var count := peers.size()
	await create_timer(2.0).timeout
	check(peers.size() == count, "no reconnect attempts in the background")

	received.clear()
	var t0 := Time.get_ticks_msec()
	root.propagate_notification(Node.NOTIFICATION_APPLICATION_RESUMED)
	root.propagate_notification(Node.NOTIFICATION_APPLICATION_FOCUS_IN)
	check(await wait_until(up), "reconnects on resume")
	print("[lifecycle] back in the seat %d ms after resume" % (Time.get_ticks_msec() - t0))
	check(peers.size() == count + 1, "one new socket, not two")
	check(received.size() > 0 and received[0] == "rejoin", "takes the seat back first: %s" % [received])
	check(not AudioServer.is_bus_mute(0) and main.can_process() and Engine.max_fps == 60, "foreground restored")

	# RESUMED never arrives (iOS): a focus-in is enough.
	root.propagate_notification(Node.NOTIFICATION_APPLICATION_PAUSED)
	root.propagate_notification(Node.NOTIFICATION_APPLICATION_FOCUS_IN)
	check(not net.is_paused() and not life.in_background, "focus in alone resumes")

	# Back button: dialog, close, dialog again, never a quit or a silent leave.
	var back: Node = main.get_children().filter(func(n: Node) -> bool: return n.has_method("go_back"))[0]
	root.propagate_notification(Node.NOTIFICATION_WM_GO_BACK_REQUEST)
	check(back.is_open() and gs.in_room(), "back in a room asks first")
	root.propagate_notification(Node.NOTIFICATION_WM_GO_BACK_REQUEST)
	check(not back.is_open() and gs.in_room(), "back again closes the question")
	check(not ProjectSettings.get_setting("application/config/quit_on_go_back", true), "quit_on_go_back is off")

	print("[lifecycle] %d checks, %d failed" % [checks, failures])
	net.clear_session()
	quit(1 if failures > 0 else 0)
