class_name HeroSkills
extends Node
## Hero (Profession) skills and passives. Active skills are SkillConfig IndividualSkills (one value
## each, unlocked by the hero armour level, SkillConfig order = HUD buttons 2 and 3); the passives
## are the AvtLevel / CheckAvatarSpecialProperty checks in Player.cs. Where the shipped code and the
## in-game descriptions disagree, the code is followed (see README_AR, G7c-2).

const TURRET_FREQ := 270.0                 # MiscConfig AutoFireAttackFreq
const TOWER_DMG_LV4 := 2.0                 # SpecialSkillAutomaticFireEngineer: m_TowerDamage += 2 at AvtLevel 4
const DRONE_OFFSETS := [Vector3(-0.87, 2.85, 1.25), Vector3(0.33, 2.85, 1.25), Vector3(-1.19, 0.77, 0.76), Vector3(0.81, 0.77, 0.76)]
const DRONE_FIRE_T := 1.0                  # SpecialSkillEngineer.m_fTime1
const DRONE_DAMAGE := 800.0
const FANATIC_TIME := 10.0                 # SpecialSkillAvatar013
const FANATIC_HP_COST := 0.2
const FANATIC_KILL_HEAL := 0.35
const SPIN_TIME := 3.0                     # SpecialSkillAvatar014 (description: 5 s)
const SPIN_RADIUS := 4.0
const DOLL_SPEED := 50.0                   # DollItem / dash speed
const DOLL_RANGE := 20.0
const THROW_EVENT := 0.55                  # Throw01_HandGun_UpperBody event 1.1 s at speed 2
const DASH_MAX := 0.5

var a: Actor
var prof := ""
var lvl := 0
var slots := []          # [{type, last, cd, lock, lock_len}]
var _t := 0.0
var _speed_buffs := []   # [[value, time left]] (Player.AddWalkSpeedBuff)
var fanatic_t := 0.0
var spin_t := 0.0
var _spin_tick := 0.0
var _spin_dmg := 0.0
var busy := ""           # "throw" / "dash": the ninja is in PlayerNinjaAssassinateState
var _busy_t := 0.0
var _dash_to := Vector3.ZERO
var _doll_target := Vector3.ZERO
var towers: Array = []
var drones: Array = []
var _drone_t := -1.0
var clones: Array = []
# Engi whisperer
var hover := ""          # SkillRollProtoss: "rise" / "glide" / "land"
var _hover_vy := 0.0
var assault_t := 0.0
var transform_t := 0.0   # Transform: invulnerable while > 0
var _cannon_t := -1.0
var _buff_victim = null
var _buff := 1.0
var _buff_t := -10.0
# Pumpkin knight
var _flame := false      # the doll/dash belongs to Flame dash (110), not Teleport (106)
var pumpkins: Array = []
const HOVER_RISE := 15.3                   # PlayerRollState_Protoss.YStartSpeed
const HOVER_GRAVITY := 9.81 * 2.5          # Physics.gravity x 2.5
const ASSAULT_TIME := 5.0                  # SpecialSkillProtossQiFangQiangGong
const ASSAULT_RATE := 6.0                  # energy restore interval / 6
const TRANSFORM_TIME := 3.0                # SpecialSkillProtossFuChouTianShi
const CANNON_EVENT := 0.467                # Skill_Protoss: ProtossThrowEnergyShell
const PUMPKIN_OFFSETS := [Vector3(-1.8, 1.7, -0.55), Vector3(1.78, 1.82, -0.12)]

func setup(actor: Actor, p: String, level: int) -> void:
	a = actor; prof = p; lvl = level
	slots.clear()
	for k in DB.HERO_SKILLS:
		var d: Dictionary = DB.HERO_SKILLS[k]
		if d.Prof == p and int(d.AvatarLevel) <= level:
			slots.append({"type": str(k), "last": -100.0, "cd": _cd(str(k), d), "lock": 0.0, "lock_len": 0.0})

## Skill.CDInterval, with the Lv 6 reductions coded in SpecialSkillGingerManSkill01 (-5 s),
## SpecialSkillSpiderRobot (-5 s) and SpecialSkillRemoteAircraft (-10 s).
func _cd(t: String, d: Dictionary) -> float:
	var cd := float(d.CD)
	if lvl >= 6:
		match t:
			"114", "112": cd -= 5.0
			"113": cd -= 10.0
	return cd

func count() -> int: return slots.size()
func info(i: int) -> Dictionary: return DB.HERO_SKILLS[slots[i].type]
func slot_of(t: String) -> int:
	for i in slots.size():
		if slots[i].type == t: return i
	return -1

# ---------------------------------------------------------------- cooldowns (Skill.CanUse / HUD)
func cd_factor(i: int) -> float:
	if i >= slots.size(): return 1.0
	var s: Dictionary = slots[i]
	var f := clampf((_t - s.last) / maxf(0.01, s.cd), 0.0, 1.0)
	if _t < s.lock: f = minf(f, 1.0 - (s.lock - _t) / maxf(0.01, s.lock_len))
	return f

func ready(i: int) -> bool:
	return i < slots.size() and _t - slots[i].last > slots[i].cd and _t >= slots[i].lock

## Hola_GameUI_ForUser: using one skill locks the other ready buttons for 3 s.
func lockout(i: int, secs: float) -> void:
	if i < slots.size() and ready(i):
		slots[i].lock = _t + secs; slots[i].lock_len = secs

## Skill.KillCD: kills that reset the hero skills (Sarutobi / Pumpkin knight / Sniper lv 6...).
func reset_cds() -> void:
	for s in slots:
		s.last = -100.0; s.lock = 0.0

func can_use(i: int) -> bool:
	if not ready(i) or not a.alive or busy != "" or spin_t > 0.0 or hover != "" or transform_t > 0.0 or _cannon_t >= 0.0: return false
	if manual_type != "" or _cake_t >= 0.0: return false
	match slots[i].type:
		"109": return assault_t <= 0.0          # not while Assault runs
		"111", "114", "115": return _grounded()
		"117", "113": return true
		"112": return _grounded() and _free_dir(4.0, [45.0, -45.0, 135.0, -135.0]).size() > 0
		"120": return _free_dir(4.0, [0.0, -90.0, -180.0, -270.0]).size() > 0
		"107": return _grounded() and _free_dir(4.0, [45.0, -45.0, 135.0, -135.0]).size() >= 2
		"105": return true
	return true

