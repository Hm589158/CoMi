class_name EntityAPI
extends RefCounted
## api.entity: the fighters (Actor) in the current match and the things in the world. An Actor
## exposes: team, faction, display_name, alive, hp, max_hp, shield, max_shield, kills, deaths,
## is_player, avatar_id, weapon_id, weapon, global_position; signals died, damaged. Components
## (ModComponent) add a mod's own data and behaviour to any node.

func actors() -> Array:
	return Mods.get_tree().get_nodes_in_group("actors")

## Living fighters; `team` -1 for every team.
func alive(team := -1) -> Array:
	return actors().filter(func(a): return a.alive and (team < 0 or a.team == team))

func enemies_of(a: Actor) -> Array:
	return actors().filter(func(o): return o.alive and o != a and Factions.hostile(a, o))

## Living fighters friendly to `a` (itself excluded).
func allies_of(a: Actor) -> Array:
	return actors().filter(func(o): return o.alive and o != a and Factions.relation(Factions.of(a), Factions.of(o)) == Factions.ALLY)

## Living fighters of a faction.
func in_faction(faction: String) -> Array:
	return actors().filter(func(o): return o.alive and Factions.of(o) == faction)

func find(display_name: String) -> Actor:
	for a in actors():
		if a.display_name == display_name: return a
	return null

## The nearest living enemy of `a`, or null.
func nearest_enemy(a: Actor) -> Actor:
	var best: Actor = null
	var bd := INF
	for o in enemies_of(a):
		var d: float = o.global_position.distance_squared_to(a.global_position)
		if d < bd: bd = d; best = o
	return best

## Living fighters within `radius` of `pos` (nearest first).
func in_radius(pos: Vector3, radius: float) -> Array:
	var r2 := radius * radius
	var out := actors().filter(func(o): return o.alive and o.global_position.distance_squared_to(pos) <= r2)
	out.sort_custom(func(x, y): return x.global_position.distance_squared_to(pos) < y.global_position.distance_squared_to(pos))
	return out

## Adds a fighter to the match (offline matches; null in LAN rooms or outside a match). `spec`:
##   team 0/1, faction, name, avatar, weapon, secondary (ids), brain (a "brains" id or a script path;
##   default the game's bot), position (Vector3; else a spawn point of its side), yaw, respawn
##   (false: it leaves the match when it dies), score (false: its kills and death count for
##   nothing), roster (true: listed on the end screen), level (0..6, armour / weapon upgrades),
##   abilities (ids to grant), statuses (ids to apply).
## The fighters a mod spawns are removed when it shuts down if `ctx` is given.
func spawn_bot(spec: Dictionary, ctx: ModContext = null) -> Actor:
	var m := Mods.api.world.current_match()
	if m == null: return null
	var a: Actor = m.spawn_actor(spec)
	if a and ctx:
		a.set_meta("mod_owner", ctx.id)
		ctx.on_cleanup(func(): if is_instance_valid(a) and is_instance_valid(m): m.remove_actor(a), a)
	return a

## Takes a fighter a mod added (or any bot) out of the match for good.
func despawn(a: Actor) -> void:
	var m := Mods.api.world.current_match()
	if m and is_instance_valid(a): m.remove_actor(a)

## Brings a fallen fighter back now at `pos` (or a spawn point of its side).
func revive(a: Actor, pos = null) -> void:
	var m := Mods.api.world.current_match()
	if m == null or not is_instance_valid(a) or a.alive: return
	if pos is Vector3: a.spawn_at(Transform3D(Basis(), pos))
	else: m._place(a)
	m._respawn.erase(a)

## Whether a mod added this fighter (api.entity.spawn_bot).
func is_spawned(a: Actor) -> bool: return is_instance_valid(a) and a.has_meta("mod_spawn")

## Attaches a component (ModComponent) to any node; freed with the node or the mod.
func attach(ctx: ModContext, host: Node, comp: ModComponent, local_id: String) -> ModComponent:
	return ctx.attach(host, comp, local_id)
## The component `id` ("<mod>:<name>") on a node, or null.
func component(host: Node, id: String) -> ModComponent: return ModComponent.find(host, id)
## The component ids on a node.
func components(host: Node) -> Array: return ModComponent.ids_on(host)
## Every node carrying component `id`.
func with_component(id: String) -> Array: return ModComponent.hosts_with(Mods.get_tree(), id)

## A new world object from the "entities" registry ({name, scene} or {name, script}); add it with
## api.world.spawn_entity to put it in the match.
func make(entity_id: String) -> Node3D: return Entities.make(entity_id)
