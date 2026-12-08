extends SceneTree
## G17 autoplay playtest: the game plays itself and reports what looks or behaves wrong.
##
## 1. Asset audits: every animation clip (length vs its keys, loop mode, the clips each weapon
##    animation set needs), every avatar and weapon model (surfaces without a material or texture),
##    every map (surfaces without a material).
## 2. Live matches on every map and mode: the player is driven by the bot brain (its camera still
##    renders the real player view) against 7 bots. Every 0.25 s each fighter is checked for: NaN or
##    out-of-world positions, standing in the bind pose (T-pose), a frozen pose while running, stuck
##    while roaming, stuck inside geometry, airborne too long, invisible while alive, HP out of range.
##    Engine errors and warnings are captured with a Logger. Frame and process times are recorded.
## 3. With a renderer: screenshots of the player view during each match, a close-up of a running bot
##    and a model gallery (every avatar holding a weapon of each animation set).
##
## --fixed-fps 60 makes every frame advance 1/60 s, so a slow software renderer plays the same match.
##   godot --headless --path . --fixed-fps 60 --script tools/playtest.gd -- [seconds=40] [maps=a,b]
##   xvfb-run -a -s '-screen 0 2576x1189x24' godot --path . --rendering-driver vulkan --resolution 2576x1189 \
##     --fixed-fps 60 --script tools/playtest.gd -- ar log/QA_G17/ [seconds=20] [maps=...] [gallery]
## The verdict line is "PLAYTEST: PASS (0 failures ...)"; the full report is printed and, with an
## output folder, written to playtest_report.md / .json there.

const ALL_MAPS := ["Map010_Net", "Map011_Net", "Map012_Net", "Map013_Net", "Map014_Net", "Map018_Net",
	"Map010_Net_ModeKOH", "Map011_Net_ModeKOH", "Map013_Net_ModeKOH",
	"Map015_Net_ModeBOMB", "Map016_Net_ModeBOMB", "Map017_Net_ModeBOMB"]
## One player loadout per map, so every animation set is played (primary, secondary).
const LOADOUTS := [["weapon_001", "weapon_002"], ["weapon_006", "weapon_002"], ["weapon_005", "weapon_002"],
	["weapon_004", "weapon_002"], ["weapon_003", "weapon_002"], ["weapon_007", "weapon_002"]]
const SAMPLE := 0.25            # seconds between checks
const STUCK_TIME := 6.0         # roaming without moving 0.6 m
const AIR_TIME := 4.0
const EMBED_TIME := 1.0
const FROZEN_SAMPLES := 3       # running with the same pose for this many samples in a row
const LIMB_BONES := ["Bip01 L Thigh", "Bip01 R Thigh", "Bip01 L Calf", "Bip01 R Calf",
	"Bip01 L UpperArm", "Bip01 R UpperArm", "Bip01 Spine"]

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

var capture := Capture.new()
var out_dir := ""
var seconds := 40.0
var maps: Array = ALL_MAPS
var gallery := false
var gui := false
var failures := 0
var report := {"audits": {}, "maps": [], "errors": {}}
var md: Array[String] = []
var game
var prof
var db

func line(t: String) -> void:
	print(t)
	md.append(t)

func check(ok: bool, what: String) -> void:
	line(("PASS " if ok else "FAIL ") + what)
	if not ok: failures += 1

func shot(name: String) -> String:
	if out_dir == "" or not gui: return ""
	await RenderingServer.frame_post_draw
	var img := root.get_texture().get_image()
	img.save_jpg(out_dir + name, 0.88)
	line("shot " + name)
	return name

func errors_to_report(where: String) -> Array:
	var got := capture.take()
	var out := []
	for e in got:
		# known harmless lines (AGENTS.md section 5)
		if e.contains("Lambda capture") and e.contains("was freed"): continue
		var key: String = e.substr(0, 220)
		var entry: Dictionary = report.errors.get(key, {"count": 0, "where": []})
		entry.count += 1
		if where not in entry.where and entry.where.size() < 6: entry.where.append(where)
		report.errors[key] = entry
		out.append(key)
	return out