## N4 LAN: the host uses a hero skill and every machine plays it ("hskill"); a player's machine plays
## it when the host says so (Net.applying), whatever its own state shows. Its effects run here with
## Net.applying off: the host deals their damage.
func use(i: int) -> bool:
	var forced := Net.is_client() and Net.applying and i >= 0 and i < slots.size() and a.alive
	if not forced and not can_use(i): return false
	if forced: Net.applying = false
	var s: Dictionary = slots[i]
	s.last = _t
	var d: Dictionary = DB.HERO_SKILLS[s.type]
	match s.type:
		"120": _autoturrets(d)
		"103": _drones()
		"104": _fanaticism()
		"105": _storm_fury(d)
		"106": _teleport()
		"107": _replication()
		"108": _assault()
		"109": _transform()
		"110": _flame_dash()
		"111": _pumpkin_missiles()
		"114": _ginger_assault()
		"115": _cake_mines()
		"116": _mark()
		"117": _strafe(d)
		"118": _sniper_shield(d)
		"112": _spider()
		"113": _aircraft()
		"119": _bombing(d)
	if _net_host(): Net.send_event("hskill", [a.net_index, i])
	return true

func _net_host() -> bool:
	return Net.in_match and Net.is_host() and a.world != null and a.world.get("net_match") == true

## N4 LAN: hero skill objects get their owner's next net_key (SkillSet._track), so "idie" finds them.
func _track(it: SkillItem) -> void:
	if a.skills: a.skills._track(it)

## `n` free directions for a skill the host already allowed (a forced use may find fewer here).
func _dirs(check: float, angles: Array, n: int) -> Array:
	var out := _free_dir(check, angles)
	for ang in angles:
		if out.size() >= n: break
		out.append(_fwd().rotated(Vector3.UP, -deg_to_rad(float(ang))))
	return out

# ---------------------------------------------------------------- passives (Player.cs)
func speed_mul() -> float:
	var m := 1.0
	for b in _speed_buffs: m += b[0]
	return m

func add_speed_buff(v: float, secs: float) -> void:
	_speed_buffs.append([v, secs])

## Fanaticism halves the fire interval (SpecialSkillAvatar013: m_fFireInterval * 0.5).
func fire_interval_mul() -> float:
	return 0.5 if fanatic_t > 0.0 else 1.0

func blocks_fire() -> bool:
	if controlled_unit() != null: return true   # the hero stands still while steering a unit
	return spin_t > 0.0 or busy != "" or hover == "rise" or hover == "land" or transform_t > 0.0 or _cannon_t >= 0.0

## Engi whisperer: Assault restores weapon energy six times faster.
func energy_rate_mul() -> float:
	return ASSAULT_RATE if assault_t > 0.0 else 1.0

## Transform: immune to all damage (Player.OnHit returns null).
func invulnerable() -> bool:
	return transform_t > 0.0

## WeaponProtossBuff (Engi whisperer Lv 2): +10 % per tracer hit on the same enemy within 2 s of
## the first hit; another enemy starts over at x1.
func protoss_buff(victim) -> float:
	if not (prof == "5" and lvl >= 2): return 1.0
	if victim == _buff_victim and _t - _buff_t < 2.0:
		_buff += 0.1
	else:
		_buff_victim = victim; _buff = 1.0; _buff_t = _t
	return _buff

## Fireowl Breaker Lv 2: critical hit chance +15 %.
func crit_bonus() -> float:
	if prof == "9": return 0.3   # Player.CalcCritProbability: Avatar_020 crits 30 % (instead of the handgun bonus)
	return 0.15 if prof == "3" and lvl >= 2 else 0.0

## The Hunter's crossbow does not get the handgun-level crit bonus.
func handgun_crit() -> bool:
	return prof != "9"

## Player.KillOther.
func on_kill() -> void:
	if prof == "2" and lvl >= 2: a.shield = a.max_shield                     # shield fully restored
	if prof == "2" and fanatic_t > 0.0: a.heal(a.max_hp * FANATIC_KILL_HEAL)   # Fanaticism
	if prof == "4" and lvl >= 6: reset_cds()                                   # Sarutobi Lv 6
	if prof == "6" and lvl >= 6: reset_cds()                                   # Pumpkin knight Lv 6
	if prof == "9" and lvl >= 4: reset_cds()                                   # Hunter Lv 4 (any kill, as coded)
	if prof == "10" and lvl >= 6: reset_cds()                                  # Sniper Lv 6

## Player.OnHit, shield just broke: Fireowl Assault Lv 4 runs 40 % faster for 3 s.
func on_shield_break() -> void:
	if prof == "2" and lvl >= 4: add_speed_buff(0.4, 3.0)

## Player.OnCreateDamage: Fireowl Breaker Lv 4 heals 20 % of the weapon damage dealt.
func on_dealt(amount: float, wid: String) -> void:
	if prof == "3" and lvl >= 4 and DB.WEAPONS.has(wid): a.heal(amount * 0.2)

func on_death() -> void:
	fanatic_t = 0.0; spin_t = 0.0; _speed_buffs.clear()
	hover = ""; assault_t = 0.0; transform_t = 0.0; _cannon_t = -1.0
	_ginger_t = -1.0; _cake_t = -1.0; _mark_ev = -1.0; manual_type = ""
	var board := a.get_node_or_null("GingerBoard")
	if board: board.queue_free()
	if is_instance_valid(craft): craft.queue_free()
	if is_instance_valid(sniper_shield): sniper_shield.die()
	if is_instance_valid(remote) and not remote.dead: remote.die()
	remote = null
	for pk in pumpkins:
		if is_instance_valid(pk): pk.queue_free()
	pumpkins.clear()
	_end_busy()
	a.rig.stop_special()
	for c in clones:
		if is_instance_valid(c): c.queue_free()
	clones.clear()
	for dr in drones:
		if is_instance_valid(dr): dr.queue_free()
	drones.clear()

