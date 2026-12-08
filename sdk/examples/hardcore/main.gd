extends RefCounted
## Hardcore Rules: a system mod. It changes rules every mode uses through hook points, so it is
## "network": "content" (everyone in a LAN room must run it) and declares "replaces":
## ["damage_rules"], so two mods that both rewrite the damage rules never load together.

var ctx: ModContext

func _mod_init(c: ModContext) -> void:
	ctx = c
	# every fighter takes more damage (hook points: sdk docs/api/hooks.md)
	c.modify("combat.damage_taken", func(v, _a: Dictionary) -> float:
		return float(v) * float(c.setting("damage_taken")))
	# shields off when the setting says so (asked when a fighter spawns or re-equips)
	c.modify("actor.max_shield", func(v, _a: Dictionary) -> float:
		return 0.0 if bool(c.setting("no_shields")) else float(v))
	# wins pay more gold
	c.modify("match.rewards", func(r: Dictionary, a: Dictionary) -> Dictionary:
		if a.get("won", false): r.gold = int(r.gold * (1.0 + float(c.setting("gold_bonus"))))
		return r)

func _mod_setting_changed(key: String, value: Variant) -> void:
	ctx.logger.info("%s = %s (applies to fighters that spawn from now on)" % [key, value])
