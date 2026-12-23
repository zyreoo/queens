extends SceneTree
## Headless test of scripts/network.gd against a scripted fake server that runs
## in this process (hangs, goes silent, drops, refuses a rejoin on command):
##   Godot --headless --path queens-gameplay -s res://tests/net_test.gd -- --profile=nettest
## Exits 0 when every check passes, 1 otherwise. Takes a few seconds.

const Net = preload("res://scripts/network.gd")
const Protocol = preload("res://scripts/protocol.gd")
const AppConfig = preload("res://scripts/app_config.gd")

var failures := 0
var checks := 0
var net: Node
var tcp := TCPServer.new()
var peers: Array[WebSocketPeer] = []
## Stands in for the Steam singleton.
class FakeSteam extends Object:
	signal get_ticket_for_web_api(auth_ticket: int, result: int, ticket_size: int, ticket_buffer: PackedByteArray)
	var replies := true
	var asked: Array = []
	var cancelled: Array = []

	func getAuthTicketForWebApi(identity: String) -> int:
		asked.append(identity)
		if replies:
			(func() -> void: get_ticket_for_web_api.emit(asked.size(), 1, 3, PackedByteArray([1, 171, 255, 0, 0]))).call_deferred()
		return asked.size()

	func cancelAuthTicket(handle: int) -> void:
		cancelled.append(handle)

	func run_callbacks() -> void:
		pass

	func clearRichPresence() -> void:
		pass

	func steamShutdown() -> void:
		pass


var steam_auth := false
var opened: Array[WebSocketPeer] = []   # peers that already got their hello
var received: Array = []                # every client message, in order
## Off where the order of the other messages is checked: a ping sent on the old
## socket just before it was dropped can still arrive after received.clear().
var record_pings := true
# What the fake server does.
var send_hello := true
var answer := true                      # false = accept and stay silent
var token_ok := true
var takes_hello := false                # features: client_hello
var hello_answer := {}                  # what the fake server says to our hello
var lost := 0
var ready_events: Array = []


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
		if send_hello and not opened.has(ws):
			opened.append(ws)
			var hi := {"type": "hello", "protocol": Protocol.VERSION, "server": "fake"}
			if takes_hello:
				hi["features"] = ["client_hello", "steam_auth"] if steam_auth else ["client_hello"]
			_reply(ws, hi)
		while ws.get_available_packet_count() > 0:
			var msg: Dictionary = JSON.parse_string(ws.get_packet().get_string_from_utf8())
			if msg.type != "ping" or record_pings:
				received.append(msg)
			if answer:
				_answer(ws, msg)
	return false


func _answer(ws: WebSocketPeer, msg: Dictionary) -> void:
	var rid: String = msg.get("request_id", "")
	match msg.type:
		"hello":
			var a := hello_answer.duplicate()
			a["request_id"] = rid
			_reply(ws, a)
		"ping":
			_reply(ws, {"type": "pong", "request_id": rid})
		"list_rooms":
			_reply(ws, {"type": "room_list", "request_id": rid, "rooms": []})
		"create_room", "rejoin":
			if msg.type == "rejoin" and not token_ok:
				_reply(ws, {"type": "error", "request_id": rid, "code": "invalid_session_token"})
				return
			_reply(ws, {"type": "joined", "request_id": rid, "room_code": "AAAAAA", "player_id": "p_1", "session_token": "tok"})
			_reply(ws, {"type": "state", "request_id": rid, "version": 1, "player_id": "p_1", "room": {"code": "AAAAAA"}, "game": null})


func _reply(ws: WebSocketPeer, msg: Dictionary) -> void:
	ws.send_text(JSON.stringify(msg))


