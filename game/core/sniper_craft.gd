class_name SniperCraft
extends Node3D
## Sniper's Precision Bombing drone (original SniperCraftItem + SkillEffect/Sniper_Craft): flies toward
## the aim at ItemMoveSpeed (10 m/s) for 3 s, stopping at anything in its way. When the time is up or
## the stop button is pressed it marks the ground below (Sniper_DingDianHongZha) and 2 s later every
## enemy within DamageRadius takes DamageValue, without falloff.

signal triggered

const FLY_TIME := 3.0
const DELAY := 2.0
var owner_actor: Actor
var dir := Vector3.FORWARD
var speed := 10.0
var damage := 600.0
var radius := 10.0
var _t := 0.0
var _fired := false
var _boom_t := -1.0
var _ground := Vector3.ZERO
var _body: Node3D
var _marker: Node3D

func start(p_owner: Actor, from: Vector3, p_dir: Vector3, d: Dictionary) -> void:
	owner_actor = p_owner
	dir = Vector3(p_dir.x, 0.0, p_dir.z).normalized() if Vector2(p_dir.x, p_dir.z).length() > 0.01 else Vector3.FORWARD
	speed = float(d.get("ItemMoveSpeed", 10.0))
	damage = float(d.get("DamageValue", 600.0))
	radius = float(d.get("DamageRadius", 10.0))
	global_position = from
	var ps := load("res://Assets/Resources/skilleffect/Sniper_Craft.prefab.scn") as PackedScene
	if ps:
		_body = ps.instantiate()
		SkillItem.prep_prefab(_body)
		for b in _body.find_children("*", "CollisionObject3D", true, false):
			b.collision_layer = 0; b.collision_mask = 0
			if b is RigidBody3D: b.freeze = true
		# the drone is a skinned mesh whose two bones carry no pose here (its Sentinel_bombing clip
		# is not converted): draw the mesh itself instead of through the empty skeleton
		for mi in _body.find_children("*", "MeshInstance3D", true, false):
			if mi.skin: mi.skin = null; mi.skeleton = NodePath()
		add_child(_body)
		_body.basis = Basis.looking_at(-dir, Vector3.UP)   # the model faces +Z

func trigger() -> void:
	if _fired: return
	_fired = true
	var q := PhysicsRayQueryParameters3D.create(global_position, global_position + Vector3.DOWN * 60.0, 1 | 4)
	var h := get_world_3d().direct_space_state.intersect_ray(q)
	_ground = h.position if h else global_position - Vector3.UP * 2.0
	_marker = _ring(radius)
	get_parent().add_child(_marker)
	_marker.global_position = _ground + Vector3.UP * 0.1
	Sfx.play3d(get_parent(), "Sniper_Skill_Lv4_02", _ground, 0.0)
	_boom_t = 0.0
	triggered.emit()

func _ring(r: float) -> Node3D:
	var mi := MeshInstance3D.new()
	var tor := TorusMesh.new(); tor.inner_radius = r - 0.25; tor.outer_radius = r
	mi.mesh = tor
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	m.albedo_color = Color(1.0, 0.25, 0.1, 0.8)
	mi.material_override = m
	return mi

func _physics_process(delta: float) -> void:
	if not is_instance_valid(owner_actor) or not owner_actor.alive:
		if not _fired: triggered.emit()
		_cleanup(); return
	_t += delta
	if not _fired:
		var step := dir * speed * delta
		var q := PhysicsRayQueryParameters3D.create(global_position, global_position + step * 2.0, 1 | 4)
		if not get_world_3d().direct_space_state.intersect_ray(q): global_position += step
		if _t >= FLY_TIME: trigger()
	elif _boom_t >= 0.0:
		_boom_t += delta
		if _boom_t >= DELAY: _boom()

func _boom() -> void:
	_boom_t = -1.0
	for e in get_tree().get_nodes_in_group("actors"):
		if e.alive and Factions.hostile(e, owner_actor) and e.global_position.distance_to(_ground) < radius:
			e.take_damage(damage, owner_actor, false, "skill_119")
	for it in get_tree().get_nodes_in_group("skill_items"):
		if Factions.hostile(it, owner_actor) and it.global_position.distance_to(_ground) < radius: it.take_damage(damage, owner_actor)
	FX.explosion(get_parent(), _ground + Vector3.UP, 4.0)
	Sfx.play3d(get_parent(), "Sniper_Skill_Lv4_03", _ground, 2.0, 90.0)
	_cleanup()

func _cleanup() -> void:
	if is_instance_valid(_marker): _marker.queue_free()
	queue_free()
