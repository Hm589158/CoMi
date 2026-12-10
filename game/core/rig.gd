class_name Rig
extends Node3D
## Visual rig: original avatar (Skeleton3D) + legacy split-body animations + weapon socket.
## Upper body (UpBodyRotate subtree) and lower body play separate clips, like Unity's
## AddMixingTransform layers in Player.SplitBodyAnimation.

const ANIMS := preload("res://game/anim/player_anims.res")
const UPPER_ROOT := "UpBodyRotate"

var skeleton: Skeleton3D
var avatar: Node3D
var anim: AnimationPlayer
var tree: AnimationTree
var socket: BoneAttachment3D
var suffix := "_SubmachineGuns"
var _dead := false
var pitch := 0.0          # radians, applied to UpBodyRotate after animation
var _upbody := -1
var special := ""          # full-body skill clip (Spin01_Knife, Assassinate...) overriding play()
var special_upper := ""    # upper-body skill clip (Throw01_HandGun_UpperBody...)
var special_speed := 1.0
var special_fire_ok := false  # the full-body special still shows the upper-body fire clip
var _bp: AnimationNodeBlendTree
const HALVES := ["lower", "upper"]
const SLOTS := ["a", "b"]
var _slot := {"lower": "a", "upper": "a"}
const XFADE := 0.3           # Player.AnimationCrossFade default
const XFADE_IDLE_UP := 0.15  # PlayerIdleState: the upper body settles faster
const XFADE_FIRE_END := 0.1  # the fire clip ends on the aim pose (the original stops it outright)
## PlayerRunState / PlayerRunAndShootState: Avatar_015 (Sarutobi, model Role21) runs its legs at
## x0.75 of the run speed; its upper body keeps the full speed.
const SLOW_LEGS_MODEL := "Role21"
const RUN_LEGS_SLOW := 0.75
const NINJA_FLAG := "31"   # Prop_Ninja_Wing
var _fire_left := 0.0
var _fire_clip := ""
var _fire_new := false
var model := ""
var props := {}            # prop type -> mounted node (Player.m_PropObjects)
var _flag_run := false     # the Warrior Flag runs at speed 2
## Perf (G16): a bot off the screen poses its skeleton every LOD_EVERY frames instead of every
## frame (the skinning and blend tree are the biggest per-fighter CPU cost on a phone). The clock
## keeps running, so its hitboxes still follow the animation, at 15 Hz.
const LOD_EVERY := 4
var lod := false
var _lod_vis: VisibleOnScreenNotifier3D
var _lod_acc := 0.0
var _lod_frame := 0
var lod_poses := 0         # skeleton updates done by the LOD clock (tests)

func setup(avatar_name: String) -> void:
	set_process(false)
	var ps: PackedScene = load("res://Assets/Resources/avatars/%s.prefab.scn" % avatar_name)
	model = avatar_name
	avatar = ps.instantiate()
	avatar.rotation.y = PI   # original models face +Z; Godot forward is -Z
	add_child(avatar)
	skeleton = avatar.get_node("Skeleton3D")
	for mi in skeleton.get_children():
		if mi is MeshInstance3D and mi.skin != null:
			mi.skeleton = NodePath("..")
	_match_player_rig()
	_add_prop_bone()
	_add_head_nub()
	_upbody = skeleton.find_bone(UPPER_ROOT)
	anim = AnimationPlayer.new()
	anim.name = "AnimationPlayer"
	avatar.add_child(anim)
	anim.root_node = NodePath("..")
	anim.add_animation_library("", ANIMS)
	_build_tree()
	socket = BoneAttachment3D.new()
	socket.name = "WeaponSocket"
	skeleton.add_child(socket)
	socket.bone_name = "Bip01 Prop1"
	skeleton.skeleton_updated.connect(_apply_pitch)

