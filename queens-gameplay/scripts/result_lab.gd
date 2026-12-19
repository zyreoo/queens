extends Control
## Result lab: shows the result screen with a fake GameState.game / room for
## 2, 3 or 4 players, plus the connection overlay in a forced-disconnected look.
## Run: Godot --path . res://scenes/result_lab.tscn
##
## Keys: 2 / 3 / 4 rebuild the result for that many players | W you win
##       A abandoned | O toggle the overlay (fake disconnected) | F12 screenshot
## Env:  QUEENS_LAB_PLAYERS=4            players at start (default 4)
##       QUEENS_LAB_STRETCH=1280x800     logical viewport (see table_lab.gd)
##       QUEENS_LAB_OVERLAY=1            start with the overlay forced on
##       QUEENS_LAB_SHOTS=dir            take mid / final / overlay screenshots
##                                       into dir and quit

const Protocol = preload("res://scripts/protocol.gd")
const UI = preload("res://scripts/ui/ui.gd")
const ResultScreen = preload("res://scenes/screens/result_screen.tscn")
const ConnectionOverlay = preload("res://scripts/ui/connection_overlay.gd")

const NAMES := ["Mira", "Teo", "Sunny", "Kai"]
const SUITS := ["Clubs", "Diamonds", "Hearts", "Spades"]

var _screen: Control
var _overlay: Control
var _players := 4
var _me_wins := false
var _abandoned := false
var _reveal_done := false


func _ready() -> void:
	theme = UI.make_theme()
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var stretch := OS.get_environment("QUEENS_LAB_STRETCH")
	if not stretch.is_empty():
		var base := Vector2i(1920, 1080)
		if stretch.contains("x"):
			var p := stretch.split("x")
			base = Vector2i(int(p[0]), int(p[1]))
		var root := get_tree().root
		root.content_scale_mode = Window.CONTENT_SCALE_MODE_CANVAS_ITEMS
		root.content_scale_aspect = Window.CONTENT_SCALE_ASPECT_EXPAND
		root.content_scale_size = base
	var n := OS.get_environment("QUEENS_LAB_PLAYERS")
	if not n.is_empty():
		_players = clampi(int(n), 2, 4)
	_rebuild()
	if OS.get_environment("QUEENS_LAB_OVERLAY") == "1":
		_set_overlay(true)
	var shots := OS.get_environment("QUEENS_LAB_SHOTS")
	if not shots.is_empty():
		_shots(shots)


## Builds result JSON in the exact shape of PROTOCOL.md "result" and injects it.
func _rebuild() -> void:
	seed(_players * 7919)
	var ids: Array = []
	var players: Array = []
	var room_players: Array = []
	for i in _players:
		var id := "p_%012x" % (0x1a2b3c4d5e6f + i * 0x111111)
		ids.append(id)
		room_players.append({"id": id, "name": NAMES[i], "connected": true, "ready": false})
		var hand: Array = []
		var score := 0
		for j in 4:
			var rank := randi_range(1, 13)
			var suit: String = SUITS[randi() % 4]
			hand.append({"id": "%08x" % randi(), "suit": suit, "rank": rank})
			score += 0 if rank == 12 else (10 if rank >= 11 else rank)
		players.append({"player_id": id, "score": score, "hand": hand})
	var me: String = ids[0]
	GameState.player_id = me
	var winners: Array = []
	var reason := Protocol.REASON_QUEENS
	if _abandoned:
		reason = Protocol.REASON_ABANDONED
	else:
		if _me_wins:
			players[0]["score"] = 1
		var low := 999
		for pr in players:
			low = mini(low, int(pr["score"]))
		for pr in players:
			if int(pr["score"]) == low:
				winners.append(pr["player_id"])
	var result := {
		"reason": reason,
		"called_by": ids[1],
		"winners": winners,
		"players": players,
	}
	if _abandoned:
		result["left_player_id"] = ids[_players - 1]
	GameState.room = {"code": "LAB4", "host_id": me, "phase": "lobby", "players": room_players}
	GameState.game = {"phase": Protocol.PHASE_FINISHED, "result": result}
	if _screen != null:
		_screen.queue_free()
	_screen = ResultScreen.instantiate()
	_reveal_done = false
	if _screen.has_signal("reveal_finished"):
		_screen.reveal_finished.connect(func() -> void: _reveal_done = true)
	add_child(_screen)
	if _overlay != null:
		move_child(_overlay, get_child_count() - 1)


func _unhandled_input(event: InputEvent) -> void:
	if not (event is InputEventKey and event.pressed and not event.echo):
		return
	match event.keycode:
		KEY_2, KEY_3, KEY_4:
			_players = event.keycode - KEY_0
			_rebuild()
		KEY_W:
			_me_wins = not _me_wins
			_rebuild()
		KEY_A:
			_abandoned = not _abandoned
			_rebuild()
		KEY_O:
			_set_overlay(_overlay == null)


## The lab has no server, so Network is never connected: the overlay would
## always show. It is only in the tree while toggled on, forced disconnected.
func _set_overlay(on: bool) -> void:
	if on and _overlay == null:
		_overlay = ConnectionOverlay.new()
		_overlay.debug_force_disconnected = true
		add_child(_overlay)
	elif not on and _overlay != null:
		_overlay.queue_free()
		_overlay = null


func _shots(dir: String) -> void:
	OS.set_environment("QUEENS_SHOT_DIR", dir)
	var tag := "%dp" % _players
	await get_tree().create_timer(5.0).timeout
	Effects.save_screenshot("result_mid_" + tag)
	if _screen.has_signal("reveal_finished"):
		if not _reveal_done:
			await _screen.reveal_finished
		await get_tree().create_timer(1.0).timeout
	else:
		await get_tree().create_timer(8.0).timeout
	Effects.save_screenshot("result_final_" + tag)
	_report_overflow()
	_set_overlay(true)
	await get_tree().create_timer(1.6).timeout
	Effects.save_screenshot("overlay")
	await get_tree().create_timer(0.2).timeout
	get_tree().quit()


func _report_overflow() -> void:
	var vp := get_viewport_rect().size
	print("lab: viewport ", vp)
	var stack: Array[Node] = [self]
	while not stack.is_empty():
		var n: Node = stack.pop_back()
		var ctl := n as Control
		# Children of a clipping control are cut to its rect (e.g. Effects.light_sweep bars).
		if ctl == null or not ctl.clip_contents:
			for c in n.get_children():
				stack.append(c)
		if ctl == null or not ctl.is_visible_in_tree():
			continue
		var r := ctl.get_global_rect()
		if r.end.y > vp.y + 1.0 or r.end.x > vp.x + 1.0 or r.position.y < -1.0 or r.position.x < -1.0:
			print("lab: overflow %s %s rect=%s" % [ctl.get_class(), ctl.name, r])
