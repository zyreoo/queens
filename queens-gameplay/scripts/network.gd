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
## - is "connected" for the rest of the game only once that rejoin has been
##   answered (is_connected_to_server(), signal session_ready);
## - keeps only menu requests (OFFLINE_OK) sent while offline and flushes them
##   once the session is ready. Game intents are never queued or replayed: the
##   table may have moved on by then. send() returns "" for those;
## - pings the server when the line is quiet and reconnects with a new
##   WebSocketPeer when nothing arrives for rx_timeout_msec;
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
## The connection is usable: hello received and, if we had a seat, the rejoin
## answered. in_room: we are back in our seat (its state has been applied).
signal session_ready(in_room: bool)
## The connection stopped being usable (dropped, timed out, closed).
signal session_lost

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
signal closing(msg: Dictionary)
signal queued(msg: Dictionary)
signal hello_ok(msg: Dictionary)
signal emote(msg: Dictionary)
signal server_restarting(msg: Dictionary)
signal update_required(msg: Dictionary)

const BACKOFF_SECONDS := [0.5, 1.0, 2.0, 4.0, 8.0, 15.0, 30.0]
## Requests that still make sense after a reconnect (one of each is kept).
const OFFLINE_OK := [Protocol.C_LIST_ROOMS, Protocol.C_CREATE_ROOM, Protocol.C_JOIN_ROOM, Protocol.C_QUICK_PLAY]
const UPDATE_TEXT := "This version of the game is too old for the server. Please update the game."
const REJOIN_REQUEST_ID := "rejoin"

# Timings in msec; variables so tests can shorten them.
var connect_timeout_msec := 8000
## From the open socket to the server's hello, and from rejoin to its answer.
var handshake_timeout_msec := 8000
## Ping when nothing arrived for this long.
var ping_after_msec := 10000
## The link is dead when nothing arrived for this long, pong included.
var rx_timeout_msec := 25000
## ...but a ping always gets at least this long (the app may have been asleep).
var ping_grace_msec := 5000

var url := ""
var connection_state: int = State.DISCONNECTED
## "queens-server-go/x.y.z" from the server's hello.
var server_version := ""
## Protocol version from the server's hello.
var server_protocol := 0
## Set when the server speaks a protocol we do not; reconnecting stops.
var incompatible := false
## The server closed the connection because we sat in the menu without doing
## anything. Not an error: connect_to_server() (or any menu request) wakes it.
var asleep := false
## The server checked our Steam account. Guests can do everything as well.
var authenticated := false
## Emote ids from the server's hello; empty = no emotes.
var emotes: Array = []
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
var _session_ready := false
var _rejoining := false
var _features: Variant = null     # Array from hello, or null
var _phase_started_msec := 0      # open / rejoin sent: start of the handshake phase
var _last_rx_msec := 0
var _ping_sent_msec := 0          # 0 = no ping waiting for an answer
var _paused := false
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
	asleep = false
	if _ws != null or _paused:
		return
	_open()


## Close the connection and stop reconnecting.
func disconnect_from_server() -> void:
	_want_connected = false
	_retry_at_msec = 0
	if _ws != null:
		_ws.close(1000, "client quit")
		_ws.poll()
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


## Reconnect now with a fresh WebSocketPeer, skipping any backoff wait. When the
## connection looks fine it is only checked: a ping that must be answered within
## ping_grace_msec, or the link is dropped and reopened. Safe to call any time.
func retry_now() -> void:
	if incompatible:
		return
	_want_connected = true
	asleep = false
	if _paused:
		return
	if is_connected_to_server():
		_last_rx_msec = Time.get_ticks_msec() - rx_timeout_msec
		_send_ping()
		return
	_drop_socket()
	_open()


## App in the background (true) or back in front (false). While paused no
## reconnect is attempted and no timeout fires; the session is kept. Coming back
## checks the connection, or reopens it at once. Safe to call repeatedly.
func set_paused(paused: bool) -> void:
	if paused == _paused:
		return
	_paused = paused
	if not paused and _want_connected:
		retry_now()


func is_paused() -> bool:
	return _paused


## Whether the server has an optional ability (Protocol.FEATURE_*). The list in
## its hello names only the additions a version number does not imply, so a
## feature missing there may still come with the version.
func supports(feature: String) -> bool:
	if _features is Array and (_features as Array).has(feature):
		return true
	return server_protocol >= int(Protocol.FEATURE_SINCE.get(feature, Protocol.VERSION + 1))


## Usable: hello received and our seat (if any) taken back. Game intents are
## accepted only now.
func is_connected_to_server() -> bool:
	return connection_state == State.CONNECTED and _session_ready


## Seconds until the next reconnect attempt (0 when not waiting).
func seconds_until_retry() -> float:
	if _retry_at_msec == 0:
		return 0.0
	return maxf(0.0, (_retry_at_msec - Time.get_ticks_msec()) / 1000.0)


func player_id() -> String:
	return _player_id


func has_session() -> bool:
	return not _token.is_empty()


