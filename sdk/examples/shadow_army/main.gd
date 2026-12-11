extends RefCounted
## Shadow Army. Built only with the platform's extension points:
##   factions (shadows play for the player's side), a bot brain (shadow_brain.gd), a status effect
##   (shade), a component on each shadow (shadow_tag.gd: its master and its time left), an ability
##   (COMMAND, command.gd), a counter + achievement, and a service (Legion) other mods can use:
##   ctx.service("shadow_army.legion") -> count(), shadows(), attack_all(target), raise(pos, like)

const ID := "shadow_army"
var ctx: ModContext
var api: ModAPI
var legion := Legion.new()

func _mod_init(c: ModContext) -> void:
	ctx = c
	api = c.api
	legion.main = self
	c.provide("shadow_army.legion", legion, "1.0.0", "The player's shadows")
	c.declare_event("raised", "A shadow rose", {"shadow": "Actor", "from": "String, the fallen fighter's name"})
	c.on("match.started", _on_match)
	c.on("actor.died", _on_died)

## Legion and this script point at each other: let go, so both are freed when the mod stops.
func _mod_shutdown() -> void:
	legion.main = null
	legion.list.clear()

func _on_match(_p: Dictionary) -> void:
	legion.list.clear()
	var me := api.player.actor()
	if me == null or api.net.active(): return
	# the shadows' faction plays for the player's side, whichever it is
	if api.factions.team_of(ID + ":shadows") != me.team: ctx.patch("factions", ID + ":shadows", {"team": me.team})
	api.abilities.grant(me, ID + ":command")

func _on_died(p: Dictionary) -> void:
	var me := api.player.actor()
	if me == null or p.killer != me or p.actor == me or not api.world.in_match(): return
	var v: Actor = p.actor
	if v.has_meta("shadow") or v.has_meta("nemesis_boss"): return   # shadows do not rise twice; bosses never
	var pos := v.global_position
	var like := {"name": v.display_name, "avatar": v.avatar_id, "weapon": v.weapon_id}
	ctx.timer(1.2, func(): legion.raise(pos, like))

## The service other mods use.
class Legion:
	var main
	var list: Array = []

	func shadows() -> Array:
		list = list.filter(func(s): return is_instance_valid(s) and s.alive)
		return list

	func count() -> int: return shadows().size()

	## Sends every shadow at `target` (a fighter).
	func attack_all(target: Actor) -> int:
		for s in shadows(): main.api.ai.attack(s, target)
		return list.size()

	## Raises a shadow at `pos` looking like `like` {name, avatar, weapon}. Null when the army is full.
	func raise(pos: Vector3, like := {}) -> Actor:
		var api: ModAPI = main.api
		var ctx: ModContext = main.ctx
		var me := api.player.actor()
		if me == null or not me.alive or count() >= int(ctx.setting("max_shadows")): return null
		var s := api.entity.spawn_bot({"team": me.team, "faction": "shadow_army:shadows",
			"name": "Shadow " + str(like.get("name", "")), "avatar": str(like.get("avatar", "epuip_002")),
			"weapon": str(like.get("weapon", "weapon_001")), "brain": "shadow_army:shadow",
			"respawn": false, "score": false, "position": api.world.nav_point(pos), "statuses": ["shadow_army:shade"]}, ctx)
		if s == null: return null
		s.set_meta("shadow", true)
		var tag = load(ctx.path("shadow_tag.gd")).new()
		tag.master = me
		tag.left = float(ctx.setting("lifetime"))
		ctx.attach(s, tag, "tag")
		api.ai.follow(s, me, 5.0)
		list.append(s)
		api.progression.count("shadow_army:raised")
		api.ui.notify("ARISE: " + s.display_name)
		ctx.emit("shadow_army.raised", {"shadow": s, "from": str(like.get("name", ""))})
		return s