# ---------------------------------------------------------------- per frame
func _process(delta: float) -> void:
	_t += delta
	for b in _speed_buffs: b[1] -= delta
	_speed_buffs = _speed_buffs.filter(func(b): return b[1] > 0.0)
	if fanatic_t > 0.0: fanatic_t -= delta
	if assault_t > 0.0: assault_t -= delta
	if transform_t > 0.0:
		transform_t -= delta
		if transform_t <= 0.0: _transform_release()
	if _ginger_t >= 0.0: _ginger_update(delta)
	if _cake_t >= 0.0:
		_cake_t += delta
		if _cake_t >= CAKE_EVENT: _throw_cakes()
	if _mark_ev >= 0.0:
		_mark_ev += delta
		if _mark_ev >= MARK_EVENT: _throw_flare()
	_mark_update(delta)
	if _cannon_t >= 0.0:
		_cannon_t += delta
		if _cannon_t >= CANNON_EVENT: _throw_cannon()
	if spin_t > 0.0: _spin(delta)
	if _drone_t >= 0.0: _update_drones(delta)
	if busy == "throw":
		_busy_t += delta
		if _busy_t >= THROW_EVENT: _throw_doll()

## Movement taken over by a skill (the ninja dash). Returns true while it is.
func override_move(delta: float) -> bool:
	if hover != "": return _hover_move(delta)
	if busy == "gdash": return _ginger_dash(delta)
	if busy == "fly":
		_busy_t += delta
		if _busy_t >= _doll_fly_time: _land_doll()
		return false
	if busy != "dash": return false
	_busy_t += delta
	var to := _dash_to - a.global_position
	if to.length() < 1.0 or _busy_t > DASH_MAX:
		_end_busy(); return false
	a.velocity = to.normalized() * DOLL_SPEED
	a.move_and_slide()
	return true

# ---------------------------------------------------------------- helpers
func _world() -> Node: return a.world if a.world else a.get_parent()
func _fwd() -> Vector3: return Vector3(-sin(a.aim_yaw), 0.0, -cos(a.aim_yaw))

func _grounded() -> bool:
	if a.net_puppet:   # N4 LAN: the network places him (no move_and_slide here): look for the floor
		var from := a.global_position + Vector3.UP * 0.2
		var q := PhysicsRayQueryParameters3D.create(from, from + Vector3.DOWN * 0.8, 1 | 4, [a.get_rid()])
		return not a.get_world_3d().direct_space_state.intersect_ray(q).is_empty()
	return a.is_on_floor()

## First directions (degrees from forward, clockwise positive like Unity) where a 0.4 m sphere can
## travel `check` m (SpecialSkill*.CanUse); returns the free unit vectors in that order.
func _free_dir(check: float, angles: Array) -> Array:
	var sh := SphereShape3D.new(); sh.radius = 0.4
	var p := PhysicsShapeQueryParameters3D.new()
	p.shape = sh
	p.collision_mask = 1 | 4
	p.exclude = [a.get_rid()]
	var space := a.get_world_3d().direct_space_state
	var out := []
	for ang in angles:
		var dir := _fwd().rotated(Vector3.UP, -deg_to_rad(float(ang)))
		p.transform = Transform3D(Basis(), a.global_position + Vector3.UP * 0.41)
		p.motion = dir * check
		var r := space.cast_motion(p)
		if r.size() > 0 and r[0] >= 1.0: out.append(dir)
	return out

func _enemies() -> Array:
	return a.get_tree().get_nodes_in_group("actors").filter(func(x): return x.alive and Factions.hostile(x, a))

func _los(from: Vector3, to: Vector3) -> bool:
	var q := PhysicsRayQueryParameters3D.create(from, to, 1, [a.get_rid()])
	return a.get_world_3d().direct_space_state.intersect_ray(q).is_empty()

func _prefab(name: String) -> Node3D:
	var ps := load("res://Assets/Resources/skilleffect/%s.prefab.scn" % name) as PackedScene
	if ps == null: return null
	var n: Node3D = ps.instantiate()
	SkillItem.prep_prefab(n)
	LegacyAnim.dress(n, "skilleffect/" + name)
	for b in n.find_children("*", "CollisionObject3D", true, false):
		b.collision_layer = 0; b.collision_mask = 0
		if b is RigidBody3D: b.freeze = true
	return n

## Nodes freed after `secs` (TimerDestroyScript).
func _expire(n: Node, secs: float) -> void:
	var tm := Timer.new()
	tm.one_shot = true; tm.wait_time = secs; tm.autostart = true
	tm.timeout.connect(n.queue_free)
	n.add_child(tm)

# ---------------------------------------------------------------- 120 Autoturrets (Guardian X-78 Lv 2)
func _autoturrets(d: Dictionary) -> void:
	for t in towers:
		if is_instance_valid(t) and not t.dead: t.die()
	towers.clear()
	var dir: Vector3 = _dirs(4.0, [0.0, -90.0, -180.0, -270.0], 1)[0]
	var dmg := float(d.DamageValue) + (TOWER_DMG_LV4 if lvl >= 4 else 0.0)
	for k in 3:
		var t := SkillTurret.new()
		t.attack_interval = 60.0 / TURRET_FREQ
		t.wid = "skill_120"
		_world().add_child(t)
		t.global_position = a.global_position + dir * float(k + 1)
		t.rotation.y = a.aim_yaw + PI
		t.build(a, float(d.Hp), dmg)
		_track(t)
		t.destroyed.connect(_on_tower_destroyed)
		towers.append(t)

## SkillTowerScript.CheckDestroyAllTowers: one engineer turret down takes the others with it.
func _on_tower_destroyed() -> void:
	var l := towers
	towers = []
	for t in l:
		if is_instance_valid(t) and not t.dead: t.die()

# ---------------------------------------------------------------- 103 Summon HW-07 Flamethrower (Lv 6)
func _drones() -> void:
	for dr in drones:
		if is_instance_valid(dr): dr.queue_free()
	drones.clear()
	for k in 4:
		var dr := _prefab("FeiXingQi")
		if dr == null: return
		var beam := dr.get_node_or_null("FirePoint/FireEffect")
		if beam: beam.visible = false
		_world().add_child(dr)
		drones.append(dr)
	_drone_t = 0.0
	_place_drones()
	Sfx.play3d(_world(), "sfx_UAV_release", a.global_position, -2.0)

