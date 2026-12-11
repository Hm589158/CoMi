class_name StatusEffects
extends Node
## Status effects on a fighter: burning, bleeding, slowed, stunned, hasted... The "status_effects"
## registry (GameRegistries) holds their definitions; the game's own Sawshark bleed is one of them
## ("bleed"), applied the same way a mod applies its own.
##
## A definition:
##   name       shown name
##   color      "#rrggbb" (for HUD and markers)
##   duration   seconds (0 = until removed)
##   tick       seconds between ticks (damage / heal / the script's on_tick)
##   damage     damage a tick (through the shield unless `pierce`), credited to the source
##   heal       health a tick
##   stats      {stat: multiplier} while active (Actor.stat: speed, damage_out, damage_in,
##              fire_interval, jump, gravity, heal_in, control (0 = stunned))
##   adds       {stat: added amount}
##   stacks     how many times it stacks (default 1); `stack_stats` true: multipliers per stack
##   refresh    true (default): applying it again restarts the duration
##   independent  true: every application runs on its own (own duration, ticks and damage), like
##              the game's bleeding wounds
##   script     a script path: an object with optional on_apply(inst), on_tick(inst), on_remove(inst)
##              where inst = {actor, id, stacks, left, source, params, data}
## `params` given to apply() override the definition's fields for that application
## (e.g. {"damage": 12, "duration": 2}).
##
## Runs where damage is dealt (offline, or the LAN host); hooks: status.apply (BEFORE may cancel,
## or change args.duration / args.stacks); events: status.applied, status.removed.

const NODE_NAME := "StatusEffects"

static var table := {}   # the "status_effects" registry's store

## The game's own effects (registered in the "comi" namespace).
const BASE := {
	"bleed": {"name": "Bleeding", "color": "#c8202a", "duration": 2.0, "tick": 1.0, "damage": 0.0, "independent": true, "weapon": "weapon_014_bleed"},
	"burn": {"name": "Burning", "color": "#ff7a1a", "duration": 3.0, "tick": 0.5, "damage": 6.0, "stacks": 3},
	"slow": {"name": "Slowed", "color": "#6ab0ff", "duration": 3.0, "stats": {"speed": 0.55}},
	"stun": {"name": "Stunned", "color": "#ffe14a", "duration": 1.5, "stats": {"control": 0.0}},
	"haste": {"name": "Haste", "color": "#7dff8a", "duration": 5.0, "stats": {"speed": 1.35}},
	"regen": {"name": "Regeneration", "color": "#45e07a", "duration": 5.0, "tick": 1.0, "heal": 12.0},
	"weaken": {"name": "Weakened", "color": "#9a7ad0", "duration": 5.0, "stats": {"damage_out": 0.7}},
	"vulnerable": {"name": "Vulnerable", "color": "#ff4ad8", "duration": 5.0, "stats": {"damage_in": 1.3}},
}

var actor: Node
var active := {}   # key (id, or id#n for independent ones) -> {id, data, stacks, left, tick_left, source, params, obj}
var _seq := 0

## The status node of a fighter (made on first use).
static func of(a: Node, create := true) -> StatusEffects:
	if not is_instance_valid(a): return null
	var n := a.get_node_or_null(NODE_NAME) as StatusEffects
	if n == null and create:
		n = StatusEffects.new()
		n.name = NODE_NAME
		n.actor = a
		a.add_child(n)
		if a.has_signal("died"): a.died.connect(func(_v, _k, _w, _h): n.clear())
	return n

## Applies effect `id` to fighter `a`. `source`: the fighter credited for its damage. False when the
## effect is unknown, the fighter is down, or a hook cancelled it.
static func apply(a: Node, id: String, source: Node = null, params := {}) -> bool:
	if not is_instance_valid(a) or not a.get("alive") or not table.has(id): return false
	var data: Dictionary = (table[id] as Dictionary).duplicate(true)
	data.merge(params, true)
	var args := {"actor": a, "id": id, "source": source, "duration": float(data.get("duration", 0.0)), "stacks": 1}
	if GameMods.m().hooks.active("status.apply"):
		if not GameMods.m().hooks.run_before("status.apply", args): return false
	data.duration = float(args.duration)
	return of(a)._add(id, data, source if is_instance_valid(source) else null, int(args.stacks), params)

## Removes every application of effect `id`.
static func remove(a: Node, id: String) -> void:
	var n := of(a, false)
	if n == null: return
	for k in n.active.keys():
		if n.active.has(k) and n.active[k].id == id: n._remove(k)

static func has(a: Node, id: String) -> bool:
	return stacks_of(a, id) > 0

## Stacks of `id` (independent applications count one each).
static func stacks_of(a: Node, id: String) -> int:
	var n := of(a, false)
	var c := 0
	if n:
		for k in n.active:
			if n.active[k].id == id: c += int(n.active[k].stacks)
	return c

