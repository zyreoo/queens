extends RefCounted
## Factories for one-shot CPUParticles2D (gl_compatibility friendly, no textures:
## particles are solid pixel squares). Effects.burst / Effects.confetti use them;
## use directly if you want to parent particles yourself:
##   const Particles = preload("res://scripts/ui/particles.gd")
##   var p := Particles.burst(Color("#D9A441"), 16); add_child(p); p.emitting = true

## Pixel Classic confetti: gold, red, cream, court blue, felt green, light gold.
const CONFETTI_COLORS := [
	Color("#D9A441"), Color("#E0483A"), Color("#F3EAD3"), Color("#3F68C4"), Color("#3E9A5E"), Color("#F2C96B"),
]


static func _fade_ramp(color: Color) -> Gradient:
	var g := Gradient.new()
	g.set_color(0, color)
	g.set_color(1, Color(color, 0.0))
	g.add_point(0.7, color)
	return g


static func _shrink_curve() -> Curve:
	var c := Curve.new()
	c.add_point(Vector2(0.0, 1.0))
	c.add_point(Vector2(0.75, 0.8))
	c.add_point(Vector2(1.0, 0.0))
	return c


static func _base(amount: int, lifetime: float) -> CPUParticles2D:
	var p := CPUParticles2D.new()
	p.amount = maxi(1, amount)
	p.lifetime = lifetime
	p.one_shot = true
	p.explosiveness = 0.95
	p.emitting = false
	p.local_coords = false
	p.z_index = 100
	return p


## Radial pop of square sparks in `color` (card play, score, click).
static func burst(color: Color, amount := 16) -> CPUParticles2D:
	var p := _base(amount, 0.55)
	p.direction = Vector2.UP
	p.spread = 180.0
	p.initial_velocity_min = 220.0
	p.initial_velocity_max = 460.0
	p.damping_min = 300.0
	p.damping_max = 500.0
	p.gravity = Vector2(0, 500)
	p.scale_amount_min = 6.0
	p.scale_amount_max = 11.0
	p.scale_amount_curve = _shrink_curve()
	p.color_ramp = _fade_ramp(color)
	p.angle_min = 0.0
	p.angle_max = 45.0
	return p


## Multicolour confetti fountain (winner).
static func confetti(amount := 60) -> CPUParticles2D:
	var p := _base(amount, 1.8)
	p.explosiveness = 0.9
	p.direction = Vector2.UP
	p.spread = 55.0
	p.initial_velocity_min = 450.0
	p.initial_velocity_max = 850.0
	p.damping_min = 150.0
	p.damping_max = 260.0
	p.gravity = Vector2(0, 700)
	p.angular_velocity_min = -540.0
	p.angular_velocity_max = 540.0
	p.angle_min = 0.0
	p.angle_max = 360.0
	p.scale_amount_min = 7.0
	p.scale_amount_max = 12.0
	var initial := Gradient.new()
	initial.interpolation_mode = Gradient.GRADIENT_INTERPOLATE_CONSTANT
	initial.set_color(0, CONFETTI_COLORS[0])
	initial.set_offset(1, 1.0)
	initial.set_color(1, CONFETTI_COLORS[CONFETTI_COLORS.size() - 1])
	for i in range(1, CONFETTI_COLORS.size()):
		initial.add_point(float(i) / CONFETTI_COLORS.size(), CONFETTI_COLORS[i])
	p.color_initial_ramp = initial
	var fade := Gradient.new()
	fade.set_color(0, Color.WHITE)
	fade.add_point(0.8, Color.WHITE)
	fade.set_color(fade.get_point_count() - 1, Color(1, 1, 1, 0))
	p.color_ramp = fade
	return p
