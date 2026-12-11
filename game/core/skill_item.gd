class_name SkillItem
extends Node3D
## Base of the placed skill objects (original ItemScript): turret, EM force field, portal, medical station.
## Owns an HP pool, takes damage from the enemy team only, and marks its collision bodies with
## meta "skill_item" so weapon rays / explosions can find it.

signal destroyed

var owner_actor: Actor
var team := 0
var max_hp := 100.0
var hp := 100.0
var avoid_chance := 0.0        # AdvancingShield.DamageAvoidPercent
var dead := false
var net_key := -1              # N3 LAN: its owner's n-th skill object (the same on every machine)

func setup_item(p_owner: Actor, p_hp: float) -> void:
	owner_actor = p_owner
	team = p_owner.team
	max_hp = maxf(1.0, p_hp)
	hp = max_hp
	add_to_group("skill_items")
	for b in find_children("*", "CollisionObject3D", true, false):
		b.set_meta("skill_item", self)

## Unidot leaves skinned meshes without a skeleton path and keeps Unity's layer numbers
## (outside the camera mask): fix both on a freshly instanced prefab.
static func prep_prefab(n: Node) -> void:
	# Unity Rigidbodies on effect prefabs (Sniper_Craft, dolls...) are moved by script, not physics
	if n is RigidBody3D: n.freeze = true
	for rb in n.find_children("*", "RigidBody3D", true, false): rb.freeze = true
	for mi in n.find_children("*", "MeshInstance3D", true, false):
		mi.layers = 1
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		if mi.skin and mi.skeleton.is_empty():
			var p := mi.get_parent()
			while p and not (p is Skeleton3D): p = p.get_parent()
			if p: mi.skeleton = mi.get_path_to(p)

## Legacy Unity Animation clips target the prefab's bones by transform path ("All/right wing"):
## retarget them onto its converted Skeleton3D (same approach as the KOH tower).
static func legacy_anims(root: Node, clips: Dictionary) -> AnimationPlayer:
	var sk := root.find_child("Skeleton3D", true, false) as Skeleton3D
	if sk == null: return null
	var ap := AnimationPlayer.new()
	ap.name = "LegacyAnim"
	root.add_child(ap)
	ap.root_node = ap.get_path_to(root)
	var lib := AnimationLibrary.new()
	for n in clips:
		var src := load(clips[n]) as Animation
		if src == null: continue
		var a := src.duplicate(true) as Animation
		for i in range(a.get_track_count() - 1, -1, -1):
			var t := a.track_get_type(i)
			if t != Animation.TYPE_POSITION_3D and t != Animation.TYPE_ROTATION_3D and t != Animation.TYPE_SCALE_3D:
				a.remove_track(i); continue
			var bone := String(a.track_get_path(i)).get_slice(":", 0).get_file()
			if sk.find_bone(bone) < 0: a.remove_track(i); continue
			a.track_set_path(i, NodePath("%s:%s" % [root.get_path_to(sk), bone]))
		a.loop_mode = Animation.LOOP_NONE if n == "skill" else Animation.LOOP_LINEAR
		lib.add_animation(n, a)
	ap.add_animation_library("", lib)
	return ap

static func from_hit(collider) -> SkillItem:
	if collider is Object and collider.has_meta("skill_item"):
		var it = collider.get_meta("skill_item")
		if is_instance_valid(it) and not it.dead: return it
	return null

func take_damage(amount: float, attacker, _headshot := false, _wid := "") -> void:
	if dead or amount <= 0.0: return
	if Net.is_client() and not Net.applying: return   # N3 LAN: the host breaks skill objects ("idie")
	if attacker != null and is_instance_valid(attacker) and not Factions.hostile(attacker, self): return
	if avoid_chance > 0.0 and randf() < avoid_chance: return
	hp -= amount
	if hp <= 0.0:
		hp = 0.0
		die()

func die() -> void:
	if dead: return
	dead = true
	if net_key >= 0 and Net.in_match and Net.is_host() and is_instance_valid(owner_actor):
		Net.send_event("idie", [owner_actor.net_index, net_key])
	remove_from_group("skill_items")
	_on_die()
	destroyed.emit()
	queue_free()

func _on_die() -> void:
	pass

## Exceptions for weapon rays: the shooter's own team never hits its own skill objects.
static func friendly_rids(tree: SceneTree, p_team: int) -> Array[RID]:
	var out: Array[RID] = []
	for it in tree.get_nodes_in_group("skill_items"):
		if it.team != p_team: continue
		for b in it.find_children("*", "CollisionObject3D", true, false): out.append(b.get_rid())
	return out
