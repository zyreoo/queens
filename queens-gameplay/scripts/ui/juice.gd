extends RefCounted
## Juice: small UI motion helpers the shared Effects autoload does not cover
## (brief §1.4 slab press, vividness mandate light sweeps / sparkles).
## Static, no autoload: const Juice = preload("res://scripts/ui/juice.gd").
## Springs and the universal pop come from Effects (Effects.Spring,
## Effects.juice_up, Effects.spring_follow).
##
##   Juice.slab_press(button)               # face drops 3 px for ~80 ms, springs back
##   Juice.wire_button(button)              # hover wiggle (Effects.juice_up 0.05) + slab press
##   Juice.light_sweep(panel)               # a flat light bar crosses the panel every 4–6 s
##   Juice.sparkles(parent, colors)         # slow drifting pixel squares behind the UI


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
			Effects.juice_up(b, 0.05, 0.03, 0.35))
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
