extends Node
## Autoload "AudioManager". Fire-and-forget sound events:
##   AudioManager.play("card_flip")
##   AudioManager.play("score_tick", 0.0, 1.0 + step * 0.02)   # rising pitch
## Every event slot holds a nullable AudioStream. Placeholder blips are
## generated in code at startup; swap real assets in with
##   AudioManager.register("card_flip", preload("res://assets/sfx/flip.ogg"))
## Unknown names and null streams are silently ignored.

const EVENTS := [
	"card_pick", "card_drop", "card_flip", "card_slide", "shuffle",
	"button_hover", "button_press", "your_turn", "queens", "king", "jack",
	"error", "score_tick", "win",
]
const POOL_SIZE := 8
const MIX_RATE := 22050
## Placeholder loudness (on top of the master volume): quiet, never annoying.
const BASE_DB := -12.0

var muted := false
## event name -> AudioStream (or null)
var streams: Dictionary = {}
## event name -> extra dB for that event (placeholders are balanced here)
var event_db: Dictionary = {"button_hover": -8.0, "score_tick": -6.0, "card_slide": -4.0}

var _volume_db := 0.0
var _players: Array[AudioStreamPlayer] = []
var _next := 0


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	# Music players belong on this bus: the Music slider sets its volume.
	if AudioServer.get_bus_index("Music") < 0:
		AudioServer.add_bus()
		AudioServer.set_bus_name(AudioServer.bus_count - 1, "Music")
	for i in POOL_SIZE:
		var p := AudioStreamPlayer.new()
		p.name = "Sfx%d" % i
		add_child(p)
		_players.append(p)
	for e in EVENTS:
		streams[e] = null
	_build_placeholders()


func play(event_name: String, pitch_var := 0.05, pitch := 1.0) -> void:
	if muted or _players.is_empty():
		return
	var stream: AudioStream = streams.get(event_name)
	if stream == null:
		return
	var p := _free_player()
	p.stream = stream
	p.pitch_scale = maxf(0.05, pitch + randf_range(-pitch_var, pitch_var))
	p.volume_db = _volume_db + BASE_DB + float(event_db.get(event_name, 0.0))
	p.play()


func register(event_name: String, stream: AudioStream) -> void:
	streams[event_name] = stream


func set_volume_db(db: float) -> void:
	_volume_db = db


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


# --- procedural placeholders ----------------------------------------------------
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
	}
	for e in defs:
		streams[e] = _synth(defs[e])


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
