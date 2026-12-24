extends SceneTree
## Headless checks of the sound, no server needed:
##   Godot --headless --path queens-gameplay -s res://tests/audio_test.gd
## Fails when an event has no stream, when a file listed in AudioManager is
## missing or has the wrong shape (effects mono and short, music looping),
## when assets/audio holds a file nobody plays or LICENSES.md does not name,
## when the folder outgrows its budget, when a slider moves the wrong bus, or
## when the music does not crossfade, hold and resume as documented.
## The music player itself is checked with two synthesized tracks, so those checks
## do not depend on the files.
## It cannot hear: whether a sound is the right one is for a person to judge.

const AUDIO_DIR := "res://assets/audio/"
const BUDGET_BYTES := 15 * 1024 * 1024
const SFX_MAX_SECONDS := 4.0
const MUSIC_MIN_SECONDS := 30.0
const SETTINGS_FILE := "user://settings.cfg"

var failures := 0
var checks := 0
var am: Node
var fx: Node


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	am = root.get_node("AudioManager")
	fx = root.get_node("Effects")
	await process_frame  # the deferred setup of the autoloads
	var before: Dictionary = fx.settings.duplicate()
	var had_file := FileAccess.file_exists(SETTINGS_FILE)
	var file_before := FileAccess.get_file_as_bytes(SETTINGS_FILE) if had_file else PackedByteArray()

	_test_events()
	_test_files()
	_test_folder()
	_test_play()
	await _test_sliders()
	await _test_music()

	for k in before:
		fx.set_setting(k, before[k], false)
	if had_file:
		FileAccess.open(SETTINGS_FILE, FileAccess.WRITE).store_buffer(file_before)
	else:
		DirAccess.remove_absolute(ProjectSettings.globalize_path(SETTINGS_FILE))
	print("[audio] %d checks, %d failed" % [checks, failures])
	quit(1 if failures > 0 else 0)


