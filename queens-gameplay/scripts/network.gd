extends Node
## Autoload "Network": one WebSocket connection to the Go server.
##
## - connects with WebSocketPeer, polled in _process;
## - reconnects with exponential backoff (+ jitter) while connect_to_server()
##   is in effect;
## - waits for the server's "hello", checks the protocol version, then sends
##   "rejoin" with the saved session token (if any) so the server puts us back
##   into our room and seat;
## - stores the token from "joined" in user://session.cfg (or
##   user://session_<profile>.cfg, see app_config.gd) together with the server
##   URL, and forgets it on "left" / invalid_session_token;
## - queues messages sent before the handshake and flushes them after it;
## - tags every request with a request_id so errors can be traced back;
## - emits message_received(type, msg) for every message plus one signal per
##   message type (see Protocol.SIGNAL_FOR_TYPE);
## - reports every failure through connection_error / state_changed so the UI
##   can show it. Nothing is swallowed.

const Protocol = preload("res://scripts/protocol.gd")
const AppConfig = preload("res://scripts/app_config.gd")

enum State { DISCONNECTED, CONNECTING, CONNECTED, RECONNECTING }

signal state_changed(state: int)
signal connection_error(message: String)
signal message_received(type: String, msg: Dictionary)

# One signal per server message type (Protocol.SIGNAL_FOR_TYPE).
# The argument is the whole message. server_error messages also carry
# "request_type": the type of the request that failed, when known.
signal hello(msg: Dictionary)
signal joined(msg: Dictionary)
signal room_list(msg: Dictionary)
signal left(msg: Dictionary)
signal state(msg: Dictionary)
signal peek(msg: Dictionary)
signal server_error(msg: Dictionary)
signal pong(msg: Dictionary)

const BACKOFF_SECONDS := [0.5, 1.0, 2.0, 4.0, 8.0, 15.0]
const CONNECT_TIMEOUT_MSEC := 8000
const MAX_QUEUE := 64

var url := ""
var connection_state: int = State.DISCONNECTED
## "queens-server-go/x.y.z" from the server's hello.
var server_version := ""
## Set when the server speaks another protocol version; reconnecting stops.
var incompatible := false
## Human-readable description of the last connection problem ("" when fine).
var last_error := ""
## Failed attempts since the last successful connection.
var attempt := 0
var player_name := ""

var _ws: WebSocketPeer = null
var _want_connected := false
var _connect_started_msec := 0
var _retry_at_msec := 0
var _queue: Array[Dictionary] = []
var _handshake_done := false
var _token := ""
var _token_url := ""
var _player_id := ""
var _next_request := 1
var _request_types: Dictionary = {}  # request_id -> type, last few only


func _ready() -> void:
	url = AppConfig.server_url()
	player_name = AppConfig.player_name()
	_load_session()
	print("[Network] server_url=%s session=%s" % [url, AppConfig.session_path()])
	if not OS.is_debug_build() and (url.contains(AppConfig.PLACEHOLDER) or url.contains("//localhost")):
		push_error("[Network] release build without a production server URL (%s); see CONFIG.md" % url)


## Start (or keep) connecting. Safe to call repeatedly.
func connect_to_server() -> void:
	if incompatible:
		return
	_want_connected = true
	if _ws != null:
		return
	_retry_at_msec = 0
	_open()


## Close the connection and stop reconnecting.
func disconnect_from_server() -> void:
	_want_connected = false
	_retry_at_msec = 0
	if _ws != null:
		_ws.close(1000, "client quit")
		_ws = null
	_set_state(State.DISCONNECTED)


## Switch to another server and connect to it (menu: Advanced -> Server).
func set_server_url(new_url: String) -> void:
	new_url = AppConfig.normalize_url(new_url.strip_edges())
	if new_url == url and is_connected_to_server():
		return
	disconnect_from_server()
	url = new_url
	incompatible = false
	last_error = ""
	attempt = 0
	_queue.clear()
	print("[Network] server_url=%s (changed in the menu)" % url)
	connect_to_server()