## Send a message built with Protocol.*. Returns the request_id it was tagged
## with, or "" when it was refused: we are offline and it is not one of
## OFFLINE_OK (those wait for the session to be ready).
func send(msg: Dictionary) -> String:
	var type := Protocol.msg_type(msg)
	var ready := is_connected_to_server() and _ws != null
	if not ready and not OFFLINE_OK.has(type):
		push_warning("[Network] offline: '%s' not sent" % type)
		return ""
	var rid := _tag(msg)
	if ready:
		return rid if _send_now(msg) else ""
	# The newest request replaces the older one; only one way into a room.
	var is_list := type == Protocol.C_LIST_ROOMS
	_queue = _queue.filter(func(m: Dictionary) -> bool:
		return (Protocol.msg_type(m) == Protocol.C_LIST_ROOMS) != is_list)
	_queue.append(msg)
	if not _want_connected:
		connect_to_server()
	return rid


func _tag(msg: Dictionary) -> String:
	var rid := "c%d" % _next_request
	_next_request += 1
	msg["request_id"] = rid
	_remember_request(rid, Protocol.msg_type(msg))
	return rid


func _remember_request(rid: String, type: String) -> void:
	_request_types[rid] = type
	if _request_types.size() > 64:
		_request_types.erase(_request_types.keys()[0])


func set_player_name(n: String) -> void:
	player_name = n.strip_edges()


## Forget the rejoin token (e.g. after the server says the session is gone).
func clear_session() -> void:
	_token = ""
	_token_url = ""
	_save_session()


func _process(_delta: float) -> void:
	var now := Time.get_ticks_msec()
	if _ws == null:
		if _want_connected and not _paused and _retry_at_msec > 0 and now >= _retry_at_msec:
			_open()
		return

	_ws.poll()
	match _ws.get_ready_state():
		WebSocketPeer.STATE_CONNECTING:
			if not _paused and now - _connect_started_msec > connect_timeout_msec:
				_lose("Timed out connecting to %s" % AppConfig.server_label(url))
		WebSocketPeer.STATE_OPEN:
			if connection_state != State.CONNECTED:
				_on_open()
			_drain()
			if _ws != null and not _paused:
				_check_link(Time.get_ticks_msec())
		WebSocketPeer.STATE_CLOSING:
			_drain()
		WebSocketPeer.STATE_CLOSED:
			_drain()
			if _ws == null:
				return
			var code := _ws.get_close_code()
			var reason := _ws.get_close_reason()
			if code == Protocol.CLOSE_UPDATE_REQUIRED:
				_refuse(UPDATE_TEXT)
				return
			if code == Protocol.CLOSE_IDLE:
				_drop_socket()
				_want_connected = false
				asleep = true
				_set_state(State.DISCONNECTED)
				return
			var why := "Could not connect to %s" % AppConfig.server_label(url)
			if connection_state == State.CONNECTED:
				why = "Connection to the server was lost"
			if code != -1:
				why += " (code %d%s)" % [code, (": " + reason) if not reason.is_empty() else ""]
			_lose(why)


## Timeouts of an open socket: the handshake first, then the heartbeat.
func _check_link(now: int) -> void:
	if not _session_ready:
		if now - _phase_started_msec > handshake_timeout_msec:
			_lose("The server accepted the connection but did not answer")
		return
	if _ping_sent_msec == 0:
		if now - _last_rx_msec >= ping_after_msec:
			_send_ping()
	elif now - _last_rx_msec >= rx_timeout_msec and now - _ping_sent_msec >= ping_grace_msec:
		_lose("The server stopped responding")


func _send_ping() -> void:
	var msg := Protocol.ping()
	_tag(msg)
	_ping_sent_msec = Time.get_ticks_msec()
	_send_now(msg)


func _open() -> void:
	_retry_at_msec = 0
	if url.is_empty():
		_fail("No server URL configured")
		return
	# Always a new peer: a used WebSocketPeer does not reconnect reliably.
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
	_rejoining = false
	_session_ready = false
	authenticated = false
	_ping_sent_msec = 0
	_last_rx_msec = Time.get_ticks_msec()
	_phase_started_msec = _last_rx_msec
	_set_state(State.CONNECTED)
	# Nothing is sent until the server's hello arrives (see _on_hello).


## Forget the socket without reading it again: whatever a dead link still
## delivers (e.g. an old "left: replaced") must not touch the new session.
func _drop_socket() -> void:
	if _ws != null:
		_ws.close(-1)
		_ws = null


func _lose(why: String) -> void:
	_drop_socket()
	_fail(why)


func _on_hello(msg: Dictionary) -> void:
	server_version = Protocol.hello_server(msg)
	var proto := Protocol.hello_protocol(msg)
	server_protocol = proto
	_features = Protocol.hello_features(msg)
	emotes = Protocol.hello_emotes(msg)
	var says_hello := supports(Protocol.FEATURE_CLIENT_HELLO)
	# A newer server that takes our hello decides itself whether we are too old.
	if proto < Protocol.MIN_VERSION or (proto > Protocol.VERSION and not says_hello):
		print("[Network] server protocol %d, client %d-%d" % [proto, Protocol.MIN_VERSION, Protocol.VERSION])
		_refuse(UPDATE_TEXT if proto > Protocol.VERSION
			else "The server is older than this version of the game. Please try again later.")
		return
	# By path: the tests load this script without the autoloads.
	var steam := get_node_or_null("/root/SteamManager")
	if says_hello and supports(Protocol.FEATURE_STEAM_AUTH) and steam != null and steam.is_steam_ready:
		_enter_with_ticket(steam)
	else:
		_enter("")


