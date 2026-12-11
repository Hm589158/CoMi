class_name SkillTurret
extends SkillItem
## Autoturret (original SkillTowerScript): attacks the nearest enemy within 30 m, one shot every
## 60 / AutoFireAttackFreq (MiscConfig: 270) s, starting 2 s after it is built. Shots are rays from the FirePoint,
## so walls block them. Destroyed only by damage (or when its owner dies while it is being built).

const RADIUS := 30.0
var attack_interval := 60.0 / 270.0       # MiscConfig AutoFireAttackFreq
var wid := "skill_4"                       # kill-feed id ("skill_120" for the Guardian's turrets)
const ATTACK_DELAY := 2.0

var damage := 10.0
var missile_interval := 0.0                # Missile Turrets talent (8..4 s); 0 = no cannon
const MISSILE_DAMAGE := 100.0              # SkillTowerScript.m_MissileDamage
const MISSILE_SPEED := 20.0
var _last_missile := 0.0
var _born := 0.0
var _last_attack := -1.0
var _target: Actor
var _sk: Skeleton3D
var _aim_bone := -1
var _fire_bone := -1
var _rest: Transform3D

func build(p_owner: Actor, p_hp: float, p_damage: float) -> void:
	var ps := load("res://Assets/Resources/skilleffect/BuildTower_%s.prefab.scn" % ("Blue" if p_owner.team == 1 else "Red")) as PackedScene
	var body: Node3D = ps.instantiate()
	body.position = Vector3.ZERO
	add_child(body)
	SkillItem.prep_prefab(body)
	# without the Missile Turrets talent the cannon part is removed (m_bBuildWithCannon == false)
	if missile_interval <= 0.0:
		for n in body.find_children("machine_004_01", "MeshInstance3D", true, false): n.queue_free()
	for n in body.find_children("*", "BoneAttachment3D", true, false):
		if String(n.name).begins_with("GunFire") or String(n.name).begins_with("machine_fire") or String(n.name).begins_with("cannon_in"):
			n.visible = false
	_sk = body.find_child("Skeleton3D", true, false)
	if _sk:
		_aim_bone = _sk.find_bone("Dummy01")
		_fire_bone = _sk.find_bone("FirePoint")
		if _aim_bone >= 0: _rest = _sk.get_bone_rest(_aim_bone)
	setup_item(p_owner, p_hp)
	damage = p_damage
	_born = 0.0
	_last_missile = 0.0
	Sfx.play3d(self, "skill_turrent_active", global_position, -2.0)

func _fire_point() -> Vector3:
	if _sk and _fire_bone >= 0: return _sk.global_transform * _sk.get_bone_global_pose(_fire_bone).origin
	return global_position + Vector3.UP * 1.0

func _process(delta: float) -> void:
	if dead: return
	_born += delta
	if _target != null and (not is_instance_valid(_target) or not _target.alive or not Factions.hostile(_target, self)
			or global_position.distance_to(_target.global_position) > RADIUS):
		_target = null
	if _target == null: _target = _find_target()
	if _target == null: return
	_aim(_target.global_position + Vector3.UP * 1.0)
	if _born < ATTACK_DELAY or _born - _last_attack < attack_interval: return
	_last_attack = _born
	if missile_interval > 0.0 and _born - _last_missile >= missile_interval:
		_last_missile = _born
		_missile()
	else:
		_shoot()

## SkillTower_MissileScript: a 20 m/s missile; explodes with ExplosionConfig type 4 (TowerMissile).
func _missile() -> void:
	var p := Projectile.new()
	p.shooter = owner_actor
	p.weapon_id = "skill_4"
	p.damage = MISSILE_DAMAGE
	p.flat = true   # a skill: no HandleHitInfo (crit, accessory buffs, Ghost)
	p.speed = MISSILE_SPEED
	var cfg: Dictionary = DB.EXPLOSIONS["4"]
	p.splash = float(cfg.max_range)
	p.splash_min = float(cfg.min_percent)
	p.model_path = "res://Assets/Resources/skilleffect/BuildTowerMissile.prefab.scn"
	get_parent().add_child(p)
	var from := _fire_point() + Vector3.UP * 0.5
	p.launch(from, (_target.global_position + Vector3.UP - from).normalized())
	Sfx.play3d(self, "skill_turret_missile_fire", from, -4.0)

func _find_target() -> Actor:
	var best: Actor = null
	var best_d := RADIUS * RADIUS
	for a in get_tree().get_nodes_in_group("actors"):
		if not a.alive or not Factions.hostile(a, self): continue   # like the original, cloaking does not hide from turrets
		var d := global_position.distance_squared_to(a.global_position)
		if d < best_d: best = a; best_d = d
	return best

## Turns the "Dummy01" bone (gun head) toward the target, like Transform.LookAt in the original.
func _aim(point: Vector3) -> void:
	if _sk == null or _aim_bone < 0: return
	var base := _sk.global_transform * _rest
	var local := base.affine_inverse() * point
	local.y = clampf(local.y, -4.0, 4.0)
	var yaw := atan2(local.x, local.z)
	var pitch := -atan2(local.y, Vector2(local.x, local.z).length())
	var q := _rest.basis.get_rotation_quaternion() * Quaternion(Vector3.UP, yaw) * Quaternion(Vector3.RIGHT, pitch)
	_sk.set_bone_pose_rotation(_aim_bone, q)

func _shoot() -> void:
	var from := _fire_point()
	var to := _target.global_position + Vector3.UP * 1.0
	var dir := (to - from).normalized()
	var ex: Array[RID] = SkillItem.friendly_rids(get_tree(), team)
	var hit := Weapon.cast(self, from, from + dir * 100.0, ex, team, 0, self)
	var end := from + dir * 100.0
	if hit:
		end = hit.position
		var c = hit.collider
		var it := SkillItem.from_hit(c)
		if c is Actor:
			c.take_damage(damage, owner_actor if is_instance_valid(owner_actor) else null, false, wid)
			FX.blood(get_parent(), hit.position)
		elif it: it.take_damage(damage, owner_actor, false, wid)
		else: FX.impact(get_parent(), hit.position, hit.normal)
	FX.tracer(get_parent(), from, end, Color(0.6, 0.85, 1.0, 0.9))
	Sfx.play3d(self, "skill_turret_fire", from, -8.0, 50.0)

func _on_die() -> void:
	Sfx.play3d(get_parent(), "skill_turrent_explo", global_position, 0.0)
	FX.explosion(get_parent(), global_position + Vector3.UP, 2.0)