## Weapon.Mount: local Quaternion.Euler(0, 0, 270), reflected across X by the importer.
## Both gameplay and shop previews use the same socket-space transform.
func mount_weapon(node: Node3D) -> void:
	socket.add_child(node)
	node.transform = Props.unity_xform(Vector3.ZERO, Vector3(0, 0, 270))

## Player.MountProps: each accessory on its bone (Props.mount_info), with its particles running.
## Head props that cover the face hide the avatar's own helmet_* mesh.
func mount_props(types: Array, shop := false) -> void:
	for t in props: if is_instance_valid(props[t]): props[t].queue_free()
	props.clear()
	_flag_run = false
	for mi in avatar.find_children("helmet_*", "GeometryInstance3D", true, false): mi.visible = true
	for t in types:
		var m := Props.mount_info(t, model, shop)
		if m.is_empty(): continue
		var fx := UnityFX.create(m.scene)
		if fx == null: continue
		fx.auto_free = false
		fx.owner_life = -1.0
		fx.name = String(m.scene).get_file()
		var inst := fx.get_child(0) as Node3D
		var sc: Vector3 = m.scale if m.scale != Vector3.ONE else inst.basis.get_scale()
		inst.transform = Transform3D.IDENTITY
		var xf := Props.unity_xform(m.pos, m.rot)
		fx.transform = Transform3D(xf.basis.scaled_local(sc), xf.origin)
		var parent: Node3D = avatar
		if m.bone != "":
			var bone: String = m.bone if skeleton.find_bone(m.bone) != -1 else Props.HEAD
			var ba := skeleton.get_node_or_null("Prop_" + bone.replace(" ", "_")) as BoneAttachment3D
			if ba == null:
				ba = BoneAttachment3D.new()
				ba.name = "Prop_" + bone.replace(" ", "_")
				skeleton.add_child(ba)
				ba.bone_name = bone
			parent = ba
		if t == "5": SeraphWings.dress(fx)
		parent.add_child(fx)
		fx.play()
		if t in Props.PETS: LegacyAnim.rest(fx, "Idle" if shop else "Move")
		props[t] = fx
		if m.hide_helmet:
			for mi in avatar.find_children("helmet_*", "GeometryInstance3D", true, false): mi.visible = false

## AvatarMounter puts every suit's mesh on Player.prefab's bones, which the shared clips animate.
## Role13 (SUIT OF MYSTERY) ships a skeleton whose bone frames are turned (Spine 180 degrees,
## Pelvis 90) although its skin is bound to Player.prefab's pose: the clips, which set Player.prefab
## local rotations, laid the fighter on its side. Such a skeleton takes Player.prefab's rests.
## The other suits match it (their few-mm bone lengths are kept).
const RIG_TOLERANCE_DEG := 1.0
func _match_player_rig() -> void:
	var ref: Node = load("res://Assets/Resources/player/Player.prefab.scn").instantiate()
	var rests := {}
	for n in ref.find_children("*", "Node3D", true, false): rests[String(n.name)] = n.transform
	ref.free()
	var turned := false
	for i in skeleton.get_bone_count():
		var nm := skeleton.get_bone_name(i)
		if not rests.has(nm): continue
		var q: Quaternion = rests[nm].basis.get_rotation_quaternion()
		if rad_to_deg(skeleton.get_bone_rest(i).basis.get_rotation_quaternion().angle_to(q)) > RIG_TOLERANCE_DEG:
			turned = true
			break
	if not turned: return
	for i in skeleton.get_bone_count():
		var nm := skeleton.get_bone_name(i)
		if rests.has(nm):
			skeleton.set_bone_rest(i, rests[nm])
			skeleton.reset_bone_pose(i)

func _add_prop_bone() -> void:
	if skeleton.find_bone("Bip01 Prop1") != -1: return
	var ref: Node = load("res://Assets/Resources/player/Player.prefab.scn").instantiate()
	var prop: Node3D = ref.get_node("Bip01/UpBodyRotate/Bip01 Prop1")
	var idx := skeleton.add_bone("Bip01 Prop1")
	skeleton.set_bone_parent(idx, skeleton.find_bone(UPPER_ROOT))
	skeleton.set_bone_rest(idx, prop.transform)
	skeleton.reset_bone_pose(idx)
	ref.free()

