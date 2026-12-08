class_name TrainRange
extends Node
## Shooting Range controller (original TrainEnemyTriggerScript + TrainEnemyConfig).
## 6 stages of StageTime seconds; each stage spawns targets every EnemyInterval up to MaxCount on the
## near/middle/far rows, puts two rotating training weapons on the pedestals, and keeps an energy meter
## that drains (DecreaseSpeed per score level) and multiplies the score x1..x3.

const DECREASE_GRACE := 0.5            # m_fDecreaseScoreFromLastKill
const MAX_SCORE_LEVEL := 3
const PICKUP_RADIUS := 2.5
## TrainEnemySpawnScript.m_fWidth from CoMHalo_Map_Train.unity (row root -> point -> width)
const WIDTHS := {
	"EnemySpawnPt_NearRoot": {"EnemySpawnPt0": 20.0, "EnemySpawnPt1": 20.0, "EnemySpawnPt1_1": 20.0, "EnemySpawnPt1_2": 20.0, "EnemySpawnPt2": 20.0, "EnemySpawnPt3": 20.0},
	"EnemySpawnPt_MiddleRoot": {"EnemySpawnPt1": 20.0, "EnemySpawnPt2": 8.0, "EnemySpawnPt3": 8.0, "EnemySpawnPt4": 20.0, "EnemySpawnPt4_1": 20.0, "EnemySpawnPt4_2": 20.0, "EnemySpawnPt5": 20.0, "EnemySpawnPt6": 20.0},
	"EnemySpawnPt_FarRoot": {"EnemySpawnPt0": 4.0, "EnemySpawnPt1": 8.0, "EnemySpawnPt2": 16.0, "EnemySpawnPt3": 13.0, "EnemySpawnPt3_1": 15.0, "EnemySpawnPt3_2": 12.0, "EnemySpawnPt4": 3.0, "EnemySpawnPt5": 1.0, "EnemySpawnPt6": 15.0},
}
const ROW_ROOTS := {1: "EnemySpawnPt_NearRoot", 2: "EnemySpawnPt_MiddleRoot", 3: "EnemySpawnPt_FarRoot"}
const PEDESTALS := [["WeaponSpawnPt1", "WeaponSpawnPt3"], ["WeaponSpawnPt2", "WeaponSpawnPt4"]]

var match_node
var difficulty := "Normal"
var cfg := {}
var rows := {}                 # 1..3 -> [[Node3D, width], ...]
var pedestal_nodes := [[], []]
var targets := []
var pickups := []              # [{node, weapon}]
var elapsed := 0.0
var stage := -1
var _spawn_t := 0.0
var energy := 0.0              # m_fCurScore
var level := 1                 # m_iCurScoreLevel
var total := 0.0               # m_fCurTotalScore
var decrease := 5.0
var last_kill := 0.0
var hits := 0
var complete := false

func setup(p_match, p_difficulty: String) -> void:
	match_node = p_match
	difficulty = p_difficulty if DB.TRAIN.has(p_difficulty) else "Normal"
	cfg = DB.TRAIN[difficulty]
	var map_root: Node3D = match_node.map_root
	for row in ROW_ROOTS:
		rows[row] = []
		var root := map_root.find_child(ROW_ROOTS[row], true, false)
		if root == null: continue
		for c in root.get_children():
			var w: float = WIDTHS[ROW_ROOTS[row]].get(String(c.name), 4.0)
			rows[row].append([c, w])
	for g in 2:
		for nm in PEDESTALS[g]:
			var n := map_root.find_child(nm, true, false)
			if n: pedestal_nodes[g].append(n)
	last_kill = 0.0

func time_left() -> float:
	return maxf(0.0, float(cfg.total_time) - elapsed)

func energy_fraction() -> float:
	return clampf(energy / float(cfg.max_energy), 0.0, 1.0)

func _process(delta: float) -> void:
	if complete or match_node == null or match_node.over or get_tree().paused: return
	elapsed += delta
	_spawn_t += delta
	if elapsed >= float(cfg.total_time):
		complete = true
		match_node.end_training(true)
		return
	if elapsed - last_kill > DECREASE_GRACE:
		energy -= decrease * delta
		if energy <= 0.0:
			energy = 0.0; level = 1
	var st := mini(int(elapsed / float(cfg.stage_time)), cfg.stages.size() - 1)
	if st > stage: _begin_stage(st)
	var info: Dictionary = cfg.stages[stage]
	targets = targets.filter(func(t): return is_instance_valid(t) and not t.is_queued_for_deletion())
	var alive := targets.filter(func(t): return not t._falling).size()
	if _spawn_t > float(info.interval) and alive < int(info.max):
		_spawn_t = 0.0
		_spawn_target(info)
	_check_pickups(delta)

