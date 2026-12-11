class_name EnergyCannon
extends Node3D
## Engi whisperer's Transform shell (original WeaponBulletProtossShellScript + Protoss_Energy_Cannon):
## drifts at 8 m/s toward the aim point and bursts four times (0.5 / 1.5 / 2.5 / 3.5 s), each burst
## 1000 damage within 4 m falling to 50 % at the edge, passed through the owner's hit rules (crit).
## The original overwrote the hit damage with each victim's falloff result, so later bursts shrank;
## that bug is not copied (README_AR, G7c-3).

const SPEED := 8.0
const BURSTS := [0.5, 1.5, 2.5, 3.5]
const DAMAGE := 1000.0
const RADIUS := 4.0
const MIN_PART := 0.5

var owner_actor: Actor
var dir := Vector3.FORWARD
var _t := 0.0
var _next := 0
var _stopped := false

func start(p_owner: Actor, from: Vector3, p_dir: Vector3) -> void:
	owner_actor = p_owner
	dir = p_dir
	global_position = from
	var ps := load("res://Assets/Resources/skilleffect/Protoss_Energy_Cannon.prefab.scn") as PackedScene
	if ps:
		var m: Node3D = ps.instantiate()
		SkillItem.prep_prefab(m)
		add_child(m)
	# the shell is mostly particles: a glowing core keeps it visible
	var mi := MeshInstance3D.new()
	var sm := SphereMesh.new(); sm.radius = 0.45; sm.height = 0.9
	mi.mesh = sm
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	mat.albedo_color = Color(0.55, 0.45, 1.0, 0.8)
	mi.material_override = mat
	add_child(mi)

func _physics_process(delta: float) -> void:
	_t += delta
	if not _stopped:
		var step := dir * SPEED * delta
		var q := PhysicsRayQueryParameters3D.create(global_position, global_position + step, 1 | 4)
		if get_world_3d().direct_space_state.intersect_ray(q): _stopped = true
		else: global_position += step
	if _next < BURSTS.size() and _t >= BURSTS[_next]:
		_next += 1
		_burst()
	if _next >= BURSTS.size(): queue_free()

func _burst() -> void:
	var ok := is_instance_valid(owner_actor)
	FX.explosion(get_parent(), global_position, RADIUS * 0.7)
	Sfx.play3d(get_parent(), "Lentiwhisperer_Skill_Lv6_3_a" if _next % 2 == 1 else "Lentiwhisperer_Skill_Lv6_3_b", global_position, 2.0, 90.0)
	for e in get_tree().get_nodes_in_group("actors"):
		if not e.alive or (ok and not Factions.hostile(e, owner_actor)): continue
		var d: float = global_position.distance_to(e.global_position + Vector3.UP * 0.7)
		if d >= RADIUS: continue
		var dmg := DAMAGE * (1.0 - d / RADIUS * (1.0 - MIN_PART))
		if ok:
			if randf() < owner_actor.crit_chance(): dmg *= 1.0 + owner_actor.crit_ratio()
			dmg *= owner_actor.out_damage_mul()
		e.take_damage(dmg, owner_actor if ok else null, false, "skill_109")
	for it in get_tree().get_nodes_in_group("skill_items"):
		if ok and not Factions.hostile(it, owner_actor): continue
		var d2: float = global_position.distance_to(it.global_position)
		if d2 < RADIUS: it.take_damage(DAMAGE * (1.0 - d2 / RADIUS * (1.0 - MIN_PART)), owner_actor if ok else null)