# ---------------------------------------------------------------- audits
func audit_animations() -> void:
	var lib: AnimationLibrary = load("res://game/anim/player_anims.res")
	var padded := []      # clip length longer than its keys: the pose holds still at the end
	var cut := []         # keys past the clip length: the end of the motion never plays
	var loops := []
	for n in lib.get_animation_list():
		var a := lib.get_animation(n)
		var last := 0.0
		for i in a.get_track_count():
			var c := a.track_get_key_count(i)
			if c > 0: last = maxf(last, a.track_get_key_time(i, c - 1))
		if last <= 0.0: continue
		if a.length > last + 0.05: padded.append("%s (%.2f s of keys in %.2f s)" % [n, last, a.length])
		if last > a.length + 0.05: cut.append("%s (%.2f s of keys, plays %.2f s)" % [n, last, a.length])
		var s := String(n)
		var want_loop := s.begins_with("Idle01") or s.begins_with("Run01")
		if want_loop and a.loop_mode == Animation.LOOP_NONE: loops.append(s + " should loop")
		if (s.begins_with("Death01") or s.begins_with("Reload01")) and a.loop_mode != Animation.LOOP_NONE: loops.append(s + " should play once")
	var missing := []
	var suffixes := {}
	for wid in db.WEAPONS: suffixes[String(db.WEAPONS[wid].AnimationSuffix)] = true
	for sfx in suffixes:
		for base in ["Idle01", "Run01", "Fire01"]:
			for part in ["_UpperBody", "_LowerBody"]:
				if not lib.has_animation(base + sfx + part) and not lib.has_animation(base + "_SubmachineGuns" + part):
					missing.append(base + sfx + part)
		if not lib.has_animation("Death01" + sfx): missing.append("Death01" + sfx + " (falls back to _SubmachineGuns)")
	report.audits.animations = {"padded": padded, "cut": cut, "loops": loops, "missing": missing}
	check(padded.is_empty(), "animation clips end on their last key (%d padded, e.g. %s)" % [padded.size(), padded.slice(0, 3)])
	check(cut.is_empty(), "no clip cuts its own motion short (%d cut, e.g. %s)" % [cut.size(), cut.slice(0, 3)])
	check(loops.is_empty(), "locomotion loops, death and reload play once (%s)" % [loops.slice(0, 4)])
	line("info: weapon animation sets %s; clips without their own set: %s" % [suffixes.keys(), missing])

## Surfaces drawn with no material at all (they render flat white/grey) and material texture slots
## pointing at nothing.
func _material_problems(root_node: Node, limit := 12) -> Array:
	var bad := []
	for gi in root_node.find_children("*", "MeshInstance3D", true, false):
		var mi := gi as MeshInstance3D
		if mi.mesh == null or not mi.is_visible_in_tree(): continue
		for s in mi.mesh.get_surface_count():
			var m := mi.get_active_material(s)
			if m == null:
				bad.append("%s surface %d: no material" % [mi.name, s])
			elif m is ShaderMaterial and m.shader:
				for u in m.shader.get_shader_uniform_list():
					if u.hint == PROPERTY_HINT_RESOURCE_TYPE and String(u.hint_string).contains("Texture") and m.get_shader_parameter(u.name) == null and String(u.name) in ["main_tex", "_MainTex", "albedo", "texture_albedo"]:
						bad.append("%s surface %d: %s has no %s" % [mi.name, s, m.resource_path.get_file(), u.name])
			elif m is StandardMaterial3D and m.albedo_texture == null and m.albedo_color == Color.WHITE and m.shading_mode != BaseMaterial3D.SHADING_MODE_UNSHADED:
				bad.append("%s surface %d: plain white StandardMaterial3D" % [mi.name, s])
			if bad.size() >= limit: return bad
	return bad

