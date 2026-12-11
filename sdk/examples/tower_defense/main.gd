extends RefCounted
## Tower Defense: everything is in data (data/content.json) and in the mode's controller (mode.gd).
## The units are Wave Kit unit types: Wave Kit must load first, which "services" in mod.json makes
## the resolver ensure (and it refuses to load this mod without it).

func _mod_init(c: ModContext) -> void:
	c.logger.info("Tower Defense ready (waves by %s)" % c.api.systems.provider("wave_kit.waves"))
