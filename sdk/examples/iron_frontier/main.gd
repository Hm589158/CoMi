extends RefCounted
## Iron Frontier: a total conversion with the platform only.
##   menus     the "lobby" screen is overridden (screens/menu.gd) + an armory screen of its own
##   rules     the Siege mode (mode.gd), factions wardens / raiders, a raider brain given to every bot
##             through the service comi.bot_brain
##   meta game scrap (currency), armory upgrades kept in the profile (api.save.profile_data), a rank
##             track, achievements
##   systems   daily missions, tasks, streak voices and the bots' form tracking are off while it runs
##   optional  with Wave Kit installed, the raiders come in waves from its service

const ID := "iron_frontier"
const UPGRADES := {
	"plating": {"name": "PLATING", "desc": "+10% health per level", "cost": [30, 60, 120]},
	"servos": {"name": "SERVOS", "desc": "+5% speed per level", "cost": [30, 60, 120]},
}
var ctx: ModContext
var api: ModAPI

func _mod_init(c: ModContext) -> void:
	ctx = c
	api = c.api
	for sys in ["comi.daily_missions", "comi.tasks", "comi.killstreak_voice", "comi.bot_form"]:
		c.disable(sys, "Iron Frontier")
	c.replace_service("comi.bot_brain", ID + ":raider")
	c.provide(ID + ".armory", self, "1.0.0", "Iron Frontier's upgrades (level, buy)")
	c.modify("actor.max_hp", func(v: float, a: Dictionary) -> float:
		return v * (1.0 + 0.1 * level("plating")), 0, {"is_player": true})
	c.on("actor.spawned", func(p: Dictionary) -> void:
		if p.is_player and level("servos") > 0:
			api.stats.add_modifier(p.actor, "speed", ID + ":servos", 1.0 + 0.05 * level("servos")))

## Wave Kit's service when it is installed and on, else null (looked up each time, never kept).
func waves():
	return ctx.service("wave_kit.waves", "^1")

## Armory (also the service iron_frontier.armory).
func upgrades() -> Dictionary:
	return UPGRADES

func level(up: String) -> int:
	return int(api.save.profile_data(ctx).get("upgrades", {}).get(up, 0))

func next_cost(up: String) -> int:
	var costs: Array = UPGRADES[up].cost
	var lv := level(up)
	return int(costs[lv]) if lv < costs.size() else 0

func buy(up: String) -> bool:
	var cost := next_cost(up)
	if cost <= 0 or not api.economy.spend(ID + ":scrap", cost, "armory"): return false
	var d := api.save.profile_data(ctx)
	var ups: Dictionary = d.get("upgrades", {})
	ups[up] = level(up) + 1
	d["upgrades"] = ups
	api.save.set_profile_data(ctx, d)
	return true
