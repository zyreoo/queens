extends TextureRect
## Low-cost version of a full-screen shader background, used by the mobile
## quality preset (Effects.lite). The background's own rect is drawn into a
## small SubViewport a few times a second and this node stretches the result
## over the screen, so a frame costs one texture read per pixel instead of the
## whole procedural shader. Moods, pulses and palettes keep working: they set
## uniforms on the same material.
##
## Usage, from the background's _ready():
##   BackgroundCache.attach(self, rect)     # follows the quality setting by itself

const RESOLUTION := 1.0 / 3.0   # of the logical size, per axis
const UPDATES_PER_SECOND := 12.0

var _source: Control
var _viewport: SubViewport
var _wait := 0.0


static func attach(host: Control, source: Control) -> void:
	var c: TextureRect = (load("res://scripts/ui/background_cache.gd") as GDScript).new()
	c.name = "BackgroundCache"
	c.set("_source", source)
	host.add_child(c)
	host.move_child(c, 0)


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
	expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	stretch_mode = TextureRect.STRETCH_SCALE
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	resized.connect(_fit)
	Effects.settings_changed.connect(func(key: String, _v: Variant) -> void:
		if key == "quality":
			_apply())
	# The host is still building its children: moving one now is an error.
	_apply.call_deferred()


func _apply() -> void:
	var on: bool = Effects.lite
	visible = on
	set_process(on)
	if on == (_viewport != null):
		return
	if on:
		_viewport = SubViewport.new()
		_viewport.disable_3d = true
		_viewport.render_target_update_mode = SubViewport.UPDATE_ONCE
		add_child(_viewport)
		_source.reparent(_viewport, false)
		texture = _viewport.get_texture()
		_fit()
	else:
		var host := get_parent()
		_source.reparent(host, false)
		host.move_child(_source, 0)
		texture = null
		_viewport.queue_free()
		_viewport = null
	_source.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)


func _fit() -> void:
	if _viewport == null:
		return
	_viewport.size = Vector2i(size * RESOLUTION).max(Vector2i(64, 64))
	_viewport.render_target_update_mode = SubViewport.UPDATE_ONCE


func _process(delta: float) -> void:
	_wait -= delta
	if _wait > 0.0 or _viewport == null:
		return
	_wait = 1.0 / UPDATES_PER_SECOND
	_viewport.render_target_update_mode = SubViewport.UPDATE_ONCE
