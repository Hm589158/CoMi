extends SceneTree
## G25 Zombies autoplay playtest: a squad run plays itself and reports what goes wrong.
## The player is driven by the squad bots' brain (ZombieBot), next to `squad` - 1 bots, on Map011,
## for up to `rounds` rounds (or `minutes` of game time, or game over). Every 0.5 s it checks:
##   zombies   NaN / out of the world, not getting closer to anyone for 12 s while away from them
##             (stuck spots, by 3 m cell), rising too long
##   fighters  stuck (moving < 0.6 m in 12 s while it has somewhere to go), out of the world
##   rounds    how long each takes, zombies relocated, downs / revives / bleed-outs, points, buys,
##             a round still running after 150 s (with where its zombies are)
##   engine    errors and warnings (a Logger), process / physics frame times
##   godot --headless --path . --fixed-fps 60 --script tools/zombies_playtest.gd -- [rounds=12] [minutes=20] [squad=4] [seed=1]
## The verdict line is "ZOMBIES PLAYTEST: PASS|FAIL (...)".

class Capture extends Logger:
	var mutex := Mutex.new()
	var lines: Array[String] = []
	func _log_error(function: String, file: String, line: int, code: String, rationale: String, _editor: bool, error_type: int, _bt: Array[ScriptBacktrace]) -> void:
		var t := "%s %s%s (%s:%d %s)" % ["W" if error_type == ERROR_TYPE_WARNING else "E", code,
			(" | " + rationale) if rationale != "" else "", file.get_file(), line, function]
		mutex.lock(); lines.append(t); mutex.unlock()
	func _log_message(message: String, error: bool) -> void:
		if error:
			mutex.lock(); lines.append("E " + message.strip_edges()); mutex.unlock()
	func take() -> Array[String]:
		mutex.lock(); var l := lines.duplicate(); lines.clear(); mutex.unlock()
		return l

const SAMPLE := 0.5
const STUCK_TIME := 12.0
const ROUND_SLOW := 150.0
var capture := Capture.new()
var rounds := 12
var minutes := 20.0
var squad_n := 4
var m
var zm
var p
var failures := 0
var errors := {}
var stuck_z := {}        # "x,z" cell -> count
var stuck_a := {}        # name -> [count, last pos]
var z_track := {}        # zombie -> [t, best distance to a member, pos]
var a_track := {}        # actor -> [t, pos]
var round_rows: Array = []
var frame_ms: Array = []
var phys_ms: Array = []
var downs := 0
var revives := 0
var outs := 0
var slow_rounds: Array = []
var hitches: Array = []      # [ms, round, what was going on]
var _last_us := 0
var bleeds := 0
var self_downs := 0       # Z3c: members downed by their own blast
var trace_from := 0          # trace=N: a status line every 3 s from round N

func note_error(lines: Array) -> void:
	for l in lines:
		if l.begins_with("W ") and (l.contains("ObjectDB") or l.contains("resources still in use")): continue
		errors[l] = int(errors.get(l, 0)) + 1

func flat(a: Vector3, b: Vector3) -> float:
	return Vector2(a.x - b.x, a.z - b.z).length()

