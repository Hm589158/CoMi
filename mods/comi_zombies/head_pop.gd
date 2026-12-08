extends SkeletonModifier3D
## G25 Zombies (Z3e): a zombie killed by a headshot loses its head in a puff of green goo (the
## cartoon way: it shrinks away, no gore). Runs after the animation each skeleton update, so the
## clips' own head keys cannot bring it back; ZombieRig.revive puts it back for the next rise.

const POP_TIME := 0.09
var head := -1
var t := -1.0                   # time since the pop; < 0: the head is on

func pop() -> void:
	t = 0.0
	active = true

func restore() -> void:
	t = -1.0
	active = false
	var sk := get_skeleton()
	if sk and head >= 0: sk.set_bone_pose_scale(head, Vector3.ONE)

func _process_modification() -> void:
	var sk := get_skeleton()
	if sk == null or head < 0 or t < 0.0: return
	t += get_process_delta_time()
	var k := clampf(1.0 - t / POP_TIME, 0.001, 1.0)
	sk.set_bone_pose_scale(head, Vector3.ONE * k)
