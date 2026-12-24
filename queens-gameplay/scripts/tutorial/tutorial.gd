extends Control
## Everything that teaches the game, in one overlay above the screens. app.gd
## adds one and blocks the screen behind it while is_open():
##   open_rules()        the "How to play" pages (how_to_play.gd)
##   offer_once()        first launch: rules, practice game or skip. The answer is
##                       kept in user://settings.cfg, [tutorial] offered
##   start_practice()    a private room with two easy bots that starts by itself;
##                       coach.gd then talks through the table's status line
##
## A run with --profile (tests, a second client) never gets the offer, except
## with --first-launch=1.

signal changed            # opened or closed

const Protocol = preload("res://scripts/protocol.gd")
const AppConfig = preload("res://scripts/app_config.gd")
const UI = preload("res://scripts/ui/ui.gd")
const InputDevice = preload("res://scripts/input_device.gd")
const HowToPlay = preload("res://scripts/tutorial/how_to_play.gd")
const Coach = preload("res://scripts/tutorial/coach.gd")
const T = preload("res://scripts/tutorial/tutorial_text.gd")

const SECTION := "tutorial"
const PRACTICE_SEATS := 3            # me and two bots
const PRACTICE_TIMEOUT := 15.0
## Above cards in flight, the zoom and the emotes, under the focus cursor.
const Z := 160

enum Practice { OFF, CONNECTING, CREATING, STARTING, ABANDONED }

var show_toast := Callable()         # func(text)

var _rules: Control
var _dialog: Control                 # the offer or "Setting up a table…"
var _dialog_start: Button
var _dialog_cancel := Callable()
var _focus_before: Control
var _practice := Practice.OFF
var _timeout: Timer


static func create(toast: Callable) -> Control:
	var t: Control = (load("res://scripts/tutorial/tutorial.gd") as GDScript).new()
	t.name = "Tutorial"
	t.set("show_toast", toast)
	return t


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	z_index = Z
	add_to_group("back_handler")
	_timeout = Timer.new()
	_timeout.one_shot = true
	_timeout.wait_time = PRACTICE_TIMEOUT
	_timeout.timeout.connect(func() -> void: _give_up(T.t("practice.offline")))
	add_child(_timeout)
	Network.session_ready.connect(func(_in_room: bool) -> void: _create_room())
	Network.session_lost.connect(func() -> void:
		if _practice == Practice.ABANDONED:
			_practice = Practice.OFF)     # no seat was given to us
	GameState.room_changed.connect(_on_room_changed)
	GameState.server_error.connect(_on_server_error)
	GameState.left_room.connect(func(_reason: String) -> void: Coach.stop())


func is_open() -> bool:
	return _rules != null or _dialog != null


func default_focus() -> Control:
	if _rules != null:
		return _rules.default_focus()
	return _dialog_start if _dialog != null else null


# --- How to play --------------------------------------------------------------

func open_rules() -> void:
	if is_open():
		return
	_opening()
	_rules = HowToPlay.create()
	_rules.practice_requested.connect(start_practice, CONNECT_DEFERRED)
	_rules.tree_exited.connect(func() -> void:
		_rules = null
		_closed())
	add_child(_rules)
	changed.emit()


# --- first launch -------------------------------------------------------------

func offer_once() -> void:
	var asked := AppConfig.cmdline_value("first-launch") == "1"
	if (not AppConfig.profile().is_empty() and not asked) or AppConfig.has_value(SECTION, "offered") or is_open():
		return
	var answer := func(choice: String, then: Callable) -> void:
		AppConfig.save_section(SECTION, {"offered": choice})
		_close_dialog()
		if then.is_valid():
			then.call()
	var skip := func() -> void: answer.call("skip", Callable())
	_open_dialog("FirstLaunch", T.t("first.title"), T.t("first.text"), T.t("first.note"), [
		UI.button(T.t("first.rules"), func() -> void: answer.call("rules", open_rules), UI.FS_BODY, "gold"),
		UI.button(T.t("first.practice"), func() -> void: answer.call("practice", start_practice), UI.FS_BODY, "red"),
		UI.button(T.t("first.skip"), skip, UI.FS_BODY, "ghost")], skip)


# --- practice game ------------------------------------------------------------

func start_practice() -> void:
	if GameState.in_room() or _practice in [Practice.CONNECTING, Practice.CREATING, Practice.STARTING]:
		return
	_practice = Practice.CONNECTING
	var cancel := func() -> void: _give_up("")
	_open_dialog("PracticeWait", T.t("nav.practice"), T.t("practice.starting"), "",
		[UI.button(T.t("practice.cancel"), cancel, UI.FS_BODY, "ghost")], cancel)
	_timeout.start()
	if Network.is_connected_to_server():
		_create_room()
	else:
		Network.connect_to_server()


