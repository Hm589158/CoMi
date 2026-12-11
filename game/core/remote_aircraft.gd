class_name RemoteAircraft
extends RemoteUnit
## Mecha smith's Unmanned plane (original RemoteAircraftScript + SkillEffect/RemoteAircraft_*): flies
## level at min(hero height + 2, map base + 4.8) at 8 m/s; while the trigger is held it fires a
## hitscan shot along the screen-centre ray every 60 / AttrRPM (240) s for Damage (100, Lv 6 x2).
## Stop 2 recalls it; it is lost beyond 110 m from the map origin or when its HP runs out (that
## explosion deals no damage).

const MAP_BASE_Y := 10000.0
const MAX_DIST := 110.0
var damage := 100.0
var interval := 0.25
var _cool := 0.0
var _fire_point: Node3D

func start(p_owner: Actor, lvl6: bool) -> void:
	speed = 8.0
	wid = "skill_113"
	damage = float(DB.MISC.get("RemoteAircraftDamage", 100.0)) * (2.0 if lvl6 else 1.0)
	interval = 60.0 / maxf(1.0, float(DB.MISC.get("RemoteAircraftRPM", 240.0)))
	build_unit(p_owner, "res://Assets/Resources/skilleffect/RemoteAircraft_%s.prefab.scn" % ("Blue" if p_owner.team == 1 else "Red"),
		float(DB.MISC.get("RemoteAircraftHp", 150.0)), {
		"idle": "res://Assets/AnimationClip/Idle_1.anim", "forward": "res://Assets/AnimationClip/move_forward_0.anim",
		"back": "res://Assets/AnimationClip/move_back.anim", "left": "res://Assets/AnimationClip/move_left.anim",
		"right": "res://Assets/AnimationClip/move_right.anim", "fire": "res://Assets/AnimationClip/Fire.anim"})
	var y := minf(p_owner.global_position.y + 2.0, MAP_BASE_Y + 4.8)
	global_position = Vector3(p_owner.global_position.x, y, p_owner.global_position.z)
	rotation.y = yaw + PI
	_fire_point = body.find_child("Fire", true, false) as Node3D
	play("idle")
	Sfx.play3d(self, "MechaSmith_Skill_Lv4", global_position, 0.0)

func cam_pivot(_yaw: float) -> Vector3:
	return global_position + Vector3.UP * 0.6

func recall() -> void:
	release(0.0)
	dead = true
	remove_from_group("skill_items")
	queue_free()

func _on_die() -> void:
	super._on_die()
	FX.explosion(get_parent(), global_position, 1.5)   # visual only

func _physics_process(delta: float) -> void:
	if dead: return
	if not is_instance_valid(owner_actor) or not owner_actor.alive:
		die(); return
	_move(delta, false)
	if Vector2(global_position.x, global_position.z).length() > MAX_DIST:
		die(); return
	# RemoteAircraftScript picks the clip from the local move direction
	var local := Basis(Vector3.UP, yaw).inverse() * move_input
	if trigger: play("fire")
	elif move_input.length() < 0.1: play("idle")
	elif absf(local.z) >= absf(local.x): play("forward" if local.z < 0.0 else "back")
	else: play("right" if local.x > 0.0 else "left")
	_cool -= delta
	if trigger and controlled and _cool <= 0.0:
		_cool = interval
		_shoot()

func _shoot() -> void:
	var dir := (aim_to - aim_from).normalized()
	var ex: Array[RID] = owner_actor.shot_exclude()
	ex.append(body.get_rid())
	ex.append_array(SkillItem.friendly_rids(get_tree(), team))
	var hit := Weapon.cast(self, aim_from, aim_from + dir * 300.0, ex, team, 0, self)
	var end := aim_from + dir * 300.0
	if hit:
		end = hit.position
		var c = hit.collider
		if c is Actor:
			c.take_damage(damage, owner_actor, false, wid)
		elif SkillItem.from_hit(c): SkillItem.from_hit(c).take_damage(damage, owner_actor, false, wid)
		# RemoteAircraftScript: CreateHitParticle(Weapon_001, point) on any hit
		if UnityFX.hit(get_parent(), "Weapon_001_BulletHitParticle", hit.position) == null:
			FX.impact(get_parent(), hit.position, hit.normal)
	var from := _fire_point.global_position if _fire_point else global_position
	# RemoteAirCraftBulletScript: WeaponBullets/RemoteAircraft_Bullet at mBulletMoveSpeed 100
	if UnityFX.bullet(get_parent(), "RemoteAircraft_Bullet", from, end, 100.0) == null:
		FX.tracer(get_parent(), from, end, Color(0.6, 0.9, 1.0, 0.9))
	Sfx.play3d(self, "Weap_smg_fire", from, -6.0, 40.0)