## Role17 (Santa Claus) is the only avatar without `Bip01 HeadNub`. In Unity the avatar mesh is
## re-bound onto Player.prefab's bones (AvatarMounter), so Santa still had the head collider; here
## the hitboxes hang off the avatar's own skeleton, and without the bone he got none at all and
## bullets went through him. Borrow the bone from Player.prefab like Bip01 Prop1.
func _add_head_nub() -> void:
	var head := skeleton.find_bone("Bip01 Head")
	if skeleton.find_bone("Bip01 HeadNub") != -1 or head == -1: return
	var ref: Node = load("res://Assets/Resources/player/Player.prefab.scn").instantiate()
	var nub: Node3D = ref.get_node("Bip01/UpBodyRotate/Bip01 Spine/Bip01 Spine1/Bip01 Neck/Bip01 Head/Bip01 HeadNub")
	var idx := skeleton.add_bone("Bip01 HeadNub")
	skeleton.set_bone_parent(idx, head)
	skeleton.set_bone_rest(idx, nub.transform)
	skeleton.reset_bone_pose(idx)
	ref.free()

func _upper_filters() -> Array:
	var out := []
	var ub := skeleton.find_bone(UPPER_ROOT)
	for i in skeleton.get_bone_count():
		var p := i
		while p != -1 and p != ub: p = skeleton.get_bone_parent(p)
		if p == ub and i != ub: out.append(NodePath("Skeleton3D:" + skeleton.get_bone_name(i)))
	return out

## Each body half is a Transition between two clip slots (a / b, each with its own speed). A new clip
## goes into the idle slot and the half cross-fades to it, like Unity's Animation.CrossFade; Play
## (fire, death) is the same switch with no fade.
func _build_tree() -> void:
	tree = AnimationTree.new()
	tree.name = "AnimationTree"
	avatar.add_child(tree)
	tree.root_node = NodePath("..")
	tree.anim_player = tree.get_path_to(anim)
	_bp = AnimationNodeBlendTree.new()
	var y := 0
	for h in HALVES:
		var tr := AnimationNodeTransition.new()
		tr.allow_transition_to_self = true
		for k in SLOTS:
			tr.add_input(k)
			_bp.add_node("%s_%s" % [h, k], AnimationNodeAnimation.new(), Vector2(0, y))
			_bp.add_node("%s_%s_s" % [h, k], AnimationNodeTimeScale.new(), Vector2(150, y))
			_bp.connect_node("%s_%s_s" % [h, k], 0, "%s_%s" % [h, k])
			y += 100
		for i in SLOTS.size(): tr.set_input_reset(i, true)
		_bp.add_node(h, tr, Vector2(300, y - 150))
		for i in SLOTS.size(): _bp.connect_node(h, i, "%s_%s_s" % [h, SLOTS[i]])
	var blend := AnimationNodeBlend2.new()
	blend.filter_enabled = true
	for f in _upper_filters(): blend.set_filter_path(f, true)
	_bp.add_node("mix", blend, Vector2(450, 150))
	_bp.connect_node("mix", 0, "lower")
	_bp.connect_node("mix", 1, "upper")
	_bp.connect_node("output", 0, "mix")
	tree.tree_root = _bp
	tree.set("parameters/mix/blend_amount", 1.0)
	tree.active = true

func enable_lod() -> void:
	if lod or tree == null: return
	lod = true
	tree.callback_mode_process = AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_MANUAL
	_lod_vis = VisibleOnScreenNotifier3D.new()
	_lod_vis.name = "LodVisibility"
	_lod_vis.aabb = AABB(Vector3(-1.2, -0.2, -1.2), Vector3(2.4, 2.8, 2.4))
	add_child(_lod_vis)
	_lod_frame = randi() % LOD_EVERY   # spread the bots over the frames
	set_process(true)

