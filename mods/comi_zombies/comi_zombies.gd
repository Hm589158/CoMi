extends RefCounted
## The Zombies survival mode, shipped as a mod (comi_zombies). Built into the Extended edition
## (res://mods/comi_zombies/); for Classic the same files are exported as a pack the player imports.
## It adds the mode through the "modes" registry, and keeps its progress (best round, THE OVERLORD
## slain) in its own save store, versioned, besides the two keys the game's profile already had.
##
## Its scripts load each other by path (preload / load), never by class_name: a pack cannot add to
## the game's class list.

var ctx: ModContext

func _mod_init(c: ModContext) -> void:
	ctx = c
	c.register("modes", "zombies", {
		"name": "Zombies",
		"controller": c.path("zombie_mode.gd"),
		"bot_brain": c.path("zombie_bot.gd"),
		"layout": c.path("maps/%s.json"),
		"nav": c.path("maps/%s_nav.res"),
		"lan": true,
		"edition": "extended",
	})
	# _mod_init runs before the game's profile is loaded: sync once everything is up
	c.on("game.ready", func(_p): _restore_progress())
	c.on("profile.changed", func(_p): _save_progress())

## Progress lives in the profile (Profile.zombie_best / zombie_overlord, read by the lobby, the end
## screen and LAN rooms) and in this mod's store. On start the better of the two wins, so progress
## survives a reset or reinstall of the game's profile; nothing is ever deleted.
func _restore_progress() -> void:
	var st := ctx.save.load_slot("progress", {})
	var best := maxi(int(st.get("best", 0)), int(Profile.zombie_best))
	var slain := bool(st.get("overlord", false)) or bool(Profile.zombie_overlord)
	if best != int(Profile.zombie_best) or slain != bool(Profile.zombie_overlord):
		Profile.zombie_best = best
		Profile.zombie_overlord = slain
		Profile.save_data()
		ctx.logger.info("progress restored from the mod's save: best round %d%s" % [best, ", OVERLORD slain" if slain else ""])
	if st.is_empty() and (best > 0 or slain): ctx.logger.info("progress moved into the mod's save (round %d)" % best)
	_save_progress()

## The store only ever grows (best round, slain): a profile reset (tests use one) never lowers it.
func _save_progress() -> void:
	var old := ctx.save.load_slot("progress", {})
	var st := {"best": maxi(int(old.get("best", 0)), int(Profile.zombie_best)),
		"overlord": bool(old.get("overlord", false)) or bool(Profile.zombie_overlord)}
	if st != old: ctx.save.save_slot(st, "progress")
