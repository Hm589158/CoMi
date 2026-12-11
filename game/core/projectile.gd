class_name Projectile
extends Node3D
## Rockets / energy bolts (original BulletSpeed < 100).

var shooter
var weapon_id := ""
var damage := 100.0
var speed := 40.0
var splash := 0.0
var splash_min := 0.4   # damage share left at the splash edge (ExplosionConfig MaxRangeDamagePercent)
var self_safe := false   # G25 Zombies Z8: the blast spares the shooter (an Ascended launcher)
var model_path := ""
var fx_key := ""        # UnityFX bullet prefab (weaponbullets/...): particles and trails
var hit_fx := ""        # WeaponHitParticle shown where it lands
var _fx: UnityFX
var hit_sound := ""     # played where it lands (Weap_alien_suger_atk for the Candy Cane)
var no_light := false
var tint := Color(0, 0, 0, 0)   # G25 Zombies: a Power Forge weapon's bolt colour (Weapon.shot_tint)
var time_bomb := false  # COURTROOM: a wall or ground hit leaves a TimeBomb
var _expired := false
var dir := Vector3.FORWARD
var life := 5.0
## Defender L-1 (Weapon012BulletScript): the slow shell carries a mini turret that shoots the
## nearest enemy within 18 m every 0.2 s for AttrDMGEx (26) damage while it flies.
var seeker_damage := 0.0
## Engi tracer bullets (WeaponBulletProtossScript): turn half-way toward the locked target every
## frame, start a few frames late, never headshot; Lv 2 stacks +10 % on the same victim.
var homing = null
var delay := 0.0
var no_head := false
var _direct_head := false   # G13: the direct hit landed on the head hitbox
var flat := false       # fixed damage, not scaled by the shooter's buffs (accessory pets)
var crit_mul := 1.0     # HandleHitInfo's crit roll (a headshot replaces it with the head multiplier)
var snap_damage := -1.0 # damage after HandleHitInfo (crit, buffs, Ghost), taken once per shot
const SEEKER_RADIUS := 18.0
const SEEKER_INTERVAL := 0.2
var _seek_t := 0.0

## The shooter's HandleHitInfo for this shot, once: at launch for most weapons, where it lands for
## COURTROOM. Flat damage (pets) is not touched.
func snap() -> void:
	if snap_damage >= 0.0: return
	if flat or not is_instance_valid(shooter):
		snap_damage = damage; return
	var r: Array = shooter.handle_hit(damage)
	snap_damage = r[0]; crit_mul = r[1]

func launch(from: Vector3, direction: Vector3) -> void:
	global_position = from
	reset_physics_interpolation()   # placed, not moved: no interpolated frame from where it was added
	dir = direction
	_fx = UnityFX.create(fx_key) if fx_key != "" else null
	if _fx:
		add_child(_fx)
		_fx.rotation.y = PI   # Unity bullets fly along +Z, this node along -Z
		_fx.owner_life = -1.0   # lives until the projectile lands
		if tint.a > 0.0: _fx.recolor(tint)
		_fx.play()
	elif model_path != "":
		var m: Node3D = load(model_path).instantiate()
		add_child(m)
	else:
		var mi := MeshInstance3D.new()
		var sm := SphereMesh.new(); sm.radius = 0.12; sm.height = 0.24
		mi.mesh = sm
		add_child(mi)
	if not no_light:
		var l := OmniLight3D.new(); l.light_color = Color(tint, 1.0) if tint.a > 0.0 else Color(0.5, 0.8, 1.0); l.omni_range = 2.5; l.light_energy = 1.5
		add_child(l)
	var up := Vector3.UP if absf(dir.y) < 0.95 else Vector3.RIGHT
	look_at(global_position + dir, up)

func _physics_process(delta: float) -> void:
	if delay > 0.0:
		delay -= delta; return
	if homing != null and is_instance_valid(homing) and homing.alive:
		var want: Vector3 = (homing.global_position + Vector3.UP - global_position).normalized()
		dir = dir.slerp(want, 0.5).normalized()
		look_at(global_position + dir, Vector3.UP if absf(dir.y) < 0.95 else Vector3.RIGHT)
	life -= delta
	if life <= 0.0:
		_expired = true
		_explode(global_position, Vector3.UP, null); return
	if seeker_damage > 0.0 and is_instance_valid(shooter):
		_seek_t -= delta
		if _seek_t <= 0.0:
			_seek_t = SEEKER_INTERVAL
			_seek()
	var step := dir * speed * delta
	var excl: Array[RID] = []
	var team := -1
	if is_instance_valid(shooter):
		excl.append_array(shooter.shot_exclude())
		excl.append_array(SkillItem.friendly_rids(get_tree(), shooter.team))
		team = shooter.team
	var hit := Weapon.cast(self, global_position, global_position + step, excl, team, 0, shooter if is_instance_valid(shooter) else null)
	if hit:
		_direct_head = hit.get("head", false)
		_explode(hit.position, hit.normal, hit.collider)
	else:
		global_position += step

