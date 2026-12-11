extends RefCounted
## {{name}}: a total conversion. The game's engine (fighters, weapons, maps, net code) stays; the
## mod replaces what the player sees and plays:
##   - its own main menu: the "screens" entry "lobby" is overridden (data/content.json), so every way
##     back to the menu leads to screens/menu.gd. The Mod Manager stays reachable (MODS button).
##   - its own mode ("{{name}} Siege", mode.gd), factions, bot brain (brains/raider.gd, given to every
##     bot through the service comi.bot_brain), a currency and a status effect
##   - game systems it does not want are switched off while it runs
## Turning the mod off in the Mod Manager gives the player the original game back.

var ctx: ModContext
var api: ModAPI

func _mod_init(c: ModContext) -> void:
	ctx = c
	api = c.api
	for sys in ["comi.daily_missions", "comi.killstreak_voice", "comi.bot_form", "comi.tasks"]:
		c.disable(sys, "{{name}}")
	c.replace_service("comi.bot_brain", "{{id}}:raider")
	# match rewards are paid in the conversion's own currency
	c.modify("match.rewards", func(r: Dictionary, a: Dictionary) -> Dictionary:
		if a.mode == "{{name}} Siege":
			api.economy.add("{{id}}:scrap", 10 + int(a.kills) * 2, "siege")
		return r)