func _process(delta: float) -> void:
	_lod_acc += delta
	_lod_frame += 1
	if _lod_vis.is_on_screen() or _lod_frame % LOD_EVERY == 0:
		if tree.active: tree.advance(minf(_lod_acc, 0.25))
		lod_poses += 1
		_lod_acc = 0.0

func _clip(base: String, part: String) -> String:
	for s in [suffix, "_SubmachineGuns", "_HandGun"]:
		var n: String = base + s + part
		if anim.has_animation(n): return n
	return ""

func clip_length(clip: String) -> float:
	return anim.get_animation(clip).length if anim.has_animation(clip) else 0.0

func set_suffix(s: String) -> void:
	suffix = s

## The slot that is (fading to) playing on a body half, and its clip (tests, previews).
func active_node(half: String) -> AnimationNodeAnimation:
	return _bp.get_node("%s_%s" % [half, _slot[half]])

func current_clip(half: String) -> String:
	return String(active_node(half).animation)

## Unity Animation.CrossFade(clip, fade) on one body half. The same clip keeps playing (only its
## direction can change) unless restart; a new clip starts from its first key in the other slot.
func _go(half: String, clip: String, fade: float, restart := false, backward := false) -> void:
	if clip == "": return
	var mode := AnimationNodeAnimation.PLAY_MODE_BACKWARD if backward else AnimationNodeAnimation.PLAY_MODE_FORWARD
	var cur := active_node(half)
	if not restart and cur.animation == StringName(clip):
		if cur.play_mode != mode: cur.play_mode = mode
		return
	var nxt: String = SLOTS[1] if _slot[half] == SLOTS[0] else SLOTS[0]
	var n: AnimationNodeAnimation = _bp.get_node("%s_%s" % [half, nxt])
	n.animation = clip
	n.play_mode = mode
	(_bp.get_node(half) as AnimationNodeTransition).xfade_time = fade
	tree.set("parameters/%s/transition_request" % half, nxt)
	_slot[half] = nxt

func _speed(half: String, scale: float) -> void:
	tree.set("parameters/%s_%s_s/scale" % [half, _slot[half]], scale)

## state: "idle" | "run"; reloading drives the upper body (reload_time: the time it takes, so the
## clip fits it like PlayerReloadState). backward plays the run cycle in reverse; speed scales both
## halves of the run cycle to the ground speed (PlayerRunState sets it on both).
## firing keeps showing the fire clip (previews; in a match the shots call fire()).
func play(state: String, firing := false, reloading := false, backward := false, speed := 1.0, reload_time := 0.0) -> void:
	if _dead: return
	_fire_left -= get_physics_process_delta_time()
	if firing and _fire_left <= 0.0: fire(0.0)
	var shooting := _fire_left > 0.0 and _fire_clip != ""
	if special != "":
		# a split clip ("JumpIdle01_Protoss" -> _LowerBody / _UpperBody) or one whole-body clip;
		# firing still shows the weapon's fire clip on the upper body (gliding Engi shoots)
		var lo_c := special + "_LowerBody" if anim.has_animation(special + "_LowerBody") else special
		var up_c := special + "_UpperBody" if anim.has_animation(special + "_UpperBody") else special
		_go("lower", lo_c, XFADE); _speed("lower", special_speed)
		if not (shooting and special_fire_ok):
			_go("upper", up_c, XFADE); _speed("upper", special_speed)
		_fire_new = false
		return
	var run := state == "run"
	var base := "Run01" if run else "Idle01"
	var lo_fire := _clip("Fire01", "_LowerBody")
	if shooting and not run and lo_fire != "" and (_fire_new or current_clip("lower") == lo_fire):
		# a standing shot also plays the legs' Fire01 (ClampForever, speed 1)
		if _fire_new: _go("lower", lo_fire, 0.0, true); _speed("lower", 1.0)
	else:
		_go("lower", _clip(base, "_LowerBody"), XFADE, false, backward and run)
		_speed("lower", speed * (RUN_LEGS_SLOW if model == SLOW_LEGS_MODEL else 1.0) if run else 1.0)
	if run != _flag_run and props.has(NINJA_FLAG) and is_instance_valid(props[NINJA_FLAG]):
		_flag_run = run   # PlayerRunState: the Warrior Flag's role_021_flag_idle at speed 2 while running
		LegacyAnim.set_speed(props[NINJA_FLAG], 2.0 if run else 1.0)
	if special_upper != "":
		_go("upper", special_upper, XFADE); _speed("upper", special_speed)
	elif reloading:
		var c := _clip("Reload01", "_UpperBody")
		if c != "" and current_clip("upper") != c:
			_go("upper", c, XFADE)
			_speed("upper", clip_length(c) / reload_time if reload_time > 0.05 else 1.0)
	elif shooting:
		pass   # the shot's clip plays out (fire)
	else:
		var from_fire := current_clip("upper") == _fire_clip
		_go("upper", _clip(base, "_UpperBody"), XFADE_FIRE_END if from_fire else (XFADE if run else XFADE_IDLE_UP))
		_speed("upper", speed if run else 1.0)
	if not shooting: _fire_clip = ""
	_fire_new = false