func _place_drones() -> void:
	var b := Basis(Vector3.UP, a.aim_yaw)
	for k in drones.size():
		var dr: Node3D = drones[k]
		if not is_instance_valid(dr): continue
		dr.global_position = a.global_position + b * DRONE_OFFSETS[k]
		dr.rotation = Vector3(0, a.aim_yaw + PI + deg_to_rad(5.0 if k == 3 else 15.0), 0)   # model faces +Z

func _update_drones(delta: float) -> void:
	_drone_t += delta
	if _drone_t < DRONE_FIRE_T:
		_place_drones(); return
	_drone_t = -1.0
	var target := _drone_target()
	var aim: Vector3 = target.global_position + Vector3.UP if target else a.aim_to
	for dr in drones:
		if not is_instance_valid(dr): continue
		var fp: Node3D = dr.get_node_or_null("FirePoint")
		dr.look_at(aim, Vector3.UP, true)
		var beam: Node3D = dr.get_node_or_null("FirePoint/FireEffect")
		if beam and fp:
			beam.visible = true
			LegacyAnim.restart(dr)   # SetActive(true): the beam's weapon_060_a scroll
			beam.scale.z = fp.global_position.distance_to(aim) / 4.0
		FX.tracer(_world(), fp.global_position if fp else dr.global_position, aim, Color(1.0, 0.55, 0.15, 0.9), 0.08)
		_expire(dr, 1.0)
	drones.clear()
	if target: target.take_damage(DRONE_DAMAGE, a, false, "skill_103")

## SpecialSkillEngineer.FindTarget: a visible enemy on screen, in front of the hero.
func _drone_target() -> Actor:
	var best: Actor = null
	var best_d := INF
	var cam := a.get_viewport().get_camera_3d() if a.is_player else null
	for e in _enemies():
		var to: Vector3 = e.global_position - a.global_position
		if to.dot(_fwd()) <= 0.0: continue
		if cam and not cam.is_position_in_frustum(e.global_position + Vector3.UP): continue
		if e.cloaked: continue
		if not _los(a.eye(), e.global_position + Vector3.UP): continue
		if to.length() < best_d: best = e; best_d = to.length()
	return best

# ---------------------------------------------------------------- 104 Fanaticism (Fireowl Assault Lv 6)
func _fanaticism() -> void:
	a.hp = maxf(1.0, a.hp - a.max_hp * FANATIC_HP_COST)    # GetHealed(-0.2 x max HP)
	fanatic_t = FANATIC_TIME
	Sfx.play3d(_world(), "skill_Absorb01", a.global_position, -2.0)
	_aura(Color(1.0, 0.35, 0.1), FANATIC_TIME)

## Stand-in for the particle auras (Skill_Avatar013 / Skill_Spin are particle-only prefabs): a
## glowing ring around the hero's feet that turns while the skill lasts.
func _aura(c: Color, secs: float, radius := 0.9) -> void:
	var mi := MeshInstance3D.new()
	var tor := TorusMesh.new()
	tor.inner_radius = radius - 0.12; tor.outer_radius = radius
	mi.mesh = tor
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	m.albedo_color = Color(c.r, c.g, c.b, 0.7)
	mi.material_override = m
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.position.y = 0.15
	mi.name = "HeroAura"
	a.add_child(mi)
	var tw := mi.create_tween().set_loops()
	tw.tween_property(mi, "rotation:y", TAU, 0.6).from(0.0)
	_expire(mi, secs)

# ---------------------------------------------------------------- 105 Storm Fury (Fireowl Breaker Lv 6)
func _storm_fury(d: Dictionary) -> void:
	_spin_type = "105"; _spin_radius = SPIN_RADIUS
	spin_t = SPIN_TIME
	_spin_tick = 0.0
	var w: Weapon = a.weapon
	_spin_dmg = float(w.data.AttrDMG) * w.upgrade_mul * float(d.get("Damage", 0.3))
	add_speed_buff(0.5, SPIN_TIME)
	a.rig.play_special("Spin01_Knife")
	Sfx.play3d(_world(), "skill_TwirlLoop01", a.global_position, -2.0)
	_aura(Color(0.75, 0.85, 1.0), SPIN_TIME, SPIN_RADIUS * 0.6)

var _spin_type := "105"
var _spin_radius := SPIN_RADIUS

func _spin(delta: float) -> void:
	spin_t -= delta
	_spin_tick -= delta
	if _spin_tick <= 0.0:
		_spin_tick = float(DB.HERO_SKILLS[_spin_type].get("DamageInterval", 0.2))
		var c := a.global_position + Vector3.UP
		for e in _enemies():
			if (e.global_position + Vector3.UP).distance_to(c) < _spin_radius:
				e.take_damage(_spin_dmg, a, false, "skill_" + _spin_type)
				FX.blood(_world(), e.global_position + Vector3.UP)
	if spin_t <= 0.0:
		spin_t = 0.0
		a.rig.stop_special()

# ---------------------------------------------------------------- 106 Teleport (Sarutobi Lv 2)
var _doll: Node3D
var _doll_fly_time := 0.0
var _doll_from := Vector3.ZERO
var _doll_end := Vector3.ZERO

func _teleport() -> void:
	_flame = false
	busy = "throw"; _busy_t = 0.0
	a.rig.play_special("Throw01_HandGun_UpperBody", true, 2.0)

## AnimEvent_ThrowGrenade -> DollItem: flies along the hero's facing at 50 m/s for at most 20 m and
## stops on the first thing it touches.
func _throw_doll() -> void:
	a.rig.stop_special()
	_doll_from = a.global_position
	var from := a.global_position + Vector3.UP * 1.0
	var to := from + _fwd() * DOLL_RANGE
	var ex: Array[RID] = a.shot_exclude()
	var hit := Weapon.cast(a, from, to, ex, -1, 4)   # stops at walls and at any fighter's hitbox
	var end := to
	if hit: end = hit.position - _fwd() * 0.5
	# land on the ground under the doll (Ninja_Smoke is snapped to the ground)
	var g := PhysicsRayQueryParameters3D.create(end, end + Vector3.DOWN * 30.0, 1 | 4, ex)
	var gh := a.get_world_3d().direct_space_state.intersect_ray(g)
	_doll_target = gh.position if gh else end - Vector3.UP
	_doll_end = end
	_doll = _prefab("Halloween012Doll" if _flame else "Doll")
	if _doll:
		_world().add_child(_doll)
		_doll.global_position = from
		_doll.rotation.y = a.aim_yaw + PI
		var tw := _doll.create_tween()
		_doll_fly_time = from.distance_to(end) / DOLL_SPEED
		tw.tween_property(_doll, "global_position", end, _doll_fly_time)
	else:
		_doll_fly_time = from.distance_to(end) / DOLL_SPEED
	busy = "fly"; _busy_t = 0.0

