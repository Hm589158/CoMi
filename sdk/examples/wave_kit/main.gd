extends RefCounted
## Wave Kit: a library mod. It offers the service "wave_kit.waves" (WaveService below) and three
## extension points of its own, used exactly like the game's:
##   registry    wave_kit.unit_types  {name, weapon, avatar, brain, faction, level, statuses, abilities}
##   hook point  wave_kit.wave_size   (modify) the units of a wave: args {wave, unit, run}
##   events      wave_kit.wave_started {wave, count, run}, wave_kit.unit_spawned {actor, run},
##               wave_kit.wave_cleared {wave, run}, wave_kit.all_cleared {waves, run}
## A user lists the service in mod.json ("services": {"wave_kit.waves": "^1"}) and calls
##   var run = ctx.service("wave_kit.waves", "^1").run(ctx, {"team": 0, "waves": [...]})
## in a match. The units belong to the user's mod: they go when that mod shuts down.

const ID := "wave_kit"
var ctx: ModContext
var service := WaveService.new()

func _mod_init(c: ModContext) -> void:
	ctx = c
	c.declare_hook("wave_size", false, "Units in a wave", {"wave": "int, 1 = the first", "unit": "String unit type", "run": "the WaveRun"}, "int units")
	c.declare_event("wave_started", "A wave began", {"wave": "int", "count": "int", "run": "WaveRun"})
	c.declare_event("unit_spawned", "A wave unit entered the match", {"actor": "Actor", "run": "WaveRun"})
	c.declare_event("wave_cleared", "Every unit of a wave fell", {"wave": "int", "run": "WaveRun"})
	c.declare_event("all_cleared", "The last wave fell", {"waves": "int", "run": "WaveRun"})
	c.create_registry("unit_types", {"required": ["name"]})
	# the library's own unit types (other mods add theirs to wave_kit.unit_types the same way)
	c.register("wave_kit.unit_types", "grunt", {"name": "Grunt", "weapon": "weapon_001", "level": 0})
	c.register("wave_kit.unit_types", "gunner", {"name": "Gunner", "weapon": "weapon_002", "level": 2})
	c.register("wave_kit.unit_types", "brute", {"name": "Brute", "weapon": "weapon_005", "level": 4, "statuses": ["haste"]})
	service.lib = self
	c.provide("wave_kit.waves", service, "1.0.0", "Enemy waves in a match")

## The service and this script point at each other: let go, so both are freed when the mod stops.
func _mod_shutdown() -> void:
	service.lib = null

## The service: what other mods call.
class WaveService:
	var lib
	## Starts waves in the current match (offline). `user`: the calling mod's ctx (it owns the
	## units). `spec`:
	##   team       the side the units play for (spawn points), 0 / 1
	##   faction    their faction ("" = the team's)
	##   waves      [{unit: unit type id, count: n, level: n (optional)}...]
	##   endless    true: after the last wave, it repeats with one more unit each time
	##   first_delay seconds before wave 1 (3), interval: seconds between a cleared wave and the next (8)
	##   spawn_gap  seconds between two units of a wave (0.5)
	##   points     [Vector3] where units enter (default: the team's spawn points)
	##   brain      a brain for every unit that has none ("" = the game's bot brain)
	## Returns the run (a Node in the match) or null outside a match.
	func run(user: ModContext, spec: Dictionary) -> Node:
		var api: ModAPI = lib.ctx.api
		var m := api.world.current_match()
		if m == null: return null
		var r := WaveRun.new()
		r.name = "WaveRun_" + user.id
		r.lib = lib
		r.user = user
		r.spec = spec.duplicate(true)
		user.add_node(r, m)
		return r

	func unit_types() -> Array:
		return lib.ctx.registry("wave_kit.unit_types").ids()

## One series of waves in a match.
class WaveRun extends Node:
	var lib
	var user: ModContext
	var spec := {}
	var wave := 0
	var alive: Array = []
	var finished := false
	var spawned := 0
	var _queue: Array = []   # unit type ids left to spawn in this wave
	var _wait := 0.0
	var _spawn_t := 0.0
	var _cleared := true

	func _ready() -> void:
		_wait = float(spec.get("first_delay", 3.0))

	func waves() -> Array: return spec.get("waves", [])

	func alive_count() -> int:
		alive = alive.filter(func(a): return is_instance_valid(a) and a.alive)
		return alive.size()

	## Stops spawning (the units already in the match stay).
	func stop() -> void:
		finished = true
		_queue.clear()

	func _process(delta: float) -> void:
		if finished: return
		if not _queue.is_empty():
			_spawn_t -= delta
			if _spawn_t <= 0.0:
				_spawn_one(str(_queue.pop_front()))
				_spawn_t = float(spec.get("spawn_gap", 0.5))
			return
		if alive_count() > 0: return
		if not _cleared:
			_cleared = true
			lib.ctx.emit("wave_kit.wave_cleared", {"wave": wave, "run": self})
			if wave >= waves().size() and not bool(spec.get("endless", false)):
				finished = true
				lib.ctx.emit("wave_kit.all_cleared", {"waves": wave, "run": self})
				return
			_wait = float(spec.get("interval", 8.0))
		_wait -= delta
		if _wait <= 0.0: _start_wave()

	func _start_wave() -> void:
		wave += 1
		var list := waves()
		if list.is_empty():
			finished = true
			return
		var w: Dictionary = list[mini(wave, list.size()) - 1]
		var unit := str(w.get("unit", "wave_kit:grunt"))
		var count := int(w.get("count", 3)) + (maxi(0, wave - list.size()) if bool(spec.get("endless", false)) else 0)
		count = maxi(0, int(lib.ctx.hooks.modify("wave_kit.wave_size", count, {"wave": wave, "unit": unit, "run": self})))
		for i in count: _queue.append(unit)
		_spawn_t = 0.0
		_cleared = false
		set_meta("level", int(w.get("level", -1)))
		lib.ctx.emit("wave_kit.wave_started", {"wave": wave, "count": count, "run": self})

	func _spawn_one(unit: String) -> void:
		var api: ModAPI = lib.ctx.api
		var t: Dictionary = lib.ctx.registry("wave_kit.unit_types").get_entry(unit, {})
		var team := int(spec.get("team", 0))
		var pts: Array = spec.get("points", [])
		if pts.is_empty(): pts = api.world.spawn_points(team).map(func(n): return n.global_position)
		var pos: Vector3 = pts[spawned % pts.size()] if not pts.is_empty() else Vector3.ZERO
		pos += Vector3(randf_range(-1.5, 1.5), 0.2, randf_range(-1.5, 1.5))
		var lv := int(get_meta("level", -1))
		var a := api.entity.spawn_bot({"team": team, "faction": str(t.get("faction", spec.get("faction", ""))),
			"name": "%s %d" % [str(t.get("name", "Unit")), spawned + 1], "weapon": str(t.get("weapon", "weapon_001")),
			"avatar": str(t.get("avatar", "epuip_002")), "brain": str(t.get("brain", spec.get("brain", ""))),
			"level": lv if lv >= 0 else int(t.get("level", 0)), "statuses": t.get("statuses", []), "abilities": t.get("abilities", []),
			"respawn": false, "score": false, "position": pos}, user)
		spawned += 1
		if a == null: return
		a.set_meta("wave_unit", unit)
		alive.append(a)
		lib.ctx.emit("wave_kit.unit_spawned", {"actor": a, "run": self})
