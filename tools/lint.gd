extends SceneTree
func _init():
	await process_frame
	var bad := 0
	for f in _walk("res://game"):
		if f.ends_with(".gd"):
			var s = load(f)
			if s == null or not s.can_instantiate(): bad += 1; print("FAIL ", f)
	print("LINT bad=", bad)
	quit()
func _walk(d: String) -> Array:
	var out := []
	for f in ResourceLoader.list_directory(d):
		if f.ends_with("/"): out.append_array(_walk(d + "/" + f.trim_suffix("/")))
		else: out.append(d + "/" + f)
	return out