## Steam answers through a callback, or not at all: then we go on as a guest.
func _enter_with_ticket(steam: Node) -> void:
	var ws := _ws
	var ticket: String = await steam.web_ticket()
	if _ws != ws or ws.get_ready_state() != WebSocketPeer.STATE_OPEN:
		return  # that connection is gone; the next one asks for its own ticket
	_enter(ticket)
	if _session_ready:
		_on_session_ready(false)


## Introduce ourselves, then take our seat back if we have one.
func _enter(steam_ticket: String) -> void:
	if supports(Protocol.FEATURE_CLIENT_HELLO):
		var steam := get_node_or_null("/root/SteamManager")
		var on_steam: bool = steam != null and steam.is_steam_ready
		var platform := "steam" if on_steam else OS.get_name().to_lower()
		var mine := Protocol.hello(AppConfig.build_number(), platform, steam_ticket)
		_tag(mine)
		_send_now(mine)
	if _token.is_empty() or _token_url != url:
		_session_ready = true
		return
	# Take our seat back before anything else is sent.
	_rejoining = true
	_phase_started_msec = Time.get_ticks_msec()
	var rejoin_msg := Protocol.rejoin(_token)
	rejoin_msg["request_id"] = REJOIN_REQUEST_ID
	_remember_request(REJOIN_REQUEST_ID, Protocol.C_REJOIN)
	_send_now(rejoin_msg)


## This client and this server do not fit: stop, and do not reconnect.
func _refuse(why: String) -> void:
	incompatible = true
	_want_connected = false
	if _ws != null:
		_ws.close(1000, "incompatible")
		_ws = null
	_queue.clear()
	last_error = why
	push_warning("[Network] " + why)
	connection_error.emit(why)
	_set_state(State.DISCONNECTED)


## The session just became usable: tell everyone, then send what waited for it.
func _on_session_ready(in_room: bool) -> void:
	attempt = 0
	last_error = ""
	var pending := _queue.duplicate()
	_queue.clear()
	session_ready.emit(in_room)
	for m in pending:
		# Back in our seat, a queued create/join would only be refused.
		if _ws != null and not (in_room and Protocol.msg_type(m) != Protocol.C_LIST_ROOMS):
			_send_now(m)


func _drain() -> void:
	while _ws != null and _ws.get_available_packet_count() > 0:
		var pkt := _ws.get_packet()
		_last_rx_msec = Time.get_ticks_msec()
		_ping_sent_msec = 0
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
	var was_ready := _session_ready
	var back_in_room := false
	if type == Protocol.S_HELLO:
		_on_hello(msg)
		if _ws == null:
			return
	elif type == Protocol.S_HELLO_OK:
		authenticated = Protocol.hello_ok_authenticated(msg)
		var why := Protocol.hello_ok_auth_error(msg)
		if not why.is_empty():
			push_warning("[Network] playing as a guest: %s" % why)
	elif type == Protocol.S_UPDATE_REQUIRED:
		update_required.emit(msg)
		_refuse(UPDATE_TEXT)
		return
	elif type == Protocol.S_STATE and _rejoining:
		# "joined" is followed by the state: usable once that is applied.
		_rejoining = false
		_session_ready = true
		back_in_room = true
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
			if _rejoining:
				_rejoining = false
				_session_ready = true
		elif _rejoining and (rid == REJOIN_REQUEST_ID or rid.is_empty()):
			# Not a verdict on our seat (rate limit, server bug): try again later.
			_lose("Could not rejoin the room (%s)" % Protocol.error_code(msg))
			return
	message_received.emit(type, msg)
	var sig: String = Protocol.SIGNAL_FOR_TYPE.get(type, "")
	if sig.is_empty():
		push_warning("[Network] unknown message type '%s'" % type)
	else:
		emit_signal(sig, msg)
	if _session_ready and not was_ready:
		_on_session_ready(back_in_room)


## False when the socket refused the message; the caller must not count on it.
func _send_now(msg: Dictionary) -> bool:
	var err := _ws.send_text(JSON.stringify(msg))
	if err == OK:
		return true
	var why := "Could not send '%s' to the server (%s)" % [Protocol.msg_type(msg), error_string(err)]
	push_warning("[Network] " + why)
	connection_error.emit(why)
	return false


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
	var was_ready := _session_ready
	if s != State.CONNECTED:
		_session_ready = false
		_rejoining = false
	if s != connection_state:
		connection_state = s
		state_changed.emit(s)
	if was_ready and not _session_ready:
		session_lost.emit()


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
