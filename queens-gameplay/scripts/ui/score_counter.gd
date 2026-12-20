class_name ScoreCounter
extends Label
## A number that counts up/down instead of jumping.
##   var sc := UI.score_counter(0, 66, UI.COLOR_GOLD)
##   sc.count_to(42)            # eased count, tick per step, final punch + shake
##   sc.set_immediate(0)
##   sc.format = "%d pts"
## Emits `finished` when the count lands.

signal finished(value: int)

## printf-style format for the value, e.g. "%d pts" or "+%d".
@export var format := "%d"
## AudioManager event per visible step ("" = silent). Pitch rises with progress.
@export var tick_sound := "score_tick"
@export var final_punch := 1.3
@export var shake_px := 4.0

var value := 0
var _shown := 0
var _count_tween: Tween
var _punch_tween: Tween
var _tick_frames := 0
var _last_tick_ms := 0
var _from := 0
var _to := 0


func _ready() -> void:
	pivot_offset = size / 2.0
	resized.connect(func() -> void: pivot_offset = size / 2.0)
	_render(value)


func set_immediate(v: int) -> void:
	if _count_tween != null:
		_count_tween.kill()
	value = v
	_shown = v
	_render(v)
	scale = Vector2.ONE


func count_to(target: int, duration := 0.6) -> void:
	if _count_tween != null:
		_count_tween.kill()
	_from = _shown
	_to = target
	value = target
	if _from == _to:
		_land()
		return
	_count_tween = create_tween()
	_count_tween.tween_method(_step, float(_from), float(_to), duration) \
		.set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	_count_tween.tween_callback(_land)


func _step(f: float) -> void:
	var n := roundi(f)
	if n == _shown:
		return
	_shown = n
	_render(n)
	# 1-frame scale tick (undone in _process unless the final punch is running).
	if _punch_tween == null or not _punch_tween.is_running():
		scale = Vector2.ONE * 1.08
		_tick_frames = 1
	var now := Time.get_ticks_msec()
	if not tick_sound.is_empty() and now - _last_tick_ms > 45:
		_last_tick_ms = now
		var span := float(absi(_to - _from))
		var progress := 0.0 if span == 0.0 else absf(float(n - _from)) / span
		_sfx(tick_sound, 0.0, 0.9 + 0.4 * progress)


func _process(_delta: float) -> void:
	if _tick_frames > 0:
		_tick_frames -= 1
		if _tick_frames == 0 and (_punch_tween == null or not _punch_tween.is_running()):
			scale = Vector2.ONE


func _land() -> void:
	_shown = value
	_render(value)
	pivot_offset = size / 2.0
	if _punch_tween != null:
		_punch_tween.kill()
	scale = Vector2.ONE * final_punch
	_punch_tween = create_tween()
	_punch_tween.tween_property(self, "scale", Vector2.ONE, 0.25).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	var fx := get_node_or_null("/root/Effects")
	if fx != null and shake_px > 0.0:
		fx.shake(self, shake_px, 0.25)
	finished.emit(value)


func _render(n: int) -> void:
	text = format % n


func _sfx(event_name: String, pv: float, pitch: float) -> void:
	var am := get_node_or_null("/root/AudioManager")
	if am != null:
		am.play(event_name, pv, pitch)
