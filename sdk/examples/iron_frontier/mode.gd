extends Node
## Siege: the player and the wardens hold for three minutes ("time_limit": 180) against raiders who
## come in waves (Wave Kit when installed, else its own). Falling ends the siege; surviving pays scrap
## and rank and counts for the achievements.

const ID := "iron_frontier"
var m: Node
var ctx: ModContext
var api: ModAPI
var main
var wave := 0
var run: Node
var won := false

func setup(match_node: Node) -> bool:
	m = match_node
	ctx = m.get_tree().root.get_node("Mods").manager.context_of(ID)
	api = ctx.api
	main = m.get_tree().root.get_node("Mods").manager.registry.get_entry(ID).instance
	var me := api.player.actor()
	api.factions.set_faction(me, ID + ":wardens")
	for b in api.entity.actors():
		if b != me: api.factions.set_faction(b, ID + (":wardens" if b.team == me.team else ":raiders"))
	var waves = main.waves()
	if waves:
		run = waves.run(ctx, {"team": 1 - me.team, "faction": ID + ":raiders", "brain": ID + ":raider", "endless": true,
			"waves": [{"unit": "wave_kit:grunt", "count": 2}, {"unit": "wave_kit:gunner", "count": 3}, {"unit": "wave_kit:brute", "count": 2}],
			"first_delay": 20.0, "interval": 10.0})
		ctx.on("wave_kit.wave_started", func(p): if p.run == run: _announce(p.wave))
	else:
		var t := Timer.new()
		t.wait_time = 30.0
		t.timeout.connect(_own_wave)
		add_child(t)
		t.start()
	return true

func _own_wave() -> void:
	var me := api.player.actor()
	if me == null or api.world.is_over(): return
	_announce(wave + 1)
	for i in mini(2 + wave, 6):
		api.entity.spawn_bot({"team": 1 - me.team, "faction": ID + ":raiders", "name": "Raider %d-%d" % [wave, i + 1],
			"brain": ID + ":raider", "respawn": false, "score": false, "level": mini(wave, 6)}, ctx)

func _announce(n: int) -> void:
	wave = n
	var me := api.player.actor()
	if me: api.status.apply(me, ID + ":rally")
	api.ui.notify("RAIDERS: WAVE %d" % n)

func _process(_delta: float) -> void:
	# the clock ran out with the player standing: the siege is won
	if m and not m.over and not m.timeless and m.time_left <= 0.5 and not won:
		won = true
		api.world.end_match(true)

func on_died(victim: Actor, _killer, _w: String, _h: bool) -> bool:
	if victim == api.player.actor():
		api.ui.notify("THE LINE BROKE")
		api.world.end_match(false)
		return true
	return false

func result() -> Dictionary:
	var me := api.player.actor()
	var kills: int = me.kills if me else 0
	if won:
		api.progression.count(ID + ":sieges")
		api.economy.add(ID + ":scrap", 15 + kills * 2 + wave * 5, "siege")
	api.progression.add_exp(ID + ":rank", kills * 10 + wave * 20 + (50 if won else 0))
	return {"waves": wave, "siege_won": won}