func audit_models() -> void:
	var bad := {}
	for id in db.AVATARS:
		var model := String(db.AVATARS[id].Model)
		var ps = load("res://Assets/Resources/avatars/%s.prefab.scn" % model)
		if ps == null:
			bad[id] = ["model %s does not load" % model]; continue
		var n: Node = ps.instantiate()
		var p := _material_problems(n)
		if not p.is_empty(): bad[id + " (" + model + ")"] = p
		n.free()
	report.audits.avatars = bad
	check(bad.is_empty(), "every avatar surface has a material and texture (%d avatars with problems: %s)" % [bad.size(), bad.keys().slice(0, 6)])

func audit_map(map_root: Node, map_id: String) -> void:
	var p := _material_problems(map_root, 40)
	report.audits["map_" + map_id] = p
	if not p.is_empty(): line("info: %s surfaces without material/texture: %d, e.g. %s" % [map_id, p.size(), p.slice(0, 5)])

# ---------------------------------------------------------------- per-actor state
class Track:
	var pos_hist: Array = []        # [time, pos]
	var air_t := 0.0
	var embed_t := 0.0
	var travel_from := 0.0          # when the bot last started travelling (not fighting)
	var frozen := 0
	var last_sig: Array = []
	var reported := {}

func _limbs(sk: Skeleton3D) -> Array:
	var out := []
	for b in LIMB_BONES:
		var i := sk.find_bone(b)
		if i >= 0: out.append(i)
	return out

## Largest angle (rad) between the given bones' poses in two signatures.
func _sig_delta(a: Array, b: Array) -> float:
	if a.size() != b.size(): return INF
	var d := 0.0
	for i in a.size(): d = maxf(d, (a[i] as Quaternion).angle_to(b[i]))
	return d

func _embedded(actor) -> bool:
	var space: PhysicsDirectSpaceState3D = actor.get_world_3d().direct_space_state
	var cap := CapsuleShape3D.new(); cap.radius = 0.26; cap.height = 0.9
	var q := PhysicsShapeQueryParameters3D.new()
	q.shape = cap; q.collision_mask = 1
	q.transform = Transform3D(Basis.IDENTITY, actor.global_position + Vector3.UP * 1.05)
	q.exclude = [actor.get_rid()]
	return not space.intersect_shape(q, 1).is_empty()

func _flag(rec: Dictionary, tr: Track, actor, kind: String, detail: String, t: float) -> bool:
	var key: String = kind
	if tr.reported.has(key) and t - float(tr.reported[key]) < 10.0: return false
	tr.reported[key] = t
	var e := {"t": snappedf(t, 0.1), "actor": actor.display_name, "kind": kind, "detail": detail,
		"pos": str(actor.global_position.snapped(Vector3.ONE * 0.1)), "weapon": actor.weapon_id, "avatar": actor.avatar_id}
	rec.anomalies.append(e)
	rec.kinds[kind] = int(rec.kinds.get(kind, 0)) + 1
	return true

