class_name Weapon
extends Node3D
## Runtime weapon driven by the original WeaponConfig values (DB.WEAPONS).
## Hitscan for BulletSpeed >= 100, projectiles otherwise; knife = melee; shotgun = pellet cone.

enum {KNIFE, HANDGUN, HEAVY, SNIPER, SMG, SHOTGUN, ROCKET}
## Shots: world (1), shot-blocking bodies on layer 2 (training targets, units, sniper shields) and the
## actors' bone hitboxes (32, Actor.HITBOX_LAYER). Always query through Weapon.cast().
const HIT_MASK := 1 | 2 | 32
const HEADSHOT_MUL := 1.5               # mean of the original Random.Range(1.25, 1.75) (projectiles use head_mul)
const LONG_MAGS_EXTRA := [1, 1, 2, 2, 3]   # Player.GetWeaponAmmoCapacityAdditive

## Player.cs: a headshot multiplies the damage by Random.Range(1.25, 1.75).
static func head_mul() -> float: return randf_range(1.25, 1.75)

## G13: every shot ray. A hit on an actor's hitbox comes back as {collider: the Actor, head: bool,
## hitbox}; the shooter's own hitboxes (in `ex`), dead actors and, when `team` >= 0, that team's
## actors are passed through (port choice: allies never soak a shot that did nothing to them).
const MAX_CAST_PASSES := 16
## `shooter`: when mods gave fighters factions, the fighters it may not hurt are skipped by faction
## (Factions.hostile) instead of by `team`.
static func cast(node: Node3D, from: Vector3, to: Vector3, ex: Array[RID], team := -1, extra_mask := 0, shooter: Object = null) -> Dictionary:
	var space := node.get_world_3d().direct_space_state
	var excl: Array[RID] = ex.duplicate()
	# A skipped fighter drops out whole (body box and head sphere), so the bound only has to
	# cover a full 6v6 roster plus a few stray colliders.
	for i in MAX_CAST_PASSES:
		var q := PhysicsRayQueryParameters3D.create(from, to, HIT_MASK | extra_mask, excl)
		q.collide_with_areas = true
		var hit := space.intersect_ray(q)
		if hit.is_empty(): return hit
		var c = hit.collider
		if c is Hitbox:
			var a: Actor = c.actor
			if not is_instance_valid(a) or not a.alive or a.get_rid() in ex or (team >= 0 and (a.team == team if shooter == null or Factions.simple else not Factions.hostile(a, shooter))):
				if is_instance_valid(a): excl.append_array(a.shot_exclude())
				else: excl.append(c.get_rid())
				continue
			hit.collider = a
			hit["head"] = c.head
			hit["hitbox"] = c
		return hit
	return {}
# CrosshairScaleAdditive describes an icon scale, not a bullet angle. Give the
# two automatic gun families their own bounded angular spread in degrees.
const AUTO_SPREAD := {
	SMG: {"base_scale": 0.20, "per_shot": 0.04, "cap": 0.35, "recovery": 1.2},
	HEAVY: {"base_scale": 0.27, "per_shot": 0.055, "cap": 0.50, "recovery": 1.2},
}
const AUTO_RECOVERY_DELAY := 0.20