func _init() -> void:
	await process_frame
	var sd := 1
	for a in OS.get_cmdline_user_args():
		if a.begins_with("rounds="): rounds = int(a.get_slice("=", 1))
		elif a.begins_with("minutes="): minutes = float(a.get_slice("=", 1))
		elif a.begins_with("squad="): squad_n = int(a.get_slice("=", 1))
		elif a.begins_with("seed="): sd = int(a.get_slice("=", 1))
		elif a.begins_with("trace="): trace_from = int(a.get_slice("=", 1))
	seed(sd)
	OS.add_logger(capture)
	var user_state = load("res://tools/test_state.gd").new(self)
	user_state.reset_fixture()
	var game = root.get_node("Game")
	var prof = root.get_node("Profile")
	load("res://game/core/edition.gd").force(1)
	prof.level = 12
	game.settings.zombie_squad = squad_n
	game.settings.map = "Map011_Net"; game.settings.mode = "Zombies"
	game.settings.loadout = prof.battle_loadout(); game.settings.weapon = prof.battle_loadout()[0]; game.settings.secondary = ""
	game.settings.avatar = prof.battle_avatar()
	change_scene_to_file("res://game/match.tscn")
	await scene_changed
	m = current_scene
	zm = m.zombies
	p = m.player
	# the player plays like a squad bot
	var pc = p.get_node("Controller")
	pc.process_mode = Node.PROCESS_MODE_DISABLED
	var auto = load("res://mods/comi_zombies/zombie_bot.gd").new()
	auto.name = "Autopilot"
	p.add_child(auto)
	zm.round_started.connect(_on_round_started)
	zm.round_ended.connect(_on_round_ended)
	process_frame.connect(_on_frame)
	zm.announce.connect(func(t, sub): _event("announce %s %s" % [t, sub]))
	zm.powerup_taken.connect(func(k, _t): _event("power-up " + k))
	zm.weapon_bought.connect(func(id, up): _event("weapon %s%s" % [id, " (Forge)" if up else ""]))
	zm.round_started.connect(func(r): _event("round %d starts" % r))
	zm.round_ended.connect(func(r): _event("round %d ends" % r))
	for z in zm.zombies:
		z.died.connect(func(zz, _k, wid, _h): _event("%s dies (%s)" % [zz.kind, wid]))
	for a in (zm.squad.members if zm.squad else [p]):   # Z3c: every member's fall, with what did it
		a.died.connect(func(v, killer, wid, _h):
			var near := []
			for z in zm.zombies:
				if z.alive and z.global_position.distance_to(v.global_position) < 6.0: near.append(z.kind)
			var by: String = "-" if killer == null else ("himself" if killer == v else str(killer.get("kind") if killer.get("kind") != null else killer.display_name))
			if killer == v: self_downs += 1
			print("DIED %s round %d by %s (%s), zombies within 6 m: %s" % [v.display_name, zm.round_no, by, wid, near]))
	note_error(capture.take())
	var t := 0.0
	var round_t := 0.0
	var last_round := 0
	var was_down := {}
	var prev_rel: int = zm.relocations
	while t < minutes * 60.0 and zm.state != zm.OVER and not (zm.round_no > rounds):
		await create_timer(SAMPLE).timeout
		t += SAMPLE
		frame_ms.append(Performance.get_monitor(Performance.TIME_PROCESS) * 1000.0)
		phys_ms.append(Performance.get_monitor(Performance.TIME_PHYSICS_PROCESS) * 1000.0)
		note_error(capture.take())
		if zm.round_no != last_round:
			last_round = zm.round_no
			round_t = 0.0
		round_t += SAMPLE
		if zm.state == zm.ACTIVE and round_t > ROUND_SLOW and not slow_rounds.has(zm.round_no):
			slow_rounds.append(zm.round_no)
			var where := []
			for z in zm.zombies:
				if z.alive: where.append("%s (%.0f,%.0f) rising %.1f" % [z.kind, z.global_position.x, z.global_position.z, z.rising])
			print("SLOW ROUND %d: %.0f s, %d to spawn, alive: %s" % [zm.round_no, round_t, zm.to_spawn, where])
		var members: Array = zm.squad.members if zm.squad else [p]
		if trace_from > 0 and zm.round_no >= trace_from and fmod(round_t, 3.0) < SAMPLE * 0.5: _trace(members, round_t)
		# fighters
		for a in members:
			var down: bool = zm.squad != null and zm.squad.is_down(a)
			if down and not was_down.get(a, false):
				downs += 1
				var near := []
				for z in zm.zombies:
					if z.alive and z.global_position.distance_to(a.global_position) < 6.0: near.append(z.kind)
				print("DOWN round %d %.0f s: %s at (%.0f,%.0f), zombies within 6 m: %s, %d up" % [zm.round_no, round_t, a.display_name,
					a.global_position.x, a.global_position.z, near, zm.squad.up().size()])
			if zm.squad.is_out(a) and not was_down.get(str(a) + "out", false): bleeds += 1
			was_down[str(a) + "out"] = zm.squad.is_out(a)
			if not down and was_down.get(a, false) and a.alive: revives += 1
			was_down[a] = down
			if not is_finite(a.global_position.x) or a.global_position.y < m.kill_y + 1.0:
				failures += 1
				print("FAIL %s out of the world at %s" % [a.display_name, a.global_position])
			if not a.alive or down or zm.squad.is_out(a):
				a_track.erase(a); continue
			var tr = a_track.get(a)
			if tr == null:
				a_track[a] = [0.0, a.global_position]; continue
			tr[0] += SAMPLE
			if tr[0] >= STUCK_TIME:
				var want: bool = a.move_input.length() > 0.2
				if want and flat(a.global_position, tr[1]) < 0.6:
					var key: String = a.display_name
					if not stuck_a.has(key): stuck_a[key] = [0, Vector3.ZERO]
					stuck_a[key][0] += 1
					stuck_a[key][1] = a.global_position
				a_track[a] = [0.0, a.global_position]
		# zombies
		for z in zm.zombies:
			if not z.alive:
				z_track.erase(z); continue
			if not is_finite(z.global_position.x):
				failures += 1
				print("FAIL zombie NaN"); continue
			if z.rising > 0.0: continue
			var best := INF
			for a in members:
				if a.alive and not zm.squad.is_down(a): best = minf(best, flat(z.global_position, a.global_position))
			var zt = z_track.get(z)
			if zt == null:
				z_track[z] = [0.0, best, z.global_position]; continue
			zt[0] += SAMPLE
			if best < zt[1] - 1.0 or best < 3.0 or z._swing >= 0.0:
				z_track[z] = [0.0, best, z.global_position]; continue
			if zt[0] >= STUCK_TIME:
				if flat(z.global_position, zt[2]) < 1.5:
					var cell := "%d,%d" % [roundi(z.global_position.x / 3.0) * 3, roundi(z.global_position.z / 3.0) * 3]
					stuck_z[cell] = int(stuck_z.get(cell, 0)) + 1
				z_track[z] = [0.0, best, z.global_position]
	process_frame.disconnect(_on_frame)
	_report(t)
	load("res://game/core/edition.gd").force(-1)
	user_state.restore()
	quit(1 if failures > 0 else 0)

