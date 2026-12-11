class_name SkillSet
extends Node
## The two common skill slots of an Actor (original Skill + SkillFragGrenade / SkillAutomaticFire /
## SkillAdvancingShield / SkillInvisible / SkillPortal / SkillMedicalStation). Values per level come
## from DB.SKILLS (SkillConfig). A skill can be used when CDTime has passed since its last start.

signal used(slot: int, type: String)

const GRENADE := "3"
const TURRET := "4"
const SHIELD := "5"
const CLOAK := "6"
const PORTAL := "7"
const STATION := "8"
const GRENADE_COUNT := [1, 1, 2, 2, 2, 3, 3]     # SkillFragGrenade.GetThrowGrenadeCount
const GRENADE_FUSE := 1.5                        # GrenadeItem.m_ExplodeTime
const GRENADE_SPEED := 19.0                      # AddForce(dir * (19 + 0.8 i), Impulse), mass 1
const PORTAL_FIRST_CD := 0.1                     # SkillPortal: second portal can follow at once

var a: Actor
var slots := []        # [{type, level, last, cd}]
var _t := 0.0
var cloak_t := 0.0
var turret: SkillTurret
var shield: SkillShield
var station: SkillStation
var portals: Array = []
var _made := 0         # N3 LAN: skill objects built so far (their net_key)

func setup(actor: Actor, loadout: Array) -> void:
	a = actor
	slots.clear()
	for e in loadout:
		var t := str(e[0])
		if not DB.SKILLS.has(t): continue
		var lvl := clampi(int(e[1]), 0, 6)
		slots.append({"type": t, "level": lvl, "last": -100.0, "cd": float(DB.SKILLS[t].CDTime[lvl]), "lock": 0.0, "lock_len": 0.0})

func count() -> int: return slots.size()

func info(i: int) -> Dictionary: return DB.SKILLS[slots[i].type]

func _process(delta: float) -> void:
	_t += delta
	if cloak_t > 0.0:
		cloak_t -= delta
		if cloak_t <= 0.0 or not a.alive: _set_cloak(false)

## 0 = just used, 1 = ready (Halo_HudPopPanel.UpdateSkillCD factor).
func cd_factor(i: int) -> float:
	if i >= slots.size(): return 1.0
	var s: Dictionary = slots[i]
	var f := clampf((_t - s.last) / maxf(0.01, s.cd), 0.0, 1.0)
	if _t < s.lock: f = minf(f, 1.0 - (s.lock - _t) / maxf(0.01, s.lock_len))
	return f

func ready(i: int) -> bool:
	return i < slots.size() and _t - slots[i].last > slots[i].cd and _t >= slots[i].lock

## Hola_GameUI_ForUser.Click_Skill*: using one skill locks the other ready buttons for 3 s.
func lockout(i: int, secs: float) -> void:
	if i < slots.size() and ready(i):
		slots[i].lock = _t + secs; slots[i].lock_len = secs

func can_use(i: int) -> bool:
	if not ready(i) or not a.alive: return false
	match slots[i].type:
		CLOAK: return true
		PORTAL, STATION: return _grounded() and _free_spot(slots[i].type) != Vector3.INF
	return true

## Original: not while jumping (m_Player.Jump).
func _grounded() -> bool:
	if a.is_on_floor(): return true
	var from := a.global_position + Vector3.UP * 0.2
	var q := PhysicsRayQueryParameters3D.create(from, from + Vector3.DOWN * 0.8, 1 | 4, [a.get_rid()])
	return not a.get_world_3d().direct_space_state.intersect_ray(q).is_empty()

## N3 LAN: the host uses a skill and every machine plays it (NetSync "skill"); a player's machine
## plays it when the host says so (Net.applying), whatever its own cooldown shows.
func use(i: int) -> bool:
	var forced := Net.is_client() and Net.applying and i < slots.size() and a.alive
	if not forced and not can_use(i): return false
	if forced: Net.applying = false   # N4: its effects play here; the host deals their damage
	var s: Dictionary = slots[i]
	s.last = _t
	var d: Dictionary = DB.SKILLS[s.type]
	var lvl: int = s.level
	match s.type:
		GRENADE:
			# Master Blaster: +damage, and the cooldown drops 1 s per talent level (min 1 s)
			s.cd = maxf(float(d.CDTime[lvl]) - a.talent_level("301") * 1.0, 1.0)
			_throw_grenades(GRENADE_COUNT[lvl], float(d.Damage[lvl]) * (1.0 + a.tv("301")))
		TURRET: _build_turret(float(d.Hp[lvl]), float(d.Damage[lvl]))
		SHIELD:
			# Unbreakable (SkillAdvancingShield.Init): + level-0 HP x the sum of the talent values up to its level
			var bonus := 0.0
			var vals: Array = DB.TALENTS["303"].Values
			for k in range(1, mini(a.talent_level("303"), vals.size() - 1) + 1): bonus += float(vals[k])
			_build_shield(float(d.Hp[lvl]) + float(d.Hp[0]) * bonus, lvl)
		CLOAK: _cloak(3.0 + 0.5 * lvl)
		PORTAL: _plant_portal(i, float(d.Hp[lvl]), float(d.Life[lvl]))
		STATION: _build_station(float(d.Hp[lvl]), float(d.Life[lvl]), float(d.Damage[lvl]))
	used.emit(i, s.type)
	if Net.in_match and Net.is_host() and a.world and a.world.get("net_match") == true:
		Net.send_event("skill", [a.net_index, i])
	return true