var id := ""
var data := {}
var type := SMG
var actor          # Actor
var model: Node3D
var muzzle: Node3D
var mag := 30
var ammo := 30
## G25 Zombies: spare rounds outside the magazine, refilled by wall buys and Max Ammo. -1 everywhere
## else: the original game reloads from an endless supply.
var reserve := -1
var reserve_max := -1
var energy := false
var energy_regen := 0.0     # shots per second
## G25 Zombies: a Power Forge weapon's shots and hits take this colour (alpha 0: the prefab's own).
var shot_tint := Color(0, 0, 0, 0)
var splash_mul := 1.0         # G25 Zombies Z8: a launcher's blast radius x this (the Forge's third tier)
var blast_safe := false       # ...and its own blast spares the shooter
var _energy_f := 0.0
var reloading := false
var shots := 0   # every shot fired, for the HUD crosshair pulse
var _reload_t := 0.0
var _cool := 0.0
var _since_fire := 9.0
var bloom := 0.0
var _trigger_prev := false
var interval := 0.15
var projectile := false
var _attack_id := 0   # invalidates delayed attack callbacks on death or weapon switch
## Modding: the weapon's behaviour script ("behavior" in its WEAPONS row: a "weapon_behaviors"
## registry id). Its `fire(weapon, origin, dir) -> bool` runs on every shot; true = it fired the
## shot itself (the game's bullets, pellets or blade are skipped; sound, recoil and ammo stay).
var behavior: Object = null
## Engi tracer (WeaponEnemyProtoss): up to EnergyCapacity charges, one every 60/EnergyRestoreAmount s;
## a shot fires every stored charge as a homing bullet and empties the gun. No reload.
var protoss := false
var _restore_t := 0.0
var _energy_iv := 0.8
var lock_target = null      # UpdateAimTargetInfo: enemy within 12 degrees of the aim
var _lock_frame := 0
const PROTOSS_SHOOT_EVENT := 0.333          # Fire01_Protoss_UpperBody: ProtossShootBullet
const PROTOSS_LOCK_DEG := 12.0
## Sniper hero rifle (WeaponPlayer020): pressing starts the charge, releasing fires; damage
## x (1 + GatherAddPer x charge), charge = held time / GatherTime (max 1).
var gather_time := 0.0
var gather_add := 0.0
var charging := false
var _gather_t := 0.0
var _shot_mul := 1.0
var _shot_big := false
## Imp Handcannon (WeaponEnemy052): pressing starts the charge (Building particles and the
## rockmangun focus sound), releasing fires one bullet. Every full 0.5 s held adds AttrDMGEx
## (90, upgraded like AttrDMG) up to 2.5 s; the bullet is Weapon_052_Bullet_S up to 1 s, _M
## after that and _B once fully charged, when the looping StateKeeping glow replaces Building.
const CANNON_ID := "weapon_064"
const CANNON_FULL := 2.5
const CANNON_STEP := 0.5
const CANNON_DMG_EX := 90.0
var _shot_add := 0.0
var _shot_bullet := ""
var _charge_fx: UnityFX
var _charge_full := false
## Original effect prefabs (UnityFX): "weapons/<Model>" holds GunFire, bullets fly as
## WeaponBullets/<WeaponBullet>, hits spawn WeaponBulletHitParticles/<WeaponHitParticle>.
var _fx_model := ""
## BEAM BAY (WeaponEnemy060): while fire is held the FireEffect laser (a 4 m beam along +Z with
## its impact glow at the far end) points at the aim point, stretched by distance / 4, and every
## 0.25 s (RealFire, = 60 / AttrRPM) the target takes one hitscan hit. No bullets are created.
const BEAM_ID := "weapon_060"
const BEAM_RANGE := 30.0
var _beam: UnityFX
var _beam_node: Node3D
var _beam_on := false
var _beam_loop: AudioStreamPlayer3D
## COURTROOM (WeaponEnemy053, a submachine-gun class): one slow bullet; where it hits a wall or
## the ground it leaves Weapon_053_Bullet_TimeBomb, which explodes after 3 s (or at once when an
## enemy touches it) with ExplosionConfig TimeBomb (type 3) falloff (WeaponBulletTimeBombScript).
const SINGLE_SHOT := ["weapon_053"]
## Candy Cane (WeaponPlayerKnife.OnCandyKnifeShoot): 0.033 s into the swing the candy trail fires
## Weapon_010_Bullet from 3.6 m ahead at BulletSpeed for 25 m, 70 % damage.
const CANDY_ID := "weapon_010"
const CANDY_DELAY := 0.033
const CANDY_POINT := Vector3(-0.083, 0.935, 3.614)   # knife_candy_trail/FirePoint, actor-local (Unity)
## WeaponPlayerKnife.Initialize: knife hit particles (parented to the victim, 1.5 m up).
const KNIFE_HIT := {"weapon_007": "Weapon_007_BulletHitParticle_01", "weapon_010": "Weapon_010_BulletHitParticle",
	"weapon_014": "Weapon_014_BulletHitParticle", "weapon_015": "Weapon_007_BulletHitParticle_01",
	"weapon_067": "Weapon_007_BulletHitParticle_01"}

func gather_percent() -> float:
	return clampf(_gather_t / gather_time, 0.0, 1.0) if gather_time > 0.0 else 0.0

func setup(weapon_id: String, owner_actor) -> void:
	id = weapon_id
	data = DB.WEAPONS[weapon_id]
	if Mods.hooks.active("weapon.stats"):   # modding: a copy, so the change stays with this weapon
		var d = Mods.hooks.modify("weapon.stats", data.duplicate(true), {"weapon": self, "id": weapon_id, "actor": owner_actor})
		if d is Dictionary: data = d
	type = data.Type
	actor = owner_actor
	var bid := str(data.get("behavior", ""))
	if bid != "": behavior = WeaponBehaviors.make(bid, self)
	interval = 60.0 / maxf(1.0, float(data.AttrRPM))
	projectile = type != KNIFE and float(data.BulletSpeed) > 0.0 and float(data.BulletSpeed) < 100.0
	if int(data.AmmoCapacity) > 0 and int(data.AmmoCapacity) < 100000:
		mag = data.AmmoCapacity
	elif int(data.EnergyCapacity) > 0:
		energy = true
		var shot := maxf(1.0, float(data.EnergyShotAmount))
		mag = int(float(data.EnergyCapacity) / shot)
		energy_regen = float(data.EnergyRestoreAmount) / shot
	else:
		mag = 0  # melee: unlimited
	ammo = mag
	if id == "weapon_068":
		protoss = true
		energy = true; energy_regen = 0.0
		mag = int(data.EnergyCapacity); ammo = 0
		_energy_iv = 60.0 / maxf(1.0, float(data.EnergyRestoreAmount))
	gather_time = float(data.get("GatherTime", 0.0))
	gather_add = float(data.get("GatherAddPer", 0.0))
	if id == CANNON_ID: gather_time = CANNON_FULL   # the controllers pass the held trigger to it
	upgrade_mul = 1.0 + actor.item_bonus(id)
	var p := Game.prefab_path("weapons", data.Model)
	if p != "":
		model = load(p).instantiate()
		add_child(model)
		muzzle = model.find_child("FirePoint", true, false)
		for a in model.find_children("*", "AudioStreamPlayer3D", true, false): a.queue_free()
		_fx_model = "weapons/" + p.get_file().get_slice(".prefab", 0)
	if muzzle == null: muzzle = self
	if id == BEAM_ID: _setup_beam()
	_warm_fx()