func inspect(m, rec: Dictionary, tracks: Dictionary, t: float) -> Array:
	var new_flags := []
	for actor in get_nodes_in_group("actors"):
		if not tracks.has(actor): tracks[actor] = Track.new()
		var tr: Track = tracks[actor]
		var p: Vector3 = actor.global_position
		if not p.is_finite():
			if _flag(rec, tr, actor, "nan_position", "position is not finite", t): new_flags.append([actor, "nan_position"])
			continue
		if not actor.alive:
			tr.pos_hist.clear(); tr.air_t = 0.0; tr.embed_t = 0.0; tr.frozen = 0
			continue
		if not is_finite(actor.hp) or actor.hp > actor.max_hp + 0.01 or actor.hp <= 0.0:
			_flag(rec, tr, actor, "bad_hp", "hp %.1f of %.1f while alive" % [actor.hp, actor.max_hp], t)
		if p.y < m.kill_y + 8.0:
			if _flag(rec, tr, actor, "below_world", "y %.1f, kill plane %.1f" % [p.y, m.kill_y], t): new_flags.append([actor, "below_world"])
		if not actor.is_visible_in_tree() and not actor.cloaked:
			_flag(rec, tr, actor, "invisible", "alive but hidden", t)
		# airborne for long (not a hover skill)
		if actor.is_on_floor() or (actor.hero != null and absf(actor.velocity.y) < 0.01):   # hero hover skills
			tr.air_t = 0.0
		else:
			tr.air_t += SAMPLE
			if tr.air_t >= AIR_TIME and _flag(rec, tr, actor, "airborne", "%.1f s without floor, vy %.1f" % [tr.air_t, actor.velocity.y], t):
				new_flags.append([actor, "airborne"])
		# inside level geometry
		if _embedded(actor):
			tr.embed_t += SAMPLE
			if tr.embed_t >= EMBED_TIME and _flag(rec, tr, actor, "embedded", "body inside level geometry for %.1f s" % tr.embed_t, t):
				new_flags.append([actor, "embedded"])
		else:
			tr.embed_t = 0.0
		# stuck while trying to travel (bots roaming / chasing, not fighting)
		tr.pos_hist.append([t, p])
		while tr.pos_hist.size() > 1 and t - float(tr.pos_hist[0][0]) > STUCK_TIME: tr.pos_hist.pop_front()
		var c = actor.get_node_or_null("AutoPilot")
		if c == null: c = actor.get_node_or_null("Controller")
		var travelling: bool = c != null and "state" in c and c.state != 1   # BotController FIGHT == 1
		if not travelling: tr.travel_from = t   # strafing in a fight is not travelling: the window restarts
		if travelling and t - tr.travel_from >= STUCK_TIME - SAMPLE and t - float(tr.pos_hist[0][0]) >= STUCK_TIME - SAMPLE:
			var moved := Vector2(p.x - tr.pos_hist[0][1].x, p.z - tr.pos_hist[0][1].z).length()
			if moved < 0.6 and actor.move_input.length() > 0.1:
				var walked := 0.0   # back and forth (a dithering path) vs pinned in place
				for i in range(1, tr.pos_hist.size()):
					var d: Vector3 = tr.pos_hist[i][1] - tr.pos_hist[i - 1][1]
					walked += Vector2(d.x, d.z).length()
				var why := "walked %.1f m, move_input %s vel %s speed %.1f state %s phys %s floor %s wall %s" % [walked, actor.move_input.snapped(Vector3.ONE * 0.01), actor.velocity.snapped(Vector3.ONE * 0.01),
					actor.speed(), c.state, actor.is_physics_processing(), actor.is_on_floor(), actor.is_on_wall()]
				why += " team %d target %s%s" % [actor.team, c.target.display_name if c.get("target") != null and is_instance_valid(c.target) else "-", _nearest(actor)]
				if _flag(rec, tr, actor, "stuck", "wants to move but moved %.2f m in %.0f s (%s)" % [moved, STUCK_TIME, why], t): new_flags.append([actor, "stuck"])
		# animation: bind pose and frozen run cycle
		var rig = actor.rig
		if rig == null or rig.skeleton == null: continue
		var sk: Skeleton3D = rig.skeleton
		var sig := []
		var rest_d := 0.0
		for b in _limbs(sk):
			var q: Quaternion = sk.get_bone_pose_rotation(b)
			sig.append(q)
			rest_d = maxf(rest_d, q.angle_to(sk.get_bone_rest(b).basis.get_rotation_quaternion()))
		if rest_d < 0.02 and not rig.special.begins_with("Dead"):
			if _flag(rec, tr, actor, "bind_pose", "skeleton in its rest pose (T-pose)", t): new_flags.append([actor, "bind_pose"])
		var running: bool = Vector2(actor.velocity.x, actor.velocity.z).length() > 2.5 and actor.is_on_floor() and rig.special == ""
		if running and tr.last_sig.size() == sig.size() and _sig_delta(sig, tr.last_sig) < 0.004:
			tr.frozen += 1
			if tr.frozen >= FROZEN_SAMPLES and _flag(rec, tr, actor, "frozen_run", "runs at %.1f m/s with a still pose for %.2f s" % [Vector2(actor.velocity.x, actor.velocity.z).length(), tr.frozen * SAMPLE], t):
				new_flags.append([actor, "frozen_run"])
		else:
			tr.frozen = 0
		tr.last_sig = sig
	return new_flags