func check(ok: bool, what: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		printerr("[net] FAIL: " + what)


func types() -> Array:
	return received.map(func(m: Dictionary) -> String: return m.type)


func wait_until(cond: Callable, seconds := 4.0) -> bool:
	var end := Time.get_ticks_msec() + int(seconds * 1000.0)
	while Time.get_ticks_msec() < end:
		if cond.call():
			return true
		await process_frame
	return false


func _run() -> void:
	root.get_node("Network").disconnect_from_server()
	check(tcp.listen(0, "127.0.0.1") == OK, "fake server listens")
	net = Net.new()
	root.add_child(net)
	net.clear_session()
	net.url = "ws://127.0.0.1:%d/ws" % tcp.get_local_port()
	net.connect_timeout_msec = 1000
	net.handshake_timeout_msec = 600
	net.ping_after_msec = 300
	net.rx_timeout_msec = 900
	net.ping_grace_msec = 300
	net.session_lost.connect(func() -> void: lost += 1)
	net.session_ready.connect(func(in_room: bool) -> void: ready_events.append(in_room))
	var up := func() -> bool: return net.is_connected_to_server()
	var down := func() -> bool: return not net.is_connected_to_server()

	# Accepted but no hello: must time out and back off, not hang or spin.
	send_hello = false
	net.connect_to_server()
	check(await wait_until(func() -> bool: return net.attempt >= 2, 5.0), "no hello: attempts keep counting up")
	check(not net.is_connected_to_server(), "no hello: not connected")

	# Offline: menu requests wait (newest of a type), game intents are refused.
	check(net.send(Protocol.draw_card()) == "", "offline draw_card is refused")
	check(net.send(Protocol.set_ready(true)) == "", "offline set_ready is refused")
	net.send(Protocol.create_room("A", "old", true, 2))
	check(net.send(Protocol.create_room("A", "new", true, 2)) != "", "offline create_room is queued")
	send_hello = true
	net.retry_now()
	check(await wait_until(up), "connects once hello arrives")
	check(await wait_until(func() -> bool: return net.has_session()), "queued create_room answered")
	check(types() == ["create_room"] and received[0].room_name == "new", "only the newest create_room was sent: %s" % [types()])
	check(net.attempt == 0, "attempt counter reset")

	# Heartbeat: quiet line -> ping, and pongs keep it up past rx_timeout.
	received.clear()
	await create_timer(1.4).timeout
	check(types().count("ping") >= 3, "pings on a quiet line")
	check(net.is_connected_to_server() and lost == 0, "pongs keep the link up")

	# Silent server: noticed, dropped, a new socket, our seat first.
	answer = false
	var sockets := peers.size()
	check(await wait_until(down, 3.0), "silent server is noticed")
	check(lost == 1, "session_lost once")
	check(net.send(Protocol.draw_card()) == "", "no intent accepted while down")
	received.clear()
	net.send(Protocol.create_room("A", "late", true, 2))
	check(net.send(Protocol.quick_play("A")) != "", "quick_play is queued while down")
	net.send(Protocol.list_rooms())
	answer = true
	check(await wait_until(up, 5.0), "reconnects")
	await create_timer(0.2).timeout
	check(peers.size() > sockets, "with a new WebSocketPeer")
	check(types()[0] == "rejoin", "rejoin is the first request")
	check(ready_events.back() == true, "session_ready(in_room = true)")
	check(not types().has("create_room") and not types().has("quick_play") and not types().has("draw_card"), "nothing stale replayed: %s" % [types()])
	check(types().has("list_rooms"), "list_rooms flushed after the rejoin")

	# Paused: no pings, no timeout; back: a dead link is replaced quickly.
	net.set_paused(true)
	answer = false
	received.clear()
	await create_timer(1.2).timeout
	check(net.is_connected_to_server() and received.is_empty(), "paused: no heartbeat, no timeout: %s" % [types()])
	net.set_paused(false)
	var t0 := Time.get_ticks_msec()
	check(await wait_until(down, 2.0) and Time.get_ticks_msec() - t0 < 800, "resume finds the dead link within the ping grace")
	net.set_paused(true)
	sockets = peers.size()
	answer = true
	await create_timer(1.2).timeout
	check(peers.size() == sockets, "paused: no reconnect attempts")
	net.set_paused(false)
	check(await wait_until(up, 2.0), "resume reconnects at once")

	# retry_now on a healthy link only checks it.
	sockets = peers.size()
	net.retry_now()
	await create_timer(0.5).timeout
	check(peers.size() == sockets and net.is_connected_to_server(), "retry_now keeps a healthy link")

	# The seat is gone.
	token_ok = false
	for ws in peers:
		ws.close()
	check(await wait_until(down), "server close is noticed")
	check(await wait_until(up, 4.0), "connects again")
	check(not net.has_session() and ready_events.back() == false, "an expired seat is forgotten")

	# A server that takes our hello gets it first, before the rejoin; whatever it
	# answers to it (short of update_required) does not cost us the seat.
	token_ok = true
	record_pings = false
	net.send(Protocol.create_room("A", "again", true, 2))
	check(await wait_until(func() -> bool: return net.has_session()), "seated again")
	takes_hello = true
	hello_answer = {"type": "error", "code": "bad_message"}
	received.clear()
	net._lose("test")
	check(await wait_until(up, 4.0), "connects with a hello")
	check(types().slice(0, 2) == ["hello", "rejoin"], "hello, then rejoin: %s" % [types()])
	check(received[0].protocol == Protocol.VERSION and int(received[0].build) == AppConfig.build_number() and received[0].platform is String,
		"hello has protocol, build, platform: %s" % [received[0]])
	check(net.has_session() and ready_events.back() == true, "a refused hello does not cost the seat")
	check(net.supports(Protocol.FEATURE_BOTS) and not net.supports(Protocol.FEATURE_KICK), "features: by version or by list")

	# With Steam the hello carries a ticket, then the seat is taken back as usual.
	check(not received[0].has("steam_ticket") and received[0].platform != "steam", "no ticket without Steam")
	var steam := root.get_node("SteamManager")
	var fake := FakeSteam.new()
	fake.get_ticket_for_web_api.connect(steam._on_web_ticket)
	steam._steam = fake
	steam.is_steam_ready = true
	steam_auth = true
	hello_answer = {"type": "hello_ok", "authenticated": true}
	received.clear()
	net._lose("test")
	check(await wait_until(up, 4.0), "connects with a ticket")
	check(types().slice(0, 2) == ["hello", "rejoin"] and received[0].get("steam_ticket") == "01abff" and received[0].platform == "steam",
		"ticket as hex, then rejoin: %s" % [received[0]])
	check(fake.asked == ["queens-server"] and net.authenticated, "authenticated")
	# Without a seat the session is ready right after the hello.
	net.clear_session()
	ready_events.clear()
	net._lose("test")
	check(await wait_until(up, 4.0) and ready_events == [false], "ready once, without a seat: %s" % [ready_events])
	check(fake.cancelled == [1], "the old ticket is cancelled")
	# Steam says nothing: a guest, a little later.
	fake.replies = false
	net.handshake_timeout_msec = 8000
	received.clear()
	net._lose("test")
	check(await wait_until(up, 6.0) and not received[0].has("steam_ticket"), "no answer from Steam: connects as a guest")
	steam.is_steam_ready = false
	steam._steam = null
	fake.free()

	hello_answer = {"type": "update_required", "min_build": 999, "min_protocol": 3}
	net._lose("test")
	check(await wait_until(func() -> bool: return net.incompatible, 4.0), "update_required stops the client")
	sockets = peers.size()
	await create_timer(1.2).timeout
	check(peers.size() == sockets and net.last_error.contains("update"), "no reconnect (%d new sockets), and it says to update: %s" % [peers.size() - sockets, net.last_error])

	net.disconnect_from_server()
	print("[net] %d checks, %d failed" % [checks, failures])
	quit(1 if failures > 0 else 0)
