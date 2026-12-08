class_name AudioAPI
extends RefCounted
## api.audio: the game's sound families (Assets/AudioClip, e.g. "Weap_smg_fire" picks one of
## Weap_smg_fire_01..03) and a mod's own sound files. Buses: "Music", "SFX".

## A 2D sound (menus, HUD).
func play(family: String, volume_db := 0.0) -> void:
	Sfx.play2d(Mods, family, volume_db)

## A 3D sound in the match at `pos`.
func play_at(family: String, pos: Vector3, volume_db := 0.0, max_dist := 60.0) -> void:
	var m := Mods.api.world.current_match()
	if m: Sfx.play3d(m, family, pos, volume_db, max_dist)

## A mod's own sound file (res://mods/<id>/... or a path from ctx.path()).
func play_file(path: String, volume_db := 0.0, bus := "SFX") -> AudioStreamPlayer:
	var st := load(path) as AudioStream
	if st == null: return null
	var p := AudioStreamPlayer.new()
	p.stream = st; p.volume_db = volume_db; p.bus = bus
	Mods.add_child(p)
	p.finished.connect(p.queue_free)
	p.play()
	return p

## Plays a music family (or a mod's file path) in place of the current music.
func music(family_or_path: String) -> void:
	if family_or_path.begins_with("res://") or family_or_path.begins_with("user://"):
		Game.stop_music()
		play_file(family_or_path, -8.0, "Music")
	else:
		Game.play_music(family_or_path)

func stop_music() -> void: Game.stop_music()
func sound_on() -> bool: return bool(Game.settings.get("sound", true))
func music_on() -> bool: return bool(Game.settings.get("music", true))