func _setup_beam() -> void:
	projectile = false
	if not is_instance_valid(model): return
	var src := model.find_child("FireEffect", false, false) as Node3D
	if src == null: return
	_beam = UnityFX.create(_fx_model, "FireEffect")
	if _beam == null: return
	src.get_parent().remove_child(src)
	src.free()   # the imported FireEffect is the always-visible "stick"
	_beam.name = "Beam"
	_beam.auto_free = false
	_beam.owner_life = -1.0
	model.add_child(_beam)
	_beam_node = _beam.get_child(0)
	_beam.visible = false
	_beam_loop = AudioStreamPlayer3D.new()
	_beam_loop.stream = Sfx.stream("Weap_alien_ShotLaserGun01Loop")
	if _beam_loop.stream is AudioStreamWAV: _beam_loop.stream.loop_mode = AudioStreamWAV.LOOP_FORWARD
	_beam_loop.volume_db = -4.0 if actor.is_player else -10.0
	_beam_loop.max_distance = 50.0
	add_child(_beam_loop)

## OnStartFire / OnStopFire / CalcTarget: show, aim and stretch the laser while it fires.
func _update_beam(on: bool) -> void:
	if _beam == null: return
	if on != _beam_on:
		_beam_on = on
		_beam.visible = on
		if on:
			_beam.play()
			Sfx.play3d(actor.world, "Weap_alien_ShotLaserGun01", global_position, -2.0 if actor.is_player else -6.0)
			if _beam_loop.stream: _beam_loop.play()
		else:
			_beam_loop.stop()
	if not on: return
	var from: Vector3 = muzzle.global_position   # FireEffect sits on Bone_Weapon/FirePoint
	var to := _beam_target()
	var d := to - from
	var dist := maxf(0.1, d.length())
	# The beam is two crossed planes along +Z (normals +X and -Y). Unity only aims it; here it also
	# rolls so one plane faces the camera, which keeps the laser visible from behind the shoulder.
	var dir := d / dist
	var up := Vector3.UP
	var cam := get_viewport().get_camera_3d()
	if cam:
		var to_cam := cam.global_position - from
		var perp := to_cam - dir * dir.dot(to_cam)
		if perp.length() > 0.01: up = perp.normalized()
	if absf(dir.dot(up)) > 0.99: up = Vector3.RIGHT
	var b := Basis.looking_at(-dir, up)
	_beam_node.global_transform = Transform3D(Basis(b.x, b.y, b.z * (dist / 4.0)), from)

## The beam stops at the first thing on the aim line, at most 30 m away (CalcTarget GetPoint(30)).
func _beam_target() -> Vector3:
	var o: Vector3 = actor.aim_origin()
	var dir: Vector3 = actor.aim_dir()
	var hit := _ray(o, o + dir * BEAM_RANGE)
	return hit.position if hit else o + dir * BEAM_RANGE

## RealFire: one hit on whatever the beam touches, without a hit particle.
func _beam_hit() -> void:
	var o: Vector3 = actor.aim_origin()
	var hit := _ray(o, o + actor.aim_dir() * BEAM_RANGE)
	if not hit: return
	var c = hit.collider
	var d := damage_roll()
	if c is Actor:
		var head: bool = hit.get("head", false)   # G13: the HeadNub sphere, as layer 18 in the original
		c.take_damage(actor.handle_hit(d * (head_mul() if head else 1.0), not head)[0], actor, head, id)
	elif c is TrainTarget: c.take_damage(d, actor, false, id)
	elif SkillItem.from_hit(c): SkillItem.from_hit(c).take_damage(actor.handle_hit(d)[0], actor, false, id)   # ItemScript.OnHit gets the processed hit

## OnCandyKnifeShoot: the candy flies straight ahead of the player, ignoring the camera pitch.
func _candy_shot(attack_id: int) -> void:
	if attack_id != _attack_id or not is_instance_valid(actor) or not actor.alive: return
	var xf: Transform3D = actor.global_transform
	var fwd: Vector3 = -xf.basis.z.normalized()
	var right: Vector3 = xf.basis.x.normalized()
	var p := Projectile.new()
	p.shooter = actor
	p.weapon_id = id
	# headShot = false and HandleHitInfo rolls the ordinary crit before the candy leaves
	p.damage = damage_roll() * 0.7
	p.no_head = true
	p.snap()
	p.speed = float(data.BulletSpeed)
	p.life = 25.0 / maxf(1.0, float(data.BulletSpeed))   # AttackRange 25
	p.fx_key = "weaponbullets/Weapon_010_Bullet"
	p.hit_fx = "Weapon_011_BulletHitParticle"            # WeaponBulletCandyTrailScript.DestroyBullet
	p.hit_sound = "Weap_alien_suger_atk"
	p.no_light = true
	p.tint = shot_tint
	actor.world.add_child(p)
	p.launch(xf.origin + right * -CANDY_POINT.x + Vector3.UP * CANDY_POINT.y + fwd * CANDY_POINT.z, fwd)

