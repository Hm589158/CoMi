class_name Actor
extends CharacterBody3D
## A combatant (player or bot). Stats from AvatarConfig (HP + regenerating shield)
## and WeaponConfig. Controllers (PlayerController / BotController) fill the input fields.

signal died(victim, killer, weapon_id, headshot)
signal damaged(amount, attacker, headshot)
## Player.ShieldOn: the shield starts regenerating after it was broken (TaskMessage_ShieldRestoreAfterBroken).
signal shield_restored
## G13: a hit that landed but did nothing (spawn protection, a hero's invulnerability, a dodge), so
## the shooter's HUD can say so instead of looking like a miss. reason: "immune" | "dodge".
signal hit_blocked(attacker, reason)
## Every shot this fighter fires (LAN play counts them: a tap of a semi-automatic weapon is one shot).
signal weapon_fired

const WALK_SPEED := 8.5            # Constant.PlayerWalkSpeedStandard
const ANIM_REF_SPEED := 7.5        # Constant.PlayerWalkSpeedBindAnimationReference
const FIRE_SLOWDOWN := -0.2        # MiscConfig.PlayerFireSlowDownPercent
const GRAVITY := 22.0
const JUMP_VELOCITY := 7.5
const MAX_FALL := 40.0              # the original falls at a fixed speed; never let gravity pile up

var team := 0
## Modding: the fighter's faction (Factions; "" = its team's, "red" / "blue"). Who it may hurt and
## who its bots shoot at follow the faction relations.
var faction := ""
var display_name := ""
var is_player := false
var avatar_id := "epuip_002"
var weapon_id := "weapon_001"
var world: Node3D
var rig: Rig
var weapon: Weapon
var weapons: Array[Weapon] = []
var slot := 0
var secondary_id := ""
var loadout_ids: Array = []        # player: up to 3 weapons from Profile
var _switch_t := 0.0
var _step_dist := 0.0
const SWITCH_TIME := 0.45
## G25 Zombies perks: movement speed, reload time and fire interval multipliers. 1.0 in every
## original mode.
var mode_speed := 1.0
var mode_reload := 1.0
var mode_fire := 1.0

var max_hp := 200.0
var hp := 200.0
var max_shield := 150.0
var shield := 150.0
var shield_delay := 6.0
var shield_rate := 0.2
var _since_hit := 99.0
var _regen_on := false
var bot_upgrades := 0         # G12: bots\' weapon / armour upgrade level from BotTier (0..6)
var last_hit_raw := 0.0
var last_hit_had_shield := false   # WeaponBulletScript: impact sound uses the shield before the hit.
var last_hit_pierce := false       # WeaponHitInfo.shieldIgnore: the hit went past the shield
var last_hit_explode := false      # HitBack_Explode: splash damage
var invuln := 0.0
var alive := true
var kills := 0
var deaths := 0
var streak := 0
var last_attacker = null
var cloaked := false               # Cloaking skill active (SkillSet)
var skills: SkillSet
var hero: HeroSkills               # hero (Profession) skills and passives, player heroes only
const SKILL_LOCKOUT := 3.0         # Hola_GameUI_ForUser: other skill buttons wait 3 s
const FIRESTORM_SHIELD_MUL := 1.3  # Player.OnHit: Weapon_013 vs shield
const FIRESTORM_HIT_BONUS := 0.2   # Player.OnHit: Weapon_013 lowers the victim's evasion
const BLEED_PART := 0.2            # PlayerDotDamageManager: Weapon_014, 2 ticks of 20 % one second apart
var props: Array = []              # equipped accessories (PropsConfig types), set before setup()
var prop_fx: PropEffects           # what they do in the match (null without accessories)
var combo_left := 0.0              # PVPBattleDataRecord: a kill within this time chains the streak
var talents := {}                  # TalentConfig type -> level (talent tree + evolve), player only
var _killed_since_spawn := false   # Killer Instinct (m_bTalentZhiJueKills)
const HANDGUN_CRIT := [0.0, 0.08, 0.08, 0.08, 0.08, 0.08, 0.08]       # DataConfig.GetWeaponHandgunCritPerAddPer
const HANDGUN_CRIT_DMG := [0.0, 0.1, 0.1, 0.1, 0.1, 0.1, 0.1]         # ...CritDamageAddPer
const CRIT_RATIO_BASE := 1.25                                          # Player.CalcCritRatio
const CLOAK_DAMAGE := 0.3                                              # damage taken while SkillInvisible runs

# controller inputs
var move_input := Vector3.ZERO
var aim_yaw := 0.0
var aim_pitch := 0.0
var trigger := false
var jump_request := false
var zoomed := false
var aim_from := Vector3.ZERO
var aim_to := Vector3.FORWARD
var _fire_anim_t := 0.0
var _life_id := 0   # delayed wounds belong to the life in which they were received

# LAN play (N1, game/net/): a puppet is moved by the network (NetController), not by move_and_slide
var net_puppet := false
var net_vel := Vector3.ZERO     # the puppet's velocity (animation, footsteps)
var net_life := 0               # the host's count of this fighter's spawns (stale input is dropped)
var net_index := -1             # the fighter's index in the match roster (the same on every peer)
var net_ups := {}               # another player's item upgrade levels (id -> 0..6)
var tag_level := -1             # the level on the name tag (-1: the player's, as the bots take it)