## A frame that took long in real time (with --fixed-fps every frame is the same game time).
func _on_frame() -> void:
	var now := Time.get_ticks_usec()
	if _last_us > 0:
		var ms := (now - _last_us) / 1000.0
		if ms > 120.0:
			var alive := 0
			var kinds := {}
			for z in zm.zombies:
				if z.alive:
					alive += 1
					kinds[z.kind] = int(kinds.get(z.kind, 0)) + 1
			var what := "round %d state %d, %d alive %s, %d pooled" % [zm.round_no, zm.state, alive, kinds, zm.zombies.size() - alive]
			# Z3c: what that frame did: resources loaded, objects made, the game's events in it
			var res := int(Performance.get_monitor(Performance.OBJECT_RESOURCE_COUNT))
			var objs := int(Performance.get_monitor(Performance.OBJECT_COUNT))
			what += " | resources %+d, objects %+d" % [res - _last_res, objs - _last_objs]
			# the engine's own clocks for the frame: far below `ms`, the time went outside the game's code
			what += " | process %.0f ms, physics %.0f ms" % [Performance.get_monitor(Performance.TIME_PROCESS) * 1000.0, Performance.get_monitor(Performance.TIME_PHYSICS_PROCESS) * 1000.0]
			var evs := _events.filter(func(e): return e[0] >= _last_us).map(func(e): return e[1])
			if not evs.is_empty(): what += " | " + ", ".join(evs)
			hitches.append([ms, what])
			print("HITCH %.0f ms: %s" % [ms, what])
	_last_us = now
	_last_res = int(Performance.get_monitor(Performance.OBJECT_RESOURCE_COUNT))
	_last_objs = int(Performance.get_monitor(Performance.OBJECT_COUNT))
	if _events.size() > 40: _events = _events.slice(-20)
	for a in (zm.squad.members if zm.squad else []):   # a member's purchases (ZombieBot.bought)
		var c = a.get_node_or_null("Autopilot")
		if c == null: c = a.get_node_or_null("Controller")
		var b = c.get("bought") if c else null
		if b is Array and b.size() > int(_bought_n.get(a, 0)):
			_event("%s buys %s" % [a.display_name, b[b.size() - 1]])
			_bought_n[a] = b.size()

var _last_res := 0
var _last_objs := 0
var _events: Array = []      # [usec, what] (the game's events, for the hitch lines)
var _bought_n := {}

func _event(what: String) -> void:
	_events.append([Time.get_ticks_usec(), what])

