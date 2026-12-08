class_name GhostPumpkin
extends Node3D
## Pumpkin knight's Pumpkin Missile (original WeaponBulletHalloween012PumpkinScript +
## SkillEffect/Halloween012GhostPumpkin): hidden for 1 s, rides beside the knight's shoulder for
## 1.2 s, then homes on its target at 12 m/s (turning half-way each frame) for up to 3 s and explodes
## (ExplosionConfig type 9) on reaching anything or when the time is up.

const HIDDEN := 1.0
const FOLLOW := 1.2
const HOME_MAX := 3.0
const SPEED := 12.0

var owner_actor: Actor
var target: Actor
var offset := Vector3.ZERO
var _t := 0.0
var _dir := Vector3.FORWARD
var _body: Node3D
var _done := false

func start(p_owner: Actor, p_offset: Vector3, p_target) -> void:
	owner_actor = p_owner; offset = p_offset; target = p_target
	var ps := load("res://Assets/Resources/skilleffect/Halloween012GhostPumpkin.prefab.scn") as PackedScene
	if ps:
		_body = ps.instantiate()
		SkillItem.prep_prefab(_body)
		for b in _body.find_children("*", "CollisionObject3D", true, false):
			b.collision_layer = 0; b.collision_mask = 0
		add_child(_body)
	visible = false
	_follow()

func _follow() -> void:
	global_position = owner_actor.global_position + Basis(Vector3.UP, owner_actor.aim_yaw) * offset
	rotation.y = owner_actor.aim_yaw + PI
	_dir = Vector3(-sin(owner_actor.aim_yaw), 0, -cos(owner_actor.aim_yaw))

func _physics_process(delta: float) -> void:
	if _done: return
	if not is_instance_valid(owner_actor) or not owner_actor.alive:
		queue_free(); return
	_t += delta
	if _t < HIDDEN + FOLLOW:
		visible = _t >= HIDDEN
		_follow()
		return
	if target != null and is_instance_valid(target) and target.alive:
		var want := (target.global_position + Vector3.UP - global_position).normalized()
		_dir = _dir.slerp(want, 0.5).normalized()
	var step := _dir * SPEED * delta
	var ex: Array[RID] = owner_actor.shot_exclude()
	ex.append_array(SkillItem.friendly_rids(get_tree(), owner_actor.team))
	if not Weapon.cast(self, global_position, global_position + step * 1.5, ex, -1, 4).is_empty() or _t > HIDDEN + FOLLOW + HOME_MAX:
		_explode(); return
	global_position += step
	look_at(global_position + _dir, Vector3.UP)
	rotate_object_local(Vector3.UP, PI)

func _explode() -> void:
	_done = true
	if is_instance_valid(owner_actor) and owner_actor.hero:
		owner_actor.hero._blast(global_position, "9", 1.0, "skill_111")
	queue_free()