# ---------------------------------------------------------------- modding: stat modifiers, knockback
## Stat modifiers by source: stat -> {key: [mul, add, until_msec (0 = lasting)]}. The stats:
##   speed, damage_out, damage_in, fire_interval, jump, gravity, heal_in, control (0 = stunned:
##   it cannot move, aim or fire). Status effects, abilities and mods add them through api.stats /
##   api.status; the game's own multipliers stay where they were.
var stat_mods := {}
var _stat_cache := {}
var _stat_timed := false
## Knockback velocity (api.movement.knockback): added to the walk, fades out.
var knockback_velocity := Vector3.ZERO   # (named so a mod fighter extending Actor keeps its own "push")
const PUSH_DAMP := 6.0

## `base` with this fighter's modifiers of `stat` applied (mul first, then add).
func stat(stat_name: String, base: float) -> float:
	if stat_mods.is_empty(): return base
	var c = _stat_cache.get(stat_name)
	if c == null:
		var m := 1.0
		var add := 0.0
		for k in stat_mods.get(stat_name, {}):
			var v: Array = stat_mods[stat_name][k]
			m *= float(v[0]); add += float(v[1])
		c = [m, add]
		_stat_cache[stat_name] = c
	return base * c[0] + c[1]

## Adds (or replaces) the modifier `key` of a stat; `seconds` > 0 makes it run out.
func add_stat_mod(stat_name: String, key: String, mul := 1.0, add := 0.0, seconds := 0.0) -> void:
	var until := Time.get_ticks_msec() + int(seconds * 1000.0) if seconds > 0.0 else 0
	stat_mods.get_or_add(stat_name, {})[key] = [mul, add, until]
	if until > 0: _stat_timed = true
	_stat_cache.erase(stat_name)

func remove_stat_mod(stat_name: String, key: String) -> void:
	if not stat_mods.has(stat_name): return
	(stat_mods[stat_name] as Dictionary).erase(key)
	if (stat_mods[stat_name] as Dictionary).is_empty(): stat_mods.erase(stat_name)
	_stat_cache.erase(stat_name)

## Removes every modifier whose key starts with `prefix` (a mod's or a status effect's).
func clear_stat_mods(prefix: String) -> void:
	for st in stat_mods.keys():
		for k in (stat_mods[st] as Dictionary).keys():
			if str(k).begins_with(prefix): remove_stat_mod(st, k)

func _expire_stat_mods() -> void:
	var now := Time.get_ticks_msec()
	var any := false
	for st in stat_mods.keys():
		for k in (stat_mods[st] as Dictionary).keys():
			var until := int(stat_mods[st][k][2])
			if until > 0:
				if until <= now: remove_stat_mod(st, k)
				else: any = true
	_stat_timed = any

## Stunned (a "control" modifier at 0): no move, aim or fire.
func controlled() -> bool:
	return stat_mods.has("control") and stat("control", 1.0) <= 0.0

func knockback(v: Vector3) -> void:
	knockback_velocity += v
	if v.y > 0.0: velocity.y = maxf(velocity.y, v.y)

## Whether this fighter and `other` fight each other (factions).
func hostile_to(other: Object) -> bool:
	return Factions.hostile(self, other)

func setup(p_team: int, p_name: String, p_avatar: String, p_weapon: String, p_world: Node3D, p_secondary := "") -> void:
	secondary_id = p_secondary
	team = p_team; display_name = p_name; avatar_id = p_avatar; weapon_id = p_weapon; world = p_world
	add_to_group("actors")
	collision_layer = 0      # G13: movement only; shots hit the bone hitboxes (HITBOX_LAYER)
	collision_mask = 1 | 4   # world + invisible walls (layer 3)
	floor_snap_length = 0.4
	safe_margin = 0.04   # default 0.001 snags capsules on the original trimesh floors
	floor_max_angle = deg_to_rad(50)
	var cs := CollisionShape3D.new()
	var cap := CapsuleShape3D.new()
	cap.radius = 0.38; cap.height = 1.45
	cs.shape = cap
	cs.position.y = 0.725
	add_child(cs)
	_setup_equipment()
	_make_shadow()

func _setup_equipment() -> void:
	var av: Dictionary = DB.AVATARS.get(avatar_id, DB.AVATARS["epuip_002"])
	max_hp = av.HP; max_shield = av.Shield
	# armour upgrades (UpgradePropAddPer): the player's own, bots' from their level (BotTier)
	var b := item_bonus(avatar_id)
	max_hp *= 1.0 + b; max_shield *= 1.0 + b
	shield_delay = av.ShieldRestoreTimeLimit; shield_rate = av.ShieldRestorePercent
	max_hp += Props.hp_add(props); max_shield += Props.shield_add(props)
	shield_delay += Props.shield_delay_add(props)
	if Mods.hooks.active("actor.max_hp"):
		max_hp = float(Mods.hooks.modify("actor.max_hp", max_hp, {"actor": self, "avatar": avatar_id, "is_player": is_player}))
	if Mods.hooks.active("actor.max_shield"):
		max_shield = float(Mods.hooks.modify("actor.max_shield", max_shield, {"actor": self, "avatar": avatar_id, "is_player": is_player}))
	rig = Rig.new()
	rig.name = "Rig"
	add_child(rig)
	rig.setup(av.Model)
	if not is_player: rig.enable_lod()
	_make_hitboxes()
	equip(weapon_id)
	_team_marker()
	rig.mount_props(props)
	if not props.is_empty():
		prop_fx = PropEffects.new()
		prop_fx.setup(self)
		add_child(prop_fx)

