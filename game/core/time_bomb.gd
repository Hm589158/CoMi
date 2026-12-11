class_name TimeBomb
extends Node3D
## COURTROOM (WeaponEnemy053.OnBulletHit): where its bullet hits a wall or the ground it leaves
## Weapon_053_Bullet_TimeBomb (WeaponBulletTimeBombScript): it explodes 3 s later, or at once when
## an enemy touches it, hurting every enemy within ExplosionConfig TimeBomb (type 3) range with
## damage x (1 - d / range x (1 - MaxRangeDamageMinPercent)), never its owner. The explosion is the
## weapon's Weapon_053_BulletHitParticle plus "Weap_explo".
const FUSE := 3.0
const TOUCH_RADIUS := 1.0
var shooter
var weapon_id := "weapon_053"
var damage := 0.0
var _t := 0.0
var _fx: UnityFX
var _done := false

func _ready() -> void:
	_fx = UnityFX.create("weaponbullets/Weapon_053_Bullet_TimeBomb")
	if _fx:
		_fx.owner_life = -1.0
		add_child(_fx)
		_fx.play()

func _physics_process(delta: float) -> void:
	if _done: return
	_t += delta
	if _t >= FUSE:
		explode(); return
	for a in get_tree().get_nodes_in_group("actors"):
		if a.alive and _hostile(a) and (a.global_position + Vector3.UP * 0.7).distance_to(global_position) < TOUCH_RADIUS:
			explode(); return

func explode() -> void:
	if _done: return
	_done = true
	var cfg: Dictionary = DB.EXPLOSIONS["3"]
	var r := float(cfg.max_range)
	var keep := 1.0 - float(cfg.min_percent)
	var owner_ok := is_instance_valid(shooter)
	var pos := global_position
	for a in get_tree().get_nodes_in_group("actors"):
		if not a.alive or a == shooter or not _hostile(a): continue
		var d: float = (a.global_position + Vector3.UP * 0.7).distance_to(pos)
		if d < r: a.take_damage(damage * (1.0 - d / r * keep), shooter if owner_ok else null, false, weapon_id, false, true)   # OnHit only: HandleHitInfo ran when it was planted
	for it in get_tree().get_nodes_in_group("skill_items"):
		if not _hostile(it): continue
		var d2: float = it.global_position.distance_to(pos)
		if d2 < r: it.take_damage(damage * (1.0 - d2 / r * keep), shooter if owner_ok else null)
	for t in get_tree().get_nodes_in_group("train_targets"):
		var d3: float = (t.global_position + Vector3.UP).distance_to(pos)
		if d3 < r: t.take_damage(damage * (1.0 - d3 / r * keep), shooter, false, weapon_id)
	var world := get_parent()
	if UnityFX.hit(world, "Weapon_053_BulletHitParticle", pos) == null: FX.explosion(world, pos, 2.0)
	Sfx.play3d(world, "Weap_explo_med", pos, 0.0, 90.0)
	if _fx:
		_fx.reparent(world)
		_fx.stop()
	queue_free()

## An enemy of the bomb's owner (factions); everyone when the owner is gone.
func _hostile(x: Object) -> bool:
	return not is_instance_valid(shooter) or Factions.hostile(x, shooter)
