extends Node
## Autoload "AudioManager": every sound of the game.
##
## Effects are fire-and-forget events, on the bus "Sfx":
##   AudioManager.play("card_flip")
##   AudioManager.play("score_tick", 0.0, 1.0 + step * 0.02)   # rising pitch
## Unknown names are silently ignored.
##
## Music is one looping track at a time, on the bus "Music", crossfading:
##   AudioManager.set_screen("game")     # app.gd, on every screen change
##   AudioManager.play_music("table")    # or by track name; "" stops it
## It is put on hold (not decoded at all) while the Music slider is at zero,
## while the app is in the background (AppLifecycle) and while `muted` is on.
##
## The files are listed in SFX_FILES and MUSIC_FILES and live in
## res://assets/audio/ (sources and licences: assets/audio/LICENSES.md). Several
## files for one event are variations: one is picked at random, never the same
## twice in a row. An event whose files are missing falls back to a blip
## synthesized at startup, so a broken import never makes the game silent.
## tests/audio_test.gd fails when a listed file is missing.
##
## Volume: Effects.gd owns the three sliders. "Volume" is the bus "Master",
## "Music" the bus "Music" (both set there), "Effects" calls set_volume_db(),
## which sets the bus "Sfx".

const EVENTS := [
	"card_pick", "card_drop", "card_flip", "card_slide", "shuffle",
	"button_hover", "button_press", "your_turn", "queens", "king", "jack",
	"error", "score_tick", "win",
	"lose", "snap_hit", "snap_miss", "timer_low", "emote", "player_join",
]
const AUDIO_DIR := "res://assets/audio/"
## event -> files under AUDIO_DIR (mono Ogg Vorbis, normalised).
const SFX_FILES := {
	"card_pick": ["sfx/card_pick_1.ogg", "sfx/card_pick_2.ogg", "sfx/card_pick_3.ogg"],
	"card_drop": ["sfx/card_drop_1.ogg", "sfx/card_drop_2.ogg", "sfx/card_drop_3.ogg"],
	"card_flip": ["sfx/card_flip_1.ogg", "sfx/card_flip_2.ogg", "sfx/card_flip_3.ogg"],
	"card_slide": ["sfx/card_slide_1.ogg", "sfx/card_slide_2.ogg", "sfx/card_slide_3.ogg", "sfx/card_slide_4.ogg"],
	"shuffle": ["sfx/shuffle.ogg"],
	"button_hover": ["sfx/button_hover_1.ogg", "sfx/button_hover_2.ogg"],
	"button_press": ["sfx/button_press_1.ogg", "sfx/button_press_2.ogg", "sfx/button_press_3.ogg"],
	"your_turn": ["sfx/your_turn.ogg"],
	"queens": ["sfx/queens.ogg"],
	"king": ["sfx/king.ogg"],
	"jack": ["sfx/jack.ogg"],
	"error": ["sfx/error.ogg"],
	"score_tick": ["sfx/score_tick.ogg"],
	"win": ["sfx/win.ogg"],
	"lose": ["sfx/lose.ogg"],
	"snap_hit": ["sfx/snap_hit.ogg"],
	"snap_miss": ["sfx/snap_miss.ogg"],
	"timer_low": ["sfx/timer_low.ogg"],
	"emote": ["sfx/emote.ogg"],
	"player_join": ["sfx/player_join.ogg"],
}
## track -> file under AUDIO_DIR (stereo Ogg Vorbis, imported with loop on).
const MUSIC_FILES := {
	"menu": "music/menu.ogg",
	"table": "music/table.ogg",
}
## The track of each screen (the names app.gd routes to). A screen that is not
## listed keeps whatever is playing.
const SCREEN_MUSIC := {"menu": "menu", "lobby": "menu", "game": "table", "result": "table"}

const SFX_BUS := &"Sfx"
const MUSIC_BUS := &"Music"
const POOL_SIZE := 8
const MIX_RATE := 22050
## Level of the synthesized blips: quiet, never annoying.
const BASE_DB := -12.0
## Level of the files, which are normalised louder than the blips.
const FILE_DB := -2.0
## Level of each track. The files are as their author mastered them (-8.1 and
## -10.4 LUFS); this brings both to about -28 LUFS, 5 to 15 dB under the effects.
const MUSIC_DB := {"menu": -20.0, "table": -17.5}
## Seconds of crossfade between two tracks.
const MUSIC_FADE := 1.5
## The same event twice within this many milliseconds plays once (a stack of
## identical samples is only louder, not richer).
const REPEAT_GUARD_MSEC := 25
## Longer for the jingles: with a shared win the result screen asks once per winner.
const REPEAT_GUARDS := {"win": 2500, "lose": 2500}