## UpgradePropAddPer of an item: the player's own levels, another LAN player's (net_ups), else the bots'.
func item_bonus(id: String) -> float:
	if is_player: return Profile.upgrade_bonus(id)
	if net_ups.has(id): return BotTier.upgrade_bonus(id, int(net_ups[id]))
	return BotTier.upgrade_bonus(id, bot_upgrades)

## GameScene.CheckChangeEquipSet: rebuild equipment at revival, keeping the fighter identity.
## Keeping this Actor preserves roster, score, projectile owners, HUD signals and camera.
func change_equipment(avatar: String, ids: Array, accessories: Array) -> void:
	assert(not alive, "Equipment changes apply at respawn only")
	# Player.Destroy removes the previous set's placed skill items.
	for item in get_tree().get_nodes_in_group("skill_items"):
		if is_instance_valid(item) and item.owner_actor == self: item.die()
	for w in weapons: w.cancel()
	for child in [rig, skills, hero, prop_fx]:
		if is_instance_valid(child):
			remove_child(child)
			child.queue_free()
	weapons.clear()
	skills = null; hero = null; prop_fx = null
	talents.clear(); cloaked = false
	avatar_id = avatar; loadout_ids = ids.duplicate()
	weapon_id = ids[0]; secondary_id = ids[1] if ids.size() > 1 else ""
	props = accessories.duplicate()
	_setup_equipment()

var _shadow: MeshInstance3D
static var _shadow_mat: StandardMaterial3D

## Blob shadow (the original game used projected blob shadows; maps are unlit).
func _make_shadow() -> void:
	if _shadow_mat == null:
		_shadow_mat = StandardMaterial3D.new()
		_shadow_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		_shadow_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		_shadow_mat.albedo_texture = load("res://game/fx/blob_shadow.png")
		_shadow_mat.render_priority = -1
	_shadow = MeshInstance3D.new()
	var q := QuadMesh.new(); q.size = Vector2(1.1, 1.1); q.orientation = PlaneMesh.FACE_Y
	_shadow.mesh = q
	_shadow.material_override = _shadow_mat
	_shadow.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_shadow.top_level = true
	add_child(_shadow)

## Perf (G16): a bot casts its ground ray every third tick (staggered); in between the blob only
## follows it across the ground.
var _shadow_tick := randi() % 3
func _update_shadow() -> void:
	_shadow_tick += 1
	if not is_player and _shadow_tick % 3 != 0 and _shadow.visible:
		_shadow.global_position.x = global_position.x; _shadow.global_position.z = global_position.z
		return
	var q := PhysicsRayQueryParameters3D.create(global_position + Vector3.UP * 0.5, global_position + Vector3.DOWN * 6.0, 1 | 4)   # floors on the invisible-wall layer too (Map012 bridges)
	var h := get_world_3d().direct_space_state.intersect_ray(q)
	_shadow.visible = not h.is_empty() and not (cloaked and not is_player)
	if h:
		_shadow.global_position = h.position + h.normal * 0.03
		var fade := clampf(1.0 - (global_position.y - h.position.y) / 6.0, 0.2, 1.0)
		_shadow.scale = Vector3.ONE * fade

const TEAM_TINT := [Color(1.0, 0.72, 0.68), Color(0.72, 0.85, 1.0)]

func _team_marker() -> void:
	for mi in rig.find_children("*", "GeometryInstance3D", true, false):
		mi.set_instance_shader_parameter("team_tint", TEAM_TINT[team])
	if is_player: return
	var l := Label3D.new()
	l.text = "%s  Lv %d" % [display_name, tag_level if tag_level >= 0 else Profile.level]   # G12: bots take the player's level
	l.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	l.no_depth_test = false
	l.fixed_size = true
	l.pixel_size = 0.0012
	l.font_size = 26
	l.outline_size = 8
	l.modulate = Color(1, 0.35, 0.3) if team == 0 else Color(0.35, 0.6, 1)
	l.position.y = 2.15   # above the tallest armour's head (G12 tags are longer: "Name  Lv N")
	l.name = "Tag"
	add_child(l)

func equip(id: String) -> void:
	for w in weapons: w.queue_free()
	weapons.clear()
	var ids: Array = loadout_ids if not loadout_ids.is_empty() else [id, secondary_id]
	for wid in ids:
		if wid == "" or not DB.WEAPONS.has(wid) or (weapons.size() > 0 and wid == id): continue
		var w := Weapon.new()
		w.name = "Weapon%d" % weapons.size()
		rig.mount_weapon(w)
		w.setup(wid, self)
		weapons.append(w)
	_select(0)

func _select(i: int) -> void:
	slot = clampi(i, 0, weapons.size() - 1)
	for j in weapons.size(): weapons[j].visible = j == slot
	weapon = weapons[slot]
	weapon_id = weapon.id
	rig.set_suffix(weapon.anim_suffix())

