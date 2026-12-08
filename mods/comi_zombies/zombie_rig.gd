extends Rig
## G25 Zombies: an original avatar in its zombie skin playing the Blender-made Z* clips
## (tools/blender/zombie_anims.py) on a plain AnimationPlayer. Zombies hold no weapon, so there is
## no split-body tree; Zombie picks the clip. Off screen the skeleton is posed at 15 Hz (Rig LOD).

const ZANIMS := preload("res://mods/comi_zombies/anims/zombie_anims.res")
const SKIN := preload("res://mods/comi_zombies/zombie_skin.gd")
const BLEND := 0.2
const HEAD_POP := preload("res://mods/comi_zombies/head_pop.gd")
var clip := ""
var starts := 0                # clips started (N2: a player's machine restarts a clip when this moves)
var head_pop                   # HeadPop modifier (a headshot kill)

func setup(avatar_name: String) -> void:
	set_process(false)
	model = avatar_name
	avatar = load("res://Assets/Resources/avatars/%s.prefab.scn" % avatar_name).instantiate()
	avatar.rotation.y = PI   # original models face +Z; Godot forward is -Z
	add_child(avatar)
	skeleton = avatar.get_node("Skeleton3D")
	SKIN.apply(avatar, avatar_name)
	for mi in skeleton.get_children():
		if mi is GeometryInstance3D: mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_add_head_nub()
	anim = AnimationPlayer.new()
	anim.name = "AnimationPlayer"
	avatar.add_child(anim)
	anim.root_node = NodePath("..")
	anim.add_animation_library("", ZANIMS)
	head_pop = HEAD_POP.new()
	head_pop.name = "HeadPop"
	head_pop.head = skeleton.find_bone("Bip01 Head")
	head_pop.active = false
	skeleton.add_child(head_pop)

## Cross-fades to `name` (no restart when it already plays unless `restart`).
func set_clip(name: String, speed := 1.0, restart := false, blend := BLEND) -> void:
	if _dead and name != "ZDeath": return
	if clip == name and not restart:
		anim.speed_scale = speed
		return
	clip = name
	starts += 1
	anim.play(name, blend)
	if restart: anim.seek(0.0, true)
	anim.speed_scale = speed

func clip_left() -> float:
	return anim.current_animation_length - anim.current_animation_position if anim.is_playing() else 0.0

# The player rig's API that Actor calls: zombies drive their clips themselves.
func play(_state: String, _firing := false, _reloading := false, _backward := false, _speed := 1.0, _reload_time := 0.0) -> void:
	pass

func fire(_interval: float) -> void:
	pass

func mount_props(_types: Array, _shop := false) -> void:
	pass

func play_death() -> void:
	set_clip("ZDeath", 1.0, true, 0.1)
	_dead = true

## The head shrinks away in a puff of goo (a headshot kill).
func pop_head() -> void:
	if head_pop and head_pop.head >= 0: head_pop.pop()

func head_popped() -> bool:
	return head_pop != null and head_pop.t >= 0.0

func revive() -> void:
	if head_pop: head_pop.restore()
	_dead = false
	clip = ""
	anim.speed_scale = 1.0
	set_clip("ZIdle", 1.0, true, 0.0)

func enable_lod() -> void:
	if lod: return
	lod = true
	anim.callback_mode_process = AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_MANUAL
	_lod_vis = VisibleOnScreenNotifier3D.new()
	_lod_vis.name = "LodVisibility"
	_lod_vis.aabb = AABB(Vector3(-1.2, -0.2, -1.2), Vector3(2.4, 2.8, 2.4))
	add_child(_lod_vis)
	_lod_frame = randi() % LOD_EVERY
	set_process(true)

func _process(delta: float) -> void:
	_lod_acc += delta
	_lod_frame += 1
	if _lod_vis.is_on_screen() or _lod_frame % LOD_EVERY == 0:
		anim.advance(minf(_lod_acc, 0.25))
		lod_poses += 1
		_lod_acc = 0.0