func _warm_fx() -> void:
	warm_fx_of(id, _fx_model)

## The effect templates weapon `wid` uses (gun fire, its bullet and hit), built ahead of its first
## shot (UnityFX keeps them). Z3c: also for a weapon nobody holds yet (ZombieArsenal.warm).
static func warm_fx_of(wid: String, fx_model: String) -> void:
	var d: Dictionary = DB.WEAPONS.get(wid, {})
	if fx_model != "":
		UnityFX.warm(fx_model, "GunFire")
		if float(d.get("GatherTime", 0.0)) > 0.0: UnityFX.warm(fx_model, "GunFire_Big")
		if wid == CANNON_ID:
			UnityFX.warm(fx_model, "Building")
			UnityFX.warm(fx_model, "StateKeeping")
	if str(d.get("WeaponBullet", "")) != "": UnityFX.warm("weaponbullets/" + str(d.WeaponBullet))
	if str(d.get("WeaponHitParticle", "")) != "": UnityFX.warm("weaponbullethitparticles/" + str(d.WeaponHitParticle))
	if KNIFE_HIT.has(wid): UnityFX.warm("weaponbullethitparticles/" + KNIFE_HIT[wid])
	if wid == CANDY_ID:
		UnityFX.warm("weaponbullets/Weapon_010_Bullet")
		UnityFX.warm("weaponbullethitparticles/Weapon_011_BulletHitParticle")
	if wid == "weapon_053":
		UnityFX.warm("weaponbullets/Weapon_053_Bullet_TimeBomb")
	if wid == CANNON_ID:
		for b in ["S", "M", "B"]: UnityFX.warm("weaponbullets/Weapon_052_Bullet_" + b)

## Damage added by `held` seconds of Handcannon charge (WeaponEnemy052.GetAttrDMG).
func cannon_bonus(held: float) -> float:
	return clampf(floorf(held / CANNON_STEP), 0.0, CANNON_FULL / CANNON_STEP) * CANNON_DMG_EX * upgrade_mul

## The bullet a Handcannon shot charged for `held` seconds fires (WeaponEnemy052.CreateBullet).
static func cannon_bullet(held: float) -> String:
	if held >= CANNON_FULL: return "Weapon_052_Bullet_B"
	return "Weapon_052_Bullet_M" if held > 1.0 else "Weapon_052_Bullet_S"

## The charge glow on the gun: Building while charging, StateKeeping once full ("" removes it).
func _set_charge_fx(part: String) -> void:
	if is_instance_valid(_charge_fx): _charge_fx.stop()
	_charge_fx = null
	if part == "" or _fx_model == "" or not is_instance_valid(model): return
	_charge_fx = UnityFX.create(_fx_model, part)
	if _charge_fx == null: return
	model.add_child(_charge_fx)
	_charge_fx.play()

## WeaponPlayer.ShowGunFire: a fresh copy of the gun's GunFire particles plays on every shot
## (WeaponPlayer020 swaps in GunFire_Big for a charged shot).
func _gun_fire() -> void:
	var fx: UnityFX = null
	if _fx_model != "" and is_instance_valid(model):
		if _shot_big: fx = UnityFX.create(_fx_model, "GunFire_Big", true)
		if fx == null: fx = UnityFX.create(_fx_model, "GunFire", true)
	if fx:
		model.add_child(fx)
		fx.play()
		FX.muzzle(muzzle, false)
	else:
		FX.muzzle(muzzle)

func _bullet_name() -> String:
	if _shot_bullet != "": return _shot_bullet
	return "Weapon_020_Bullet_Big" if _shot_big else str(data.get("WeaponBullet", ""))

func _hit_name() -> String:
	if _shot_big and id == "weapon_073": return "Weapon_020_BulletHitParticle_Big"
	return str(data.get("WeaponHitParticle", ""))

## The weapon's hit particle where a shot landed (the invented sparks remain as a fallback).
func _hit_fx(pos: Vector3, normal: Vector3) -> void:
	if UnityFX.hit(actor.world, _hit_name(), pos) == null:
		FX.impact(actor.world, pos, normal)
	if shot_tint.a > 0.0: FX.spark(actor.world, pos, normal, 0.45, shot_tint)   # Zombies: the Forge tier's colour

## The bullet visual from the muzzle to where the shot landed (WeaponPlayerShootWeapon.Fire).
func _bullet_fx(end: Vector3) -> void:
	var fx := UnityFX.bullet(actor.world, _bullet_name(), muzzle.global_position, end, maxf(100.0, float(data.BulletSpeed)))
	if shot_tint.a > 0.0:
		if fx: fx.recolor(shot_tint)
		FX.tracer(actor.world, muzzle.global_position, end, Color(shot_tint, 0.75), 0.06)
	elif fx == null:
		FX.tracer(actor.world, muzzle.global_position, end)