func _land_doll() -> void:
	if is_instance_valid(_doll): _doll.queue_free()
	if _flame:
		# Halloween012Doll_Explode: ExplosionConfig type 8 where the doll stopped
		_blast(_doll_end, "8", 1.0, "skill_110")
		Sfx.play3d(_world(), "Pumpkinknight_Skill_Lv2_1", _doll_end, 0.0)
		busy = "dash"; _busy_t = 0.0
		_dash_to = _doll_target
		return
	var fake := _prefab("FakeDoll")
	if fake:
		_world().add_child(fake)
		fake.global_position = _doll_from
		fake.rotation.y = a.aim_yaw + PI
		_expire(fake, 3.0)
	FX.explosion(_world(), _doll_target + Vector3.UP * 0.5, 1.2)   # stand-in for Ninja_Smoke (particles)
	Sfx.play3d(_world(), "Sarutobi_Skill_Lv2_1", _doll_target, 0.0)
	_set_hidden(true)
	busy = "dash"; _busy_t = 0.0
	_dash_to = _doll_target

func _end_busy() -> void:
	# The port drives doll flight from this state; cancellation must also release
	# its prefab (the original DollItem destroys itself after collision/range).
	if is_instance_valid(_doll): _doll.queue_free()
	_doll = null
	if _flame and busy == "dash":   # Halloween012FireSprintExplode on arrival
		FX.explosion(_world(), a.global_position + Vector3.UP * 0.6, 1.5)
		Sfx.play3d(_world(), "Pumpkinknight_Skill_Lv2_2", a.global_position, 0.0)
	if busy == "dash" or busy == "fly": _set_hidden(false)
	if busy == "throw" and is_instance_valid(a.rig): a.rig.stop_special()
	busy = ""

func _set_hidden(on: bool) -> void:
	if is_instance_valid(a.rig): a.rig.visible = not on

# ---------------------------------------------------------------- 107 Replication (Sarutobi Lv 4)
func _replication() -> void:
	for c in clones:
		if is_instance_valid(c): c.queue_free()
	clones.clear()
	var dirs := _dirs(4.0, [45.0, -45.0, 135.0, -135.0], 2)
	# NinjaFenshenScript targeting: each clone takes the nearest enemy within 20 m not yet taken
	var near := _enemies().filter(func(e): return e.global_position.distance_to(a.global_position) < 20.0)
	near.sort_custom(func(x, y): return x.global_position.distance_to(a.global_position) < y.global_position.distance_to(a.global_position))
	var targets := []
	var waits := []
	if near.size() >= 2: targets = [near[0], near[1]]; waits = [1.0, 1.0]
	elif near.size() == 1: targets = [near[0], near[0]]; waits = [1.0, 1.5]
	else: targets = [null, null]; waits = [2.0, 2.0]
	var dmg := 800.0 if lvl >= 6 else 400.0
	for k in 2:
		var c := NinjaClone.new()
		_world().add_child(c)
		c.global_position = a.global_position + dirs[k] * 2.0
		c.rotation.y = a.aim_yaw
		c.start(a, targets[k], waits[k], dmg)
		clones.append(c)
	Sfx.play3d(_world(), "Sarutobi_Skill_Lv4", a.global_position, 0.0)

## ExplosionConfig damage: D x (1 - d / R x (1 - min%)) inside R, to enemies and their skill objects.
func _blast(pos: Vector3, etype: String, mul: float, wid: String, base := -1.0) -> void:
	var cfg: Dictionary = DB.EXPLOSIONS[etype]
	var r: float = cfg.max_range
	var dmg: float = (float(cfg.damage) if base < 0.0 else base) * mul
	for e in _enemies():
		var d: float = pos.distance_to(e.global_position + Vector3.UP * 0.7)
		if d < r: e.take_damage(dmg * (1.0 - d / r * (1.0 - float(cfg.min_percent))), a, false, wid, false, true)
	for it in a.get_tree().get_nodes_in_group("skill_items"):
		if not Factions.hostile(it, a): continue
		var d2: float = pos.distance_to(it.global_position)
		if d2 < r: it.take_damage(dmg * (1.0 - d2 / r * (1.0 - float(cfg.min_percent))), a)
	FX.explosion(_world(), pos + Vector3.UP * 0.3, minf(r * 0.5, 3.5))
	Sfx.play3d(_world(), "Weap_explo_med", pos, 0.0, 90.0)

# ---------------------------------------------------------------- Engi whisperer (Avatar_016)
## Jump button (SkillRollProtoss): on the ground it lifts off (15.3 m/s, gravity x 2.5) and glides at
## the top of the climb, holding altitude while moving and shooting; pressed again it lands.
func on_jump() -> bool:
	if prof != "5": return false
	if hover == "" and a.is_on_floor() and transform_t <= 0.0 and _cannon_t < 0.0:
		hover = "rise"; _hover_vy = HOVER_RISE
		a.rig.play_special("JumpStar01_Protoss")
	elif hover == "rise" or hover == "glide":
		hover = "land"; _hover_vy = 0.0
		a.rig.play_special("JumpEnd01_Protoss")
	return true

func _hover_move(delta: float) -> bool:
	var mv: Vector3 = a.move_input.limit_length(1.0) * a.speed()
	match hover:
		"rise":   # Step_Start: straight up only
			a.velocity = Vector3(0, _hover_vy, 0)
			_hover_vy -= HOVER_GRAVITY * delta
			if _hover_vy < 0.0:
				hover = "glide"
				a.rig.play_special("JumpIdle01_Protoss", false, 1.0, true)
		"glide":
			a.velocity = Vector3(mv.x, 0, mv.z)
		"land":
			_hover_vy -= HOVER_GRAVITY * delta
			a.velocity = Vector3(mv.x, _hover_vy, mv.z)
	a.move_and_slide()
	if hover == "land" and a.is_on_floor():
		hover = ""
		a.rig.stop_special()
	return true

