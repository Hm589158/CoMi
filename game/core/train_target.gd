class_name TrainTarget
extends StaticBody3D
## Shooting Range target (original TrainEnemyScript). Types:
##  1 static, 2 slide 1 m/s, 3 slide 2 m/s, 4/5 burst-move 5 m/s (type 5 also falls after 6 s).
## Stands up (rotate X 90° -> 0° over 0.6 s), falls down when destroyed. Damage x WeaponConfig.TrainDmgPer.

signal destroyed(target, score, energy)
signal vanished(target)

const MODELS := {1: "TrainEnemy01", 2: "TrainEnemy02", 3: "TrainEnemy02", 4: "TrainEnemy03", 5: "TrainEnemy03"}
const AUTO_DISAPPEAR := 6.0

var type := 1
var hp := 120.0
var max_hp := 120.0
var score := 20.0
var energy := 12.0
var bound := Vector2(-10, 10)      # world-x range it may move in
var _pivot: Node3D
var _speed := 0.0
var _dir := 1.0
var _moving := true
var _timer := 0.0
var _move_time := 2.5
var _age := 0.0
var _falling := false
var _ready_to_hit := false

func setup(p_type: int, cfg: Dictionary, p_bound: Vector2, face_to: Vector3) -> void:
	type = p_type
	hp = float(cfg.hp); max_hp = hp
	score = float(cfg.score); energy = float(cfg.energy)
	bound = p_bound
	add_to_group("train_targets")
	collision_layer = 2
	collision_mask = 0
	# face the firing line
	var d := face_to - global_position
	rotation.y = atan2(d.x, d.z)
	_pivot = Node3D.new()
	add_child(_pivot)
	var path := "res://Assets/Resources/enemy/%s.prefab.scn" % MODELS.get(type, "TrainEnemy01")
	var model: Node3D = load(path).instantiate()
	_pivot.add_child(model)
	for n in model.find_children("*", "Area3D", true, false): n.queue_free()   # Unity trigger collider
	# re-centre the board: bottom-centre at the target origin
	var box := _local_aabb(model)
	model.position -= Vector3(box.get_center().x, box.position.y, box.get_center().z)
	var cs := CollisionShape3D.new()
	var shape := BoxShape3D.new()
	shape.size = Vector3(maxf(box.size.x, 0.6), maxf(box.size.y, 0.6), 0.4)
	cs.shape = shape
	cs.position.y = box.size.y * 0.5
	add_child(cs)
	match type:
		2: _speed = 1.0
		3: _speed = 2.0
		4, 5: _speed = 5.0; _move_time = randf_range(1.0, 2.5)
	_dir = 1.0 if randf() < 0.5 else -1.0
	# stand up
	_pivot.rotation.x = deg_to_rad(90)
	var tw := create_tween()
	tw.tween_property(_pivot, "rotation:x", 0.0, 0.6).set_ease(Tween.EASE_OUT).set_trans(Tween.TRANS_EXPO)
	tw.tween_callback(func(): _ready_to_hit = true)
	_ready_to_hit = true   # original targets can be hit while standing up

func _local_aabb(root: Node3D) -> AABB:
	var out := AABB(); var first := true
	for mi in root.find_children("*", "MeshInstance3D", true, false):
		var xf: Transform3D = global_transform.affine_inverse() * mi.global_transform
		var b: AABB = xf * mi.get_aabb()
		out = b if first else out.merge(b)
		first = false
	return out if not first else AABB(Vector3(-1, 0, -0.1), Vector3(2, 2, 0.2))

func _physics_process(delta: float) -> void:
	if _falling: return
	_age += delta
	if type == 5 and _age > AUTO_DISAPPEAR:
		vanished.emit(self)
		fall_down()
		return
	if _speed <= 0.0: return
	if type >= 4:
		_timer += delta
		if _moving and _timer > _move_time:
			_moving = false; _timer = 0.0
		elif not _moving and _timer > 1.5:
			_moving = true; _timer = 0.0; _move_time = randf_range(1.0, 2.5)
		if not _moving: return
	global_position.x += _dir * _speed * delta
	if global_position.x > bound.y: global_position.x = bound.y; _dir = -1.0
	elif global_position.x < bound.x: global_position.x = bound.x; _dir = 1.0

## Called by weapons / projectiles (same signature as Actor.take_damage).
func take_damage(amount: float, attacker, headshot: bool, wid: String) -> void:
	if _falling or hp <= 0.0: return
	var mul := float(DB.WEAPONS.get(wid, {}).get("TrainDmgPer", 1.0))
	if mul <= 0.0: mul = 1.0
	var dmg := amount * mul
	var before := hp
	hp -= dmg
	var world := get_parent()
	if world and world.get("hud") and world.hud.get("damage_numbers"):
		world.hud.damage_numbers.spawn(minf(dmg, before), global_position + Vector3.UP * 1.4, headshot)
	if hp <= 0.0:
		destroyed.emit(self, score, energy)
		Sfx.play3d(get_parent(), "imp_amour", global_position, -4.0, 40.0)
		fall_down()

func fall_down() -> void:
	if _falling: return
	_falling = true
	collision_layer = 0
	var tw := create_tween()
	tw.tween_property(_pivot, "rotation:x", deg_to_rad(90), 0.6).set_ease(Tween.EASE_OUT).set_trans(Tween.TRANS_EXPO)
	tw.tween_callback(queue_free)
