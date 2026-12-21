extends Control
## CardSlot: an empty, card-sized place on the table (dashed rounded outline).
## Used for the drawn-card slot and reusable for the centre / any drop zone.
##
## Usage:
##   const CardSlot = preload("res://scripts/ui/card_slot.gd")
##   var slot := CardSlot.new(); parent.add_child(slot); slot.setup(Vector2(140, 210))
##   slot.position = ...            # the root is never animated, position it freely
##   slot.set_state("active")
##
## API
##   setup(card_size)               size the slot like a card (card.gd's setup)
##   set_state(state)               "idle"   faint white 25% dashed outline
##                                  "active" gold solid outline + soft glow pulse
##                                           (your drawn card sits here)
##                                  "target" gold marching dashes, brighter + faint
##                                           gold fill (valid drop while dragging)
##   get_state() -> String
##   card_global_position() -> Vector2   top-left where a card of card_size goes
##   get_drop_rect() -> Rect2       global rect of the outline, for hit testing
##
## The root's rect equals a card node's rect (card.gd setup(card_size)), so a
## card placed at card_global_position() sits exactly in the slot. The card
## PNGs have transparent margins (art is ~72% x 79% of the 200x300 texture), so
## the outline hugs the art (art_rect), not the full control rect.
##
## Static helpers shared by deck_stack.gd / discard_pile.gd:
##   CardSlot.art_rect(card_size) -> Rect2   visible card art inside a card rect
##   CardSlot.draw_dashed_round_rect(ci, rect, radius, color, width, dash, gap, phase)
##   CardSlot.draw_glow_ring(ci, rect, radius, color, glow_size)
## The outline is drawn in _draw (behind any card added as a child).

const GOLD := Color("#D9A441")   # UI.COLOR_GOLD (Pixel Classic)
const IDLE_COLOR := Color(0.953, 0.918, 0.827, 0.25)  # cream #F3EAD3 @ 25%
const RADIUS := 10.0
const LINE_WIDTH := 3.0
const DASH := 12.0
const GAP := 8.0
## Outline sits this far outside the card rect.
const PAD := 6.0
## Visible art inside the card textures, as fractions of the texture size.
## The 160x240 pixel deck has no transparent margins, so this is the full rect.
const ART_POS := Vector2(0.0, 0.0)
const ART_SIZE := Vector2(1.0, 1.0)
const PULSE_SPEED := 4.2  # rad/s, ~1.5 s period
const MARCH_SPEED := 30.0  # px/s

var card_size := Vector2(140, 210)

var _state := "idle"
var _time := 0.0
var _strength := 0.0  # 0 = idle look, 1 = full state look (eased on change)


func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE


func _ready() -> void:
	set_process(_state != "idle")


func setup(new_card_size: Vector2) -> void:
	card_size = new_card_size
	custom_minimum_size = new_card_size
	size = new_card_size
	pivot_offset = new_card_size / 2.0
	queue_redraw()


func set_state(state: String) -> void:
	if state not in ["idle", "active", "target"]:
		push_warning("CardSlot: unknown state %s" % state)
		state = "idle"
	if state == _state:
		return
	_state = state
	_strength = 0.0
	set_process(true)
	queue_redraw()


func get_state() -> String:
	return _state


func card_global_position() -> Vector2:
	return global_position


## Global rect of the outline (card art + PAD).
func get_drop_rect() -> Rect2:
	var r := art_rect(size).grow(PAD)
	return Rect2(global_position + r.position, r.size)


func _process(delta: float) -> void:
	_time += delta
	_strength = minf(1.0, _strength + delta / 0.18)
	queue_redraw()
	if _state == "idle" and _strength >= 1.0:
		set_process(false)


func _draw() -> void:
	var rect := art_rect(size).grow(PAD)
	match _state:
		"idle":
			draw_style_box(_fill_box(Color(0.039, 0.031, 0.055, 0.25)), rect)
			draw_dashed_round_rect(self, rect, RADIUS, IDLE_COLOR, LINE_WIDTH, DASH, GAP, 0.0)
		"active":
			var pulse := 0.5 + 0.5 * sin(_time * PULSE_SPEED)
			var glow := GOLD
			glow.a = (0.25 + 0.35 * pulse) * _strength
			draw_glow_ring(self, rect, RADIUS, glow, 10.0 + 8.0 * pulse)
			var line := GOLD
			line.a = (0.75 + 0.25 * pulse) * _strength
			draw_style_box(_outline_box(line, LINE_WIDTH), rect)
		"target":
			var pulse := 0.5 + 0.5 * sin(_time * PULSE_SPEED * 1.4)
			draw_style_box(_fill_box(Color(GOLD, (0.06 + 0.06 * pulse) * _strength)), rect)
			var glow := Color(GOLD, (0.15 + 0.15 * pulse) * _strength)
			draw_glow_ring(self, rect, RADIUS, glow, 8.0)
			draw_dashed_round_rect(self, rect, RADIUS, Color(GOLD, 0.95 * maxf(_strength, 0.3)),
				LINE_WIDTH + 1.0, DASH, GAP, _time * MARCH_SPEED)