## Short melodies: always at their own pitch, whatever pitch_var the caller gives.
const MELODIC := ["your_turn", "queens", "king", "jack", "win", "lose", "snap_hit", "player_join"]

var muted := false
## event name -> the AudioStream it plays now (file, variations or blip; never null for EVENTS)
var streams: Dictionary = {}
## event name -> the synthesized blip (AudioStreamWAV)
var fallbacks: Dictionary = {}
## event name -> extra dB for that event (the mix is balanced here)
var event_db: Dictionary = {
	"button_hover": -13.0, "button_press": -3.0, "score_tick": -6.0, "timer_low": -3.0,
	"card_slide": -2.0, "shuffle": 2.0, "emote": -3.0,
}
## The track that should be playing ("" = none).
var music_track := ""

var _volume_db := 0.0
var _players: Array[AudioStreamPlayer] = []
var _next := 0
## event name -> true when it plays files, not the blip
var _from_files: Dictionary = {}
var _last_play_msec: Dictionary = {}
## Two players so one track can fade out while the next fades in.
var _music: Array[AudioStreamPlayer] = []
var _music_gain: Array[float] = [0.0, 0.0]   # linear, 0..1
var _music_db: Array[float] = [0.0, 0.0]     # level of the track each one holds
var _music_started: Array[bool] = [false, false]
var _music_live := 0
var _music_fade := MUSIC_FADE
var _music_streams: Dictionary = {}
var _background := false


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	for bus in [MUSIC_BUS, SFX_BUS]:
		if AudioServer.get_bus_index(bus) < 0:
			AudioServer.add_bus()
			AudioServer.set_bus_name(AudioServer.bus_count - 1, bus)
	for i in POOL_SIZE:
		var p := AudioStreamPlayer.new()
		p.name = "Sfx%d" % i
		p.bus = SFX_BUS
		add_child(p)
		_players.append(p)
	for i in 2:
		var m := AudioStreamPlayer.new()
		m.name = "Music%d" % i
		m.bus = MUSIC_BUS
		m.volume_db = -80.0
		add_child(m)
		_music.append(m)
	for e in EVENTS:
		streams[e] = null
	_build_placeholders()
	_load_files()
	# AppLifecycle is a later autoload: it does not exist yet.
	_watch_lifecycle.call_deferred()


func play(event_name: String, pitch_var := 0.05, pitch := 1.0) -> void:
	if muted or _players.is_empty():
		return
	var stream: AudioStream = streams.get(event_name)
	if stream == null:
		return
	var now := Time.get_ticks_msec()
	if now - int(_last_play_msec.get(event_name, -10000)) < int(REPEAT_GUARDS.get(event_name, REPEAT_GUARD_MSEC)):
		return
	_last_play_msec[event_name] = now
	var p := _free_player()
	p.stream = stream
	if event_name in MELODIC:
		pitch_var = 0.0
	p.pitch_scale = maxf(0.05, pitch + randf_range(-pitch_var, pitch_var))
	p.volume_db = (FILE_DB if _from_files.get(event_name, false) else BASE_DB) + float(event_db.get(event_name, 0.0))
	p.play()


## Replace the sound of an event (a blip or the listed files) with any stream.
func register(event_name: String, stream: AudioStream) -> void:
	streams[event_name] = stream
	_from_files[event_name] = stream != null and not (stream is AudioStreamWAV)


## True when the event plays its files, false when it fell back to the blip.
func uses_files(event_name: String) -> bool:
	return _from_files.get(event_name, false)


## The Effects slider (see effects.gd): the volume of the bus "Sfx".
func set_volume_db(db: float) -> void:
	_volume_db = db
	var i := AudioServer.get_bus_index(SFX_BUS)
	if i >= 0:
		AudioServer.set_bus_volume_db(i, maxf(db, -80.0))
		AudioServer.set_bus_mute(i, db <= -79.0)


func get_volume_db() -> float:
	return _volume_db


func set_muted(m: bool) -> void:
	muted = m
	if m:
		for p in _players:
			p.stop()