## The run cycle sampled between two checks: share of 1/60 s frames in which the legs did not move
## while the fighter ran (a padded loop holds its last key for the rest of the clip).
func sample_run_holds(m, rec: Dictionary, frames := 90) -> void:
	var still := 0; var running := 0
	var last := {}
	var poses := {}
	for f in frames:
		await process_frame
		for actor in get_nodes_in_group("actors"):
			if not actor.alive or actor.rig == null: continue
			var rig = actor.rig
			if rig.lod:   # an off-screen bot poses every few frames: compare only fresh poses
				if poses.get(actor, -1) == rig.lod_poses: continue
				poses[actor] = rig.lod_poses
			var sk: Skeleton3D = rig.skeleton
			var i := sk.find_bone("Bip01 L Thigh")
			if i < 0: continue
			var q := sk.get_bone_pose_rotation(i)
			var moving: bool = Vector2(actor.velocity.x, actor.velocity.z).length() > 2.5 and actor.is_on_floor() and rig.special == ""
			if moving and last.has(actor):
				running += 1
				if q.angle_to(last[actor]) < 0.0005: still += 1
			last[actor] = q if moving else null
			if not moving: last.erase(actor)
	rec.run_frames = running
	rec.run_still_frames = still

## The closest other fighter, when one is close enough to block the way.
func _nearest(actor) -> String:
	var best = null
	var bd := 1.5
	for o in get_nodes_in_group("actors"):
		if o == actor or not o.alive: continue
		var d: float = o.global_position.distance_to(actor.global_position)
		if d < bd: best = o; bd = d
	return "" if best == null else ", %.1f m from %s (team %d)" % [bd, best.display_name, best.team]

## What a slow frame created: the effect key, scene file or name of each new subtree root.
func _added_names(added: Array) -> String:
	var names := []
	for n in added:
		if not is_instance_valid(n) or added.has(n.get_parent()): continue
		var nm: String = str(n.get_meta("fx_key", "")) if n.has_meta("fx_key") else (n.scene_file_path.get_file() if n.scene_file_path != "" else str(n.name))
		if not names.has(nm): names.append(nm)
	return ", ".join(names.slice(0, 4))

