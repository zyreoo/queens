extends RefCounted
## Juice: interim motion helpers for the BALATRO-BRIEF rules (§2) until the
## shared Effects.juice_up / spring helpers land on the UI branch. Static, no
## autoload: const Juice = preload("res://scripts/ui/juice.gd").
##
##   var s := Juice.Spring.new(0.0)         # damped spring (stiffness 300, damping 22)
##   s.target = 1.0; s.step(delta); s.value
##   Juice.juice_up(node, 0.3, 0.1)         # brief §2.3 pop: decaying sine on scale + rotation
##   Juice.slab_press(button)               # face drops 3 px for ~80 ms, springs back
##   Juice.light_sweep(panel)               # a flat light bar crosses the panel every 4–6 s
##   Juice.sparkles(parent, colors)         # slow drifting pixel squares behind the UI
##   Juice.slide_in_from_below(ctrl, dist)  # brief §7: screens enter from below on a spring
## Scales and positions are driven relative to the node's value at call time.


## Semi-implicit Euler damped spring (brief §2.1). Slightly underdamped so it
## overshoots a little and settles.
class Spring:
	var value: float
	var target: float
	var velocity := 0.0
	var stiffness := 300.0
	var damping := 22.0

	func _init(start := 0.0, stiff := 300.0, damp := 22.0) -> void:
		value = start
		target = start
		stiffness = stiff
		damping = damp

	## Advances by dt in fixed 1/120 s substeps (brief §8). Returns the value.
	func step(dt: float) -> float:
		var remaining := minf(dt, 0.1)
		while remaining > 0.0:
			var h := minf(remaining, 1.0 / 120.0)
			var force := (target - value) * stiffness - velocity * damping
			velocity += force * h
			value += velocity * h
			remaining -= h
		return value

	func settled(eps := 0.001) -> bool:
		return absf(value - target) < eps and absf(velocity) < eps * 10.0

	func snap(v: float) -> void:
		value = v
		target = v
		velocity = 0.0


## Universal pop (brief §2.3): extraScale = amount*(1-k)^2*sin(k*PI*4),
## extraRot = rot*(1-k)^2*sin(k*PI*5). Small 0.05 for hover, 0.3 triggers, 0.5+ big.
static func juice_up(node: CanvasItem, amount := 0.3, rot_amount := 0.0, dur := 0.4) -> void:
	if not is_instance_valid(node):
		return
	if node is Control:
		(node as Control).pivot_offset = (node as Control).size / 2.0
	var base_scale: Vector2 = node.get_meta("_juice_base_scale", node.scale)
	var base_rot: float = node.get_meta("_juice_base_rot", node.rotation)
	node.set_meta("_juice_base_scale", base_scale)
	node.set_meta("_juice_base_rot", base_rot)
	if node.has_meta("_juice_tween"):
		var old: Variant = node.get_meta("_juice_tween")
		if old is Tween and (old as Tween).is_valid():
			(old as Tween).kill()
	var tw := node.create_tween()
	node.set_meta("_juice_tween", tw)
	var step := func(k: float) -> void:
		if not is_instance_valid(node):
			return
		var decay := pow(1.0 - k, 2.0)
		node.scale = base_scale * (1.0 + amount * decay * sin(k * PI * 4.0))
		node.rotation = base_rot + rot_amount * decay * sin(k * PI * 5.0)
	tw.tween_method(step, 0.0, 1.0, dur)
	tw.tween_callback(func() -> void:
		if is_instance_valid(node):
			node.scale = base_scale
			node.rotation = base_rot
			node.remove_meta("_juice_base_scale")
			node.remove_meta("_juice_base_rot"))


## Pressable slab (brief §1.4): the face drops onto its base for ~80 ms, then
## springs back with a small overshoot.
static func slab_press(button: Control, drop := 3.0) -> void:
	if not is_instance_valid(button):
		return
	var base_y: float = button.get_meta("_slab_base_y", button.position.y)
	button.set_meta("_slab_base_y", base_y)
	if button.has_meta("_slab_tween"):
		var old: Variant = button.get_meta("_slab_tween")
		if old is Tween and (old as Tween).is_valid():
			(old as Tween).kill()
	var tw := button.create_tween()
	button.set_meta("_slab_tween", tw)
	tw.tween_property(button, "position:y", base_y + drop, 0.03)
	tw.tween_interval(0.05)
	tw.tween_property(button, "position:y", base_y, 0.25).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	tw.tween_callback(func() -> void:
		if is_instance_valid(button):
			button.position.y = base_y
			button.remove_meta("_slab_base_y"))