## Only once we are online: a request sent earlier would wait in the queue and
## open a room after the player gave up.
func _create_room() -> void:
	if _practice != Practice.CONNECTING or GameState.in_room():
		return
	if not Network.supports(Protocol.FEATURE_BOTS):
		_give_up(T.t("practice.unsupported"))
		return
	_practice = Practice.CREATING
	var player: String = Network.player_name.strip_edges()
	var msg := Protocol.create_room(player if not player.is_empty() else SteamManager.player_name,
		T.t("practice.room"), false, PRACTICE_SEATS)
	msg["room_options"] = {"fill_with_bots": true, "bot_level": "easy"}
	Network.send(msg)


func _on_room_changed() -> void:
	if not GameState.in_room():
		return
	match _practice:
		Practice.ABANDONED:
			_practice = Practice.OFF
			GameState.leave_room.call_deferred()
		Practice.CREATING:
			if Protocol.room_options(GameState.room).get("fill_with_bots") != true:
				_give_up(T.t("practice.unsupported"))
				return
			_practice = Practice.STARTING
			Coach.start(Protocol.room_code(GameState.room))
			Network.send(Protocol.set_ready(true))
		Practice.STARTING:
			if not GameState.phase().is_empty():
				_practice = Practice.OFF
				_timeout.stop()
				_close_dialog()
		_:
			# A Steam invite or a rejoin was faster than the answer.
			if _dialog != null:
				_close_dialog()


func _on_server_error(_code: String, _text: String, request_type: String) -> void:
	if request_type == Protocol.C_CREATE_ROOM or request_type == Protocol.C_SET_READY:
		if _practice == Practice.ABANDONED:
			_practice = Practice.OFF
		elif _practice != Practice.OFF:
			_give_up("")      # app.gd shows what the server said


## Cancel, no answer, or a server that cannot do it. A room that is on its way
## is left as soon as it arrives.
func _give_up(why: String) -> void:
	var was := _practice
	_practice = Practice.OFF
	_timeout.stop()
	_close_dialog()
	if GameState.in_room():
		GameState.leave_room.call_deferred()
	elif was == Practice.CREATING:
		_practice = Practice.ABANDONED
	if not why.is_empty() and show_toast.is_valid():
		show_toast.call(why)


# --- dialogs ------------------------------------------------------------------

func _open_dialog(id: String, title: String, text: String, note: String, buttons: Array, cancel: Callable) -> void:
	_opening()
	_dialog = Control.new()
	_dialog.name = id
	_dialog.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(_dialog)
	_dialog.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_dialog_cancel = cancel
	var dim := ColorRect.new()
	dim.color = Color(UI.COLOR_INK, 0.8)
	dim.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_dialog.add_child(dim)
	dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var col := UI.centered_column(_dialog, 860.0)
	col.add_theme_constant_override("separation", 18)
	col.add_child(_centred(UI.heading(title)))
	col.add_child(_centred(UI.label(text)))
	var row := UI.hbox(16)
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	for b: Button in buttons:
		row.add_child(b)
	col.add_child(row)
	if not note.is_empty():
		col.add_child(_centred(UI.label(note, UI.FS_SMALL, UI.COLOR_MUTED)))
	HowToPlay.link_buttons(buttons, true)
	_dialog_start = buttons[0]
	if InputDevice.kind != InputDevice.Kind.MOUSE:
		_dialog_start.grab_focus()
	changed.emit()


func _centred(l: Label) -> Label:
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.custom_minimum_size.x = 820.0
	return l


func _close_dialog() -> void:
	if _dialog == null:
		return
	remove_child(_dialog)
	_dialog.queue_free()
	_dialog = null
	_closed()


func _opening() -> void:
	if not is_open():
		_focus_before = get_viewport().gui_get_focus_owner()


func _closed() -> void:
	if is_open() or not is_inside_tree():
		return
	changed.emit()      # app.gd unblocks the screen, then the cursor can go back
	_give_focus_back.call_deferred(_focus_before)
	_focus_before = null


## Deferred: the next panel may open in the same breath and keep the cursor.
func _give_focus_back(to: Variant) -> void:
	if not is_open() and is_instance_valid(to) and (to as Control).is_visible_in_tree():
		(to as Control).grab_focus()


func _unhandled_input(event: InputEvent) -> void:
	if _dialog != null and (event.is_action_pressed("ui_cancel") or event.is_action_pressed("pause")):
		get_viewport().set_input_as_handled()
		_dialog_cancel.call()


## Group "back_handler" (Android back button). The pages have their own.
func handle_back() -> bool:
	if _dialog == null:
		return false
	_dialog_cancel.call()
	return true