# ---------------------------------------------------------------- matches
func play_map(map_id: String, index: int) -> void:
	var rec := {"map": map_id, "anomalies": [], "kinds": {}, "shots": [], "errors": []}
	var lo: Array = LOADOUTS[index % LOADOUTS.size()]
	game.settings.map = map_id
	game.settings.mode = "Team Deathmatch"
	game.settings.bots_per_team = 4
	game.settings.kill_limit = 999
	game.settings.time_limit = seconds + 120.0
	game.settings.weapon = lo[0]; game.settings.secondary = lo[1]
	game.settings.loadout = lo.duplicate()
	var avatars: Array = db.AVATARS.keys()
	game.settings.avatar = avatars[(index * 5) % avatars.size()]
	rec.player = {"avatar": game.settings.avatar, "weapons": lo}
	errors_to_report("before " + map_id)
	var t_load := Time.get_ticks_msec()
	var m = load("res://game/match.tscn").instantiate()
	root.add_child(m)
	current_scene = m
	await process_frame
	await process_frame
	rec.load_ms = Time.get_ticks_msec() - t_load
	if m.over or m.player == null:
		check(false, map_id + " loads into a playable match")
		report.maps.append(rec)
		m.queue_free(); current_scene = null
		return
	audit_map(m.map_root, map_id)
	rec.mode = String(game.settings.mode)
	var p = m.player
	var pc = p.get_node("Controller")
	pc.autopilot = true
	var ap = load("res://game/core/bot_controller.gd").new()
	ap.name = "AutoPilot"
	p.add_child(ap)
	m.time_left = seconds + 120.0
	var tracks := {}
	var t := 0.0
	var next_sample := SAMPLE
	var shot_at := [0.25, 0.5, 0.75, 1.0].map(func(x): return x * seconds - 0.5)
	var closeup_at := seconds * 0.6
	var frame_ms: Array[float] = []
	var flag_shots := 0
	var tick := Time.get_ticks_usec()
	var draw_calls := 0
	var spikes := []
	var sum_ms := 0.0
	var nodes_was := int(Performance.get_monitor(Performance.OBJECT_NODE_COUNT))
	var added := []                 # the roots of what entered the tree this frame (names a spike)
	var on_added := func(n: Node):
		if added.size() < 200: added.append(n)
	node_added.connect(on_added)
	while t < seconds:
		await process_frame
		# the engine's own frame: from the end of this loop's work (inspection, pictures) to the next one
		var ms := (Time.get_ticks_usec() - tick) / 1000.0
		frame_ms.append(ms)
		sum_ms += ms
		var nodes_now := int(Performance.get_monitor(Performance.OBJECT_NODE_COUNT))
		if frame_ms.size() > 30 and ms > 3.0 * sum_ms / frame_ms.size() and ms > 20.0:
			spikes.append([ms, t, nodes_now - nodes_was, _added_names(added)])
		nodes_was = nodes_now
		added.clear()
		t += 1.0 / 60.0
		if not is_instance_valid(m) or m.over:
			check(false, map_id + " match kept running for the whole playtest")
			break
		if t >= next_sample:
			next_sample += SAMPLE
			var flags := inspect(m, rec, tracks, t)
			for e in errors_to_report(map_id): rec.errors.append("%.1f s: %s" % [t, e])
			for f in flags:
				if flag_shots < 3 and gui:
					flag_shots += 1
					var nm := await closeup(m, f[0], "%s_flag_%s_%d.jpg" % [map_id, f[1], flag_shots])
					if nm != "": rec.shots.append(nm)
		if not shot_at.is_empty() and t >= shot_at[0]:
			shot_at.pop_front()
			draw_calls = maxi(draw_calls, RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME))
			var nm := await shot("%s_view_%d.jpg" % [map_id, 4 - shot_at.size()])
			if nm != "": rec.shots.append(nm)
		if closeup_at > 0.0 and t >= closeup_at:
			closeup_at = -1.0
			var subject = _runner_near(m)
			if subject:
				var nm := await closeup(m, subject, "%s_closeup.jpg" % map_id)
				if nm != "": rec.shots.append(nm)
			await sample_run_holds(m, rec)
			t += 90.0 / 60.0
			next_sample = t + SAMPLE
		tick = Time.get_ticks_usec()
	node_added.disconnect(on_added)
	rec.player_kd = [p.kills, p.deaths]
	rec.score = m.score.duplicate()
	var kills := 0
	var shots := 0
	for a in get_nodes_in_group("actors"):
		kills += a.kills
		for w in a.weapons: shots += w.shots
	rec.kills = kills
	rec.shots_fired = shots
	frame_ms.sort()
	if not frame_ms.is_empty():
		rec.frame_ms = {"avg": snappedf(_avg(frame_ms), 0.01), "p95": snappedf(frame_ms[int(frame_ms.size() * 0.95)], 0.01), "max": snappedf(frame_ms[-1], 0.01)}
	spikes.sort_custom(func(x, y): return x[0] > y[0])
	rec.spikes = spikes.slice(0, 5).map(func(x): return "%.0f ms at %.1f s (%+d nodes%s)" % [x[0], x[1], x[2], (": " + x[3]) if x[3] != "" else ""])
	rec.spike_count = spikes.size()
	rec.draw_calls = draw_calls
	rec.nodes = int(Performance.get_monitor(Performance.OBJECT_NODE_COUNT))
	report.maps.append(rec)
	var hard := 0
	for k in ["nan_position", "bind_pose", "frozen_run", "below_world"]: hard += int(rec.kinds.get(k, 0))
	line("MAP %s (%s) player %s %s: kills %d, score %s, anomalies %s, errors %d, frame ms %s, load %d ms, run frames still %d/%d" % [
		map_id, rec.mode, rec.player.avatar, lo, kills, rec.score, rec.kinds, rec.errors.size(),
		rec.get("frame_ms", {}), rec.load_ms, rec.get("run_still_frames", 0), rec.get("run_frames", 0)])
	if not rec.spikes.is_empty(): line("   %d frame spikes, worst: %s" % [rec.spike_count, ", ".join(rec.spikes)])
	for e in rec.anomalies.slice(0, 8): line("   %s" % e)
	for e in rec.errors.slice(0, 6): line("   err " + e)
	check(hard == 0, map_id + " no fighter is in a T-pose, a frozen run, NaN or below the world")
	# a short (picture) run may end before the first kill; then the shots show the fight
	check(kills > 0 if seconds >= 30.0 else shots > 0, map_id + " the fighters fight (%d kills, %d shots in %.0f s)" % [kills, shots, seconds])
	m.queue_free()
	current_scene = null
	for i in 4: await process_frame
	errors_to_report("unload " + map_id)