## Hover reaction for scene-built buttons (brief §1.4): scale 1.04 + wiggle.
static func wire_button(b: Button) -> void:
	b.mouse_entered.connect(func() -> void:
		if not b.disabled:
			juice_up(b, 0.05, 0.03, 0.35))
	b.button_down.connect(func() -> void:
		if not b.disabled:
			slab_press(b))


## A flat light bar sweeping across `panel` every 4–6 s (vividness mandate:
## nothing static for 3 s). Added as a clipped overlay child; the panel's own
## layout gives the overlay the content rect.
static func light_sweep(panel: Control, color := Color(1.0, 1.0, 1.0, 0.10), first_delay := -1.0) -> void:
	var overlay := Control.new()
	overlay.name = "LightSweep"
	overlay.mouse_filter = Control.MOUSE_FILTER_IGNORE
	overlay.clip_contents = true
	var bar := ColorRect.new()
	bar.color = color
	bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	bar.size = Vector2(70, 4000)
	bar.rotation = deg_to_rad(18.0)
	bar.position = Vector2(-4000, -1000)
	overlay.add_child(bar)
	panel.add_child(overlay)
	panel.move_child(overlay, 0)
	var run := func() -> void:
		var tw := overlay.create_tween().set_loops()
		tw.tween_interval(randf_range(4.0, 6.0) if first_delay < 0.0 else first_delay)
		tw.tween_method(func(k: float) -> void:
			var w := overlay.size.x
			bar.position = Vector2(lerpf(-400.0, w + 100.0, k), -1000.0),
			0.0, 1.0, 0.8).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
		tw.tween_callback(func() -> void: bar.position.x = -4000.0)
		tw.tween_interval(randf_range(3.5, 5.5))
	if panel.is_inside_tree():
		run.call()
	else:
		panel.ready.connect(run, CONNECT_ONE_SHOT)


## Slow drifting pixel squares behind the UI (30–60 on screen).
static func sparkles(parent: Control, colors: Array, amount := 44) -> CPUParticles2D:
	var p := CPUParticles2D.new()
	p.name = "Sparkles"
	p.amount = amount
	p.lifetime = 7.0
	p.preprocess = 7.0
	p.emission_shape = CPUParticles2D.EMISSION_SHAPE_RECTANGLE
	p.direction = Vector2(0, -1)
	p.spread = 25.0
	p.gravity = Vector2.ZERO
	p.initial_velocity_min = 10.0
	p.initial_velocity_max = 28.0
	p.scale_amount_min = 3.0
	p.scale_amount_max = 6.0
	var g := Gradient.new()
	g.set_color(0, Color(colors[0], 0.0))
	g.set_color(1, Color(colors[colors.size() - 1], 0.0))
	g.add_point(0.25, Color(colors[0], 0.55))
	g.add_point(0.7, Color(colors[mini(1, colors.size() - 1)], 0.45))
	p.color_ramp = g
	var tex := ImageTexture.create_from_image(Image.create(1, 1, false, Image.FORMAT_RGBA8))
	var img := Image.create(1, 1, false, Image.FORMAT_RGBA8)
	img.set_pixel(0, 0, Color.WHITE)
	tex.set_image(img)
	p.texture = tex
	parent.add_child(p)
	var fit := func() -> void:
		p.position = parent.size / 2.0
		p.emission_rect_extents = parent.size / 2.0
	parent.resized.connect(fit)
	fit.call()
	p.emitting = true
	return p


## Brief §7: screens slide in from below on a spring, never hard cuts. Call
## after the first layout (await process_frame) so offsets are sane.
static func slide_in_from_below(ctrl: Control, distance := 520.0) -> void:
	var base := ctrl.position
	var s := Spring.new(distance, 220.0, 20.0)
	s.target = 0.0
	ctrl.position = base + Vector2(0, distance)
	ctrl.modulate.a = 0.0
	var tw := ctrl.create_tween()
	tw.set_parallel(true)
	tw.tween_property(ctrl, "modulate:a", 1.0, 0.2)
	var last_t := 0.0
	tw.tween_method(func(t: float) -> void:
		if not is_instance_valid(ctrl):
			return
		s.step(t - last_t)
		last_t = t
		ctrl.position = base + Vector2(0, s.value), 0.0, 0.9, 0.9)
	tw.chain().tween_callback(func() -> void:
		if is_instance_valid(ctrl):
			ctrl.position = base)
