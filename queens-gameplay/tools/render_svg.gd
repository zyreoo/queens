extends SceneTree
## Rasterises an SVG with Godot's own renderer (keeps transparency, no extra tools).
##   godot --headless -s tools/render_svg.gd -- in.svg out.png 1024


func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	if args.size() < 3:
		printerr("usage: render_svg.gd -- in.svg out.png size")
		quit(2)
		return
	var side := int(args[2])
	var svg := FileAccess.get_file_as_string(args[0])
	var probe := Image.new()
	if svg.is_empty() or probe.load_svg_from_string(svg, 1.0) != OK:
		printerr("cannot read %s" % args[0])
		quit(1)
		return
	var img := Image.new()
	img.load_svg_from_string(svg, float(side) / float(maxi(probe.get_width(), probe.get_height())))
	if img.get_size() != Vector2i(side, side):
		img.resize(side, side, Image.INTERPOLATE_LANCZOS)
	quit(0 if img.save_png(args[1]) == OK else 1)