## WeaponPlayerKnife.CreateKnifeHitParticles
func _knife_fx(victim: Node3D) -> void:
	var fx: UnityFX = UnityFX.create("weaponbullethitparticles/" + KNIFE_HIT[id]) if KNIFE_HIT.has(id) else null
	if fx == null:
		FX.blood(actor.world, victim.global_position + Vector3.UP); return
	victim.add_child(fx)
	fx.position = Vector3.ZERO if id == "weapon_014" else Vector3.UP * 1.5
	if shot_tint.a > 0.0: fx.recolor(shot_tint)
	fx.play()

## Long Mags (magazine size) for the actor's talents; Reloaded is read at reload time.
func apply_talents() -> void:
	if protoss: return   # Player.cs: the Long Mags talent skips the Engi tracer
	var lvl: int = actor.talent_level("102")
	if lvl <= 0 or mag <= 0 or type == KNIFE: return
	var v: float = actor.tv("102")
	var extra: int = LONG_MAGS_EXTRA[mini(lvl, 5) - 1]
	if energy:
		var shot := maxf(1.0, float(data.EnergyShotAmount))
		mag += int((floor(float(data.EnergyCapacity) * v) + extra * shot) / shot)
	else:
		mag += int(floor(float(data.AmmoCapacity) * v)) + extra
	ammo = mag

func anim_suffix() -> String:
	return data.AnimationSuffix

func move_factor() -> float:
	return 1.0 + float(data.AttrMoveSpeedFac)

func is_auto() -> bool:
	return int(data.WeaponShotContinuous) == 1

func ammo_text() -> String:
	if mag == 0: return "∞"
	return "%d / %d" % [ammo, mag]

func start_reload() -> void:
	if mag == 0 or energy or reloading or ammo >= mag or reserve == 0: return
	reloading = true
	_reload_t = float(data.ReloadTime) * maxf(1.0 - actor.tv("204"), 0.1) * actor.mode_reload   # Reloaded
	var fam: String = Sfx.RELOAD_BY_TYPE.get(type, "")
	if fam != "": Sfx.play3d(actor.world, fam, global_position, -4.0, 25.0)

func reload_left() -> float:
	return _reload_t if reloading else 0.0

func cancel() -> void:
	_update_beam(false)
	reloading = false
	charging = false
	if id == CANNON_ID: _set_charge_fx("")
	_attack_id += 1
	_trigger_prev = false

func reset_for_spawn() -> void:
	cancel()
	ammo = 0 if protoss else mag   # WeaponEnemyProtoss.Initialize starts with no charge
	_reload_t = 0.0; _cool = 0.0; _since_fire = 9.0
	_energy_f = 0.0; bloom = 0.0
	_restore_t = 0.0; _lock_frame = 0; lock_target = null

## Returns true when a shot was fired this tick.
func tick(delta: float, trigger: bool) -> bool:
	_cool -= delta
	_since_fire += delta
	if AUTO_SPREAD.has(type):
		var recovery_time := clampf(_since_fire - AUTO_RECOVERY_DELAY, 0.0, delta)
		bloom = move_toward(bloom, 0.0, recovery_time * float(AUTO_SPREAD[type].recovery))
	else:
		bloom = move_toward(bloom, 0.0, delta * 2.0)
	if reloading:
		_reload_t -= delta
		if _reload_t <= 0.0:
			reloading = false
			if reserve >= 0:
				var take := mini(mag - ammo, reserve)
				ammo += take; reserve -= take
			else:
				ammo = mag
	# G25 Zombies (Z5): there the charge comes out of a limited reserve (-1 elsewhere: endless)
	if energy and _since_fire > 0.6 and ammo < mag and reserve != 0:
		_energy_f += energy_regen * delta
		while _energy_f >= 1.0 and ammo < mag and reserve != 0:
			ammo += 1; _energy_f -= 1.0
			if reserve > 0: reserve -= 1
	if protoss: _protoss_tick(delta)
	if _beam: _update_beam(trigger and actor.alive and not reloading and ammo > 0 and is_visible_in_tree())
	var pressed := trigger and (is_auto() or not _trigger_prev)
	if gather_time > 0.0:
		if trigger and not _trigger_prev and not charging and not reloading and _cool <= 0.0 and ammo > 0:
			charging = true; _gather_t = 0.0
			if id == CANNON_ID:   # WeaponEnemy052.PreStart
				Sfx.play3d(actor.world, "Weap_alien_rockmangun_atk01", global_position, -4.0, 30.0)
				_charge_full = false
				_set_charge_fx("Building")
			else:
				Sfx.play3d(actor.world, "Sniper_Weapon_PowerUp", global_position, -4.0, 30.0)
		if charging: _gather_t += delta
		if charging and id == CANNON_ID and not _charge_full and _gather_t > CANNON_FULL:
			_charge_full = true
			_set_charge_fx("StateKeeping")
		pressed = charging and not trigger   # fires on release
		if pressed:
			charging = false
			if id == CANNON_ID:
				_set_charge_fx("")   # WeaponEnemy052.OnDoFire
				_shot_add = cannon_bonus(_gather_t)
				_shot_bullet = cannon_bullet(_gather_t)
			else:
				_shot_mul = 1.0 + gather_add * gather_percent()
				_shot_big = gather_percent() >= 1.0
	_trigger_prev = trigger
	if not pressed or reloading or _cool > 0.0: return false
	if mag > 0 and ammo <= 0:
		if not energy: start_reload()
		return false
	_cool = interval * actor.fire_interval_mul()
	_since_fire = 0.0
	if mag > 0 and not protoss: ammo -= 1
	_fire()
	if mag > 0 and ammo == 0 and not energy: start_reload()
	return true

