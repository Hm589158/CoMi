extends SceneTree
## Exercise restoration from a non-default caller, with existing and missing save files.
var failures := 0
func check(ok: bool, message: String) -> void:
	print(("PASS " if ok else "FAIL ") + message)
	if not ok: failures += 1
func _init() -> void:
	await process_frame
	var snapshot_script := load("res://tools/test_state.gd")
	var original = snapshot_script.new(self)
	var game = root.get_node("Game"); var profile = root.get_node("Profile")
	profile.gold = 9876; profile.skill_equip = ["4","6"]
	game.settings.map = "Map013_Net"; game.settings.sound = false
	game.stats.wins = 12; game.last_result = {"score":[2,5]}
	var profile_file := ConfigFile.new(); profile_file.set_value("p","gold",9876)
	profile_file.save("user://player.cfg")
	var settings_file := ConfigFile.new(); settings_file.set_value("settings","map","Map013_Net")
	settings_file.save("user://profile.cfg")
	var profile_bytes := FileAccess.get_file_as_bytes("user://player.cfg")
	var settings_bytes := FileAccess.get_file_as_bytes("user://profile.cfg")
	Engine.time_scale = 0.5
	var state = snapshot_script.new(self)
	state.reset_fixture()
	check(game.settings.map == "Map010_Net" and profile.gold != 9876, "fixture uses defaults instead of the caller's inventory and map")
	profile.gold = 1; profile.skill_equip[0] = "3"; game.stats.wins = 99
	game.last_result = {"score":[0,0]}; Engine.time_scale = 1.0
	state.restore()
	check(profile.gold == 9876 and profile.skill_equip == ["4","6"] and game.settings.map == "Map013_Net" and not game.settings.sound, "non-default inventory and settings return in memory")
	check(game.stats.wins == 12 and game.last_result.score == [2,5] and Engine.time_scale == 0.5, "statistics, result and caller clock return")
	check(FileAccess.get_file_as_bytes("user://player.cfg") == profile_bytes and FileAccess.get_file_as_bytes("user://profile.cfg") == settings_bytes, "both existing save files return byte-for-byte")
	DirAccess.remove_absolute(ProjectSettings.globalize_path("user://player.cfg"))
	DirAccess.remove_absolute(ProjectSettings.globalize_path("user://profile.cfg"))
	state = snapshot_script.new(self)
	state.reset_fixture(); state.restore()
	check(not FileAccess.file_exists("user://player.cfg") and not FileAccess.file_exists("user://profile.cfg"), "missing caller files stay absent after the fixture writes saves")
	original.restore()
	print("TEST STATE: %s (%d failures)" % ["PASS" if failures == 0 else "FAIL",failures])
	quit(1 if failures else 0)
