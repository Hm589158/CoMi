extends Node3D
## A tower: shoots the nearest creep in range it can see, twice a second. Its hits are credited to
## the player who built it (kills drop gold).

const RANGE := 20.0
const DAMAGE := 34.0
var api: ModAPI
var owner_actor: Actor
var kills := 0
var _t := 0.0
var _head: Node3D

func setup(_m: Node, params: Dictionary) -> void:
	api = get_tree().root.get_node("Mods").api
	owner_actor = params.get("owner")
	var base := MeshInstance3D.new()
	var box := BoxMesh.new()
	box.size = Vector3(1.0, 1.6, 1.0)
	base.mesh = box
	base.position.y = 0.8
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.75, 0.6, 0.2)
	base.material_override = mat
	add_child(base)
	_head = MeshInstance3D.new()
	var barrel := BoxMesh.new()
	barrel.size = Vector3(0.25, 0.25, 1.2)
	(_head as MeshInstance3D).mesh = barrel
	_head.position.y = 1.8
	add_child(_head)

func _physics_process(delta: float) -> void:
	_t -= delta
	if _t > 0.0 or api == null or api.world.is_over(): return
	_t = 0.5
	var eye := global_position + Vector3.UP * 1.8
	for a in api.entity.in_radius(global_position, RANGE):
		if api.factions.of(a) != "tower_defense:creeps": continue
		var aim: Vector3 = a.global_position + Vector3.UP
		if not api.world.line_of_sight(eye, aim): continue
		_head.look_at(aim, Vector3.UP)
		var was_alive: bool = a.alive
		api.combat.damage(a, DAMAGE, owner_actor if is_instance_valid(owner_actor) else null, "tower_defense:tower")
		if was_alive and not a.alive: kills += 1
		return