func spread_deg() -> float:
	# Owner: every sniper shot follows the aim ray, including rapid/charged fire.
	if type == SNIPER: return 0.0
	var base := (100.0 - float(data.AttrACC)) * 0.05
	if AUTO_SPREAD.has(type): base *= float(AUTO_SPREAD[type].base_scale)
	return base + bloom

func _dir_with_spread(dir: Vector3, deg: float) -> Vector3:
	if deg <= 0.0: return dir
	var r := deg_to_rad(deg) * sqrt(randf())
	var a := randf() * TAU
	var up := Vector3.UP if absf(dir.y) < 0.95 else Vector3.RIGHT
	var x := dir.cross(up).normalized()
	var y := x.cross(dir).normalized()
	return (dir + (x * cos(a) + y * sin(a)) * tan(r)).normalized()

var upgrade_mul := 1.0

func damage_roll() -> float:
	var lo := float(data.DMGMinRangePer)
	var hi := float(data.DMGMaxRangePer)
	return (float(data.AttrDMG) * upgrade_mul * _shot_mul + _shot_add) * (1.0 + (randf_range(lo, hi) if lo <= hi else 0.0))

func _fire() -> void:
	shots += 1   # WeaponBase.Fire sets ShotOnce: the HUD pulses the crosshair on it
	if _beam:   # the laser has its own start/loop sounds and no muzzle flash
		actor.on_weapon_fired()
		_beam_hit()
		return
	var fam: String = Sfx.FIRE.get(id, "Weap_smg_fire")
	Sfx.play3d(actor.world, fam, global_position, -2.0 if actor.is_player else -6.0)
	if type != KNIFE: _gun_fire()
	actor.on_weapon_fired()
	var origin: Vector3 = actor.aim_origin()
	var dir: Vector3 = actor.aim_dir()
	if Mods.hooks.active("weapon.fire"):   # modding: BEFORE may cancel the shot (after its sound) or bend it
		var fa := {"actor": actor, "weapon": self, "id": id, "origin": origin, "dir": dir}
		if not Mods.hooks.run_before("weapon.fire", fa):
			_shot_mul = 1.0; _shot_big = false; _shot_add = 0.0; _shot_bullet = ""
			return
		if fa.dir is Vector3 and (fa.dir as Vector3).length() > 0.01: dir = (fa.dir as Vector3).normalized()
	if behavior != null and behavior.has_method("fire") and behavior.fire(self, origin, dir) == true:
		_shot_mul = 1.0; _shot_big = false; _shot_add = 0.0; _shot_bullet = ""
		return
	match type:
		KNIFE:
			if HERO_KNIFE.has(id): _hero_knife()
			else: _melee()
			if id == CANDY_ID:
				get_tree().create_timer(CANDY_DELAY, false).timeout.connect(_candy_shot.bind(_attack_id))
		SHOTGUN when protoss:
			_restore_t = 0.0   # StartFire: lastRestoreAmmoTime = now
			var tm := Timer.new()
			tm.one_shot = true; tm.wait_time = PROTOSS_SHOOT_EVENT; tm.autostart = true
			tm.timeout.connect(_protoss_shoot.bind(tm, _attack_id))
			add_child(tm)
		SHOTGUN when id in SINGLE_SHOT or id == CANNON_ID:   # WeaponBuilder: category 1003 is a submachine-gun class
			_spawn_projectile(_dir_with_spread(dir, spread_deg()))
		SHOTGUN when id == "weapon_017":   # Defender L-1: WeaponPlayer012 is an SMG-type single shot
			_spawn_projectile(_dir_with_spread(dir, spread_deg()))
		SHOTGUN:
			if projectile:
				for i in 3: _spawn_projectile(_dir_with_spread(dir, 4.0 + spread_deg()))
			else:
				_shotgun(origin, dir)
		_:
			if projectile: _spawn_projectile(_dir_with_spread(dir, spread_deg()))
			else:
				for b in _bullets_per_shot(): _hitscan(origin, _dir_with_spread(dir, spread_deg()), damage_roll())
	_shot_mul = 1.0; _shot_big = false; _shot_add = 0.0; _shot_bullet = ""
	if AUTO_SPREAD.has(type):
		bloom = minf(bloom + float(AUTO_SPREAD[type].per_shot), float(AUTO_SPREAD[type].cap))
	elif type != SNIPER:
		bloom = minf(bloom + float(data.CrosshairScaleAdditive) * 10.0, 4.0)

## Pistolero (Player.GetFireBulletCountOfHandGun): pistols may fire 3 or 4 bullets for one round.
func _bullets_per_shot() -> int:
	if type != HANDGUN or randf() >= actor.tv("304"): return 1
	return 4 if randi() % 100 >= 50 else 3

func _ray(from: Vector3, to: Vector3) -> Dictionary:
	var ex: Array[RID] = actor.shot_exclude()
	ex.append_array(SkillItem.friendly_rids(actor.get_tree(), actor.team))   # allied skill objects let shots through
	return cast(actor, from, to, ex, actor.team, 0, actor)