func _track(it: SkillItem) -> void:
	it.net_key = _made
	_made += 1

func slot_of(t: String) -> int:
	for i in slots.size():
		if slots[i].type == t: return i
	return -1

func _fwd() -> Vector3:
	return Vector3(-sin(a.aim_yaw), 0.0, -cos(a.aim_yaw))

func _world() -> Node:
	return a.world if a.world else a.get_parent()

## Original: put the object `dist` m ahead unless a wall is closer, then at the actor's feet.
func _place_ahead(dist: float) -> Vector3:
	var from := a.global_position + Vector3.UP
	var q := PhysicsRayQueryParameters3D.create(from, from + _fwd() * dist, 1, [a.get_rid()])
	if a.get_world_3d().direct_space_state.intersect_ray(q): return a.global_position
	return a.global_position + _fwd() * dist

## SkillPortal / SkillMedicalStation.CanUse: first of the four directions (front, right, back, left)
## where a 0.4 m sphere can travel `check` m; the object goes `dist` m that way.
func _free_spot(t: String) -> Vector3:
	var dist := 2.5 if t == PORTAL else 1.0
	var check := 6.0 if t == PORTAL else 2.0
	var sh := SphereShape3D.new(); sh.radius = 0.4
	var p := PhysicsShapeQueryParameters3D.new()
	p.shape = sh
	p.collision_mask = 1 | 4
	p.exclude = [a.get_rid()]
	var space := a.get_world_3d().direct_space_state
	for k in 4:
		var dir := _fwd().rotated(Vector3.UP, -PI * 0.5 * k)
		p.transform = Transform3D(Basis(), a.global_position + Vector3.UP * 0.41)
		p.motion = dir * check
		var r := space.cast_motion(p)
		if r.size() > 0 and r[0] >= 1.0: return a.global_position + dir * dist
	return Vector3.INF

# ---------------------------------------------------------------- grenade
func _throw_grenades(n: int, dmg: float) -> void:
	var ps := load("res://Assets/Resources/skilleffect/FragGrenade.prefab.scn") as PackedScene
	var start := a.eye() + _fwd() * 0.4 + _fwd().cross(Vector3.UP) * -0.3
	# Quaternion.Euler(CameraPitch - 10, yaw, 0): 10 degrees above the aim
	var dir := Basis.from_euler(Vector3(a.aim_pitch + deg_to_rad(10.0), a.aim_yaw, 0.0)) * Vector3.FORWARD
	for i in n:
		var g: RigidBody3D = ps.instantiate()
		SkillItem.prep_prefab(g)
		g.freeze = false   # the grenade itself is thrown by physics
		g.collision_layer = 0
		g.collision_mask = 1 | 4
		g.continuous_cd = true
		_world().add_child(g)
		g.global_position = start
		g.add_collision_exception_with(a)
		g.linear_velocity = dir * (GRENADE_SPEED + 0.8 * i)
		g.angular_velocity = Vector3(randf_range(-6, 6), randf_range(-6, 6), randf_range(-6, 6))
		get_tree().create_timer(GRENADE_FUSE, false).timeout.connect(_explode.bind(g, dmg))
	Sfx.play3d(_world(), "fs_jump_lit", a.global_position, -10.0, 15.0)

