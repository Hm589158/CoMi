extends RefCounted
## Restore the caller's user state after tests that use the real match/shop systems.
var game
var profile
var settings: Dictionary
var stats: Dictionary
var last_result: Dictionary
var profile_values := {}
var files := {}
var time_scale: float
var mouse_mode: int
var perf: Node

func _init(tree: SceneTree) -> void:
	game = tree.root.get_node("Game")
	profile = tree.root.get_node("Profile")
	perf = tree.root.get_node_or_null("Perf")
	settings = game.settings.duplicate(true)
	stats = game.stats.duplicate(true)
	last_result = game.last_result.duplicate(true)
	for property in profile.get_property_list():
		if int(property.usage) & PROPERTY_USAGE_SCRIPT_VARIABLE:
			var value = profile.get(property.name)
			profile_values[property.name] = value.duplicate(true) if value is Array or value is Dictionary else value
	for path in ["user://player.cfg", "user://profile.cfg", "user://player.cfg.bak1", "user://player.cfg.bak2", "user://player.cfg.bak3"]:
		files[path] = {"exists": FileAccess.file_exists(path), "bytes": FileAccess.get_file_as_bytes(path) if FileAccess.file_exists(path) else PackedByteArray()}
	time_scale = Engine.time_scale
	mouse_mode = Input.mouse_mode

func reset_fixture() -> void:
	# Profile.reset reloads its file, so remove the fixture copy first.
	DirAccess.remove_absolute(ProjectSettings.globalize_path("user://player.cfg"))
	profile.reset()
	var defaults = game.get_script().new()
	game.settings = defaults.settings.duplicate(true)
	defaults.free()
	game.apply_audio()
	if perf:
		perf.set_mode(String(game.settings.get("graphics", "auto")), false)
		perf.set_fps(int(game.settings.get("fps", 60)), false)
		perf.set_show_fps(bool(game.settings.get("show_fps", false)), false)

func restore() -> void:
	for key in profile_values: profile.set(key, profile_values[key])
	game.settings = settings; game.stats = stats; game.last_result = last_result
	game.apply_audio()
	for path in files:
		if files[path].exists:
			var file := FileAccess.open(path, FileAccess.WRITE)
			file.store_buffer(files[path].bytes)
		else:
			DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
	Engine.time_scale = time_scale
	Input.mouse_mode = mouse_mode
	if perf:
		perf.set_mode(String(settings.get("graphics", "auto")), false)
		perf.set_fps(int(settings.get("fps", 60)), false)
		perf.set_show_fps(bool(settings.get("show_fps", false)), false)
