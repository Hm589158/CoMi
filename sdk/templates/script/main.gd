extends RefCounted
## {{name}}: the entry script (mod.json "entry"). The game makes one of these when the mod loads.
##
## Script mods run code: the player must trust them in the Mod Manager first, and they are not
## sandboxed. Load your other scripts with preload("res://...") or ctx.path("x.gd"), never through
## class_name (a mod cannot add global classes).
## Reference: docs/api/api.md, hooks.md, events.md, registries.md.

var ctx: ModContext
var api: ModAPI

## Register content, hooks and listeners. The player's profile is not loaded yet: wait for the
## "game.ready" event for anything that reads it.
func _mod_init(c: ModContext) -> void:
	ctx = c
	api = c.api
	# A modifier: the player's fighter runs faster. actor.speed is asked every physics frame, keep it cheap.
	c.modify("actor.speed", func(v: float, a: Dictionary) -> float:
		return v * (1.0 + float(c.setting("speed_bonus"))) if a.actor.is_player else v)
	# A listener: a message when the player takes someone down.
	c.on("actor.died", func(p: Dictionary) -> void:
		if bool(c.setting("announce")) and p.killer != null and p.killer == api.player.actor():
			api.ui.notify("DOWN: " + p.actor.display_name))
	c.on("game.ready", func(_p): c.logger.info("ready, player level %d" % api.player.level()))

## Every mod is loaded and the first screen is up.
func _mod_ready() -> void:
	pass

## The player changed a setting in the Mod Manager (ctx.setting(key) already has the new value).
func _mod_setting_changed(key: String, value: Variant) -> void:
	ctx.logger.info("%s = %s" % [key, value])

## The game is closing or the mod is being turned off: save what you need (ctx.save).
## Hooks, listeners, registered content and nodes added with ctx.add_node are removed for you.
func _mod_shutdown() -> void:
	pass