## 108 Assault (Lv 4): breaks the own shield, weapon energy six times faster for 5 s.
func _assault() -> void:
	a.shield = 0.0
	assault_t = ASSAULT_TIME
	var fx := _prefab("Protoss_Energy_Burst")
	if fx:
		a.add_child(fx)
		fx.position = Vector3(0, 1.4, 0)
		_expire(fx, ASSAULT_TIME)
	_aura(Color(0.3, 0.8, 1.0), ASSAULT_TIME, 0.8)
	Sfx.play3d(_world(), "Lentiwhisperer_Skill_Lv2", a.global_position, 0.0)

## 109 Transform (Lv 6): 3 s immune to all damage (SkillJuNeng_Protoss, moving but not firing), then
## Skill_Protoss throws the energy cannon toward the aim point.
func _transform() -> void:
	transform_t = TRANSFORM_TIME
	a.rig.play_special("SkillJuNeng_Protoss")
	var fx := _prefab("Protoss_Shaped")
	if fx:
		a.add_child(fx)
		_expire(fx, TRANSFORM_TIME)
	_aura(Color(0.6, 0.4, 1.0), TRANSFORM_TIME, 1.0)
	Sfx.play3d(_world(), "Lentiwhisperer_Skill_Lv6_1", a.global_position, 0.0)

func _transform_release() -> void:
	transform_t = 0.0
	a.rig.play_special("Skill_Protoss")
	_cannon_t = 0.0

func _throw_cannon() -> void:
	_cannon_t = -1.0
	a.rig.stop_special()
	var c := EnergyCannon.new()
	_world().add_child(c)
	var from := a.global_position + Vector3.UP * 1.4 + _fwd() * 0.6
	c.start(a, from, (a.aim_to - from).normalized())
	Sfx.play3d(_world(), "Lentiwhisperer_Skill_Lv6_2", from, 0.0)

# ---------------------------------------------------------------- Pumpkin knight (Avatar_017)
## 110 Flame dash (Lv 2): the knight vanishes in fire, throws Halloween012Doll (50 m/s, 20 m); where it
## stops it explodes (type 8) and the knight dashes there.
func _flame_dash() -> void:
	_flame = true
	_set_hidden(true)
	FX.explosion(_world(), a.global_position + Vector3.UP * 0.6, 1.2)   # Halloween012FireSprintStart
	_throw_doll()

## 111 Pumpkin Missile (Lv 4): two ghost pumpkins appear by the shoulders, follow the knight, then
## home on the nearest enemies (20 m) and explode (type 9).
func _pumpkin_missiles() -> void:
	for pk in pumpkins:
		if is_instance_valid(pk): pk.queue_free()
	pumpkins.clear()
	var near := _enemies().filter(func(e): return e.global_position.distance_to(a.global_position) < 20.0)
	near.sort_custom(func(x, y): return x.global_position.distance_to(a.global_position) < y.global_position.distance_to(a.global_position))
	a.rig.play_special("Halloween012_Skill02", false, 2.0)
	var tm := Timer.new()
	tm.one_shot = true; tm.wait_time = 0.5; tm.autostart = true
	tm.timeout.connect(func(): if a.rig.special == "Halloween012_Skill02": a.rig.stop_special())
	tm.timeout.connect(tm.queue_free)
	add_child(tm)
	for k in 2:
		var pk := GhostPumpkin.new()
		_world().add_child(pk)
		var target = near[k] if k < near.size() else (near[0] if near.size() > 0 else null)
		pk.start(a, PUMPKIN_OFFSETS[k], target)
		pumpkins.append(pk)
	Sfx.play3d(_world(), "Pumpkinknight_Skill_Lv4", a.global_position, 0.0)

# ---------------------------------------------------------------- manual-stop skills (SkillStopRoot)
## Skills with ManualStop (SkillConfig) keep running until the player presses a stop button; while
## one runs the HUD swaps SkillMainRoot for SkillStopRoot (Hola_GameUI_ForUser).
var manual_type := ""

func manual_active() -> bool:
	return manual_type != ""

## Stop button k (0 = Button_Skill_Stop_1, 1 = Button_Skill_Stop_2). N4 LAN: the host stops it and
## every machine does the same ("hstop").
func manual_stop(k: int) -> bool:
	var ok := _manual_stop(k)
	if ok and _net_host(): Net.send_event("hstop", [a.net_index, k])
	return ok

func _manual_stop(k: int) -> bool:
	match manual_type:
		"119":
			if k == 1 and is_instance_valid(craft): craft.trigger(); return true
		"112":
			if is_instance_valid(remote) and remote.controlled:
				if k == 0: remote.self_destruct()
				else: remote.burrow()
				return true
		"113":
			if k == 1 and is_instance_valid(remote) and remote.controlled: remote.recall(); return true
	return false

func manual_icons() -> Array:
	if manual_type == "" or not DB.HERO_SKILLS.has(manual_type): return []
	return DB.HERO_SKILLS[manual_type].get("ManualStopIcons", [])

func _manual_end(t: String) -> void:
	if manual_type == t: manual_type = ""

# ---------------------------------------------------------------- Ginger soldier (Avatar_019)
const GINGER_EVENT := 0.9                  # Skill02_Role026: GingerManSkill01End
const GINGER_DASH_MAX := 0.8
const GINGER_DOLL_RANGE := 30.0
const CAKE_EVENT := 0.317                  # Skill01_Role026 at speed 2: ThrowGrenade
var _ginger_t := -1.0
var _cake_t := -1.0