func _avg(a: Array) -> float:
	var s := 0.0
	for x in a: s += x
	return s / maxf(1.0, a.size())

func _runner_near(m):
	var best = null
	var best_d := INF
	var eye: Vector3 = m.player.global_position
	for a in get_nodes_in_group("actors"):
		if a == m.player or not a.alive: continue
		var sp := Vector2(a.velocity.x, a.velocity.z).length()
		var d: float = a.global_position.distance_to(eye) - (20.0 if sp > 2.0 else 0.0)
		if d < best_d: best_d = d; best = a
	return best

## A side camera 3.6 m from the fighter for one shot (the player's camera is put back after).
func closeup(m, subject, name: String) -> String:
	if not gui or out_dir == "": return ""
	var pc = m.player.get_node("Controller")
	var cam := Camera3D.new()
	cam.fov = 50.0
	m.add_child(cam)
	var c: Vector3 = subject.global_position + Vector3.UP * 1.0
	var side: Vector3 = subject.global_basis.x.normalized()
	var from: Vector3 = c + side * 3.0 + (-subject.global_basis.z) * 1.6 + Vector3.UP * 0.4
	cam.look_at_from_position(from, c)
	cam.current = true
	await process_frame
	var nm := await shot(name)
	cam.queue_free()
	if pc and pc.cam: pc.cam.current = true
	return nm

