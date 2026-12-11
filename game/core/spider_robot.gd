class_name SpiderRobot
extends RemoteUnit
## Mecha smith's Spider Landmine (original SpiderRobotScript + SkillEffect/SpiderRobot_*): a remote
## spider (150 HP, 4 m/s). Stop 1 blows it up at once; stop 2 burrows it (Skill clip) into a mine and
## hands control back 1 s later. The mine goes off when an enemy comes within 0.6 m, after 30 s, or
## when its HP runs out. Blast: ExplosionConfig type 10 (500, 10 m, 50 %).

const MINE_TRIGGER := 0.6
const MINE_LIFE := 30.0
var mine := false
var _mine_t := 0.0
var _frame := 0
var _exploded := false

func start(p_owner: Actor, pos: Vector3) -> void:
	speed = 8.0 * 0.5
	wid = "skill_112"
	build_unit(p_owner, "res://Assets/Resources/skilleffect/SpiderRobot_%s.prefab.scn" % ("Blue" if p_owner.team == 1 else "Red"),
		float(DB.MISC.get("SpiderRobotHp", 150.0)), {
		"idle": "res://Assets/AnimationClip/Idle_6.anim", "move": "res://Assets/AnimationClip/move_forward.anim",
		"skill": "res://Assets/AnimationClip/Skill_0.anim"})
	global_position = pos
	rotation.y = yaw + PI
	play("idle")
	Sfx.play3d(self, "MechaSmith_Skill_Lv2_1", pos, 0.0)

func cam_pivot(_yaw: float) -> Vector3:
	return global_position + Vector3.UP * 0.9

func self_destruct() -> void:
	explode()

func burrow() -> void:
	if mine or not controlled: return
	mine = true
	play("skill")
	Sfx.play3d(self, "MechaSmith_Skill_Lv2_2", global_position, 0.0)
	release(1.0)

func explode() -> void:
	if _exploded: return
	_exploded = true
	if is_instance_valid(owner_actor) and owner_actor.hero:
		owner_actor.hero._blast(global_position, "10", 1.0, wid)
	else:
		FX.explosion(get_parent(), global_position, 4.0)
	die()

func _on_die() -> void:
	super._on_die()
	if not _exploded:   # killed by damage: it still blows up
		_exploded = true
		if is_instance_valid(owner_actor) and owner_actor.hero:
			owner_actor.hero._blast(global_position, "10", 1.0, wid)

func _physics_process(delta: float) -> void:
	if dead: return
	if not is_instance_valid(owner_actor) or not owner_actor.alive:
		die(); return
	_move(delta, true)
	if controlled:
		play("move" if move_input.length() > 0.1 else "idle")
	if mine and not Net.is_client():   # N4 LAN: the host sets the mine off ("idie")
		_mine_t += delta
		_frame += 1
		if _frame % 2 == 0:
			for e in get_tree().get_nodes_in_group("actors"):
				if e.alive and Factions.hostile(e, self) and e.global_position.distance_to(global_position) < MINE_TRIGGER + 0.38:
					explode(); return
		if _mine_t > MINE_LIFE: explode()