## 114 Ginger Assault (Lv 2): rides the skateboard; an invisible doll marks where the dash ends
## (50 m/s, 30 m); at the animation event the soldier dashes there (at most 0.8 s) and explodes:
## type 8 where he lands, plus up to four type 11 blasts x0.7 two metres out 0.5 s later. Lv 6: x2.
func _ginger_assault() -> void:
	var from := a.global_position + Vector3.UP
	var to := from + _fwd() * GINGER_DOLL_RANGE
	var hit := Weapon.cast(a, from, to, a.shot_exclude(), -1, 4)
	var end: Vector3 = hit.position - _fwd() * 0.5 if hit else to
	var g := PhysicsRayQueryParameters3D.create(end, end + Vector3.DOWN * 30.0, 1 | 4, [a.get_rid()])
	var gh := a.get_world_3d().direct_space_state.intersect_ray(g)
	_dash_to = gh.position if gh else end - Vector3.UP
	a.rig.play_special("Skill02_Role026")
	var board := _prefab("GingerManSkateBoard")
	if board:
		board.scale = Vector3.ONE * 0.7
		board.name = "GingerBoard"
		a.add_child(board)
	busy = "ginger"; _ginger_t = 0.0

func _ginger_update(delta: float) -> void:
	_ginger_t += delta
	if busy == "ginger" and _ginger_t >= GINGER_EVENT:
		busy = "gdash"; _busy_t = 0.0

func _ginger_dash(delta: float) -> bool:
	_busy_t += delta
	var to := _dash_to - a.global_position
	if to.length() < 1.0 or _busy_t > GINGER_DASH_MAX:
		_ginger_explode(); return false
	a.velocity = to.normalized() * DOLL_SPEED
	a.move_and_slide()
	return true

func _ginger_explode() -> void:
	busy = ""; _ginger_t = -1.0
	a.rig.stop_special()
	var board := a.get_node_or_null("GingerBoard")
	if board: board.queue_free()
	var mul := 2.0 if lvl >= 6 else 1.0
	var pos := a.global_position
	_blast(pos, "8", mul, "skill_114")
	var dirs := _free_dir(2.0, [45.0, -45.0, 135.0, -135.0])
	var tm := Timer.new()
	tm.one_shot = true; tm.wait_time = 0.5; tm.autostart = true
	tm.timeout.connect(func():
		for d in dirs: _blast(pos + d * 2.0, "11", 0.7 * mul, "skill_114")
		tm.queue_free())
	add_child(tm)

## 115 Cake landmine (Lv 4): three cakes thrown 10 degrees above the aim with impulses 19 / 21 / 23;
## each explodes (type 12, Lv 6 x2) when an enemy comes within 2.5 m, or after 8 s.
func _cake_mines() -> void:
	a.rig.play_special("Skill01_Role026", false, 2.0)
	_cake_t = 0.0

func _throw_cakes() -> void:
	_cake_t = -1.0
	a.rig.stop_special()
	var dir := Basis.from_euler(Vector3(a.aim_pitch + deg_to_rad(10.0), a.aim_yaw, 0.0)) * Vector3.FORWARD
	for k in 3:
		var c := CakeMine.new()
		_world().add_child(c)
		c.start(a, a.eye() + _fwd() * 0.5, dir * (19.0 + 2.0 * k), 2.0 if lvl >= 6 else 1.0)

# ---------------------------------------------------------------- Hunter (Avatar_020)
const MARK_EVENT := 0.5                    # Skill01_Role027 at speed 2: HunterSkill01ThrowGrenade
const MARK_TIME := 15.0                    # Player.Update: the mark lasts 15 s (description: 5 s)
const MARK_LOCK_DEG := 12.0
var marked = null
var _marked_t := 0.0
var _mark_fx: Node3D
var _mark_ev := -1.0

func _mark() -> void:
	a.rig.play_special("Skill01_Role027", false, 2.0)
	busy = "mark"; _mark_ev = 0.0

## SkillHunterMarkItemScript: a flare thrown at the aim point; it homes (50 m/s) on an enemy within
## 12 degrees of the aim, otherwise flies straight up to 100 m. A hit marks that enemy for 15 s.
func _throw_flare() -> void:
	_mark_ev = -1.0
	busy = ""
	a.rig.stop_special()
	var f := MarkFlare.new()
	_world().add_child(f)
	var lock = _aim_lock(MARK_LOCK_DEG)
	f.start(a, a.eye() + _fwd() * 0.5, a.aim_dir(), lock, float(DB.HERO_SKILLS["116"].get("ItemMoveSpeed", 50.0)))
	Sfx.play3d(_world(), "Hunter_Skill_Lv2", a.global_position, 0.0)

func _aim_lock(deg: float):
	var best = null
	var best_d := INF
	for e in _enemies():
		if e.cloaked: continue
		var to: Vector3 = e.global_position + Vector3.UP - a.aim_origin()
		if rad_to_deg(a.aim_dir().angle_to(to)) > deg: continue
		if not _los(a.aim_origin(), e.global_position + Vector3.UP): continue
		if to.length() < best_d: best = e; best_d = to.length()
	return best

func set_marked(e) -> void:
	if is_instance_valid(_mark_fx): _mark_fx.queue_free()
	marked = e; _marked_t = MARK_TIME
	_mark_fx = _prefab("HunterMark")
	if _mark_fx == null:   # visible stand-in if the prefab is only particles
		_mark_fx = Node3D.new()
	var tip := MeshInstance3D.new()
	var pm := PrismMesh.new(); pm.size = Vector3(0.35, 0.45, 0.1)
	tip.mesh = pm
	tip.rotation.z = PI
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.albedo_color = Color(1.0, 0.25, 0.15)
	m.billboard_mode = BaseMaterial3D.BILLBOARD_FIXED_Y
	tip.material_override = m
	_mark_fx.add_child(tip)
	e.add_child(_mark_fx)
	_mark_fx.position = Vector3(0, 3.0, 0)

func _mark_update(delta: float) -> void:
	if marked == null: return
	_marked_t -= delta
	if _marked_t <= 0.0 or not is_instance_valid(marked) or not marked.alive:
		marked = null
		if is_instance_valid(_mark_fx): _mark_fx.queue_free()

## 117 Strafe (Lv 4): 3 s spinning volley, +50 % speed, DamageValue (15) every 0.2 s within 8 m.
func _strafe(d: Dictionary) -> void:
	_spin_type = "117"; _spin_radius = float(d.get("DamageRadius", 8.0))
	_spin_dmg = float(d.get("DamageValue", 15.0))
	spin_t = 3.0
	_spin_tick = 0.0
	add_speed_buff(0.5, 3.0)
	a.rig.play_special("Skill02_Role027", false, 0.5)
	Sfx.play3d(_world(), "Hunter_Skill_Lv4", a.global_position, 0.0)
	_aura(Color(1.0, 0.8, 0.3), 3.0, _spin_radius * 0.5)