func _hitscan(origin: Vector3, dir: Vector3, dmg: float, range := 300.0) -> void:
	var hit := _ray(origin, origin + dir * range)
	var end := origin + dir * range
	if hit:
		end = hit.position
		_apply_hit(hit, dmg)
	_bullet_fx(end)
	if type == SNIPER: FX.sniper_line(actor.world, muzzle.global_position, end)

func _apply_hit(hit: Dictionary, dmg: float) -> void:
	var c = hit.collider
	if c is Actor:
		var head: bool = hit.get("head", false)   # G13: the HeadNub sphere, as layer 18 in the original
		var d: float = actor.handle_hit(dmg * (head_mul() if head else 1.0), not head)[0]   # crit unless a headshot
		c.take_damage(d, actor, head, id, randf() < actor.tv("1003"))      # Piercing Rounds
	elif c is TrainTarget:
		c.take_damage(dmg, actor, false, id)
	elif SkillItem.from_hit(c):
		SkillItem.from_hit(c).take_damage(actor.handle_hit(dmg)[0], actor, false, id)   # ItemScript.OnHit gets the processed hit
	_hit_fx(hit.position, hit.normal)   # WeaponPlayer.OnBulletHit: the same particle on any surface

func _shotgun(origin: Vector3, dir: Vector3) -> void:
	# Mirrors WeaponPlayerShotgun: full damage up to 6 m, falling to 30 % at 25 m; one hit per target.
	var dmg := damage_roll()
	var hit_actors := {}
	for i in 8:
		var d := _dir_with_spread(dir, 5.0 + spread_deg())
		var hit := _ray(origin, origin + d * 35.0)
		var end := origin + d * 35.0
		if hit:
			end = hit.position
			var tgt = hit.collider if (hit.collider is Actor or hit.collider is TrainTarget) else SkillItem.from_hit(hit.collider)
			if tgt != null and not hit_actors.has(tgt):
				hit_actors[tgt] = hit
			elif tgt == null:
				_hit_fx(hit.position, hit.normal)
		_bullet_fx(end)   # assumption: the original shotgun shows no pellets (CreateBullet returns null)
	for a in hit_actors:
		var h: Dictionary = hit_actors[a]
		var dist := origin.distance_to(h.position)
		var f := 1.0
		if dist > 25.0: f = 0.0
		elif dist > 6.0: f = clampf(0.3 + (1.0 - (dist - 6.0) / 19.0) * 0.7, 0.0, 1.0)
		if f > 0.0: _apply_hit(h, dmg * f)

func _melee() -> void:
	var fwd: Vector3 = -actor.global_basis.z
	for a in actor.get_tree().get_nodes_in_group("actors"):
		if a == actor or not a.alive or not Factions.hostile(a, actor): continue
		var to: Vector3 = a.global_position - actor.global_position
		if to.length() < 2.6 and fwd.dot(to.normalized()) > 0.35:
			a.take_damage(actor.handle_hit(damage_roll())[0], actor, false, id)   # DoDamage -> HandleHitInfo per hit
			_knife_fx(a)
			Sfx.play3d(actor.world, "act_imp_knife", a.global_position, -2.0)
	for t in actor.get_tree().get_nodes_in_group("train_targets"):
		var tt: Vector3 = t.global_position + Vector3.UP - actor.global_position
		if tt.length() < 2.8 and fwd.dot(tt.normalized()) > 0.35:
			t.take_damage(damage_roll(), actor, false, id)

func _protoss_tick(delta: float) -> void:
	if ammo < mag:
		var mul: float = actor.hero.energy_rate_mul() if actor.hero else 1.0
		_restore_t += delta * mul
		if _restore_t >= _energy_iv:
			_restore_t = 0.0
			ammo += 1
	_lock_frame += 1
	if _lock_frame % 10 == 1: lock_target = _find_lock()

func _find_lock():
	var origin: Vector3 = actor.aim_origin()
	var fwd: Vector3 = actor.aim_dir()
	var best = null
	var best_d := INF
	for a in actor.get_tree().get_nodes_in_group("actors"):
		if not a.alive or not Factions.hostile(a, actor) or a.cloaked: continue
		var to: Vector3 = a.global_position + Vector3.UP - origin
		if rad_to_deg(fwd.angle_to(to)) > PROTOSS_LOCK_DEG or to.length() > 300.0: continue
		var hit := _ray(origin, a.global_position + Vector3.UP)
		if hit and hit.collider != a: continue
		if to.length() < best_d: best = a; best_d = to.length()
	return best