## A shot (PlayerShootState): the upper-body fire clip restarts with no fade and is played to its
## end, sped up to fit the fire interval when it is longer; then the half fades back.
func fire(interval: float) -> void:
	if _dead or special_upper != "" or (special != "" and not special_fire_ok): return   # the skill pose wins
	var c := _clip("Fire01", "_UpperBody")
	if c == "": return
	var length := clip_length(c)
	_fire_left = minf(length, interval) if interval > 0.0 else length
	_fire_clip = c
	_fire_new = true
	_go("upper", c, 0.0, true)
	_speed("upper", length / interval if interval > 0.0 and length > interval else 1.0)

## Skill animations (the original PlayerXxxState clips) cross-fade in from their first key.
func play_special(clip: String, upper_only := false, speed := 1.0, fire_ok := false) -> void:
	if not anim.has_animation(clip) and not anim.has_animation(clip + "_LowerBody"): return
	special_fire_ok = fire_ok
	special_speed = speed
	_fire_left = 0.0
	if upper_only:
		special_upper = clip
		_go("upper", clip, XFADE, true); _speed("upper", speed)
	else:
		special = clip
		_go("lower", clip + "_LowerBody" if anim.has_animation(clip + "_LowerBody") else clip, XFADE, true)
		_go("upper", clip + "_UpperBody" if anim.has_animation(clip + "_UpperBody") else clip, XFADE, true)
		_speed("lower", speed); _speed("upper", speed)

func stop_special() -> void:
	special = ""; special_upper = ""; special_speed = 1.0

## PlayerDeadState: AnimationPlay (no fade), ClampForever.
func play_death() -> void:
	_dead = true
	tree.active = false
	var n := "Death01" + suffix
	if not anim.has_animation(n): n = "Death01_SubmachineGuns"
	anim.play(n)

func revive() -> void:
	_dead = false
	stop_special()
	_fire_left = 0.0; _fire_clip = ""
	anim.stop()
	tree.active = true
	for h in HALVES:
		_go(h, _clip("Idle01", "_%sBody" % h.capitalize()), 0.0, true)
		_speed(h, 1.0)

func _apply_pitch() -> void:
	if not is_inside_tree(): return   # skeleton_updated can fire while the scene is being freed
	if _upbody < 0 or _dead or absf(pitch) < 0.001: return
	var pose := skeleton.get_bone_pose(_upbody)
	var parent_g := skeleton.get_bone_global_pose(skeleton.get_bone_parent(_upbody))
	var right_local := (parent_g.basis.inverse() * (skeleton.global_basis.inverse() * global_basis.x)).normalized()
	pose.basis = Basis(right_local, pitch) * pose.basis
	skeleton.set_bone_pose(_upbody, pose)