# ---------------------------------------------------------------- Sniper (Avatar_021)
var sniper_shield: SniperShield
var craft: SniperCraft

## 118 Energy shield (Lv 2): a 3000 HP sphere around the sniper that blocks shots for 2.5 s
## (Lv6LifeTime 4 s). Firing cancels the shield pose (Role028_Skill01) but not the shield.
func _sniper_shield(d: Dictionary) -> void:
	if is_instance_valid(sniper_shield): sniper_shield.die()
	sniper_shield = SniperShield.new()
	a.add_child(sniper_shield)
	var life := float(d.get("Lv6LifeTime", 4.0)) if lvl >= 6 else float(d.get("LifeTime", 2.5))
	var bonus := 0.0
	var vals: Array = DB.TALENTS["303"].Values   # NengLiangLiChang / Unbreakable talent, like the EM field
	for k in range(1, mini(a.talent_level("303"), vals.size() - 1) + 1): bonus += float(vals[k])
	sniper_shield.build(a, float(d.Hp) * (1.0 + bonus), life)
	_track(sniper_shield)
	# PlayerSniperShieldState: speed = clip length / build time
	a.rig.play_special("Role028_Skill01", true, a.rig.clip_length("Role028_Skill01") / maxf(0.1, life))
	Sfx.play3d(_world(), "Sniper_Skill_Lv2", a.global_position, 0.0)

## 119 Precision Bombing (Lv 4): an aerial drone flies toward the aim (10 m/s, 3 s); when its time
## is up or the stop button is pressed it marks the ground, and 2 s later 600 damage hits every
## enemy within 10 m.
func _bombing(d: Dictionary) -> void:
	if is_instance_valid(craft): craft.queue_free()
	craft = SniperCraft.new()
	_world().add_child(craft)
	var from := a.global_position + _fwd() * 3.0 + Vector3.UP * 2.0
	craft.start(a, from, (a.aim_to - from).normalized(), d)
	craft.triggered.connect(_manual_end.bind("119"))
	manual_type = "119"
	Sfx.play3d(_world(), "Sniper_Skill_Lv4_01", from, 0.0)

# ---------------------------------------------------------------- Mecha smith (Avatar_018)
## The unit the player steers while a Mecha smith skill runs (PlayerController reads it).
var remote: RemoteUnit

## Controlled unit, or null.
func controlled_unit() -> RemoteUnit:
	return remote if is_instance_valid(remote) and not remote.dead and remote.controlled else null

## 112 Summon Spide Landmine (Lv 2): a remote spider 2 m out in the first free diagonal.
func _spider() -> void:
	var dir: Vector3 = _dirs(4.0, [45.0, -45.0, 135.0, -135.0], 1)[0]
	var sp := SpiderRobot.new()
	_world().add_child(sp)
	sp.start(a, a.global_position + dir * 2.0)
	_take_control(sp, "112")

## 113 Summon unmanned plane (Lv 4).
func _aircraft() -> void:
	var ac := RemoteAircraft.new()
	_world().add_child(ac)
	ac.start(a, lvl >= 6)
	_take_control(ac, "113")

func _take_control(u: RemoteUnit, t: String) -> void:
	if is_instance_valid(remote) and not remote.dead and remote.controlled: remote.die()
	_track(u)
	remote = u
	manual_type = t
	u.released.connect(_on_remote_released.bind(u, t))

## Control returns to the hero (0.5 s after the unit dies, 1 s after the spider burrows); the
## timer lives here because the unit may already be freed.
func _on_remote_released(delay: float, u: RemoteUnit, t: String) -> void:
	if delay <= 0.0:
		_manual_end(t); return
	var tm := Timer.new()
	tm.one_shot = true; tm.wait_time = delay; tm.autostart = true
	tm.timeout.connect(func():
		_manual_end(t)
		tm.queue_free())
	add_child(tm)

# ---------------------------------------------------------------- N4 LAN
const HOVERS := ["", "rise", "glide", "land"]

## A hero another machine moves (NetController places him): the skill states that end with his
## movement (doll flight, the dashes, the Ginger dash) end here without moving him. The network
## places him a little late, so the arrival checks are a little looser.
func puppet_tick(delta: float) -> void:
	match busy:
		"fly":
			_busy_t += delta
			if _busy_t >= _doll_fly_time: _land_doll()
		"dash":
			_busy_t += delta
			if a.global_position.distance_to(_dash_to) < 1.5 or _busy_t > DASH_MAX + 0.2: _end_busy()
		"gdash":
			_busy_t += delta
			if a.global_position.distance_to(_dash_to) < 1.5 or _busy_t > GINGER_DASH_MAX + 0.2: _ginger_explode()

## N5: his machine left the match (a bot takes his fighter): what only his buttons could end ends
## now: the unit he steers (the spider burrows, the plane is recalled, the bombing drone marks) and
## his hover (he lands).
func net_release() -> void:
	if manual_active(): manual_stop(1)
	if hover == "rise" or hover == "glide":
		hover = "land"; _hover_vy = 0.0
		a.rig.play_special("JumpEnd01_Protoss")

## What the other machines need each tick: the Engi whisperer's hover and the steered unit.
func hover_code() -> int:
	return maxi(0, HOVERS.find(hover))

func unit_state() -> Array:
	var u := controlled_unit()
	if u == null: return []
	return [u.global_position, u.yaw, u.trigger, u.aim_from, u.aim_to]

func net_state(code: int, unit) -> void:
	var h: String = HOVERS[clampi(code, 0, HOVERS.size() - 1)]
	if prof == "5" and h != hover:
		hover = h
		match h:
			"rise": a.rig.play_special("JumpStar01_Protoss")
			"glide": a.rig.play_special("JumpIdle01_Protoss", false, 1.0, true)
			"land": a.rig.play_special("JumpEnd01_Protoss")
			_: a.rig.stop_special()
	if unit is Array and unit.size() == 5 and unit[0] is Vector3 and unit[3] is Vector3 and unit[4] is Vector3 \
			and is_instance_valid(remote) and not remote.dead and remote.controlled:
		remote.net_follow(unit[0], float(unit[1]), bool(unit[2]), unit[3], unit[4])
