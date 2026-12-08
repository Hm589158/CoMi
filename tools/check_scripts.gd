extends SceneTree
# Loads every game script after autoloads are up; reports any that fail to compile.
# Usage: godot --headless --path . --script tools/check_scripts.gd
func _init():
	await process_frame
	var bad := 0
	var files := []
	for root in ["res://game", "res://addons/modkit", "res://mods"]:
		if DirAccess.dir_exists_absolute(root): _collect(root, files)
	for f in files:
		var s = load(f)
		if s == null or not (s is GDScript) or not s.can_instantiate():
			print("BAD ", f); bad += 1
	print("CHECKED %d scripts, %d bad" % [files.size(), bad])
	quit(1 if bad > 0 else 0)
func _collect(dir: String, out: Array) -> void:
	for d in DirAccess.get_directories_at(dir): _collect(dir + "/" + d, out)
	for f in DirAccess.get_files_at(dir):
		if f.ends_with(".gd"): out.append(dir + "/" + f)