## G25 Zombies (wall buys, the Mystery Box): weapon `id` into slot `i` (replacing what is there, or a
## new slot at the end) and in hand. Returns the new Weapon.
func give_weapon(id: String, i := -1) -> Weapon:
	var w := Weapon.new()
	w.name = "Weapon%d" % weapons.size()
	rig.mount_weapon(w)
	w.setup(id, self)
	w.apply_talents()
	weapon.cancel()
	if i >= 0 and i < weapons.size():
		weapons[i].queue_free()
		weapons[i] = w
	else:
		weapons.append(w)
		i = weapons.size() - 1
	zoomed = false
	_select(i)
	_switch_t = SWITCH_TIME
	Sfx.play3d(world, "UI_weapon_equip", global_position, -10.0, 15.0)
	return w

## Swap primary/secondary (original game: two weapon slots).
func switch_weapon() -> void:
	if weapons.size() < 2 or not alive or _switch_t > 0.0: return
	weapon.cancel()
	zoomed = false
	_select((slot + 1) % weapons.size())
	_switch_t = SWITCH_TIME
	Sfx.play3d(world, "UI_weapon_equip", global_position, -10.0, 15.0)

func spawn_at(xf: Transform3D) -> void:
	var reviving := not alive
	_life_id += 1
	var se := StatusEffects.of(self, false)   # a new life carries no wounds, burns or buffs of the last one
	if se: se.clear()
	global_position = xf.origin + Vector3.UP * 0.1
	aim_yaw = xf.basis.get_euler().y
	aim_pitch = 0.0
	rotation = Vector3(0, aim_yaw, 0)
	velocity = Vector3.ZERO
	move_input = Vector3.ZERO
	trigger = false; jump_request = false; zoomed = false
	_switch_t = 0.0; _fire_anim_t = 0.0; _step_dist = 0.0
	_since_hit = 99.0
	last_attacker = null
	hp = max_hp; shield = max_shield
	alive = true
	invuln = 2.0
	streak = 0
	combo_left = 0.0
	reset_physics_interpolation()   # a teleport: no one-frame slide from where it died
	if prop_fx: prop_fx.on_spawn()
	set_hitboxes(true)
	for w in weapons:
		w.reset_for_spawn()
	_select(0)
	rig.revive()
	visible = true
	# Player.ShowRevivalEffect: the original rebirth cue accompanies a new life.
	if Mods.events.has_listeners("actor.spawned"):
		Mods.events.emit("actor.spawned", {"actor": self, "is_player": is_player, "team": team})
	if reviving:
		Sfx.play3d(world, "UI_reborn", global_position)
		_show_revival_fx()
	# Player.CreatePlayerSubEffectObjects / ShowRevivalEffect: the local player's team chevron, in
	# the (network) matches only: the original shooting range is local play and has none.
	if is_player and not (world and world.get("is_training") == true): ReviveMarker.show_on(self, team)

## G24: Misc/RevivalEffect, parented at (0, 0.65, 0) for the spawn protection (the original's
## m_fRevivalInvincibleTime), then its particles fade out (iTween alpha 0 over 0.5 s; here the
## emitters stop and the live particles finish).
var _revival_fx: UnityFX

func _show_revival_fx() -> void:
	_end_revival_fx()
	_revival_fx = UnityFX.create("misc/RevivalEffect")
	if _revival_fx == null: return
	add_child(_revival_fx)
	_revival_fx.position = Vector3(0, 0.65, 0)
	_revival_fx.play()

func _end_revival_fx() -> void:
	if is_instance_valid(_revival_fx): _revival_fx.stop()
	_revival_fx = null

func revival_fx_active() -> bool:
	return is_instance_valid(_revival_fx)

# ---------------------------------------------------------------- hitboxes (G13)
## Physics layer of the shot hitboxes (layer 6); Weapon.HIT_MASK includes it.
const HITBOX_LAYER := 32
## Player.prefab: BoxCollider on Bip01 (size 1 x 1 x 1.2, the long side up in the rest pose) and
## SphereCollider r 0.5 on Bip01 HeadNub with its centre 0.3 m back towards the head.
const BODY_BOX := Vector3(1.0, 1.2, 1.0)
const HEAD_RADIUS := 0.5
const HEAD_INSET := 0.3
var hitboxes: Array[Hitbox] = []

func _make_hitboxes() -> void:
	hitboxes.clear()
	var sk: Skeleton3D = rig.skeleton if rig else null
	if sk == null: return
	var body_bone := sk.find_bone("Bip01")
	var nub := sk.find_bone("Bip01 HeadNub")
	var head_bone := sk.find_bone("Bip01 Head")
	if body_bone < 0 or nub < 0: return
	var skg := sk.global_transform
	var up := global_basis.orthonormalized()   # actor-aligned in the pose the rig is built in
	var box := BoxShape3D.new(); box.size = BODY_BOX
	_attach_hitbox(sk, body_bone, Hitbox.make(self, false, box), Transform3D(up, skg * sk.get_bone_global_pose(body_bone).origin))
	var top: Vector3 = skg * sk.get_bone_global_pose(nub).origin
	var neck: Vector3 = skg * sk.get_bone_global_pose(head_bone if head_bone >= 0 else body_bone).origin
	var sph := SphereShape3D.new(); sph.radius = HEAD_RADIUS
	_attach_hitbox(sk, nub, Hitbox.make(self, true, sph), Transform3D(up, top + (neck - top).normalized() * HEAD_INSET))
	set_hitboxes(alive)

