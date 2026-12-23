extends RefCounted
## What kind of screen we run on, in one place. All static:
##   const Device = preload("res://scripts/device.gd")
##   Device.is_touch()       phone or tablet (fingers, no hover, no keyboard)
##   Device.is_phone()       touch and less than 600 pt on the short side
##   Device.min_target()     44 pt in logical px: the smallest thing a finger can hit
##   Device.drag_threshold() how far a press may move and still be a tap
##   Device.safe_insets()    {left, top, right, bottom} in logical px (notch, home bar)
##   Device.hint(a, b)       a with a mouse, b with a finger ("Click…" / "Tap…")
##
## "pt" is an iOS point or an Android dp (160 per inch). On touch screens
## touch_layout.gd scales the canvas so that one logical px is 6/11 pt: the
## smallest font of the game, 22 px, is then 12 pt on every phone.
##
## Desktop overrides for testing (docs/MOBILE-BUILD.md):
##   QUEENS_DEVICE=phone|tablet    pretend to be one (also turns on touch emulation)
##   QUEENS_POINT_SCALE=2          physical px per pt
##   QUEENS_SAFE_AREA=47,0,47,21   left, top, right, bottom in pt
##   QUEENS_KEYBOARD=200           height of the on-screen keyboard in pt

const PT_PER_UNIT := 6.0 / 11.0
const PHONE_SHORT_SIDE_PT := 600.0
const MIN_TARGET_PT := 44.0
const DRAG_THRESHOLD_MOUSE := 10.0
const DRAG_THRESHOLD_PT := 12.0


static func forced() -> String:
	return OS.get_environment("QUEENS_DEVICE")


static func is_touch() -> bool:
	return OS.has_feature("mobile") or not forced().is_empty()


static func is_phone() -> bool:
	if not forced().is_empty():
		return forced() == "phone"
	if not OS.has_feature("mobile"):
		return false
	var s := DisplayServer.screen_get_size()
	return minf(s.x, s.y) / pixels_per_point() < PHONE_SHORT_SIDE_PT


static func is_ios() -> bool:
	return OS.has_feature("ios")


## Physical pixels per pt.
static func pixels_per_point() -> float:
	var env := OS.get_environment("QUEENS_POINT_SCALE")
	if not env.is_empty():
		return maxf(0.5, float(env))
	if OS.has_feature("android"):
		return maxf(1.0, DisplayServer.screen_get_dpi() / 160.0)
	if OS.has_feature("ios"):
		return maxf(1.0, DisplayServer.screen_get_scale())
	return 1.0


## Physical pixels per logical px, as the root window scales the canvas now.
static func pixels_per_unit() -> float:
	var tree := Engine.get_main_loop() as SceneTree
	return maxf(0.01, tree.root.get_final_transform().get_scale().x) if tree != null else 1.0


static func pt(points: float) -> float:
	return points * pixels_per_point() / pixels_per_unit()


static func min_target() -> float:
	return ceilf(pt(MIN_TARGET_PT))


static func drag_threshold() -> float:
	return pt(DRAG_THRESHOLD_PT) if is_touch() else DRAG_THRESHOLD_MOUSE


## True when a finger that went down at `press` may come up at `release` on a
## control of rect `rect` and still mean a tap (global coordinates).
static func is_tap(press: Vector2, release: Vector2) -> bool:
	return press.distance_to(release) < drag_threshold()


static func hint(mouse_text: String, touch_text: String) -> String:
	return touch_text if is_touch() else mouse_text


static func safe_insets() -> Dictionary:
	var none := {"left": 0.0, "top": 0.0, "right": 0.0, "bottom": 0.0}
	if not is_touch():
		return none
	var env := OS.get_environment("QUEENS_SAFE_AREA").split(",", false)
	if env.size() == 4:
		return {"left": pt(float(env[0])), "top": pt(float(env[1])), "right": pt(float(env[2])), "bottom": pt(float(env[3]))}
	if not OS.has_feature("mobile"):
		return none
	var screen := DisplayServer.screen_get_size()
	var safe := DisplayServer.get_display_safe_area()
	if safe.size.x <= 0 or safe.size.y <= 0:
		return none
	var k := pixels_per_unit()
	return {
		"left": maxf(0.0, safe.position.x / k),
		"top": maxf(0.0, safe.position.y / k),
		"right": maxf(0.0, (screen.x - safe.end.x) / k),
		"bottom": maxf(0.0, (screen.y - safe.end.y) / k),
	}


## Height of the on-screen keyboard in logical px (0 when it is away).
static func keyboard_height() -> float:
	var env := OS.get_environment("QUEENS_KEYBOARD")
	if not env.is_empty():
		var tree := Engine.get_main_loop() as SceneTree
		return pt(float(env)) if tree.root.gui_get_focus_owner() is LineEdit else 0.0
	if not OS.has_feature("mobile"):
		return 0.0
	return DisplayServer.virtual_keyboard_get_height() / pixels_per_unit()
