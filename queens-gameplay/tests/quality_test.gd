extends SceneTree
## Checks the mobile quality preset (Effects.lite) on the real main scene:
##   Godot --headless --path queens-gameplay -s res://tests/quality_test.gd -- --profile=qualitytest
## With a window it also compares the frame rate of both presets with vsync and
## frame caps off (30 cards over the table background):
##   Godot --path queens-gameplay --rendering-driver opengl3 --disable-vsync \
##       -s res://tests/quality_test.gd -- --profile=qualitytest
## Exits 0 when every check passes, 1 otherwise. Never saves settings.

const SUITS := ["Hearts", "Spades", "Clubs", "Diamonds"]
const BENCH_SECONDS := 2.0

var failures := 0
var checks := 0
var fx: Node
var life: Node


func _initialize() -> void:
	_run.call_deferred()


func _check(ok: bool, what: String) -> void:
	checks += 1
	if not ok:
		failures += 1
	print("%s %s" % ["ok  " if ok else "FAIL", what])


func _run() -> void:
	fx = root.get_node("Effects")
	life = root.get_node("AppLifecycle")
	fx._crt_chosen = false  # whatever this machine has saved
	fx.set_setting("quality", "nonsense", false)
	_check(fx.setting("quality") == "auto", "unknown quality falls back to auto")
	_check(not fx.lite, "auto means high on a desktop")
	_check(fx.setting("crt_enabled"), "high: CRT on by default")

	var host := Control.new()
	root.add_child(host)
	host.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var bg: Control = load("res://scripts/ui/table_background.gd").create()
	host.add_child(bg)
	# Loaded here: card.gd needs the autoloads, which a -s script comes before.
	var card_scene: PackedScene = load("res://scenes/card.tscn")
	var cards: Array = []
	for i in 30:
		var c: Control = card_scene.instantiate()
		host.add_child(c)
		c.setup(Vector2(150, 225))
		c.set_card({"id": "c%d" % i, "suit": SUITS[i % 4], "rank": 11 + i % 3} if i < 12 else {"id": "c%d" % i})
		c.home_position = Vector2(40 + (i % 10) * 170, 60 + (i / 10) * 260)
		c.bob_enabled = true
		cards.append(c)
	await _frames(5)
	_check(_materials(cards) == 30, "high: one material per card (%d)" % _materials(cards))
	fx.install_crt(host)
	var high := await _bench("high")

	fx.set_setting("quality", "mobile", false)
	await _frames(5)
	_check(fx.lite, "mobile preset on")
	_check(not fx.setting("crt_enabled"), "mobile: CRT off by default")
	# Three ranks with an accent glow + the plain back.
	_check(_materials(cards) <= 8, "mobile: cards share materials (%d)" % _materials(cards))
	_check(cards[12].get_node("Visual/Face").material == cards[13].get_node("Visual/Face").material, "two card backs share one")
	_check(not cards[0].get_node("Visual/Foil").visible, "mobile: no foil pass")
	var before: Material = cards[12].get_node("Visual/Face").material
	cards[12].selected = true
	_check(cards[12].get_node("Visual/Face").material != before, "a selected card leaves the shared look")
	_check(cards[13].get_node("Visual/Face").material == before, "and its neighbour keeps it")
	cards[12].selected = false
	_check(cards[12].get_node("Visual/Face").material == before, "deselected: shared again")
	cards[12].play_shake()
	await _frames(3)
	_check(cards[13].get_node("Visual/Face").self_modulate == Color.WHITE, "the error flash stays on its own card")
	_check(bg.get_node_or_null("Swirl") == null and bg.get_node("BackgroundCache").visible, "background drawn small")
	life.set_screen("menu")
	_check(life.foreground_fps == 30, "menu capped at 30 fps")
	life.set_screen("game")
	_check(life.foreground_fps == 60, "game capped at 60 fps")
	var mobile := await _bench("mobile")

	fx.set_setting("crt_enabled", true, false)
	_check(fx.setting("crt_enabled"), "the player's own CRT choice wins over the preset")
	fx.set_setting("quality", "high", false)
	await _frames(3)
	_check(bg.get_node_or_null("Swirl") != null, "high again: the background is back in place")
	_check(_materials(cards) == 30, "high again: own materials")
	_check(life.foreground_fps == 0, "high: no frame cap")
	if high > 0.0:
		print("bench: high %.2f ms, mobile %.2f ms per frame at %s" % [high, mobile, root.size])
	print("%d checks, %d failed" % [checks, failures])
	quit(1 if failures > 0 else 0)


func _frames(n: int) -> void:
	for i in n:
		await process_frame


func _materials(cards: Array) -> int:
	var seen := {}
	for c in cards:
		seen[c.get_node("Visual/Face").material] = true
	return seen.size()


## Average milliseconds per frame with nothing holding the frame rate back.
func _bench(_label: String) -> float:
	if DisplayServer.get_name() == "headless":
		return 0.0
	var cap: int = life.foreground_fps
	life.focused = true
	life.foreground_fps = 0
	await create_timer(0.5).timeout
	Engine.max_fps = 0
	var from := Time.get_ticks_usec()
	var n := 0
	while Time.get_ticks_usec() - from < BENCH_SECONDS * 1000000.0:
		await process_frame
		n += 1
	var ms := (Time.get_ticks_usec() - from) / 1000.0 / n
	life.foreground_fps = cap
	return ms