## Bind `h` to `bone` so that it sits at `want` (global) in the current pose and follows the bone.
## The offset is computed in skeleton space, independent of when the attachment updates.
func _attach_hitbox(sk: Skeleton3D, bone: int, h: Hitbox, want: Transform3D) -> void:
	var att := BoneAttachment3D.new()
	att.name = h.name + "Bone"
	sk.add_child(att)
	att.bone_idx = bone
	att.add_child(h)
	h.transform = sk.get_bone_global_pose(bone).affine_inverse() * (sk.global_transform.affine_inverse() * want)
	hitboxes.append(h)

func set_hitboxes(on: bool) -> void:
	for h in hitboxes:
		if is_instance_valid(h): h.collision_layer = HITBOX_LAYER if on else 0

## RIDs a shot from this actor must pass through: its body and its own hitboxes.
func shot_exclude() -> Array[RID]:
	var ex: Array[RID] = [get_rid()]
	for h in hitboxes:
		if is_instance_valid(h): ex.append(h.get_rid())
	return ex

func aim_origin() -> Vector3: return aim_from
func aim_dir() -> Vector3: return (aim_to - aim_from).normalized() if aim_to != aim_from else -global_basis.z
func eye() -> Vector3: return global_position + Vector3.UP * 1.25

func speed() -> float:
	var s := WALK_SPEED * weapon.move_factor()
	if hero: s *= hero.speed_mul()
	if _killed_since_spawn: s *= 1.0 + tv("104")   # Killer Instinct
	if _fire_anim_t > 0.0: s *= 1.0 + FIRE_SLOWDOWN
	if prop_fx: s *= prop_fx.speed_mul()
	s = stat("speed", s * mode_speed)
	if Mods.hooks.active("actor.speed"): return float(Mods.hooks.modify("actor.speed", s, {"actor": self}))
	return s

## Falling without dropping: the capsule sits in a crease between colliders too steep to stand on
## (Map012 Collider04), so it is never "on the floor" and could neither walk nor jump out. Treat it as
## standing and ease it off the wall.
var _wedged := false
func _unwedge(y0: float) -> void:
	_wedged = not is_on_floor() and velocity.y < -2.0 and absf(global_position.y - y0) < 0.001
	if not _wedged: return
	velocity.y = 0.0
	if is_on_wall():
		var n := get_wall_normal()
		global_position += Vector3(n.x, 0.0, n.z).normalized() * 0.04

## CharacterController.stepOffset 0.3 (Player.prefab): walking into a lip lower than that climbs it.
## CharacterBody3D has no step, so a bot could run on the spot at the foot of a ramp whose edge
## stands proud of the floor (Map016 dimian05). Only runs when the move was blocked.
const STEP_OFFSET := 0.3
func _step_up(p0: Vector3, want: Vector3) -> void:
	if want.length() < 0.001 or not is_on_floor() or velocity.y > 0.1: return
	var moved := global_position - p0
	if Vector2(moved.x, moved.z).length() > want.length() * 0.5: return
	var xf := Transform3D(global_basis, p0)
	var up := Vector3.UP * STEP_OFFSET
	if test_move(xf, up): return            # no head room
	xf.origin += up
	var fwd := want.normalized() * maxf(want.length(), 0.08)
	if test_move(xf, fwd): return           # a wall, not a step
	xf.origin += fwd
	var hit := KinematicCollision3D.new()
	if not test_move(xf, -up * 1.5, hit): return
	if hit.get_normal().angle_to(Vector3.UP) > floor_max_angle: return
	global_position = xf.origin + hit.get_travel()
	apply_floor_snap()

func on_weapon_fired() -> void:
	_fire_anim_t = 0.35
	# PlayerShootState: the BEAM BAY keeps its Idle01 upper body while it fires
	if weapon.id != Weapon.BEAM_ID: rig.fire(weapon.interval * fire_interval_mul())
	weapon_fired.emit()
	if Mods.events.has_listeners("weapon.fired"): Mods.events.emit("weapon.fired", {"actor": self, "weapon": weapon.id})

