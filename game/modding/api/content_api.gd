class_name ContentAPI
extends RefCounted
## api.content: read access to the game's content registries (weapons, avatars, skills, talents,
## professions, hero_skills, props, explosions, tasks, play_modes, maps, levels). To add or change
## content use ctx.register / ctx.patch / ctx.override / ctx.remove or a data file (mod.json "data").

func registries() -> Array: return Mods.manager.registries.keys()
func registry(reg_name: String) -> ModContentRegistry: return Mods.registry(reg_name)
## An entry (a copy) or {} if there is none.
func get_entry(reg_name: String, id: String) -> Dictionary:
	var r := Mods.registry(reg_name)
	var v = r.get_entry(id) if r else null
	return (v as Dictionary).duplicate(true) if v is Dictionary else {}
func ids(reg_name: String) -> Array:
	var r := Mods.registry(reg_name)
	return r.ids() if r else []
## Ids of one namespace: "comi" for the original content, or a mod id.
func ids_of(reg_name: String, ns: String) -> Array:
	var r := Mods.registry(reg_name)
	return r.ids_in(ns) if r else []
## Adds a loading-screen tip (removed when the mod shuts down).
func add_loading_tip(ctx: ModContext, text: String) -> void:
	DB.LOADING_TIPS.append(text)
	ctx.on_cleanup(func(): DB.LOADING_TIPS.erase(text))