## ProtossShootBullet: one bullet per stored charge, side by side (+-0.7 m), each 3 frames later.
func _protoss_shoot(tm: Timer, attack_id: int) -> void:
	tm.queue_free()
	if attack_id != _attack_id or not is_instance_valid(actor) or not actor.alive: return
	var dir: Vector3 = (actor.aim_to - muzzle.global_position).normalized()
	var side := dir.cross(Vector3.UP).normalized()
	# ShootBullet: one HandleHitInfo for the volley, shared by every charge
	var hit_info: Array = actor.handle_hit(float(data.AttrDMG) * upgrade_mul)
	for i in ammo:
		var p := Projectile.new()
		p.shooter = actor
		p.weapon_id = id
		p.damage = float(data.AttrDMG) * upgrade_mul
		p.speed = maxf(20.0, float(data.BulletSpeed))
		p.life = 10.0
		p.no_head = true
		p.snap_damage = hit_info[0]; p.crit_mul = hit_info[1]
		p.homing = lock_target
		p.delay = i * 3.0 / 60.0
		p.fx_key = "weaponbullets/" + str(data.WeaponBullet)
		p.hit_fx = _hit_name()
		p.tint = shot_tint
		actor.world.add_child(p)
		var off: Vector3 = side * (-0.7 * (i / 2) if i % 2 == 0 else 0.7 * ((i + 1) / 2))
		p.launch(muzzle.global_position + dir * 0.5 + off, dir)
	ammo = 0
	_restore_t = _energy_iv * 0.5

## WeaponPlayerKnife for the hero blades: delayed hit checks (Shadow slashes twice), 3 m reach,
## within 120 degrees of the facing. The Sawshark's wounds bleed (Actor._bleed).
const HERO_KNIFE := {"weapon_014": [0.5], "weapon_067": [0.5], "weapon_015": [0.3, 0.7]}
const HERO_KNIFE_RANGE := 3.0

func _hero_knife() -> void:
	for t in HERO_KNIFE[id]:
		actor.get_tree().create_timer(t, false).timeout.connect(_knife_check.bind(_attack_id))

func _knife_check(attack_id: int) -> void:
	if attack_id != _attack_id or not is_instance_valid(actor) or not actor.alive: return
	var fwd: Vector3 = -actor.global_basis.z
	var c: Vector3 = actor.global_position + Vector3.UP
	var hit := false
	for a in actor.get_tree().get_nodes_in_group("actors"):
		if a == actor or not a.alive or not Factions.hostile(a, actor): continue
		var to: Vector3 = a.global_position + Vector3.UP - c
		if to.length() < HERO_KNIFE_RANGE + 0.38 and rad_to_deg(fwd.angle_to(Vector3(to.x, 0, to.z))) < 120.0:
			a.take_damage(actor.handle_hit(damage_roll())[0], actor, false, id)
			_knife_fx(a)
			hit = true
	for it in actor.get_tree().get_nodes_in_group("skill_items"):
		if not Factions.hostile(it, actor): continue
		if (it.global_position + Vector3.UP - c).length() < HERO_KNIFE_RANGE + 0.5: it.take_damage(actor.handle_hit(damage_roll())[0], actor, false, id)
	for t in actor.get_tree().get_nodes_in_group("train_targets"):
		if (t.global_position + Vector3.UP - c).length() < HERO_KNIFE_RANGE + 0.3: t.take_damage(damage_roll(), actor, false, id)
	if hit: Sfx.play3d(actor.world, "act_imp_knife", actor.global_position, -2.0)

## Modding (api.weapons, behaviours): one shot of this weapon's kind along `dir` from the aim: a
## projectile when the weapon fires projectiles, else a hitscan bullet. `damage` < 0: the weapon's.
func shoot(dir: Vector3, damage := -1.0) -> void:
	if projectile: _spawn_projectile(dir, damage)
	else: _hitscan(actor.aim_origin(), dir.normalized(), damage if damage >= 0.0 else damage_roll())

func _spawn_projectile(dir: Vector3, damage := -1.0) -> void:
	var p := Projectile.new()
	if id == "weapon_072" and actor.hero and actor.hero.marked != null and is_instance_valid(actor.hero.marked):
		p.homing = actor.hero.marked   # HunterArrowBulletScript: bolts chase the marked enemy
	p.seeker_damage = float(data.get("AttrDMGEx", 0.0)) if id == "weapon_017" else 0.0
	if id == "weapon_017": p.life = 4.0   # AttackRange = BulletSpeed x 4
	p.shooter = actor
	p.weapon_id = id
	p.damage = damage if damage >= 0.0 else damage_roll()
	p.speed = maxf(20.0, float(data.BulletSpeed))
	p.splash = 4.0 * splash_mul if type == ROCKET else 0.0
	p.self_safe = blast_safe
	p.fx_key = "weaponbullets/" + _bullet_name()
	p.hit_fx = _hit_name()
	p.tint = shot_tint
	if id == CANNON_ID: p.hit_sound = "Weap_alien_rockmangun_hit01"   # WeaponEnemy052.OnBulletHit
	if id == "weapon_053":   # its hit particle is the time bomb's explosion, not a bullet impact
		p.hit_fx = ""
		p.time_bomb = true   # WeaponEnemy053.OnBulletHit runs HandleHitInfo where it lands
	else:
		p.snap()   # WeaponPlayerRPG.Fire: HandleHitInfo before the shot leaves
	actor.world.add_child(p)
	# start at the muzzle but travel along the aim ray so the shot lands under the crosshair
	var origin: Vector3 = actor.aim_origin()
	var target := origin + dir * 200.0
	var hit := _ray(origin, target)
	if hit: target = hit.position
	var start := muzzle.global_position
	p.launch(start, (target - start).normalized())