func _free_player() -> AudioStreamPlayer:
	for i in _players.size():
		var p := _players[(_next + i) % _players.size()]
		if not p.playing:
			_next = (_next + i + 1) % _players.size()
			return p
	var q := _players[_next]
	_next = (_next + 1) % _players.size()
	return q


func _load_files() -> void:
	for e in SFX_FILES:
		var found: Array[AudioStream] = []
		for f in SFX_FILES[e]:
			var s := _load_stream(f)
			if s != null:
				found.append(s)
		if found.is_empty():
			continue  # the blip stays
		if found.size() == 1:
			streams[e] = found[0]
		else:
			var r := AudioStreamRandomizer.new()
			r.playback_mode = AudioStreamRandomizer.PLAYBACK_RANDOM_NO_REPEATS
			for s in found:
				r.add_stream(-1, s)
			streams[e] = r
		_from_files[e] = true


func _load_stream(file: String) -> AudioStream:
	var path: String = AUDIO_DIR + file
	if not ResourceLoader.exists(path):
		return null
	return load(path) as AudioStream


# --- music ------------------------------------------------------------------------

## Called by app.gd with "menu", "lobby", "game" or "result".
func set_screen(screen: String) -> void:
	if SCREEN_MUSIC.has(screen):
		play_music(SCREEN_MUSIC[screen])


## Crossfade to a track of MUSIC_FILES; "" (or a track with no file) fades to silence.
func play_music(track: String, fade := MUSIC_FADE) -> void:
	var stream := _music_stream(track)
	if stream == null:
		track = ""
	if track == music_track:
		return
	music_track = track
	_music_fade = fade
	if track.is_empty():
		return  # _process fades the live player out
	# The idle player takes the new track; the other one fades out.
	_music_live = 1 - _music_live
	var p := _music[_music_live]
	p.stop()
	p.stream_paused = false
	p.stream = stream
	_music_db[_music_live] = MUSIC_DB[track]
	_music_gain[_music_live] = 0.0
	_music_started[_music_live] = false


func stop_music(fade := MUSIC_FADE) -> void:
	play_music("", fade)


## Nothing of the music would be heard now: do not decode it either.
func music_on_hold() -> bool:
	return muted or _background or AudioServer.is_bus_mute(AudioServer.get_bus_index(MUSIC_BUS))


func _music_stream(track: String) -> AudioStream:
	if not MUSIC_FILES.has(track):
		return null
	if not _music_streams.has(track):
		_music_streams[track] = _load_stream(MUSIC_FILES[track])
	return _music_streams[track]


func _process(delta: float) -> void:
	var hold := music_on_hold()
	for i in _music.size():
		var p := _music[i]
		var want := 1.0 if i == _music_live and not music_track.is_empty() else 0.0
		if hold:
			_music_gain[i] = want  # inaudible anyway: no fade to wait for
		else:
			_music_gain[i] = move_toward(_music_gain[i], want, delta / maxf(_music_fade, 0.01))
		if want <= 0.0 and _music_gain[i] <= 0.0:
			if _music_started[i]:
				p.stop()
				p.stream_paused = false
				_music_started[i] = false
			continue
		# Square root: the two tracks keep the same total power through the fade.
		p.volume_db = _music_db[i] + linear_to_db(maxf(sqrt(_music_gain[i]), 0.0001))
		if hold:
			if _music_started[i]:
				p.stream_paused = true
		elif not _music_started[i]:
			p.play()
			_music_started[i] = true
		elif p.stream_paused:
			p.stream_paused = false


func _watch_lifecycle() -> void:
	var life := get_node_or_null("/root/AppLifecycle")
	if life != null:
		life.entered_background.connect(_set_background.bind(true))
		life.entered_foreground.connect(_set_background.bind(false))
		_background = life.in_background


## At once, not on the next frame: a phone may not give us one after PAUSED.
func _set_background(on: bool) -> void:
	_background = on
	_process(0.0)


# --- synthesized fallbacks ----------------------------------------------------------
# Each is a list of segments: [wave, f0, f1, dur_s, amp]; segments play in sequence.