func _seek() -> void:
	var best = null
	var best_d := SEEKER_RADIUS
	for a in get_tree().get_nodes_in_group("actors"):
		if not a.alive or not Factions.hostile(a, shooter): continue
		var d: float = a.global_position.distance_to(global_position)
		if d < best_d: best = a; best_d = d
	if best == null: return
	var to: Vector3 = best.global_position + Vector3.UP
	var excl: Array[RID] = shooter.shot_exclude()
	excl.append_array(SkillItem.friendly_rids(get_tree(), shooter.team))
	var hit := Weapon.cast(self, global_position, global_position + (to - global_position).normalized() * 100.0, excl, shooter.team, 0, shooter)
	if hit.is_empty(): return
	FX.tracer(get_parent(), global_position, hit.position, Color(0.5, 0.85, 1.0, 0.9), 0.025)
	if hit.collider is Actor:
		hit.collider.take_damage(seeker_damage, shooter, false, weapon_id)
	elif SkillItem.from_hit(hit.collider):
		SkillItem.from_hit(hit.collider).take_damage(seeker_damage, shooter, false, weapon_id)

func _explode(pos: Vector3, normal: Vector3, direct) -> void:
	set_physics_process(false)
	var world := get_parent()
	global_position = pos
	if _fx and is_instance_valid(_fx):   # the bullet's particles and trail fade out where it landed
		_fx.reparent(world)
		_fx.stop()
	var hit_shown := UnityFX.hit(world, hit_fx, pos) != null
	if hit_sound != "": Sfx.play3d(world, hit_sound, pos, -2.0, 60.0)
	# COURTROOM runs HandleHitInfo only from OnBulletHit: a shot that expires in the air hits nothing
	if not (time_bomb and direct == null): snap()
	var surface := direct != null and not (direct is Actor) and not (direct is TrainTarget) and SkillItem.from_hit(direct) == null
	if time_bomb and surface and not _expired:
		var bomb := TimeBomb.new()
		bomb.shooter = shooter
		bomb.weapon_id = weapon_id
		bomb.damage = snap_damage   # HandleHitInfo at placement (heals the Ghost suit once)
		world.add_child(bomb)
		bomb.global_position = pos + normal * 0.2
		hit_shown = true
	if splash > 0.0:
		if not hit_shown: FX.explosion(world, pos, splash)
		Sfx.play3d(world, "Weap_explo_med", pos, 2.0, 90.0)
		for a in get_tree().get_nodes_in_group("actors"):
			if not a.alive: continue
			if is_instance_valid(shooter) and a != shooter and not Factions.hostile(a, shooter): continue
			var d: float = (a.global_position + Vector3.UP * 0.7).distance_to(pos)
			if d < splash:
				var f := 1.0 - (d / splash) * (1.0 - splash_min)
				if a == shooter:
					if self_safe: continue
					f *= 0.5
				a.take_damage((snap_damage if a != shooter else damage) * f, shooter if is_instance_valid(shooter) else null, false, weapon_id, false, true)
		for it in get_tree().get_nodes_in_group("skill_items"):
			if is_instance_valid(shooter) and not Factions.hostile(it, shooter): continue
			var idist: float = (it.global_position + Vector3.UP * 0.7).distance_to(pos)
			if idist < splash: it.take_damage(snap_damage * (1.0 - (idist / splash) * (1.0 - splash_min)), shooter if is_instance_valid(shooter) else null)
		for t in get_tree().get_nodes_in_group("train_targets"):
			var td: float = (t.global_position + Vector3.UP).distance_to(pos)
			if td < splash: t.take_damage(damage * (1.0 - 0.6 * (td / splash)), shooter, false, weapon_id)
	else:
		if weapon_id == "weapon_068":   # WeaponBulletProtossScript.Explode: Weapon_068_BulletHitParticle + "Weap_explo"
			if not hit_shown: FX.explosion(world, pos, 0.7)
			Sfx.play3d(world, "Weap_explo_med", pos, -6.0, 60.0)
		if direct is Actor and is_instance_valid(shooter):
			var head: bool = not no_head and _direct_head   # G13: the HeadNub sphere was hit
			var d: float = snap_damage * (Weapon.head_mul() / crit_mul if head else 1.0)
			if weapon_id == "weapon_068" and shooter.hero: d *= shooter.hero.protoss_buff(direct)
			direct.take_damage(d, shooter, head, weapon_id, false, weapon_id == "weapon_068")   # the Protoss shell explodes
			# HunterArrowBulletScript.HitTargetPlayer: a bolt that reaches the marked enemy heals the
			# hunter by its whole damage
			if weapon_id == "weapon_072" and shooter.hero and direct == shooter.hero.marked: shooter.heal(d)
			if not hit_shown: FX.blood(world, pos)
		elif direct is TrainTarget:
			direct.take_damage(damage, shooter, false, weapon_id)
			if not hit_shown: FX.spark(world, pos, normal, 0.4)
		elif SkillItem.from_hit(direct) and is_instance_valid(shooter):
			SkillItem.from_hit(direct).take_damage(snap_damage, shooter, false, weapon_id)
			if not hit_shown: FX.spark(world, pos, normal, 0.4)
		elif not hit_shown:
			FX.spark(world, pos, normal, 0.4)
	queue_free()