func _physics_process(delta: float) -> void:
	_update_shadow()
	if net_puppet:
		_puppet_physics(delta)
		return
	if not alive:
		velocity.x = 0; velocity.z = 0
		velocity.y = maxf(velocity.y - GRAVITY * delta, -MAX_FALL)
		move_and_slide()
		return
	_tick_status(delta)
	if _stat_timed: _expire_stat_mods()
	if not stat_mods.is_empty() and controlled():
		move_input = Vector3.ZERO; trigger = false; jump_request = false
	rotation.y = aim_yaw
	rig.pitch = aim_pitch
	if jump_request and hero and hero.on_jump(): jump_request = false   # Engi whisperer hovers instead
	if hero and hero.override_move(delta):
		jump_request = false
	else:
		var mv := move_input.limit_length(1.0) * speed()
		velocity.x = mv.x + knockback_velocity.x; velocity.z = mv.z + knockback_velocity.z
		if knockback_velocity != Vector3.ZERO: knockback_velocity = knockback_velocity.move_toward(Vector3.ZERO, PUSH_DAMP * delta * maxf(1.0, knockback_velocity.length()))
		if is_on_floor() or _wedged:
			if jump_request:
				var jv := stat("jump", JUMP_VELOCITY)
				if Mods.hooks.active("actor.jump"): jv = float(Mods.hooks.modify("actor.jump", jv, {"actor": self}))
				if jv > 0.0:
					velocity.y = jv
					Sfx.play3d(world, "fs_jump_lit", global_position, -8.0, 20.0)
		else:
			velocity.y = maxf(velocity.y - stat("gravity", GRAVITY) * delta, -MAX_FALL)
		jump_request = false
		var p0 := global_position
		move_and_slide()
		_unwedge(p0.y)
		_step_up(p0, Vector3(mv.x, 0.0, mv.z) * delta)
	_tick_weapon(delta)
	_animate(velocity, delta, is_on_floor())
	if world and global_position.y < world.kill_y:
		take_damage(99999.0, null, false, "fall")

func _tick_status(delta: float) -> void:
	invuln = maxf(0.0, invuln - delta)
	combo_left = maxf(0.0, combo_left - delta)
	_since_hit += delta
	# Player.CalcShieldSelfRestoreSpeed: ShieldOn every time regeneration goes from stopped to running
	var regen := _since_hit > shield_delay and shield < max_shield
	if regen and not _regen_on and max_shield > 0.0: shield_restored.emit()
	_regen_on = regen
	if regen:
		shield = minf(max_shield, shield + max_shield * shield_rate * delta)
	_fire_anim_t -= delta

func _tick_weapon(delta: float) -> void:
	_switch_t -= delta
	var fired := weapon.tick(delta, trigger and _switch_t <= 0.0 and not (hero and hero.blocks_fire()))
	if fired and invuln > 0.0: invuln = 0.0
	if _revival_fx != null and invuln <= 0.0: _end_revival_fx()

func _animate(v: Vector3, delta: float, grounded: bool) -> void:
	var hv := Vector2(v.x, v.z)
	var moving := hv.length() > 0.5
	var fwd := -global_basis.z
	var backward := moving and Vector2(fwd.x, fwd.z).dot(hv.normalized()) < -0.35
	rig.play("run" if moving else "idle", false, weapon.reloading or _switch_t > 0.0, backward, hv.length() / ANIM_REF_SPEED,
		weapon.reload_left() if weapon.reloading else _switch_t)
	if moving and grounded:
		_step_dist += hv.length() * delta
		if _step_dist > 2.6:
			_step_dist = 0.0
			Sfx.play3d(world, "fs_run_dirt", global_position, -9.0 if is_player else -14.0, 22.0)

## LAN: the network places this fighter (NetController); it still turns, shoots and animates here.
## The host still owns its falls (kill_y).
func _puppet_physics(delta: float) -> void:
	if not alive: return
	_tick_status(delta)
	if _stat_timed: _expire_stat_mods()
	if not stat_mods.is_empty() and controlled():
		move_input = Vector3.ZERO; trigger = false; jump_request = false
	rotation.y = aim_yaw
	rig.pitch = aim_pitch
	if hero: hero.puppet_tick(delta)   # N4: dashes and doll flights end here too
	_tick_weapon(delta)
	_animate(net_vel, delta, absf(net_vel.y) < 1.0)
	if world and global_position.y < world.kill_y:
		take_damage(99999.0, null, false, "fall")

## Skill slots for this match: [[type, level], ...] (Profile.skill_loadout for the player).
func setup_skills(loadout: Array) -> void:
	skills = SkillSet.new()
	skills.name = "Skills"
	add_child(skills)
	skills.setup(self, loadout)

## Hero skills for a player hero (Profile.battle_profession, armour level 0..6).
func setup_hero(prof: String, level: int) -> void:
	hero = HeroSkills.new()
	hero.name = "HeroSkills"
	add_child(hero)
	hero.setup(self, prof, level)

## HUD buttons 1..3 (Player.GetSkillSlot): a soldier has his two common skills on 1 and 2; a hero
## has his set's common skill on 1 and his own skills on 2 and 3. Returns [source, index] or [].
func skill_button(b: int) -> Array:
	if hero:
		if b == 0: return [skills, 0] if skills and skills.count() > 0 else []
		return [hero, b - 1] if b - 1 < hero.count() else []
	return [skills, b] if skills and b < skills.count() else []

func use_skill_button(b: int) -> bool:
	if is_player and Net.is_client() and Net.in_match and not Net.applying:   # N3/N4 LAN: the host uses it
		if hero and hero.manual_active():
			if b < 1: return false
			Net.send_request("hstop", [b - 1])
			return true
		var nb := skill_button(b)
		if nb.is_empty() or not nb[0].can_use(nb[1]): return false
		Net.send_request("hskill" if nb[0] == hero else "skill", [nb[1]])
		return true
	if hero and hero.manual_active():   # SkillStopRoot: buttons 2 and 3 are the stop buttons
		return b >= 1 and hero.manual_stop(b - 1)
	var sb := skill_button(b)
	if sb.is_empty() or not sb[0].use(sb[1]): return false
	for o in 3:
		if o == b: continue
		var ob := skill_button(o)
		if not ob.is_empty(): ob[0].lockout(ob[1], SKILL_LOCKOUT)
	return true

