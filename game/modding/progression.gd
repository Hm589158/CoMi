class_name Progression
extends RefCounted
## Progression beside the player's level: tracks (a mod's own levels: a battle pass, a weapon
## mastery, a Nemesis rank), counters (numbers kept in the save: "shadows_raised") and achievements
## unlocked by counters or by a mod. The player's level itself is the track "level" (read-only here:
## it moves with the game's experience, hook progression.exp_gain).
##
## Registries (GameRegistries):
##   tracks        {name, levels: [exp to reach level 2, level 3, ...] or step: exp per level, max_level}
##   achievements  {name, desc, counter: counter name, goal: number (unlocks when the counter
##                  reaches it; no counter = unlocked by api.progression.unlock), reward: {currency: n}}
## Saved in the player's save (Profile.mod_tracks / mod_counters / mod_achievements).
## Events: progression.level_up {track, level, gained}, achievement.unlocked {id, name}.

static var tracks := {}
static var achievements := {}

static func _profile() -> Node:
	var t := Engine.get_main_loop() as SceneTree
	return t.root.get_node_or_null("Profile") if t else null

## Experience on a track.
static func exp_of(track: String) -> int:
	var p := _profile()
	if p == null: return 0
	if track == "level": return int(p.exp)
	return int(p.mod_tracks.get(track, 0))

## The exp to reach level `lv` + 1 from level `lv` (0: no more levels).
static func exp_for(track: String, lv: int) -> int:
	if track == "level":
		var p := _profile()
		return int(p.exp_to_next()) if p and lv == int(p.level) else 0
	var t: Dictionary = tracks.get(track, {})
	var mx := int(t.get("max_level", 0))
	if mx > 0 and lv >= mx: return 0
	var lv_list = t.get("levels", [])
	if lv_list is Array and not (lv_list as Array).is_empty():
		return int(lv_list[lv - 1]) if lv - 1 < lv_list.size() else 0
	return maxi(1, int(t.get("step", 100)))

## The level reached on a track (1 = start).
static func level_of(track: String) -> int:
	var p := _profile()
	if p == null: return 1
	if track == "level": return int(p.level)
	var e := exp_of(track)
	var lv := 1
	while true:
		var need := exp_for(track, lv)
		if need <= 0 or e < need: break
		e -= need
		lv += 1
		if lv > 10000: break
	return lv

## Adds experience to a mod track (not "level": the game's level moves with matches and
## api.player.reward). Returns the levels gained.
static func add_exp(track: String, amount: int) -> int:
	var p := _profile()
	if p == null or track == "level" or not tracks.has(track) or amount <= 0: return 0
	var before := level_of(track)
	p.mod_tracks[track] = exp_of(track) + amount
	var after := level_of(track)
	p._save_changed()
	if after > before and GameMods.m().events.has_listeners("progression.level_up"):
		GameMods.m().events.emit("progression.level_up", {"track": track, "level": after, "gained": after - before})
	return after - before

static func counter(name: String) -> int:
	var p := _profile()
	return int(p.mod_counters.get(name, 0)) if p else 0

## Adds to a counter (saved) and unlocks the achievements it reaches. Returns the new value.
static func count(name: String, n := 1) -> int:
	var p := _profile()
	if p == null: return 0
	var v := counter(name) + n
	p.mod_counters[name] = v
	for id in achievements:
		var a: Dictionary = achievements[id]
		if str(a.get("counter", "")) == name and v >= int(a.get("goal", 1)): unlock(id, false)
	p._save_changed()
	return v

static func unlocked(id: String) -> bool:
	var p := _profile()
	return p != null and p.mod_achievements.has(id)

## Unlocks an achievement once (pays its reward). False when it was already unlocked or is unknown.
static func unlock(id: String, save := true) -> bool:
	var p := _profile()
	if p == null or not achievements.has(id) or p.mod_achievements.has(id): return false
	p.mod_achievements[id] = int(Time.get_unix_time_from_system())
	var rw = achievements[id].get("reward", {})
	if rw is Dictionary:
		for cur in rw:
			if Economy.exists(str(cur)): Economy.add(str(cur), int(rw[cur]), "achievement")
	if save: p._save_changed()
	if GameMods.m().events.has_listeners("achievement.unlocked"):
		GameMods.m().events.emit("achievement.unlocked", {"id": id, "name": str(achievements[id].get("name", id))})
	return true
