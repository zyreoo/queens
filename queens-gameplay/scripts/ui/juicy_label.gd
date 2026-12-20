class_name JuicyLabel
extends Label
## A Label that pops when its text changes. Use for anything that changes
## while you look at it (deck count, status, turns left).
##   var l := UI.juicy_label("12", 44, UI.COLOR_GOLD)
##   l.set_text_juicy("11")                       # punch 0.6 -> 1.1 -> 1.0
##   l.set_text_juicy("LAST", Color("#FF4B5C"))    # + colour flash
##   l.wobble(); l.bounce()
## The pivot follows the centre automatically.

## Modulate flash colour used when set_text_juicy() gets none (alpha 0 = no flash).
@export var flash_color := Color(0, 0, 0, 0)
@export var punch_from := 0.6
@export var punch_peak := 1.1

var _scale_tween: Tween
var _flash_tween: Tween
var _rot_tween: Tween
var _pos_tween: Tween
var _bounce_base_y := NAN


func _ready() -> void:
	_center_pivot()
	resized.connect(_center_pivot)


func _center_pivot() -> void:
	pivot_offset = size / 2.0


## Sets the text; pops only when it actually changed. Returns true if it changed.
func set_text_juicy(t: String, flash: Color = Color(0, 0, 0, 0)) -> bool:
	if t == text:
		return false
	text = t
	pop()
	var fc := flash if flash.a > 0.0 else flash_color
	if fc.a > 0.0:
		_flash(fc)
	return true


## Scale punch without changing text.
func pop() -> void:
	_center_pivot()
	if _scale_tween != null:
		_scale_tween.kill()
	scale = Vector2.ONE * punch_from
	_scale_tween = create_tween()
	_scale_tween.tween_property(self, "scale", Vector2.ONE * punch_peak, 0.15) \
		.set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	_scale_tween.tween_property(self, "scale", Vector2.ONE, 0.1) \
		.set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)


## Quick decaying rotation wiggle.
func wobble(angle_deg := 7.0, dur := 0.4) -> void:
	_center_pivot()
	if _rot_tween != null:
		_rot_tween.kill()
	rotation = 0.0
	var a := deg_to_rad(angle_deg)
	_rot_tween = create_tween()
	var steps := 5
	for i in steps:
		var k := 1.0 - float(i) / steps
		_rot_tween.tween_property(self, "rotation", a * k * (1.0 if i % 2 == 0 else -1.0), dur / (steps + 1)) \
			.set_trans(Tween.TRANS_SINE)
	_rot_tween.tween_property(self, "rotation", 0.0, dur / (steps + 1)).set_trans(Tween.TRANS_SINE)


## Hop up and land with a bounce.
func bounce(height := 14.0) -> void:
	if _pos_tween != null:
		_pos_tween.kill()
		position.y = _bounce_base_y
	_bounce_base_y = position.y
	_pos_tween = create_tween()
	_pos_tween.tween_property(self, "position:y", _bounce_base_y - height, 0.12) \
		.set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	_pos_tween.tween_property(self, "position:y", _bounce_base_y, 0.3) \
		.set_trans(Tween.TRANS_BOUNCE).set_ease(Tween.EASE_OUT)
	_pos_tween.tween_callback(func() -> void: _pos_tween = null)


func _flash(c: Color) -> void:
	if _flash_tween != null:
		_flash_tween.kill()
	modulate = c
	_flash_tween = create_tween()
	_flash_tween.tween_property(self, "modulate", Color.WHITE, 0.3).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
