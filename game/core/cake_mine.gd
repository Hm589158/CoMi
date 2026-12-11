class_name CakeMine
extends RigidBody3D
## Ginger soldier's Cake landmine (original GingerManGrenadeItem + SkillEffect/GingerManGrenade):
## a thrown cake that explodes (ExplosionConfig type 12) when an enemy comes within 2.5 m, or 8 s
## after it was thrown.

const TRIGGER := 2.5
const LIFE := 8.0

var owner_actor: Actor
var mul := 1.0
var _t := 0.0
var _done := false

func start(p_owner: Actor, from: Vector3, impulse: Vector3, p_mul: float) -> void:
	owner_actor = p_owner; mul = p_mul
	collision_layer = 0
	collision_mask = 1 | 4
	continuous_cd = true
	mass = 1.0
	var cs := CollisionShape3D.new()
	var sh := SphereShape3D.new(); sh.radius = 0.25
	cs.shape = sh
	add_child(cs)
	var ps := load("res://Assets/Resources/skilleffect/GingerManGrenade.prefab.scn") as PackedScene
	if ps:
		var m: Node3D = ps.instantiate()
		SkillItem.prep_prefab(m)
		for b in m.find_children("*", "CollisionObject3D", true, false):
			b.collision_layer = 0; b.collision_mask = 0
			if b is RigidBody3D: b.freeze = true
		if m is RigidBody3D:
			(m as RigidBody3D).freeze = true
			m.collision_layer = 0; m.collision_mask = 0
		add_child(m)
	global_position = from
	add_collision_exception_with(owner_actor)
	linear_velocity = impulse / mass

func _physics_process(delta: float) -> void:
	if _done: return
	_t += delta
	if not is_instance_valid(owner_actor):
		queue_free(); return
	var near := false
	for e in get_tree().get_nodes_in_group("actors"):
		if e.alive and Factions.hostile(e, owner_actor) and e.global_position.distance_to(global_position) < TRIGGER:
			near = true; break
	if near or _t > LIFE:
		_done = true
		if owner_actor.hero: owner_actor.hero._blast(global_position, "12", mul, "skill_115")
		queue_free()
