class_name SaveAPI
extends RefCounted
## api.save: the game's save, as seen by mods. A mod's own data goes in its store, `ctx.save`
## (user://mod_data/<mod_id>/, versioned and backed up); this API reads the game's profile and
## asks the game to save now.

## A read-only copy of the player's profile (the keys of user://player.cfg).
func profile() -> Dictionary:
	var out := {}
	for k in ["gold", "crystal", "obsidian", "level", "exp", "weapons", "avatars", "equip", "avatar", "kills",
			"deaths", "wins", "matches", "player_name", "skills", "talents", "professions", "props"]:
		var v = Profile.get(k)
		out[k] = v.duplicate(true) if v is Dictionary or v is Array else v
	return out

## Writes the game's save now (it also saves on its own after every change).
func save_now() -> void:
	Profile.save_data()
	Game.save_profile()
