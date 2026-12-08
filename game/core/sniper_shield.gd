class_name SniperShield
extends SkillItem
## Sniper's Energy shield (original AdvancingShieldScript on SkillEffect/Sniper_Shield): a sphere
## (r 1.3 m, 1.5 m up) around the sniper that stops enemy shots until its HP or its time runs out.

const RADIUS := 1.3
var life := 2.5
var _t := 0.0

func build(p_owner: Actor, p_hp: float, p_life: float) -> void:
	life = p_life
	position = Vector3(0, 1.5, 0)
	var ps := load("res://Assets/Resources/skilleffect/Sniper_Shield.prefab.scn") as PackedScene
	if ps:
		var m: Node3D = ps.instantiate()
		SkillItem.prep_prefab(m)
		for b in m.find_children("*", "CollisionObject3D", true, false):
			b.collision_layer = 0; b.collision_mask = 0
		m.position = Vector3(0, -1.5, 0)
		add_child(m)
	var mi := MeshInstance3D.new()   # the bubble itself (prefab glow is particle-based)
	var sm := SphereMesh.new(); sm.radius = RADIUS; sm.height = RADIUS * 2.0
	mi.mesh = sm
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	mat.albedo_color = Color(0.35, 0.7, 1.0, 0.25)
	mi.material_override = mat
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mi)
	var body := StaticBody3D.new()
	body.collision_layer = 2      # enemy weapon rays (Weapon.HIT_MASK) stop on it
	body.collision_mask = 0
	var cs := CollisionShape3D.new()
	var sh := SphereShape3D.new(); sh.radius = RADIUS
	cs.shape = sh
	body.add_child(cs)
	add_child(body)
	body.add_collision_exception_with(p_owner)
	setup_item(p_owner, p_hp)

func _process(delta: float) -> void:
	if dead: return
	_t += delta
	if _t >= life or not is_instance_valid(owner_actor) or not owner_actor.alive:
		die()

func _on_die() -> void:
	if is_instance_valid(owner_actor) and owner_actor.rig and owner_actor.rig.special_upper == "Role028_Skill01":
		owner_actor.rig.stop_special()