## N3 LAN, this player's machine: the host used his skill `slot` (N4: of his hero skills when
## `of_hero`): the other buttons lock as if pressed here.
func net_skill_used(slot: int, of_hero := false) -> void:
	var src = hero if of_hero else skills
	for o in 3:
		var ob := skill_button(o)
		if not ob.is_empty() and not (ob[0] == src and ob[1] == slot): ob[0].lockout(ob[1], SKILL_LOCKOUT)

## Fanaticism doubles the rate of fire.
func fire_interval_mul() -> float:
	return stat("fire_interval", (hero.fire_interval_mul() if hero else 1.0) * mode_fire)

# ---------------------------------------------------------------- talents (Player.cs uses of Talent.enTalentType)
## Talent value at the learned level (TalentConfig Values), 0 when not learned.
func tv(t: String) -> float:
	var lvl := int(talents.get(t, 0))
	if lvl <= 0 or not DB.TALENTS.has(t): return 0.0
	var v: Array = DB.TALENTS[t].Values
	return float(v[mini(lvl, v.size() - 1)])

func talent_level(t: String) -> int: return int(talents.get(t, 0))

## Shields Up (max shield), Death-Resistant (max HP), Turbocharge (shield regen), and the
## weapon talents (Long Mags, Reloaded) applied once the loadout is known.
func setup_talents(d: Dictionary) -> void:
	talents = d.duplicate()
	if talents.is_empty(): return
	max_shield *= 1.0 + tv("101")
	max_hp *= 1.0 + tv("1001")
	if shield_rate > 0.0: shield_rate += tv("201")
	hp = max_hp; shield = max_shield
	for w in weapons: w.apply_talents()

func _weapon_level() -> int:
	if is_player and Profile.prof_item_level(weapon_id) >= 0: return Profile.prof_item_level(weapon_id)
	if not is_player and net_ups.has(weapon_id): return int(net_ups[weapon_id])   # another LAN player's level
	return clampi(Profile.item_level(weapon_id) - 1, 0, 6) if is_player else bot_upgrades

## Player.CalcCritProbability / CalcCritRatio (handguns crit by weapon level; Retinal Implants, Deathblow).
func crit_chance() -> float:
	var c := tv("103") + (hero.crit_bonus() if hero else 0.0) + (prop_fx.crit_bonus() if prop_fx else 0.0)
	if weapon.type == Weapon.HANDGUN and (hero == null or hero.handgun_crit()):
		for i in _weapon_level() + 1: c += HANDGUN_CRIT[i]
	if Mods.hooks.active("combat.crit_chance"): c = float(Mods.hooks.modify("combat.crit_chance", c, {"actor": self, "weapon": weapon.id}))
	return clampf(c, 0.0, 1.0)

func crit_ratio() -> float:
	var r := CRIT_RATIO_BASE
	if weapon.type == Weapon.HANDGUN:
		for i in _weapon_level() + 1: r += HANDGUN_CRIT_DMG[i]
	return r * (1.0 + tv("202"))

## Kamikaze: more damage while the own shield is gone.
func out_damage_mul() -> float:
	var m := 1.0 + tv("1002") if shield <= 0.0 else 1.0
	return stat("damage_out", m * (prop_fx.damage_mul() if prop_fx else 1.0))

## GameData.GetPVPKillBreakTime (Flame Mask and Warrior suit add 5 s each).
## Player.HandleHitInfo, once per weapon hit on the shooter's side (before the target's OnHit):
## the critical roll (skipped for headshots), the outgoing damage multipliers and the Ghost suit heal.
## Returns [damage, crit multiplier].
func handle_hit(base: float, can_crit := true) -> Array:
	var cm := 1.0 + crit_ratio() if can_crit and randf() < crit_chance() else 1.0
	var out := base * cm * out_damage_mul()
	if Mods.hooks.active("combat.damage_dealt"):
		out = float(Mods.hooks.modify("combat.damage_dealt", out, {"attacker": self, "base": base, "crit_mul": cm}))
	if prop_fx: prop_fx.on_dealt(out)
	return [out, cm]

## CalcMaxHp multiplies the whole HP subtotal (suit stacks and max-HP buffs too) by Death-Resistant.
func max_hp_scale() -> float: return 1.0 + tv("1001")

func kill_break_time() -> float: return PropEffects.kill_break_time(props)

## Called by the match when this actor kills someone (Player.KillOther).
func on_kill(victim = null) -> void:
	_killed_since_spawn = true
	if prop_fx: prop_fx.on_kill(victim)
	if hero: hero.on_kill()
	if tv("203") > 0.0: hp = minf(max_hp, hp + tv("203"))   # Reaper

## Player.GetHealed: HP only, capped at max HP.
func heal(amount: float) -> void:
	if not alive or amount <= 0.0: return
	amount = stat("heal_in", amount)
	if Mods.hooks.active("combat.heal"): amount = float(Mods.hooks.modify("combat.heal", amount, {"actor": self}))
	if amount <= 0.0: return
	hp = minf(max_hp, hp + amount)