func _build_placeholders() -> void:
	var defs := {
		"card_pick": [["sine", 700.0, 1100.0, 0.05, 0.5]],
		"card_drop": [["thump", 220.0, 90.0, 0.07, 0.45]],
		"card_flip": [["noise", 0.0, 0.0, 0.04, 0.35], ["sine", 1400.0, 1700.0, 0.02, 0.2]],
		"card_slide": [["noise", 0.0, 0.0, 0.08, 0.25]],
		"shuffle": [["noise", 0.0, 0.0, 0.03, 0.3], ["rest", 0, 0, 0.02, 0], ["noise", 0.0, 0.0, 0.03, 0.3],
				["rest", 0, 0, 0.02, 0], ["noise", 0.0, 0.0, 0.03, 0.3]],
		"button_hover": [["sine", 1320.0, 1320.0, 0.025, 0.35]],
		"button_press": [["square", 520.0, 360.0, 0.05, 0.25]],
		"your_turn": [["sine", 660.0, 660.0, 0.07, 0.5], ["sine", 990.0, 990.0, 0.1, 0.5]],
		"queens": [["square", 523.0, 523.0, 0.06, 0.22], ["square", 659.0, 659.0, 0.06, 0.22],
				["square", 784.0, 784.0, 0.06, 0.22], ["square", 1047.0, 1047.0, 0.14, 0.22]],
		"king": [["sine", 440.0, 880.0, 0.12, 0.5]],
		"jack": [["square", 330.0, 330.0, 0.06, 0.22], ["square", 247.0, 247.0, 0.09, 0.22]],
		"error": [["square", 150.0, 120.0, 0.12, 0.25]],
		"score_tick": [["sine", 1500.0, 1500.0, 0.02, 0.35]],
		"win": [["sine", 523.0, 523.0, 0.08, 0.5], ["sine", 659.0, 659.0, 0.08, 0.5],
				["sine", 784.0, 784.0, 0.08, 0.5], ["sine", 1047.0, 1047.0, 0.25, 0.5]],
		"lose": [["sine", 392.0, 392.0, 0.1, 0.45], ["sine", 330.0, 330.0, 0.1, 0.45],
				["sine", 262.0, 247.0, 0.28, 0.45]],
		"snap_hit": [["square", 784.0, 784.0, 0.05, 0.22], ["square", 1175.0, 1175.0, 0.09, 0.22]],
		"snap_miss": [["square", 300.0, 200.0, 0.08, 0.25], ["square", 160.0, 110.0, 0.14, 0.25]],
		"timer_low": [["sine", 1000.0, 1000.0, 0.03, 0.4]],
		"emote": [["sine", 880.0, 1320.0, 0.06, 0.4]],
		"player_join": [["sine", 523.0, 523.0, 0.06, 0.45], ["sine", 784.0, 784.0, 0.1, 0.45]],
	}
	for e in defs:
		fallbacks[e] = _synth(defs[e])
		streams[e] = fallbacks[e]


func _synth(segments: Array) -> AudioStreamWAV:
	var data := PackedByteArray()
	var rng := RandomNumberGenerator.new()
	rng.seed = 1234
	for seg in segments:
		var wave: String = seg[0]
		var f0: float = seg[1]
		var f1: float = seg[2]
		var dur: float = seg[3]
		var amp: float = seg[4]
		var n := int(dur * MIX_RATE)
		var phase := 0.0
		var lp := 0.0
		for i in n:
			var t := float(i) / float(n)
			var f := lerpf(f0, f1, t)
			phase += TAU * f / MIX_RATE
			var s := 0.0
			match wave:
				"sine":
					s = sin(phase)
				"square":
					s = 1.0 if sin(phase) >= 0.0 else -1.0
				"thump":
					s = sin(phase) + 0.3 * rng.randf_range(-1.0, 1.0) * (1.0 - t)
				"noise":
					lp = lerpf(lp, rng.randf_range(-1.0, 1.0), 0.5)
					s = lp
				_:
					s = 0.0
			# 3 ms attack, exponential-ish release: no clicks.
			var env := minf(1.0, float(i) / (0.003 * MIX_RATE)) * pow(1.0 - t, 1.6)
			var v := int(clampf(s * amp * env, -1.0, 1.0) * 32767.0)
			data.append(v & 0xFF)
			data.append((v >> 8) & 0xFF)
	var wav := AudioStreamWAV.new()
	wav.format = AudioStreamWAV.FORMAT_16_BITS
	wav.mix_rate = MIX_RATE
	wav.stereo = false
	wav.data = data
	return wav
