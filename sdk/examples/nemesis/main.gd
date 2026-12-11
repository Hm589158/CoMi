extends RefCounted
## Nemesis. Built only with the platform's extension points:
##   the player's profile data (api.save.profile_data) keeps the nemesis between matches;
##   its own registry "nemesis.traits" ({name, stats: {stat: mul}, status, last_stand, on_hit})
##   that other mods extend; its own hook point "nemesis.promote" (modify the record when it rises)
##   and events nemesis.appeared / nemesis.defeated; hooks actor.death (the "last stand" trait);
##   a currency, a counter + achievement; a HUD line; and, when Shadow Army is there (an optional
##   service), the player's shadows go for the nemesis.

const ID := "nemesis"
const TITLES := ["the Relentless", "the Butcher", "the Hound", "the Unbroken", "the Viper", "the Warden"]
var ctx: ModContext
var api: ModAPI
var boss: Actor
var _hud: Label

func _mod_init(c: ModContext) -> void:
	ctx = c
	api = c.api
	c.create_registry("traits", {"required": ["name"]})
	c.register("nemesis.traits", "iron", {"name": "Iron Hide", "stats": {"damage_in": 0.7}})
	c.register("nemesis.traits", "swift", {"name": "Swift", "stats": {"speed": 1.3}})
	c.register("nemesis.traits", "deadly", {"name": "Deadly", "stats": {"damage_out": 1.35}})
	c.register("nemesis.traits", "last_stand", {"name": "Last Stand", "last_stand": true})
	c.register("nemesis.traits", "burning", {"name": "Burning Rounds", "on_hit": "burn"})
	c.declare_hook("promote", false, "A nemesis rises or ranks up", {"killer": "Actor"}, "Dictionary, the nemesis record {name, rank, traits, avatar, weapon, wins}")
	c.declare_event("appeared", "The nemesis entered the match", {"actor": "Actor", "record": "Dictionary"})
	c.declare_event("defeated", "The player took the nemesis down", {"record": "Dictionary", "trophies": "int"})
	c.on("match.started", _on_match)
	c.on("actor.died", _on_died)
	c.on("actor.damaged", _on_damaged)
	c.before("actor.death", func(a: Dictionary) -> void:
		if a.actor == boss and _has_trait("last_stand") and not boss.has_meta("stood"):
			boss.set_meta("stood", true)
			a.hp = boss.max_hp * 0.4
			a.cancel = true
			api.ui.notify("%s REFUSES TO FALL" % boss.display_name))

## Shadow Army's service when it is installed and on, else null. Looked up each time, never kept:
## its provider can be turned off while this mod runs.
func shadow_legion():
	return ctx.service("shadow_army.legion", "^1")

## The saved record ({} when there is no nemesis).
func record() -> Dictionary:
	return api.save.profile_data(ctx).get("nemesis", {})

func _save_record(r: Dictionary) -> void:
	var d := api.save.profile_data(ctx)
	d["nemesis"] = r
	api.save.set_profile_data(ctx, d)

func _has_trait(t: String) -> bool:
	return ("nemesis:" + t) in record().get("traits", [])

func _on_match(_p: Dictionary) -> void:
	boss = null
	if is_instance_valid(_hud): _hud.queue_free()
	if record().is_empty() or api.net.active(): return
	ctx.timer(float(ctx.setting("delay")), _appear)

func _appear() -> void:
	var me := api.player.actor()
	var r := record()
	if me == null or r.is_empty() or not api.world.in_match() or api.world.is_over(): return
	var pts := api.world.spawn_points(1 - me.team)
	boss = api.entity.spawn_bot({"team": 1 - me.team, "name": str(r.name), "avatar": str(r.get("avatar", "epuip_002")),
		"weapon": str(r.get("weapon", "weapon_001")), "level": mini(6, int(r.rank) + 1), "respawn": false, "roster": true,
		"statuses": ["nemesis:marked"], "position": pts[0].global_position if not pts.is_empty() else null}, ctx)
	if boss == null: return
	boss.set_meta("nemesis_boss", true)
	for t in r.get("traits", []):
		var tr: Dictionary = ctx.registry("nemesis.traits").get_entry(str(t), {})
		var st: Dictionary = tr.get("stats", {})
		for s in st: api.stats.add_modifier(boss, s, "nemesis:" + str(t), float(st[s]))
		if tr.has("status"): api.status.apply(boss, str(tr.status))
	api.ai.attack(boss, me)
	var legion = shadow_legion()
	if legion: legion.attack_all(boss)
	_hud = api.ui.add_hud(ctx, Label.new())
	if _hud:
		_hud.text = "NEMESIS: %s  (rank %d)" % [r.name, int(r.rank)]
		_hud.position = Vector2(24, 140)
		_hud.add_theme_color_override("font_color", Color(1, 0.3, 0.3))
		_hud.add_theme_font_size_override("font_size", 24)
	api.ui.notify("%s HAS COME FOR YOU" % str(r.name).to_upper())
	ctx.emit("nemesis.appeared", {"actor": boss, "record": r})

func _on_died(p: Dictionary) -> void:
	var me := api.player.actor()
	if me == null: return
	if p.actor == me and p.killer != null and p.killer != me and is_instance_valid(p.killer) and not p.killer.is_player:
		_promote(p.killer)
	elif p.actor == boss and p.killer == me:
		var r := record()
		var trophies := 5 * int(r.get("rank", 1))
		_save_record({})
		api.economy.add("nemesis:trophies", trophies, "nemesis")
		api.progression.count("nemesis:defeated")
		api.ui.notify("NEMESIS DEFEATED: +%d TROPHIES" % trophies)
		if is_instance_valid(_hud): _hud.queue_free()
		ctx.emit("nemesis.defeated", {"record": r, "trophies": trophies})
		boss = null

func _promote(killer: Actor) -> void:
	var r := record()
	var all: Array = ctx.registry("nemesis.traits").ids()
	if r.is_empty() or killer != boss:
		if not r.is_empty() and killer != boss: return   # one nemesis at a time: others do not take its place
		r = {"name": "%s %s" % [killer.display_name, TITLES[randi() % TITLES.size()]], "rank": 1, "traits": [],
			"avatar": killer.avatar_id, "weapon": killer.weapon_id, "wins": 0}
	else:
		r.rank = int(r.rank) + 1
	r.wins = int(r.get("wins", 0)) + 1
	var free := all.filter(func(t): return not t in r.traits)
	if not free.is_empty(): r.traits.append(free[randi() % free.size()])
	r = ctx.hooks.modify("nemesis.promote", r, {"killer": killer})
	_save_record(r)
	api.ui.notify("%s REMEMBERS YOU (rank %d)" % [str(r.name).to_upper(), int(r.rank)])

func _on_damaged(p: Dictionary) -> void:
	if boss == null or p.attacker != boss or not is_instance_valid(p.actor): return
	for t in record().get("traits", []):
		var hit := str(ctx.registry("nemesis.traits").get_entry(str(t), {}).get("on_hit", ""))
		if hit != "": api.status.apply(p.actor, hit, boss)
