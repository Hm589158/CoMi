class_name NinjaClone
extends Node3D
## Sarutobi's Replication clone (original NinjaFenshenScript + SkillEffect/Role21_Fenshen): idles,
## dashes to its target at 50 m/s (Assassinate_Knife2, at most 3 s or until 2 m away), then slashes
## (Skill02_Knife2). Every enemy that touched the blade box during the slash takes the damage when
## the clip ends; the clone then vanishes.

const SPEED := 50.0
const MOVE_MAX := 3.0
const STOP_DIST := 2.0
# Role21_Fenshen trigger box: 0.33 x 0.28 x 2.35 m, centred 1.79 m ahead
const BOX_HALF := Vector3(0.6, 1.2, 1.18)
const BOX_Z := 1.79

var owner_actor: Actor
var target: Actor
var damage := 400.0
var _state := "idle"
var _t := 0.0
var _wait := 1.0
var _hit := {}
var _body: Node3D
var _anim: AnimationPlayer

func start(p_owner: Actor, p_target: Actor, wait: float, dmg: float) -> void:
	owner_actor = p_owner; target = p_target; _wait = wait; damage = dmg
	var ps := load("res://Assets/Resources/skilleffect/Role21_Fenshen.prefab.scn") as PackedScene
	_body = ps.instantiate()
	_body.rotation.y = PI          # original models face +Z
	add_child(_body)
	SkillItem.prep_prefab(_body)
	for n in ["Skeleton3D/Iaido_Chopped_01", "Skeleton3D/_Shadow"]:
		var x := _body.get_node_or_null(n)
		if x: x.visible = false
	_anim = AnimationPlayer.new()
	_body.add_child(_anim)
	_anim.root_node = NodePath("..")
	_anim.add_animation_library("", Rig.ANIMS)
	_play("Skill01_Idle_Knife2")
	FX.explosion(get_parent(), global_position + Vector3.UP * 0.6, 1.0)   # stand-in for the smoke puff

func _play(clip: String) -> void:
	if _anim.has_animation(clip): _anim.play(clip)

func _process(delta: float) -> void:
	_t += delta
	if not is_instance_valid(owner_actor) or not owner_actor.alive:
		queue_free(); return
	match _state:
		"idle":
			if target != null and is_instance_valid(target): _face(target.global_position)
			if _t >= _wait:
				_t = 0.0
				if target != null and is_instance_valid(target) and target.alive:
					_state = "move"; _play("Assassinate_Knife2")
				else:
					_kill()
		"move":
			if target == null or not is_instance_valid(target) or not target.alive:
				_kill(); return
			var to := target.global_position - global_position
			_face(target.global_position)
			if to.length() <= STOP_DIST or _t > MOVE_MAX:
				_kill(); return
			global_position += to.normalized() * minf(SPEED * delta, to.length() - STOP_DIST * 0.9)
		"kill":
			_gather()
			var len := _anim.current_animation_length if _anim.is_playing() else 0.8
			if _t >= len:
				for e in _hit:
					if is_instance_valid(e) and e.alive:
						e.take_damage(damage, owner_actor, false, "skill_107")
						FX.blood(get_parent(), e.global_position + Vector3.UP)
				FX.explosion(get_parent(), global_position + Vector3.UP * 0.6, 1.0)
				queue_free()

func _face(p: Vector3) -> void:
	var d := p - global_position
	if Vector2(d.x, d.z).length() > 0.01: rotation.y = atan2(-d.x, -d.z)

func _kill() -> void:
	_state = "kill"; _t = 0.0
	_play("Skill02_Knife2")
	Sfx.play3d(get_parent(), "act_imp_knife", global_position, -2.0)

## Enemies inside the blade box (local -Z is forward here).
func _gather() -> void:
	for e in get_tree().get_nodes_in_group("actors"):
		if not e.alive or not Factions.hostile(e, owner_actor): continue
		var l: Vector3 = global_transform.affine_inverse() * (e.global_position + Vector3.UP)
		if absf(l.x) < BOX_HALF.x and absf(l.y - 1.0) < BOX_HALF.y and absf(-l.z - BOX_Z) < BOX_HALF.z:
			_hit[e] = true