## Skip the backoff wait and try again now.
func retry_now() -> void:
	if incompatible:
		return
	_want_connected = true
	if _ws != null and connection_state == State.CONNECTED:
		return
	if _ws != null:
		_ws.close()
		_ws = null
	_retry_at_msec = 0
	_open()


## Connected and past the handshake: messages go out right away.
func is_connected_to_server() -> bool:
	return connection_state == State.CONNECTED and _handshake_done


## Seconds until the next reconnect attempt (0 when not waiting).
func seconds_until_retry() -> float:
	if _retry_at_msec == 0:
		return 0.0
	return maxf(0.0, (_retry_at_msec - Time.get_ticks_msec()) / 1000.0)


func player_id() -> String:
	return _player_id


func has_session() -> bool:
	return not _token.is_empty()


## Send a message built with Protocol.*. Queued until connected and past the
## handshake. Returns the request_id it was tagged with.
func send(msg: Dictionary) -> String:
	var rid := "c%d" % _next_request
	_next_request += 1
	msg["request_id"] = rid
	_request_types[rid] = Protocol.msg_type(msg)
	if _request_types.size() > 64:
		_request_types.erase(_request_types.keys()[0])
	if is_connected_to_server() and _ws != null:
		_send_now(msg)
		return rid
	if _queue.size() >= MAX_QUEUE:
		_queue.pop_front()
		push_warning("[Network] send queue full, dropping oldest message")
	_queue.append(msg)
	if not _want_connected:
		connect_to_server()
	return rid


func set_player_name(n: String) -> void:
	player_name = n.strip_edges()


## Forget the rejoin token (e.g. after the server says the session is gone).
func clear_session() -> void:
	_token = ""
	_token_url = ""
	_save_session()


func _process(_delta: float) -> void:
	if _ws == null:
		if _want_connected and _retry_at_msec > 0 and Time.get_ticks_msec() >= _retry_at_msec:
			_retry_at_msec = 0
			_open()
		return

	_ws.poll()
	match _ws.get_ready_state():
		WebSocketPeer.STATE_CONNECTING:
			if Time.get_ticks_msec() - _connect_started_msec > CONNECT_TIMEOUT_MSEC:
				_ws.close()
				_ws = null
				_fail("Timed out connecting to %s" % url)
		WebSocketPeer.STATE_OPEN:
			if connection_state != State.CONNECTED:
				_on_open()
			_drain()
		WebSocketPeer.STATE_CLOSING:
			_drain()
		WebSocketPeer.STATE_CLOSED:
			_drain()
			if _ws == null:
				return
			var code := _ws.get_close_code()
			var reason := _ws.get_close_reason()
			var was_connected := connection_state == State.CONNECTED
			_ws = null
			var why := ""
			if was_connected:
				why = "Connection to the server was lost"
			else:
				why = "Could not connect to %s" % url
			if code != -1:
				why += " (code %d%s)" % [code, (": " + reason) if not reason.is_empty() else ""]
			_fail(why)


func _open() -> void:
	if url.is_empty():
		_fail("No server URL configured")
		return
	_ws = WebSocketPeer.new()
	_ws.inbound_buffer_size = 1 << 20
	var err := _ws.connect_to_url(url)
	if err != OK:
		_ws = null
		_fail("Invalid server URL %s (%s)" % [url, error_string(err)])
		return
	_connect_started_msec = Time.get_ticks_msec()
	_set_state(State.CONNECTING if attempt == 0 else State.RECONNECTING)


func _on_open() -> void:
	attempt = 0
	last_error = ""
	_handshake_done = false
	_set_state(State.CONNECTED)
	# Nothing is sent until the server's hello arrives (see _on_hello).


