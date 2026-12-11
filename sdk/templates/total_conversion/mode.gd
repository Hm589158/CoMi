extends Node
## The Siege mode: the player's side (wardens) holds out until the clock runs out ("time_limit" in
## the mode entry); the raiders come in waves. setup(match) is called when the match starts.

const MOD_ID := "{{id}}"
var m: Node
var ctx: ModContext
var api: ModAPI
var wave := 0

func setup(match_node: Node) -> bool:
	m = match_node
	ctx = m.get_tree().root.get_node("Mods").manager.context_of(MOD_ID)
	api = ctx.api
	var p: Actor = api.player.actor()
	api.factions.set_faction(p, MOD_ID + ":wardens")
	for b in api.entity.actors():
		if b != p: api.factions.set_faction(b, MOD_ID + (":wardens" if b.team == p.team else ":raiders"))
	var t := Timer.new()
	t.wait_time = 30.0
	t.timeout.connect(_wave)
	add_child(t)
	t.start()
	return true

func _wave() -> void:
	wave += 1
	var p: Actor = api.player.actor()
	for i in mini(2 + wave, 6):
		api.entity.spawn_bot({"team": 1 - p.team, "faction": MOD_ID + ":raiders", "name": "Raider %d-%d" % [wave, i + 1],
			"brain": MOD_ID + ":raider", "respawn": false, "score": false, "level": mini(wave, 6)}, ctx)
	api.status.apply(p, MOD_ID + ":rally")
	api.ui.notify("WAVE %d" % wave)

## Rules modes may take over deaths: true = the game does nothing more (no score, no respawn).
func on_died(victim: Actor, killer, _weapon: String, _headshot: bool) -> bool:
	if victim == api.player.actor():
		api.world.end_match(false)
		return true
	return false

## Merged into the end screen's result.
func result() -> Dictionary:
	return {"waves": wave}
