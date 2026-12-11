extends RefCounted
## {{name}}: a library mod. It offers a service, "{{id}}.counter", that other mods get with
## ctx.service("{{id}}.counter", "^1") once they list it in their mod.json:
##   "services": {"{{id}}.counter": "^1"}
## The resolver then loads this mod first (and refuses to load theirs without it). It also offers
## extension points of its own, used exactly like the game's:
##   hook point  {{id}}.points  (modify: the points a kill gives)
##   event       {{id}}.scored  ({actor, points, total})
##   registry    {{id}}.bonuses ({name, points}: other mods add bonuses with ctx.register)
## Everything here is withdrawn when the mod shuts down; the mods using it are told by the resolver.

## The service: any object. Keep its public methods stable within a major version; bump the
## version in "provides" when they change.
class Counter:
	var ctx: ModContext
	var totals := {}   # actor name -> points

	## Adds the points of a kill by `who` (after the hook {{id}}.points); returns the new total.
	func score(who: Node, base := 1) -> int:
		var pts := int(ctx.hooks.modify("{{id}}.points", base, {"actor": who}))
		for id in ctx.registry("{{id}}.bonuses").ids():
			pts += int(ctx.registry("{{id}}.bonuses").get_entry(id).get("points", 0))
		var k := str(who.get("display_name"))
		totals[k] = int(totals.get(k, 0)) + pts
		ctx.emit("{{id}}.scored", {"actor": who, "points": pts, "total": totals[k]})
		return totals[k]

	func total(who: Node) -> int:
		return int(totals.get(str(who.get("display_name")), 0))

	func reset() -> void:
		totals.clear()

var ctx: ModContext
var counter := Counter.new()

func _mod_init(c: ModContext) -> void:
	ctx = c
	c.declare_hook("points", false, "The points one kill gives", {"actor": "Actor, the killer"}, "int points")
	c.declare_event("scored", "A fighter scored", {"actor": "Actor", "points": "int", "total": "int"})
	c.create_registry("bonuses", {"required": ["points"]})
	counter.ctx = c
	c.provide("{{id}}.counter", counter, "1.0.0", "Kill points with bonuses from other mods")
	# the library uses its own service like anyone else
	c.on("actor.died", func(p: Dictionary) -> void:
		if p.killer != null and p.killer != p.actor: counter.score(p.killer))
	c.on("match.started", func(_p): counter.reset())
