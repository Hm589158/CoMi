extends Node
## The Tower Defense mode (a rules mode: "bots": false, "time_limit": 0, "kill_limit": 0 in its entry).
## The core stands at the player's spawn; Wave Kit sends five waves of creeps from the other side;
## a creep that reaches the core hurts it and is gone. Creeps the player or a tower takes down drop
## gold; BUILD (an ability) spends it on a tower in front of the player.

const ID := "tower_defense"
const TOWER_COST := 50
const CORE_REACH := 3.0
const WAVES := [{"unit": "tower_defense:creep", "count": 3}, {"unit": "tower_defense:creep", "count": 5},
	{"unit": "tower_defense:tank", "count": 2}, {"unit": "tower_defense:creep", "count": 7}, {"unit": "tower_defense:tank", "count": 4}]

var m: Node
var ctx: ModContext
var api: ModAPI
var core: Node3D
var run: Node
var towers: Array = []
var wave := 0
var _handles: Array[int] = []
var _hud: Label
var _t := 0.0

func setup(match_node: Node) -> bool:
	m = match_node
	ctx = m.get_tree().root.get_node("Mods").manager.context_of(ID)
	api = ctx.api
	var me := api.player.actor()
	api.economy.set_balance(ID + ":gold", int(ctx.setting("start_gold")), "match")
	api.abilities.grant(me, ID + ":build")
	var home := api.world.spawn_points(me.team)
	var at: Vector3 = home[0].global_position if not home.is_empty() else me.global_position
	core = api.world.spawn_entity(ID + ":core", api.world.nav_point(at), 0.0, ctx, {"hp": int(ctx.setting("core_hp"))})
	var waves = ctx.service("wave_kit.waves", "^1")
	run = waves.run(ctx, {"team": 1 - me.team, "faction": ID + ":creeps", "waves": WAVES, "first_delay": 4.0, "interval": 6.0, "spawn_gap": 0.7})
	_handles.append(ctx.on("wave_kit.wave_started", func(p): if p.run == run: _on_wave(p.wave)))
	_handles.append(ctx.on("wave_kit.all_cleared", func(p): if p.run == run: api.world.end_match(true)))
	_handles.append(ctx.on("actor.died", _on_died))
	_hud = api.ui.add_hud(ctx, Label.new())
	if _hud:
		_hud.position = Vector2(24, 120)
		_hud.add_theme_font_size_override("font_size", 26)
		_hud.add_theme_color_override("font_outline_color", Color.BLACK)
		_hud.add_theme_constant_override("outline_size", 6)
	return true

func _on_wave(n: int) -> void:
	wave = n
	api.ui.notify("WAVE %d / %d" % [n, WAVES.size()])

func _on_died(p: Dictionary) -> void:
	var v = p.actor
	if not is_instance_valid(v) or api.factions.of(v) != ID + ":creeps": return
	if p.killer != null and is_instance_valid(p.killer) and p.killer.is_player:
		api.economy.add(ID + ":gold", 25 if v.get_meta("wave_unit", "") == ID + ":tank" else 10, "creep")

## Builds a tower `dist` metres in front of `who`, if the gold is there. (The BUILD ability calls it.)
func build_tower(who: Actor, dist := 3.0) -> Node3D:
	if not api.economy.spend(ID + ":gold", TOWER_COST, "tower"): 
		api.ui.notify("NEED %d GOLD" % TOWER_COST)
		return null
	var fwd := -who.global_basis.z
	fwd.y = 0.0
	var at := api.world.nav_point(who.global_position + fwd.normalized() * dist)
	var t := api.world.spawn_entity(ID + ":tower", at, who.rotation.y, ctx, {"owner": who})
	towers.append(t)
	return t

func _process(delta: float) -> void:
	if m == null or api.world.is_over() or not is_instance_valid(core): return
	_t -= delta
	if _t > 0.0: return
	_t = 0.25
	for a in api.entity.in_radius(core.global_position, CORE_REACH):
		if api.factions.of(a) == ID + ":creeps":
			core.hurt(10 if a.get_meta("wave_unit", "") != ID + ":tank" else 25)
			api.entity.despawn(a)
	if core.hp <= 0:
		api.ui.notify("THE CORE FELL")
		api.world.end_match(false)
	if _hud:
		_hud.text = "WAVE %d/%d   CORE %d   GOLD %d   TOWERS %d" % [wave, WAVES.size(), core.hp, api.economy.balance(ID + ":gold"), towers.size()]

## Rules modes may handle deaths; this one lets the match do it (creeps leave, the player respawns).
func on_died(_victim: Actor, _killer, _w: String, _h: bool) -> bool:
	return false

func result() -> Dictionary:
	return {"waves": wave, "core": core.hp if is_instance_valid(core) else 0, "towers": towers.size()}

func _exit_tree() -> void:
	for h in _handles: ctx.off(h)
	_handles.clear()