## The visible card art inside a card-sized rect at the origin.
static func art_rect(card_size: Vector2) -> Rect2:
	return Rect2((card_size * ART_POS).round(), (card_size * ART_SIZE).round())


static func _fill_box(color: Color) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = color
	sb.set_corner_radius_all(int(RADIUS))
	return sb


static func _outline_box(color: Color, width: float) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.draw_center = false
	sb.border_color = color
	sb.set_border_width_all(int(width))
	sb.set_corner_radius_all(int(RADIUS))
	return sb


## Soft glow ring OUTSIDE `rect` (nothing drawn inside, so empty slots stay
## empty): concentric rounded outlines with falling alpha.
static func draw_glow_ring(ci: CanvasItem, rect: Rect2, radius: float, color: Color, glow_size: float) -> void:
	const RINGS := 5
	var step := maxf(glow_size / float(RINGS), 1.0)
	for k in RINGS:
		var sb := StyleBoxFlat.new()
		sb.draw_center = false
		var f := 1.0 - float(k) / float(RINGS)
		sb.border_color = Color(color, color.a * f * f)
		sb.set_border_width_all(int(ceilf(step)))
		sb.set_corner_radius_all(int(radius + step * float(k + 1)))
		ci.draw_style_box(sb, rect.grow(step * float(k + 1)))


## Draws a dashed rounded rectangle on `ci` (call from its _draw). `phase`
## shifts the dash pattern along the perimeter in px (animate it to march).
static func draw_dashed_round_rect(ci: CanvasItem, rect: Rect2, radius: float, color: Color,
		width: float = 3.0, dash: float = 12.0, gap: float = 8.0, phase: float = 0.0) -> void:
	var pts := _round_rect_points(rect, radius)
	var n := pts.size()
	var cum := PackedFloat32Array()
	cum.resize(n + 1)
	cum[0] = 0.0
	for i in n:
		cum[i + 1] = cum[i] + pts[i].distance_to(pts[(i + 1) % n])
	var total: float = cum[n]
	var period := dash + gap
	if total <= 0.0 or period <= 0.0:
		return
	var start := -fposmod(phase, period)
	var seg := 0
	var s := start
	while s < total:
		var a := maxf(s, 0.0)
		var b := minf(s + dash, total)
		if b > a:
			var line := PackedVector2Array()
			while seg < n - 1 and cum[seg + 1] <= a:
				seg += 1
			line.append(_point_at(pts, cum, seg, a))
			var k := seg
			while k < n and cum[k + 1] < b:
				line.append(pts[(k + 1) % n])
				k += 1
			line.append(_point_at(pts, cum, mini(k, n - 1), b))
			ci.draw_polyline(line, color, width)
		s += period


static func _point_at(pts: PackedVector2Array, cum: PackedFloat32Array, seg: int, s: float) -> Vector2:
	var n := pts.size()
	var seg_len: float = cum[seg + 1] - cum[seg]
	var f := 0.0 if seg_len <= 0.0 else clampf((s - cum[seg]) / seg_len, 0.0, 1.0)
	return pts[seg].lerp(pts[(seg + 1) % n], f)


static func _round_rect_points(rect: Rect2, radius: float) -> PackedVector2Array:
	var r := minf(radius, minf(rect.size.x, rect.size.y) * 0.5)
	var pts := PackedVector2Array()
	var corners := [
		[rect.position + Vector2(rect.size.x - r, r), -PI / 2.0],  # top-right
		[rect.end - Vector2(r, r), 0.0],  # bottom-right
		[rect.position + Vector2(r, rect.size.y - r), PI / 2.0],  # bottom-left
		[rect.position + Vector2(r, r), PI],  # top-left
	]
	const STEPS := 5
	for c in corners:
		var centre: Vector2 = c[0]
		var a0: float = c[1]
		for i in STEPS + 1:
			var a := a0 + (PI / 2.0) * float(i) / float(STEPS)
			pts.append(centre + Vector2(cos(a), sin(a)) * r)
	return pts