func _on_hello(msg: Dictionary) -> void:
	server_version = Protocol.hello_server(msg)
	var proto := Protocol.hello_protocol(msg)
	if proto != Protocol.VERSION:
		incompatible = true
		_want_connected = false
		var why := "The server speaks protocol %d but this client needs %d. Please update the game." % [proto, Protocol.VERSION]
		_ws.close(1000, "protocol mismatch")
		_ws = null
		_queue.clear()
		last_error = why
		push_warning("[Network] " + why)
		connection_error.emit(why)
		_set_state(State.DISCONNECTED)
		return
	_handshake_done = true
	# Rejoin our seat first; the server handles messages in order.
	if not _token.is_empty() and _token_url == url:
		var rejoin_msg := Protocol.rejoin(_token)
		rejoin_msg["request_id"] = "rejoin"
		_request_types["rejoin"] = Protocol.C_REJOIN
		_send_now(rejoin_msg)
	var pending := _queue.duplicate()
	_queue.clear()
	for m in pending:
		_send_now(m)


func _drain() -> void:
	while _ws != null and _ws.get_available_packet_count() > 0:
		var pkt := _ws.get_packet()
		_handle_text(pkt.get_string_from_utf8())


func _handle_text(text: String) -> void:
	var parsed: Variant = JSON.parse_string(text)
	if not (parsed is Dictionary):
		var msg := "Server sent a message the client cannot read"
		push_warning("[Network] %s: %s" % [msg, text.left(200)])
		connection_error.emit(msg)
		return
	var msg: Dictionary = parsed
	var type := Protocol.msg_type(msg)
	if type == Protocol.S_HELLO:
		_on_hello(msg)
		if _ws == null:
			return
	elif type == Protocol.S_JOINED:
		_player_id = Protocol.joined_player_id(msg)
		_token = Protocol.joined_token(msg)
		_token_url = url
		_save_session()
	elif type == Protocol.S_LEFT:
		clear_session()
	elif type == Protocol.S_ERROR:
		var rid := Protocol.request_id(msg)
		msg["request_type"] = str(_request_types.get(rid, ""))
		if Protocol.error_code(msg) == Protocol.ERR_INVALID_SESSION_TOKEN:
			clear_session()
	message_received.emit(type, msg)
	var sig: String = Protocol.SIGNAL_FOR_TYPE.get(type, "")
	if sig.is_empty():
		push_warning("[Network] unknown message type '%s'" % type)
		return
	emit_signal(sig, msg)


func _send_now(msg: Dictionary) -> void:
	var err := _ws.send_text(JSON.stringify(msg))
	if err != OK:
		var why := "Could not send '%s' to the server (%s)" % [Protocol.msg_type(msg), error_string(err)]
		push_warning("[Network] " + why)
		connection_error.emit(why)
		# Keep it for the next connection rather than losing the player's action.
		_queue.append(msg)


func _fail(message: String) -> void:
	last_error = message
	push_warning("[Network] " + message)
	connection_error.emit(message)
	if not _want_connected:
		_set_state(State.DISCONNECTED)
		return
	var delay: float = BACKOFF_SECONDS[mini(attempt, BACKOFF_SECONDS.size() - 1)]
	delay *= randf_range(0.8, 1.2)
	attempt += 1
	_retry_at_msec = Time.get_ticks_msec() + int(delay * 1000.0)
	_set_state(State.RECONNECTING)


func _set_state(s: int) -> void:
	if s != State.CONNECTED:
		_handshake_done = false
	if s == connection_state:
		return
	connection_state = s
	state_changed.emit(s)


func _load_session() -> void:
	var cfg := ConfigFile.new()
	var err := cfg.load(AppConfig.session_path())
	if err == ERR_FILE_NOT_FOUND:
		return
	if err != OK:
		push_warning("[Network] could not read %s (%s)" % [AppConfig.session_path(), error_string(err)])
		return
	_token = str(cfg.get_value("session", "token", ""))
	_token_url = str(cfg.get_value("session", "server_url", ""))
	_player_id = str(cfg.get_value("session", "player_id", ""))


func _save_session() -> void:
	var cfg := ConfigFile.new()
	cfg.set_value("session", "token", _token)
	cfg.set_value("session", "server_url", _token_url)
	cfg.set_value("session", "player_id", _player_id)
	var err := cfg.save(AppConfig.session_path())
	if err != OK:
		var why := "Could not save the session file (%s)" % error_string(err)
		push_warning("[Network] " + why)
		connection_error.emit(why)