static func time_left(a: Node, id: String) -> float:
	var n := of(a, false)
	var t := 0.0
	if n:
		for k in n.active:
			if n.active[k].id == id: t = maxf(t, float(n.active[k].left))
	return t

## Ids of the effects on a fighter.
static func list(a: Node) -> Array:
	var n := of(a, false)
	var out := []
	if n:
		for k in n.active:
			if not n.active[k].id in out: out.append(n.active[k].id)
	return out

func _add(id: String, data: Dictionary, source: Node, add_stacks: int, params: Dictionary) -> bool:
	var max_st := maxi(1, int(data.get("stacks", 1)))
	var key := id
	if bool(data.get("independent", false)):
		_seq += 1
		key = "%s#%d" % [id, _seq]
	var fresh := not active.has(key)
	var inst: Dictionary = active.get(key, {"data": data, "stacks": 0, "left": 0.0, "tick_left": float(data.get("tick", 0.0)),
		"source": source, "params": params, "obj": null, "id": id, "actor": actor, "key": key})
	if not fresh and int(inst.stacks) >= max_st and not bool(data.get("refresh", true)):
		# full and not refreshed: the newest application replaces the oldest (a new wound)
		inst.data = data
	inst.stacks = mini(max_st, int(inst.stacks) + maxi(1, add_stacks))
	if fresh or bool(data.get("refresh", true)): inst.left = float(data.get("duration", 0.0))
	if source: inst.source = source
	active[key] = inst
	_apply_stats(key, inst)
	if fresh:
		var sp := str(data.get("script", ""))
		if sp != "" and (ResourceLoader.exists(sp) or FileAccess.file_exists(sp)):
			var sc = load(sp)
			if sc is Script and (sc as Script).can_instantiate(): inst.obj = (sc as Script).new()
		if inst.obj and inst.obj.has_method("on_apply"): inst.obj.on_apply(inst)
	set_physics_process(true)
	if GameMods.m().events.has_listeners("status.applied"):
		GameMods.m().events.emit("status.applied", {"actor": actor, "id": id, "stacks": inst.stacks, "source": source})
	return true

func _apply_stats(id: String, inst: Dictionary) -> void:
	var key := "status:" + id
	var per_stack := bool(inst.data.get("stack_stats", false))
	var n := int(inst.stacks) if per_stack else 1
	var stats = inst.data.get("stats", {})
	if stats is Dictionary:
		for st in stats: actor.add_stat_mod(str(st), key, pow(float(stats[st]), n))
	var adds = inst.data.get("adds", {})
	if adds is Dictionary:
		for st in adds: actor.add_stat_mod(str(st), key + "+", 1.0, float(adds[st]) * n)

func _remove(key: String) -> void:
	if not active.has(key): return
	var inst: Dictionary = active[key]
	active.erase(key)
	if is_instance_valid(actor):
		actor.clear_stat_mods("status:" + key)
	if inst.obj and inst.obj.has_method("on_remove"): inst.obj.on_remove(inst)
	if GameMods.m().events.has_listeners("status.removed"):
		GameMods.m().events.emit("status.removed", {"actor": actor, "id": inst.id})

## Removes every effect (the fighter died, or a cleanse).
func clear() -> void:
	for k in active.keys(): _remove(k)

func _ready() -> void:
	set_physics_process(not active.is_empty())

func _physics_process(delta: float) -> void:
	if active.is_empty():
		set_physics_process(false)
		return
	for k in active.keys():
		if not active.has(k): continue
		var inst: Dictionary = active[k]
		var tick := float(inst.data.get("tick", 0.0))
		if tick > 0.0:
			inst.tick_left -= delta
			while inst.tick_left <= 0.0 and active.has(k):
				inst.tick_left += tick
				_tick(inst)
		if not active.has(k): continue
		if float(inst.data.get("duration", 0.0)) > 0.0:
			inst.left -= delta
			if inst.left <= 0.0:
				# the last tick falls on the end of the duration: never lose it to rounding
				if tick > 0.0 and inst.tick_left <= 0.01 and active.has(k): _tick(inst)
				_remove(k)

func _tick(inst: Dictionary) -> void:
	if not is_instance_valid(actor) or not actor.alive: return
	var dmg := float(inst.data.get("damage", 0.0)) * (int(inst.stacks) if int(inst.data.get("stacks", 1)) > 1 and bool(inst.data.get("refresh", true)) else 1)
	if dmg > 0.0:
		var src = inst.source if is_instance_valid(inst.source) else null
		actor.take_damage(dmg, src, false, str(inst.data.get("weapon", "status:" + str(inst.id))), bool(inst.data.get("pierce", false)), false)
	var hl := float(inst.data.get("heal", 0.0))
	if hl > 0.0 and is_instance_valid(actor) and actor.alive: actor.heal(hl * int(inst.stacks))
	if inst.obj and inst.obj.has_method("on_tick"): inst.obj.on_tick(inst)