func check(ok: bool, what: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		printerr("[audio] FAIL: " + what)


func near(got: float, want: float, what: String) -> void:
	check(absf(got - want) < 0.05, "%s: got %.2f, want %.2f" % [what, got, want])


func _bus(bus_name: String) -> int:
	return AudioServer.get_bus_index(bus_name)


# --- every event has a sound ----------------------------------------------------------

func _test_events() -> void:
	check(am.EVENTS.size() >= 20, "the 14 first events and the newer ones are all there")
	for e in am.EVENTS:
		check(am.streams.get(e) != null, "event '%s' has a stream" % e)
		var blip: AudioStreamWAV = am.fallbacks.get(e)
		check(blip != null and blip.data.size() > 100, "event '%s' has a synthesized fallback" % e)
		check(am.SFX_FILES.has(e), "event '%s' has files listed" % e)
		check(am.uses_files(e), "event '%s' plays its files, not the fallback" % e)
	for e in am.SFX_FILES:
		check(am.EVENTS.has(e), "SFX_FILES names the unknown event '%s'" % e)
	check(am.call("_load_stream", "sfx/no_such_file.ogg") == null, "a missing file loads as null")
	# The moments that used to borrow another event's sound.
	for e in ["snap_hit", "snap_miss", "timer_low", "emote", "player_join", "lose"]:
		check(am.EVENTS.has(e), "event '%s' exists" % e)
	# Every name the scripts play is a real event ("no_such_event" is ui_lab's own check).
	var used := _events_in_scripts("res://scripts")
	check(used.size() >= 14, "found the play() calls in the scripts: %d" % used.size())
	for e in used:
		check(am.EVENTS.has(e) or e == "no_such_event", "a script plays the unknown event '%s'" % e)


func _events_in_scripts(dir: String) -> Array:
	var found: Array = []
	var re := RegEx.new()
	re.compile("(?:AudioManager\\.play|_sfx|play_chain)\\(\\s*\"([a-z_]+)\"(?:\\s+if\\s+[^\"]+else\\s+\"([a-z_]+)\")?")
	for path in _list(dir, ".gd"):
		for m in re.search_all(FileAccess.get_file_as_string(path)):
			for g in [1, 2]:
				var e := m.get_string(g)
				if not e.is_empty() and not found.has(e):
					found.append(e)
	return found


# --- the listed files exist and have the right shape ----------------------------------------

func _test_files() -> void:
	for e in am.SFX_FILES:
		var files: Array = am.SFX_FILES[e]
		check(not files.is_empty(), "event '%s' lists at least one file" % e)
		for f in files:
			var stream := _stream(f)
			if stream == null:
				continue
			var head := _ogg_header(f)
			check(head.channels == 1, "%s is mono (channels: %d)" % [f, head.channels])
			check(not stream.loop, "%s does not loop" % f)
			var secs := stream.get_length()
			check(secs > 0.02 and secs <= SFX_MAX_SECONDS, "%s is an effect, not a track: %.2f s" % [f, secs])
	# The sounds heard most have variations.
	for e in ["card_pick", "card_drop", "card_flip", "card_slide", "button_press"]:
		check(am.SFX_FILES[e].size() >= 3, "'%s' has at least three variations" % e)
		check(am.streams[e] is AudioStreamRandomizer, "'%s' picks one of its variations at random" % e)
	for track in am.MUSIC_FILES:
		var f: String = am.MUSIC_FILES[track]
		var stream := _stream(f)
		if stream == null:
			continue
		check(stream.loop, "music '%s' is imported with loop on" % track)
		check(stream.get_length() >= MUSIC_MIN_SECONDS, "music '%s' is a track: %.1f s" % [track, stream.get_length()])
	for track in am.MUSIC_FILES:
		check(am.MUSIC_DB.has(track), "music '%s' has a level" % track)
	for screen in am.SCREEN_MUSIC:
		check(am.MUSIC_FILES.has(am.SCREEN_MUSIC[screen]), "screen '%s' has a track that exists" % screen)
	for screen in ["menu", "lobby", "game", "result"]:
		check(am.SCREEN_MUSIC.has(screen), "screen '%s' has music" % screen)


func _stream(file: String) -> AudioStreamOggVorbis:
	var path := AUDIO_DIR + file
	check(FileAccess.file_exists(path), "%s is in the repository" % file)
	check(ResourceLoader.exists(path), "%s is imported" % file)
	if not ResourceLoader.exists(path):
		return null
	var stream := load(path) as AudioStreamOggVorbis
	check(stream != null, "%s is Ogg Vorbis" % file)
	return stream


## Channels and sample rate from the Vorbis identification header.
func _ogg_header(file: String) -> Dictionary:
	var bytes := FileAccess.get_file_as_bytes(AUDIO_DIR + file).slice(0, 80)
	var at := -1
	var mark := "\u0001vorbis".to_ascii_buffer()
	for i in maxi(bytes.size() - mark.size(), 0):
		if bytes.slice(i, i + mark.size()) == mark:
			at = i
			break
	if at < 0:
		return {"channels": 0, "rate": 0}
	return {"channels": bytes[at + 11], "rate": bytes.decode_u32(at + 12)}


# --- the folder holds what is played, is credited and stays small ---------------------------

func _test_folder() -> void:
	var listed: Array = []
	for e in am.SFX_FILES:
		listed.append_array(am.SFX_FILES[e])
	listed.append_array(am.MUSIC_FILES.values())
	var licenses := FileAccess.get_file_as_string(AUDIO_DIR + "LICENSES.md")
	check(not licenses.is_empty(), "assets/audio/LICENSES.md exists")
	var total := 0
	for path in _list(AUDIO_DIR.trim_suffix("/"), ".ogg"):
		var rel: String = path.trim_prefix(AUDIO_DIR)
		total += FileAccess.get_file_as_bytes(path).size()
		check(listed.has(rel), "%s is in the folder but nothing plays it" % rel)
	for rel in listed:
		check(licenses.contains("`%s`" % rel), "LICENSES.md names %s" % rel)
	check(total > 0 and total <= BUDGET_BYTES, "the audio folder is %.1f MB (budget: 15)" % (total / 1048576.0))
	print("[audio] %d files, %.2f MB" % [listed.size(), total / 1048576.0])


func _list(dir: String, suffix: String) -> Array:
	var out: Array = []
	for f in DirAccess.get_files_at(dir):
		if f.ends_with(suffix):
			out.append(dir + "/" + f)
	for d in DirAccess.get_directories_at(dir):
		out.append_array(_list(dir + "/" + d, suffix))
	return out


# --- playing an event ---------------------------------------------------------------

func _test_play() -> void:
	var pool: Array = am.get("_players")
	for p in pool:
		check(p.bus == &"Sfx", "%s plays on the bus Sfx" % p.name)
	am.play("card_flip")
	var busy := pool.filter(func(p: AudioStreamPlayer) -> bool: return p.stream == am.streams["card_flip"])
	check(busy.size() == 1, "play() starts one player")
	am.get("_last_play_msec")["card_flip"] = Time.get_ticks_msec()  # the first play() may itself take a while
	am.play("card_flip")
	busy = pool.filter(func(p: AudioStreamPlayer) -> bool: return p.stream == am.streams["card_flip"])
	check(busy.size() == 1, "the same event in the same instant plays once")
	am.play("no_such_event")  # must not throw
	am.play("win")
	am.play("win")
	check(pool.filter(func(p: AudioStreamPlayer) -> bool: return p.stream == am.streams["win"]).size() == 1,
		"two winners, one jingle")
	am.set_muted(true)
	am.play("king")
	check(pool.all(func(p: AudioStreamPlayer) -> bool: return p.stream != am.streams["king"]), "muted: nothing plays")
	am.set_muted(false)


# --- the three sliders ----------------------------------------------------------------

func _test_sliders() -> void:
	check(_bus("Master") == 0 and _bus("Sfx") > 0 and _bus("Music") > 0, "buses Master, Sfx and Music exist")
	var panel: Control = load("res://scripts/ui/settings_panel.gd").new()
	root.add_child(panel)
	await process_frame
	var sliders: Dictionary = panel.get("_sliders")
	for k in ["master_volume", "sfx_volume", "music_volume"]:
		check(sliders.has(k), "the settings panel has the slider %s" % k)
		(sliders[k] as HSlider).value = 1.0
	var bus_of := {"master_volume": "Master", "sfx_volume": "Sfx", "music_volume": "Music"}
	var levels := {"master_volume": 0.5, "sfx_volume": 0.25, "music_volume": 0.75}
	for k in bus_of:
		(sliders[k] as HSlider).value = levels[k]
		for other in bus_of:
			var want: float = linear_to_db(levels[k]) if other == k else 0.0
			near(AudioServer.get_bus_volume_db(_bus(bus_of[other])), want, "slider %s, bus %s" % [k, bus_of[other]])
		(sliders[k] as HSlider).value = 1.0
	for k in bus_of:
		(sliders[k] as HSlider).value = 0.0
		for other in bus_of:
			check(AudioServer.is_bus_mute(_bus(bus_of[other])) == (other == k), "slider %s at zero mutes only %s (bus %s)" % [k, bus_of[k], bus_of[other]])
		(sliders[k] as HSlider).value = 1.0
		check(not AudioServer.is_bus_mute(_bus(bus_of[k])), "slider %s back up: %s is heard again" % [k, bus_of[k]])
	panel.queue_free()


# --- music: one track per screen, crossfade, hold -----------------------------------------

## Runs the crossfade for `seconds` of music time, whatever the frame rate is.
func _advance(seconds: float) -> void:
	am.call("_process", seconds)
	await process_frame


func _test_music() -> void:
	var players: Array = am.get("_music")
	var started: Array = am.get("_music_started")
	check(players.size() == 2, "two music players")
	for p in players:
		check(p.bus == &"Music", "%s plays on the bus Music" % p.name)
	fx.set_setting("music_volume", 0.8, false)
	am.stop_music(0.0)
	await _advance(1.0)
	var real: Dictionary = am.get("_music_streams").duplicate()
	am.set("_music_streams", {"menu": _loop(220.0), "table": _loop(330.0)})
	check(not started[0] and not started[1], "no music before a screen asks for it")

	am.set_screen("menu")
	check(am.music_track == "menu", "the menu has its track")
	await _advance(am.MUSIC_FADE + 0.1)
	var live: int = am.get("_music_live")
	var menu: AudioStreamPlayer = players[live]
	check(started[live] and not menu.stream_paused, "the menu track plays")
	check(menu.stream == am.get("_music_streams")["menu"], "it is the menu file")
	near(menu.volume_db, am.MUSIC_DB["menu"], "full level after the fade")
	check(not started[1 - live], "the other player is idle")

	am.set_screen("lobby")
	check(am.music_track == "menu" and am.get("_music_live") == live, "the lobby keeps the menu track going")

	am.set_screen("game")
	check(am.music_track == "table", "the table has its own track")
	var table: AudioStreamPlayer = players[1 - live]
	check(am.get("_music_live") == 1 - live, "the other player takes the new track")
	await _advance(am.MUSIC_FADE * 0.5)
	check(started[live] and started[1 - live], "both tracks sound during the crossfade")
	check(menu.volume_db < am.MUSIC_DB["menu"] - 1.0 and table.volume_db < am.MUSIC_DB["table"] - 1.0, "one fades out, one fades in")
	await _advance(am.MUSIC_FADE)
	await _advance(0.1)
	check(not started[live] and not menu.playing, "the old track is stopped after the fade")
	near(table.volume_db, am.MUSIC_DB["table"], "the new track is at full level")
	am.set_screen("result")
	check(am.music_track == "table", "the result keeps the table track")
	am.set_screen("some_new_screen")
	check(am.music_track == "table", "an unknown screen changes nothing")

	# Music slider at zero: on hold, nothing decoded, and back where it was after.
	fx.set_setting("music_volume", 0.0, false)
	await _advance(0.1)
	check(am.music_on_hold() and table.stream_paused, "slider at zero: the music is paused")
	am.set_screen("menu")
	await _advance(0.1)
	check(not started[1 - live], "a screen change while silent stops the old track at once")
	check(not started[live], "and does not start the new one yet")
	fx.set_setting("music_volume", 0.8, false)
	await _advance(0.1)
	check(not am.music_on_hold() and started[live] and not menu.stream_paused, "slider back up: the menu track starts")

	# App in the background (phone): paused, and resumed with the app.
	var life := root.get_node("AppLifecycle")
	life.entered_background.emit()
	check(am.music_on_hold() and menu.stream_paused, "background: the music is paused at once, no frame needed")
	life.entered_foreground.emit()
	await _advance(0.1)
	check(not am.music_on_hold() and not menu.stream_paused and started[live], "foreground: the music goes on")

	# The effects mute (ui_lab) holds the music too.
	am.set_muted(true)
	await _advance(0.1)
	check(menu.stream_paused, "muted: the music is paused")
	am.set_muted(false)
	await _advance(0.1)
	check(not menu.stream_paused, "unmuted: the music goes on")

	am.stop_music(0.2)
	await _advance(0.3)
	await _advance(0.1)
	check(am.music_track.is_empty() and not started[0] and not started[1], "stop_music() ends in silence")

	# A track with no file: silence, never the previous screen's music.
	am.set_screen("menu")
	await _advance(0.1)
	am.set("_music_streams", {"menu": am.get("_music_streams")["menu"], "table": null})
	am.set_screen("game")
	await _advance(am.MUSIC_FADE + 0.1)
	await _advance(0.1)
	check(am.music_track.is_empty() and not started[0] and not started[1], "a missing track is silence")
	am.set("_music_streams", real)


## A looping tone that stands in for a music file.
func _loop(hz: float) -> AudioStreamWAV:
	var wav: AudioStreamWAV = am.call("_synth", [["sine", hz, hz, 1.0, 0.3]])
	wav.loop_mode = AudioStreamWAV.LOOP_FORWARD
	wav.loop_end = am.MIX_RATE
	return wav