## `explode`: WeaponHitInfo.hitBackType HitBack_Explode (splash damage; the camera rolls harder).
func take_damage(amount: float, attacker, headshot: bool, wid: String, pierce := false, explode := false) -> void:
	if not alive or amount <= 0.0: return
	if Net.is_client() and not Net.applying: return   # LAN: the host deals every hit (NetSync sends them)
	# WeaponHitInfo.damage before any reduction (m_bSeckill: > 1000); environmental damage (falls)
	# has no attacker and is not a weapon hit
	last_hit_raw = amount if attacker != null else 0.0
	if not is_instance_valid(attacker): attacker = null
	if attacker != null and attacker != self and not Factions.hostile(attacker, self): return  # no friendly fire (factions)
	if invuln > 0.0 or (hero and hero.invulnerable()):   # spawn protection / Engi whisperer's Transform
		if attacker != null and attacker != self: hit_blocked.emit(attacker, "immune")
		return
	var evade := tv("1004") - (FIRESTORM_HIT_BONUS if wid == "weapon_013" else 0.0)
	if attacker != null and attacker != self and randf() < evade:   # Enhanced Reflexes: dodged
		hit_blocked.emit(attacker, "dodge")
		return
	amount *= clampf(1.0 - tv("1001"), 0.0, 1.0)   # Death-Resistant also reduces damage taken
	if cloaked: amount *= CLOAK_DAMAGE
	if prop_fx: amount *= prop_fx.taken_mul()   # Yeti suit
	if wid == "weapon_013" and shield > 0.0 and not pierce: amount *= FIRESTORM_SHIELD_MUL
	amount = stat("damage_in", amount)
	if Mods.hooks.active("combat.damage_taken"):   # modding: BEFORE may cancel the hit, MODIFY changes it
		var v = Mods.hooks.run("combat.damage_taken", {"target": self, "attacker": attacker, "amount": amount,
			"headshot": headshot, "weapon": wid, "pierce": pierce, "explode": explode}, func(h): return h.amount, null)
		if v == null or float(v) <= 0.0: return
		amount = float(v)
	_since_hit = 0.0
	var before := maxf(0.0, hp) + maxf(0.0, shield)
	var a := amount
	var had_shield := shield > 0.0
	last_hit_had_shield = had_shield
	last_hit_pierce = pierce
	last_hit_explode = explode
	if shield > 0.0 and not pierce:   # Piercing Rounds go straight to HP
		var s := minf(shield, a)
		shield -= s; a -= s
	hp = maxf(0.0, hp - a)
	if hp <= 0.0 and Mods.hooks.active("actor.death"):   # modding: BEFORE may keep it alive (last stand, revive)
		var da := {"actor": self, "killer": attacker, "weapon": wid, "headshot": headshot}
		if not Mods.hooks.run_before("actor.death", da): hp = maxf(1.0, float(da.get("hp", 1.0)))
	# Piercing rounds leave the shield intact; report only the resources actually lost.
	var applied := before - (hp + maxf(0.0, shield))
	if had_shield and shield <= 0.0 and hero: hero.on_shield_break()
	# Player.OnCreateDamage heals from the hit damage, while HUD reports actual HP/shield loss.
	if attacker != null and attacker != self and is_instance_valid(attacker) and attacker.hero: attacker.hero.on_dealt(amount, wid)
	if wid == "weapon_014" and applied > 0.0: _bleed(applied * BLEED_PART, attacker)
	if attacker != null and attacker != self: last_attacker = attacker
	damaged.emit(applied, attacker, headshot)
	if Mods.events.has_listeners("actor.damaged"):
		Mods.events.emit("actor.damaged", {"actor": self, "amount": applied, "attacker": attacker, "headshot": headshot})
	if hp <= 0.0:
		_die(attacker, wid, headshot)
	elif randf() < 0.25:
		_hurt_sound()

func _hurt_sound() -> void:
	Sfx.play3d(world, "Vox_hurt", global_position, -6.0, 25.0)

## Sawshark wounds bleed: two ticks, one second apart (they hit the shield first). The status
## effect "bleed" (StatusEffects), one independent application per wound; death clears it.
func _bleed(amount: float, attacker) -> void:
	StatusEffects.apply(self, "bleed", attacker if is_instance_valid(attacker) else null, {"damage": amount})

func _die(killer, wid: String, headshot: bool) -> void:
	alive = false
	hp = 0.0
	if hero: hero.on_death()
	if prop_fx: prop_fx.on_death()
	if cloaked and skills: skills._set_cloak(false)
	_killed_since_spawn = false
	deaths += 1
	streak = 0
	trigger = false
	set_hitboxes(false)   # a corpse no longer stops bullets
	_end_revival_fx()
	var marker := get_node_or_null("ReviveMarker") as ReviveMarker
	if marker: marker.restart_hidden()
	weapon.cancel()
	rig.play_death()
	Sfx.play3d(world, "Vox_death", global_position, -2.0, 40.0)
	if killer == null and last_attacker != null and is_instance_valid(last_attacker): killer = last_attacker
	died.emit(self, killer, wid, headshot)
	if Mods.events.has_listeners("actor.died"):
		Mods.events.emit("actor.died", {"actor": self, "killer": killer, "weapon": wid, "headshot": headshot})
	last_attacker = null
