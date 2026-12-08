class_name SkillPortal
extends SkillItem
## Portal (original PortalScript): placed in pairs by the Portal skill. A team-mate who steps within
## 0.75 m of one portal appears at its partner, and must walk 2 m away from it before it can be used
## again. A portal dies after `life` seconds or when its HP runs out, and takes its partner with it.

const ENTER_RADIUS := 0.75
const EXIT_RADIUS := 2.0

var partner: SkillPortal
var life := 30.0
var _t := 0.0
var _just_arrived := {}          # actor -> true until it leaves EXIT_RADIUS

func build(p_owner: Actor, p_hp: float, p_life: float) -> void:
	var body: Node3D = (load("res://Assets/Resources/skilleffect/Portal.prefab.scn") as PackedScene).instantiate()
	add_child(body)
	SkillItem.prep_prefab(body)
	var tag_on := "tag_blue" if p_owner.team == 1 else "tag_red"
	for n in ["tag_blue", "tag_red"]:
		var x := body.get_node_or_null(n)
		if x: x.visible = n == tag_on
	for a in body.find_children("*", "Area3D", true, false):
		a.monitoring = false; a.collision_layer = 0
	# the glow column (machine_013_m) is driven by its Unity animation (machine_013_a), which is not
	# converted; without it the column floats beside the pad, so only the pad is shown
	var col := body.get_node_or_null("machine_013_m")
	if col: col.visible = false
	setup_item(p_owner, p_hp)
	life = p_life
	Sfx.play3d(self, "sfx_portal_release", global_position, -2.0)

func _process(delta: float) -> void:
	if dead: return
	_t += delta
	if _t > life or not is_instance_valid(owner_actor):
		die(); return
	if partner == null or not is_instance_valid(partner) or partner.dead: return
	for a in get_tree().get_nodes_in_group("actors"):
		if not a.alive or a.team != team or a.net_puppet: continue   # N3 LAN: each machine moves its own fighters
		var d: float = Vector2(a.global_position.x - global_position.x, a.global_position.z - global_position.z).length()
		if _just_arrived.has(a):
			if d > EXIT_RADIUS: _just_arrived.erase(a)
			continue
		if d < ENTER_RADIUS and absf(a.global_position.y - global_position.y) < 2.0:
			partner.receive(a)

func receive(a: Actor) -> void:
	_just_arrived[a] = true
	a.global_position = global_position + Vector3.UP * 0.1
	a.velocity = Vector3.ZERO
	a.reset_physics_interpolation()
	Sfx.play3d(self, "sfx_portal_out", global_position, -2.0)

func _on_die() -> void:
	if partner and is_instance_valid(partner) and not partner.dead:
		var p := partner
		partner = null
		p.partner = null
		p.die()
