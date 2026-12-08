class_name RemoteUnit
extends SkillItem
## Mecha smith's remote-controlled units (original SpiderRobotScript / RemoteAircraftScript): while
## `controlled`, the PlayerController steers the unit instead of the hero and the camera follows it.
## The prefab root is a CharacterBody3D; this node follows it every physics frame.

signal released(delay: float)   # control goes back to the hero after `delay` s

var body: CharacterBody3D
var anim: AnimationPlayer
var move_input := Vector3.ZERO
var yaw := 0.0
var trigger := false
var aim_from := Vector3.ZERO
var aim_to := Vector3.FORWARD
var controlled := true
var speed := 4.0
var wid := ""
var _net_pos = null      # N4 LAN: where its owner's machine has it (the owner is a puppet here)

## Builds the unit from its team prefab and binds the legacy clips {name: AnimationClip file}.
func build_unit(p_owner: Actor, prefab: String, p_hp: float, clips: Dictionary) -> void:
	body = (load(prefab) as PackedScene).instantiate()
	SkillItem.prep_prefab(body)
	if body is CharacterBody3D:
		body.collision_layer = 2          # enemy shots hit it
		body.collision_mask = 1 | 4
		body.add_collision_exception_with(p_owner)
	for s in body.find_children("*", "AudioStreamPlayer3D", true, false): s.queue_free()
	add_child(body)
	anim = SkillItem.legacy_anims(body, clips)
	setup_item(p_owner, p_hp)
	yaw = p_owner.aim_yaw

func play(n: String) -> void:
	if anim and anim.has_animation(n) and anim.current_animation != n: anim.play(n)

## Camera pivot while controlled (behind and above the unit).
func cam_pivot(_yaw: float) -> Vector3:
	return global_position + Vector3.UP * 1.0

func release(delay: float) -> void:
	if not controlled: return
	controlled = false
	trigger = false; move_input = Vector3.ZERO
	released.emit(delay)

## N4 LAN: its owner's machine steers it; this machine follows (HeroSkills.net_state).
func net_follow(pos: Vector3, p_yaw: float, p_trigger: bool, p_from: Vector3, p_to: Vector3) -> void:
	_net_pos = pos
	yaw = p_yaw; trigger = p_trigger
	aim_from = p_from; aim_to = p_to

func _move(delta: float, gravity: bool) -> void:
	if body == null: return
	if is_instance_valid(owner_actor) and owner_actor.net_puppet:
		if _net_pos != null and controlled:
			var to: Vector3 = _net_pos - global_position
			move_input = (Vector3(to.x, 0.0, to.z) * 5.0).limit_length(1.0) if to.length() > 0.05 else Vector3.ZERO   # the clips
			global_position = _net_pos if to.length() > 4.0 else global_position.lerp(_net_pos, 1.0 - exp(-18.0 * delta))
			rotation.y = yaw + PI
		else:
			move_input = Vector3.ZERO
		return
	var v := move_input.limit_length(1.0) * speed if controlled else Vector3.ZERO
	body.velocity.x = v.x; body.velocity.z = v.z
	if gravity:
		body.velocity.y = 0.0 if body.is_on_floor() else body.velocity.y - 22.0 * delta
	else:
		body.velocity.y = 0.0
	body.move_and_slide()
	var p := body.global_position
	body.position = Vector3.ZERO
	global_position = p
	if controlled: rotation.y = yaw + PI   # the models face +Z

func _on_die() -> void:
	if controlled:   # SpecialSkill*: control comes back 0.5 s after the unit is gone
		controlled = false
		released.emit(0.5)