# ---------------------------------------------------------------- gallery
## Every avatar standing in a row, each holding a weapon of a different animation set, in idle and
## mid-run (left: idle, right: run), lit like a match. One picture per 8 avatars.
func model_gallery() -> void:
	if not gui or out_dir == "": return
	var ids: Array = db.AVATARS.keys()
	var sets := ["weapon_001", "weapon_006", "weapon_005", "weapon_004", "weapon_003", "weapon_007", "weapon_002"]
	var stage := Node3D.new()
	root.add_child(stage)
	current_scene = stage
	var env := WorldEnvironment.new(); env.environment = Environment.new()
	env.environment.background_mode = Environment.BG_COLOR
	env.environment.background_color = Color(0.32, 0.36, 0.42)
	env.environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.environment.ambient_light_color = Color(0.72, 0.72, 0.78)
	env.environment.ambient_light_energy = 0.9
	env.environment.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	env.environment.tonemap_exposure = 0.9; env.environment.tonemap_white = 2.5
	stage.add_child(env)
	var sun := DirectionalLight3D.new(); sun.rotation_degrees = Vector3(-55, 35, 0); sun.light_energy = 0.55
	stage.add_child(sun)
	var cam := Camera3D.new(); cam.fov = 30.0
	stage.add_child(cam)
	cam.current = true
	var page := 0
	for start in range(0, ids.size(), 8):
		var rigs := []
		for k in range(start, mini(start + 8, ids.size())):
			for run in 2:
				var r = load("res://game/core/rig.gd").new()
				stage.add_child(r)
				r.setup(String(db.AVATARS[ids[k]].Model))
				var wd: Dictionary = db.WEAPONS[sets[k % sets.size()]]
				r.set_suffix(String(wd.AnimationSuffix))
				r.play("run" if run == 1 else "idle", false, false, false, 1.0)
				var col := k - start
				r.position = Vector3((col - 3.5) * 1.6 + (0.45 if run == 1 else -0.45), 0, 0)
				r.rotation.y = PI + (0.6 if run == 1 else 0.0)
				rigs.append(r)
				var wp: String = game.prefab_path("weapons", wd.Model)
				if wp != "" and ResourceLoader.exists(wp):
					r.mount_weapon(load(wp).instantiate())
		cam.look_at_from_position(Vector3(0, 1.4, 15.5), Vector3(0, 1.0, 0))
		for i in 20: await process_frame
		await shot("gallery_%d.jpg" % page)
		page += 1
		for r in rigs: r.queue_free()
		await process_frame
	stage.queue_free()
	current_scene = null
	await process_frame

# ---------------------------------------------------------------- main
func _initialize() -> void:
	OS.add_logger(capture)
	var args := OS.get_cmdline_user_args()
	for a in args:
		if a.ends_with("/"): out_dir = a
		elif a.begins_with("seconds="): seconds = maxf(5.0, float(a.get_slice("=", 1)))
		elif a.begins_with("maps="): maps = Array(a.get_slice("=", 1).split(",", false))
		elif a == "gallery": gallery = true
	gui = DisplayServer.get_name() != "headless"
	if out_dir != "": DirAccess.make_dir_recursive_absolute(out_dir)
	if args.has("ar"):
		TranslationServer.set_locale("ar")
		root.set_layout_direction(Window.LAYOUT_DIRECTION_RTL)
	await process_frame
	game = root.get_node("Game"); prof = root.get_node("Profile")
	db = load("res://game/data/db.gd")
	var state = load("res://tools/test_state.gd").new(self)
	state.reset_fixture()
	prof.level = 24          # bots draw their gear from the player's level: a varied field
	line("# Playtest %s — %s %s, %s, %.0f s per map" % [Time.get_datetime_string_from_system(), RenderingServer.get_current_rendering_driver_name(),
		RenderingServer.get_video_adapter_name(), "renderer" if gui else "headless", seconds])
	line("## Audits")
	audit_animations()
	audit_models()
	errors_to_report("audits")
	if gallery:
		line("## Model gallery")
		await model_gallery()
	line("## Matches")
	for i in maps.size():
		await play_map(String(maps[i]), i)
	line("## Engine errors and warnings (deduplicated)")
	var keys: Array = report.errors.keys()
	keys.sort_custom(func(x, y): return report.errors[x].count > report.errors[y].count)
	for k in keys.slice(0, 40): line("- x%d %s  [%s]" % [report.errors[k].count, k, ", ".join(report.errors[k].where)])
	state.restore()
	line("PLAYTEST: %s (%d failures; %d maps; %d distinct engine messages)" % ["PASS" if failures == 0 else "FAIL", failures, maps.size(), keys.size()])
	if out_dir != "":
		var f := FileAccess.open(out_dir + "playtest_report.md", FileAccess.WRITE)
		f.store_string("\n".join(md) + "\n")
		f = FileAccess.open(out_dir + "playtest_report.json", FileAccess.WRITE)
		f.store_string(JSON.stringify(report, "\t"))
	quit(1 if failures else 0)
