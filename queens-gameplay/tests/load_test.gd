extends SceneTree
## Loads every script and scene of the project, so a parse error shows in
## seconds. Godot itself exits 0 when a screen does not compile.
##   Godot --headless --path queens-gameplay -s res://tests/load_test.gd


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var bad: Array = []
	var count := 0
	var dirs := ["res://scripts", "res://scenes", "res://tests"]
	while not dirs.is_empty():
		var dir: String = dirs.pop_back()
		for sub in DirAccess.get_directories_at(dir):
			dirs.append(dir.path_join(sub))
		for file in DirAccess.get_files_at(dir):
			if not file.get_extension() in ["gd", "tscn"]:
				continue
			count += 1
			var res := load(dir.path_join(file))
			if res == null or (res is GDScript and not (res as GDScript).can_instantiate()):
				bad.append(dir.path_join(file))
	for path in bad:
		printerr("[load] FAIL: %s" % path)
	print("[load] %d checks, %d failed" % [count, bad.size()])
	quit(1 if not bad.is_empty() else 0)