func _trace(members: Array, rt: float) -> void:
	var alive := 0
	var boss := ""
	for z in zm.zombies:
		if z.alive:
			alive += 1
			if z.kind == "boss": boss = " boss %.0f%%" % (100.0 * z.hp / z.max_hp)
	var who := []
	for a in members:
		var c = a.get_node_or_null("Controller")
		if not (c and c.get("task") != null): c = a.get_node_or_null("Autopilot")
		var f = c.foe if c and is_instance_valid(c.foe) else null
		who.append("%s %s hp %.0f/%.0f %s %d/%d foe %s %s near %.1f" % [a.display_name.left(5), "DOWN" if zm.squad.is_down(a) else ("OUT" if zm.squad.is_out(a) else ""),
			a.hp, a.max_hp, a.weapon.id if a.weapon else "-", a.weapon.ammo if a.weapon else 0, a.weapon.reserve if a.weapon else 0,
			f.kind if f else "-", c.task.get("kind", "") if c else "", c.near_d if c else 0.0])
	print("T r%d %3.0f s: alive %d, to spawn %d%s | %s" % [zm.round_no, rt, alive, zm.to_spawn, boss, " | ".join(who)])

var _round_start := {}
func _on_round_started(r: int) -> void:
	_round_start = {"r": r, "t": Time.get_ticks_msec(), "game_t": 0.0, "rel": zm.relocations, "downs": downs, "rev": revives,
		"spawn": zm.to_spawn}

func _on_round_ended(r: int) -> void:
	if _round_start.is_empty(): return
	var pts := []
	for a in (zm.squad.members if zm.squad else [p]):
		pts.append("%s %d" % [a.display_name.left(8), zm.purse(a)])
	round_rows.append({"r": r, "rel": zm.relocations - int(_round_start.rel), "downs": downs - int(_round_start.downs),
		"rev": revives - int(_round_start.rev), "pts": pts, "spawn": _round_start.spawn})

func _report(t: float) -> void:
	print("\n==== ZOMBIES PLAYTEST: %.0f s of game, reached round %d, state %d (OVER=%d) ====" % [t, zm.round_no, zm.state, zm.OVER])
	for row in round_rows:
		print("round %2d: zombies %3d, relocated %2d, downs %d, revives %d | %s" % [row.r, row.spawn, row.rel, row.downs, row.rev, ", ".join(row.pts)])
	print("downs %d, revives %d, bled out %d, by their own blast %d" % [downs, revives, bleeds, self_downs])
	var bought := []
	for a in zm.squad.members:
		var c = a.get_node_or_null("Controller")
		if not (c and c.get("bought") != null): c = a.get_node_or_null("Autopilot")
		bought.append("%s: %s | perks %s | guns %s" % [a.display_name, c.bought if c else "-", zm.stations.perks_of(a),
			a.weapons.map(func(w): return "%s%s" % [w.id, "+%d" % zm.ARS.pap_level(w) if zm.ARS.is_pap(w) else ""])])
	print("BUYS\n  " + "\n  ".join(bought))
	var cells := stuck_z.keys()
	cells.sort_custom(func(a, b): return stuck_z[a] > stuck_z[b])
	print("ZOMBIE STUCK CELLS (%d): %s" % [cells.size(), ", ".join(cells.slice(0, 15).map(func(c): return "%s x%d" % [c, stuck_z[c]]))])
	print("FIGHTER STUCK: %s" % [stuck_a])
	print("SLOW ROUNDS: %s" % [slow_rounds])
	print("HITCHES > 120 ms: %d%s" % [hitches.size(), "" if hitches.is_empty() else ", worst %.0f ms" % hitches.map(func(h): return h[0]).max()])
	frame_ms.sort(); phys_ms.sort()
	if not frame_ms.is_empty():
		# the monitors hold the worst frame of the last real second (the loading frame shows up as max)
		print("frame ms p50 %.1f p95 %.1f max %.1f | physics p50 %.1f p95 %.1f max %.1f" % [frame_ms[frame_ms.size() / 2], frame_ms[int(frame_ms.size() * 0.95)], frame_ms.back(),
			phys_ms[phys_ms.size() / 2], phys_ms[int(phys_ms.size() * 0.95)], phys_ms.back()])
	print("ENGINE ERRORS (%d kinds)" % errors.size())
	for e in errors: print("  x%d %s" % [errors[e], e])
	var errs := 0
	for e in errors:
		if e.begins_with("E "): errs += 1
	failures += errs
	print("ZOMBIES PLAYTEST: %s (%d failures, %d stuck zombie cells, %d slow rounds)" % ["PASS" if failures == 0 else "FAIL", failures, cells.size(), slow_rounds.size()])