func _begin_stage(st: int) -> void:
	stage = st
	for t in targets:
		if is_instance_valid(t): t.queue_free()
	targets.clear()
	for p in pickups:
		if is_instance_valid(p.node): p.node.queue_free()
	pickups.clear()
	var ws: Array = cfg.stages[st].weapons.duplicate()
	ws = ws.filter(func(w): return DB.WEAPONS.has(w))
	if ws.is_empty(): return
	ws.shuffle()
	var pair := [ws[0], ws[0] if ws.size() == 1 else ws[1]]
	for g in 2:
		for n in pedestal_nodes[g]: _add_pickup(n, pair[g])
	if match_node.hud: match_node.hud.show_notice("STAGE %d" % (st + 1))

func _add_pickup(at: Node3D, wid: String) -> void:
	var p := Game.prefab_path("weapons", DB.WEAPONS[wid].Model)
	if p == "": return
	var holder := Node3D.new()
	match_node.add_child(holder)
	holder.global_position = at.global_position
	var m: Node3D = load(p).instantiate()
	for a in m.find_children("*", "AudioStreamPlayer3D", true, false): a.queue_free()
	holder.add_child(m)
	m.scale = Vector3.ONE * 0.85
	var light := OmniLight3D.new(); light.light_color = Color(0.4, 0.8, 1.0); light.omni_range = 2.5; light.light_energy = 1.2
	holder.add_child(light)
	pickups.append({"node": holder, "weapon": wid})

func _check_pickups(delta: float) -> void:
	var pl: Actor = match_node.player
	for i in range(pickups.size() - 1, -1, -1):
		var p: Dictionary = pickups[i]
		if not is_instance_valid(p.node): pickups.remove_at(i); continue
		p.node.rotate_y(delta * TAU * 0.5)   # iTween RotateBy y=1 loop
		if pl and pl.alive and pl.global_position.distance_to(p.node.global_position) < PICKUP_RADIUS:
			_give_weapon(pl, p.weapon)
			p.node.queue_free()
			pickups.remove_at(i)

func _give_weapon(pl: Actor, wid: String) -> void:
	pl.loadout_ids = [wid]
	pl.equip(wid)
	pl.zoomed = false
	Sfx.play2d(match_node, "UI_weapon_equip", -4.0)
	if match_node.hud: match_node.hud.show_notice(DB.WEAPONS[wid].TextName)

func _spawn_target(info: Dictionary) -> void:
	var type: int = info.types[randi() % info.types.size()]
	var row: int = info.rows[randi() % info.rows.size()]
	var pts: Array = rows.get(row, [])
	if pts.is_empty(): return
	var pick: Array = pts[randi() % pts.size()]
	var node: Node3D = pick[0]
	var w: float = pick[1]
	var c := node.global_position
	var b := Vector2(c.x - w * 0.5, c.x + w * 0.5)
	var t := TrainTarget.new()
	match_node.add_child(t)
	t.global_position = Vector3(randf_range(b.x, b.y), c.y, c.z)
	var cfg_e: Dictionary = cfg.enemies.get(str(type), cfg.enemies.get(type, {"hp": 120, "score": 20, "energy": 12}))
	var face: Vector3 = match_node.player.global_position if match_node.player else c + Vector3(0, 0, -10)
	t.setup(type, cfg_e, b, face)
	t.destroyed.connect(_on_destroyed)
	targets.append(t)

func _on_destroyed(t, sc: float, en: float) -> void:
	hits += 1
	last_kill = elapsed
	energy += en
	total += sc * level
	if match_node.hud: match_node.hud.show_notice("+%d" % int(sc * level))
	var dec: Array = cfg.decrease
	decrease = dec[level] if dec.size() > level else 5.0
	if energy >= float(cfg.max_energy):
		if level >= MAX_SCORE_LEVEL:
			energy = float(cfg.max_energy)
		else:
			level += 1
			energy = float(cfg.max_energy) * 0.3
			Sfx.play2d(match_node, "Vox_DoubleKill" if level == 2 else "Vox_TripleKill", -3.0)