## GrenadeItem: ExplosionConfig type 1 (Grenade): damage x (1 - d / MaxRange x (1 - MaxRangeDamagePercent)).
func _explode(g: RigidBody3D, dmg: float) -> void:
	if not is_instance_valid(g): return
	var pos := g.global_position
	g.queue_free()
	var cfg: Dictionary = DB.EXPLOSIONS["1"]
	var r: float = cfg.max_range
	var owner_ok := is_instance_valid(a)
	for x in get_tree().get_nodes_in_group("actors"):
		if not x.alive or (owner_ok and (x == a or not Factions.hostile(x, a))): continue
		var d: float = pos.distance_to(x.global_position)
		if d < r: x.take_damage(dmg * (1.0 - d / r * (1.0 - cfg.min_percent)), a if owner_ok else null, false, "skill_3", false, true)
	for it in get_tree().get_nodes_in_group("skill_items"):
		if owner_ok and not Factions.hostile(it, a): continue
		var d2: float = pos.distance_to(it.global_position)
		if d2 < r: it.take_damage(dmg * (1.0 - d2 / r * (1.0 - cfg.min_percent)), a if owner_ok else null)
	var w := _world()
	FX.explosion(w, pos + Vector3.UP * 0.5, 3.0)
	Sfx.play3d(w, "Weap_explo_med", pos, 2.0, 90.0)

# ---------------------------------------------------------------- placed objects
func _build_turret(hp: float, dmg: float) -> void:
	if turret and is_instance_valid(turret): turret.queue_free()   # one turret per player (re-placed)
	turret = SkillTurret.new()
	_world().add_child(turret)
	turret.global_position = _place_ahead(1.0)
	turret.rotation.y = a.aim_yaw + PI
	turret.missile_interval = a.tv("302")   # Missile Turrets (seconds between missiles, 0 = none)
	turret.build(a, hp, dmg)
	_track(turret)

func _build_shield(hp: float, lvl: int) -> void:
	if shield and is_instance_valid(shield): shield.queue_free()
	shield = SkillShield.new()
	_world().add_child(shield)
	shield.global_position = _place_ahead(2.0)
	shield.rotation.y = a.aim_yaw + PI
	shield.build(a, hp, lvl)
	_track(shield)

func _build_station(hp: float, life: float, heal: float) -> void:
	var spot := _free_spot(STATION)
	if spot == Vector3.INF: spot = a.global_position   # N3 LAN: the host found room; this machine may not
	if station and is_instance_valid(station) and not station.dead: station.die()
	station = SkillStation.new()
	_world().add_child(station)
	station.global_position = spot
	station.build(a, hp, life, heal)
	_track(station)

func _plant_portal(i: int, hp: float, life: float) -> void:
	var spot := _free_spot(PORTAL)
	if spot == Vector3.INF: spot = a.global_position
	portals = portals.filter(func(p): return is_instance_valid(p) and not p.dead)
	if portals.size() >= 2:
		for p in portals: p.die()
		portals.clear()
	var p := SkillPortal.new()
	_world().add_child(p)
	p.global_position = spot
	p.build(a, hp, life)
	_track(p)
	p.destroyed.connect(_on_portal_destroyed.bind(i))
	var full := float(DB.SKILLS[PORTAL].CDTime[slots[i].level])
	if portals.is_empty():
		slots[i].cd = PORTAL_FIRST_CD
	else:
		slots[i].cd = full
		p.partner = portals[0]
		portals[0].partner = p
	portals.append(p)

## SkillPortal.CheckAutoTriggerCD: the lone first portal died -> the full cooldown applies.
func _on_portal_destroyed(i: int) -> void:
	if i < slots.size() and is_equal_approx(slots[i].cd, PORTAL_FIRST_CD):
		slots[i].cd = float(DB.SKILLS[PORTAL].CDTime[slots[i].level])
		portals.clear()

# ---------------------------------------------------------------- cloaking
func _cloak(duration: float) -> void:
	cloak_t = duration
	_set_cloak(true)
	Sfx.play3d(_world(), "skills_invisible", a.global_position, -2.0)

## SkillInvisible: the local player sees himself as a faint blue ghost; everybody else sees nothing.
func _set_cloak(on: bool) -> void:
	if not on: cloak_t = 0.0
	a.cloaked = on
	if a.rig == null: return
	for mi in a.rig.find_children("*", "GeometryInstance3D", true, false):
		mi.transparency = (0.65 if a.is_player else 1.0) if on else 0.0
	var tag = a.get_node_or_null("Tag")
	if tag:
		if on:
			if not a.has_meta("tag_vis"): a.set_meta("tag_vis", tag.visible)
			tag.visible = false
		elif a.has_meta("tag_vis"):
			tag.visible = a.get_meta("tag_vis"); a.remove_meta("tag_vis")

func clear_objects() -> void:
	for o in [turret, shield, station]:
		if o and is_instance_valid(o) and not o.dead: o.queue_free()
	for p in portals:
		if is_instance_valid(p) and not p.dead: p.queue_free()
	portals.clear()
