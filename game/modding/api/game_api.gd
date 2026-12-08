class_name GameAPI
extends RefCounted
## api.game: the game itself: versions, edition, screens, settings, time.

## The game's version (application/config/version), e.g. "0.19.0".
func version() -> String: return Mods.game_version()
## The modding API version (semantic: same major = compatible).
func api_version() -> String: return Mods.API_VERSION
## "CLASSIC" or "EXTENDED".
func edition() -> String: return Edition.label()
func is_extended() -> bool: return Edition.extended()
## Touch controls in use (phones, tablets, --touch).
func is_touch() -> bool: return Game.is_touch()
func is_mobile() -> bool: return OS.has_feature("mobile")

## A read-only copy of the game settings (map, mode, bots_per_team, difficulty, sound, ...).
func settings() -> Dictionary: return Game.settings.duplicate(true)
func setting(key: String, default: Variant = null) -> Variant: return Game.settings.get(key, default)

## Opens a menu screen: "lobby", "shop", "options", "lan", or a mod's scene path (res://...tscn).
func goto(screen: String) -> void:
	if screen.begins_with("res://"):
		Engine.time_scale = 1.0
		Mods.get_tree().paused = false
		Mods.get_tree().change_scene_to_file(screen)
	else:
		Game.goto(screen)

## The name of the scene on screen ("lobby", "match", ...).
func current_screen() -> String:
	var sc := Mods.get_tree().current_scene
	return sc.scene_file_path.get_file().get_basename() if sc else ""

func time_scale() -> float: return Engine.time_scale
func set_time_scale(v: float) -> void: Engine.time_scale = clampf(v, 0.05, 4.0)
func scene_tree() -> SceneTree: return Mods.get_tree()
