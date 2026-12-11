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

## The profile's data of `ctx`'s mod: a Dictionary saved inside the player's profile (it moves with
## it: cloud copies, backups). Keep it small and plain; write it back with set_profile_data. For
## larger data, ctx.save.
func profile_data(ctx: ModContext) -> Dictionary:
	return (Profile.mod_data.get(ctx.id, {}) as Dictionary).duplicate(true)
func set_profile_data(ctx: ModContext, data: Dictionary, save := true) -> void:
	if not NetMessages.plain(data):
		ctx.logger.warn("profile data must be plain (no objects)")
		return
	Profile.mod_data[ctx.id] = data.duplicate(true)
	if save: Profile.save_data()
