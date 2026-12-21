class_name Banner
extends Control
## Full-screen overlay that slams big words in from above ("YOUR TURN", "QUEENS!").
##   var banner := UI.banner(self)          # adds a full-rect Banner to `self`
##   banner.shake_target = self              # what screen-shake moves (Control/CanvasLayer/Node2D)
##   banner.show_banner("YOUR TURN", UI.COLOR_GOLD)
##   banner.show_banner("QUEENS!", UI.COLOR_GOLD, 1.4, 8.0)
## Calls queue: each banner plays after the previous one leaves.

signal banner_started(text: String)
signal banner_finished(text: String)

const THEME_PATH := "res://theme/queens_theme.tres"
const INK := Color("#0A080E")   # UI.COLOR_INK

@export var font_size := 88
## Where the banner rests, as a fraction of the overlay height (0.5 = centre).
## The table uses ~0.29: the band between the top plaque and the centre row.
@export var rest_fraction := 0.5
## Node moved by screen shake (empty = no shake even if requested).
var shake_target: Node

var _queue: Array = []
var _busy := false
var _tween: Tween
var _current_text := ""
var _current_valid := Callable()
var _bar: ColorRect
var _label: Label


func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)


func _ready() -> void:
	if theme == null:
		theme = load(THEME_PATH)
	_bar = ColorRect.new()
	_bar.color = Color(INK, 0.72)
	_bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_bar.visible = false
	add_child(_bar)
	_label = Label.new()
	_label.theme_type_variation = &"BannerLabel"
	_label.add_theme_font_size_override("font_size", font_size)
	_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_label.visible = false
	add_child(_label)


## still_valid: optional Callable -> bool, checked when the banner's turn to
## play comes; a queued announcement that no longer applies (the turn it
## announced has passed while QUEENS! was on screen) is skipped silently.
func show_banner(text: String, color: Color, duration := 1.2, shake := 0.0, still_valid := Callable()) -> void:
	_queue.append([text, color, duration, shake, still_valid])
	if not _busy:
		_next()


## Remove queued (not yet playing) banners with this text.
func drop_queued(text: String) -> void:
	_queue = _queue.filter(func(item: Array) -> bool: return item[0] != text)


func clear() -> void:
	_queue.clear()


func is_busy() -> bool:
	return _busy


func _next() -> void:
	if _queue.is_empty() or not is_inside_tree():
		_busy = false
		return
	_busy = true
	if size.x <= 0.0 or size.y <= 0.0:
		# Shown in the same frame the banner was created: wait for the first layout.
		await get_tree().process_frame
		if size.x <= 0.0 or size.y <= 0.0:
			size = get_viewport_rect().size
	var item: Array = _queue.pop_front()
	var still_valid: Callable = item[4]
	if still_valid.is_valid() and not bool(still_valid.call()):
		_next()
		return
	var text: String = item[0]
	_current_text = text
	_current_valid = still_valid
	var color: Color = item[1]
	var duration: float = item[2]
	var shake: float = item[3]

	_label.text = text
	_label.add_theme_color_override("font_color", color)
	banner_started.emit(text)
	var h := _label.get_combined_minimum_size().y
	var w := size.x
	var rest_y := size.y * rest_fraction - h / 2.0
	_label.size = Vector2(w, h)
	_label.position = Vector2(0, -h - 40.0)
	_label.pivot_offset = Vector2(w / 2.0, h / 2.0)
	_label.scale = Vector2.ONE
	_label.modulate = Color.WHITE
	_label.visible = true

	var bar_h := h + 36.0
	var bar_y := size.y * rest_fraction - bar_h / 2.0
	_bar.size = Vector2(w, bar_h)
	_bar.position = Vector2(0, bar_y)
	_bar.pivot_offset = Vector2(w / 2.0, bar_h / 2.0)
	_bar.scale = Vector2(0.0, 1.0)
	_bar.modulate.a = 1.0
	_bar.visible = true
	# The bar is free-positioned inside this full-rect overlay: drop it in from
	# a little above on a spring so it lands with the word (brief 2.1).
	var fx := get_node_or_null("/root/Effects")
	if fx != null:
		fx.spring_stop(_bar)
		_bar.position.y = bar_y - 36.0
		fx.spring_follow(_bar, Vector2(0, bar_y), 320.0, 16.0)

	var tw := create_tween()
	_tween = tw
	tw.set_parallel(true)
	tw.tween_property(_bar, "scale:x", 1.0, 0.22).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	tw.tween_property(_label, "position:y", rest_y, 0.3).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	tw.chain().tween_callback(func() -> void: _on_landed(shake))
	tw.chain().tween_interval(maxf(0.1, duration))
	tw.chain().tween_property(_label, "position:y", -h - 40.0, 0.18).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_IN)
	tw.tween_property(_bar, "scale:y", 0.0, 0.18).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_IN)
	tw.chain().tween_callback(func() -> void:
		var fx2 := get_node_or_null("/root/Effects")
		if fx2 != null:
			fx2.spring_stop(_bar)
		_label.visible = false
		_bar.visible = false
		banner_finished.emit(text)
		_next())


## A playing banner whose still_valid turned false leaves at once (the turn
## it announced passed while it was on screen); queued ones are dropped.
func cancel(text: String) -> void:
	drop_queued(text)
	if _busy and _current_text == text:
		_leave_now()


func _process(_delta: float) -> void:
	if _busy and _current_valid.is_valid() and not bool(_current_valid.call()):
		_leave_now()


func _leave_now() -> void:
	_current_valid = Callable()
	if _tween != null and _tween.is_valid():
		_tween.kill()
	var text := _current_text
	var h := _label.size.y
	var tw := create_tween()
	_tween = tw
	tw.set_parallel(true)
	tw.tween_property(_label, "position:y", -h - 40.0, 0.14).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_IN)
	tw.tween_property(_bar, "scale:y", 0.0, 0.14).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_IN)
	tw.chain().tween_callback(func() -> void:
		var fx := get_node_or_null("/root/Effects")
		if fx != null:
			fx.spring_stop(_bar)
		_label.visible = false
		_bar.visible = false
		banner_finished.emit(text)
		_next())


func _on_landed(shake: float) -> void:
	_label.scale = Vector2.ONE * 1.08
	var t := _label.create_tween()
	t.tween_property(_label, "scale", Vector2.ONE, 0.2).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	if shake > 0.0 and shake_target != null and is_instance_valid(shake_target):
		var fx := get_node_or_null("/root/Effects")
		if fx != null:
			fx.screen_shake(shake_target, shake, 0.4)
