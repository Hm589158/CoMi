class_name MarkFlare
extends Node3D
## Hunter's Mark flare (original SkillHunterMarkItemScript + SkillEffect/HunterMarkDoll): homes on the
## enemy locked at the throw (turning half-way each frame), otherwise flies straight; up to 100 m.
## Touching an enemy that is not cloaked marks it.

const RANGE := 100.0
var owner_actor: Actor
var target = null
var dir := Vector3.FORWARD
var speed := 50.0
var _flown := 0.0

func start(p_owner: Actor, from: Vector3, p_dir: Vector3, p_target, p_speed: float) -> void:
	owner_actor = p_owner; dir = p_dir; target = p_target; speed = p_speed
	global_position = from
	var ps := load("res://Assets/Resources/skilleffect/HunterMarkDoll.prefab.scn") as PackedScene
	if ps:
		var m: Node3D = ps.instantiate()
		SkillItem.prep_prefab(m)
		for b in m.find_children("*", "CollisionObject3D", true, false):
			b.collision_layer = 0; b.collision_mask = 0
			if b is RigidBody3D: b.freeze = true
		add_child(m)
	var l := OmniLight3D.new(); l.light_color = Color(1.0, 0.3, 0.2); l.omni_range = 3.0
	add_child(l)

func _physics_process(delta: float) -> void:
	if not is_instance_valid(owner_actor):
		queue_free(); return
	if target != null and is_instance_valid(target) and target.alive:
		dir = dir.slerp((target.global_position + Vector3.UP - global_position).normalized(), 0.5).normalized()
	var step := dir * speed * delta
	var hit := Weapon.cast(self, global_position, global_position + step, owner_actor.shot_exclude(), -1, 4)
	if hit:
		var c = hit.collider
		if c is Actor and c.alive and Factions.hostile(c, owner_actor) and not c.cloaked and owner_actor.hero:
			owner_actor.hero.set_marked(c)
		queue_free(); return
	global_position += step
	_flown += step.length()
	if _flown > RANGE: queue_free()
