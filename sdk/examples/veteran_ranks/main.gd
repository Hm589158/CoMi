extends RefCounted
## Veteran Ranks: a progression mod. Kills over all matches give ranks; each new rank pays crystals
## once and adds experience to every gain (hook progression.exp_gain).
##
## Its own save (ctx.save, user://mod_data/veteran_ranks/state.json) is versioned:
##   save_version 1 (mod 1.0.x): {"kills": int}
##   save_version 2 (mod 1.1.x): {"kills": int, "rank": int, "paid": [rank, ...], "level_ups": int}
## The migration below turns version 1 data into version 2 when 1.1 first reads it (the old file is
## kept as state.json.premigrate). The data stays when the mod is turned off or removed.

const RANKS := [["RECRUIT", 0, 0], ["SOLDIER", 25, 5], ["VETERAN", 100, 10], ["ELITE", 300, 20], ["LEGEND", 1000, 50]]   # name, kills, crystals

var ctx: ModContext
var api: ModAPI
var state := {"kills": 0, "rank": 0, "paid": [], "level_ups": 0}

func _mod_init(c: ModContext) -> void:
	ctx = c
	api = c.api
	c.save.add_migration(1, func(d: Dictionary) -> Dictionary:
		var k := int(d.get("kills", 0))
		var r := rank_for(k)
		return {"kills": k, "rank": r, "paid": range(1, r + 1), "level_ups": 0})   # ranks reached before 1.1 count as paid
	state.merge(c.save.load_slot("state", {}), true)
	state.paid = state.paid.map(func(x): return int(x))   # JSON numbers come back as floats
	c.modify("progression.exp_gain", func(v, _a: Dictionary) -> int:
		return int(v) + int(round(int(v) * int(state.rank) * float(c.setting("exp_per_rank")))))
	c.on("actor.died", _on_died)
	c.on("player.level_up", func(p): state.level_ups = int(state.level_ups) + int(p.gained))
	c.on("match.ended", func(_p): save())
	api.content.add_loading_tip(c, "Veteran Ranks: every rank adds experience to what you earn.")

static func rank_for(kills: int) -> int:
	var r := 0
	for i in RANKS.size():
		if kills >= RANKS[i][1]: r = i
	return r

func rank_name() -> String: return RANKS[int(state.rank)][0]

func _on_died(p: Dictionary) -> void:
	var me = api.player.actor()
	if me == null or p.killer != me or p.actor == me: return
	state.kills = int(state.kills) + 1
	var r := rank_for(int(state.kills))
	if r <= int(state.rank): return
	state.rank = r
	if not r in state.paid:
		state.paid.append(r)
		api.player.add_crystal(int(RANKS[r][2]))
	api.ui.notify("RANK UP: %s (+%d crystals)" % [RANKS[r][0], RANKS[r][2]])
	ctx.emit("veteran_ranks.rank_up", {"rank": r, "name": RANKS[r][0]})
	save()

func save() -> void:
	ctx.save.save_slot(state)

func _mod_shutdown() -> void:
	save()
