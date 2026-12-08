extends RefCounted
## G25 Zombies (Z2): the player's weapons in a run. Everyone starts with the GLOCK PISTOL and the
## HW-10 MACHAIRODUS knife; wall buys and the Mystery Box add guns (two at most, the one in hand is
## swapped out after that), a box knife replaces the knife. Guns carry a limited reserve (the original
## game reloads from an endless supply), topped up by buying ammo or by Max Ammo; energy weapons
## recharge from a limited charge reserve too (Z5). Pack-a-Punch (the Power Forge) works twice, on
## guns and blades alike (Z5): tier 1 doubles the damage, enlarges the magazine and reserve and paints
## a violet camo; tier 2 (twice the price) adds +60 % damage and a quarter more ammo under a crimson
## camo. Each tier recolours the weapon's shots. Z8: tier 3, ASCENDED (20000): +50 % damage again,
## more ammo, a camo of its own (gold over black, blue veins of light, embers rising off it) and a
## gift by the weapon's kind (ASCEND: zombie_mode.gd ascend_hit puts it to work).

const START := ["weapon_002", "weapon_007"]   # GLOCK PISTOL, HW-10 MACHAIRODUS
const MAX_GUNS := 2
const PAP_DAMAGE := 2.0
const PAP_MAG := 1.5
const PAP_RESERVE := 1.5
const PAP2_DAMAGE := 1.6       # tier 2, on top of tier 1: x3.2 in all
const PAP2_MAG := 1.25
const PAP2_RESERVE := 1.25
const PAP3_DAMAGE := 1.5       # Z8 tier 3, on top of tier 2: x4.8 in all
const PAP3_MAG := 1.25
const PAP3_RESERVE := 1.5
const MAX_PAP := 3
## The shots' colour per tier (Weapon.shot_tint) and the camo colours (col_a, col_b, strength, speed).
const PAP_TINT := [Color(0, 0, 0, 0), Color(0.68, 0.3, 1.0, 0.9), Color(1.0, 0.1, 0.06, 0.95), Color(1.0, 0.8, 0.28, 0.95)]
const PAP_CAMO := [{}, {"a": Color(0.62, 0.18, 1.0), "b": Color(0.1, 0.85, 1.0), "strength": 0.55, "speed": 1.0},
	{"a": Color(0.9, 0.02, 0.02), "b": Color(0.12, 0.0, 0.02), "strength": 0.85, "speed": 2.2}]
const CAMO := preload("res://mods/comi_zombies/pap_camo.gdshader")
const CAMO3 := preload("res://mods/comi_zombies/ascend_camo.gdshader")
## Z8: the third tier's gift, by the weapon's kind (Weapon.type): name, the line under it, and what
## it does (zombie_mode.gd ascend_hit). Chosen so each kind holds out in the high rounds its own way.
const ASCEND := {
	Weapon.HANDGUN: {"name": "CHAIN SPARK", "desc": "HITS ARC TO NEARBY ZOMBIES"},
	Weapon.SMG: {"name": "CHAIN SPARK", "desc": "HITS ARC TO NEARBY ZOMBIES"},
	Weapon.HEAVY: {"name": "FROSTBITE", "desc": "HITS FREEZE ZOMBIES TO A CRAWL"},
	Weapon.SHOTGUN: {"name": "DRAGONFIRE", "desc": "HITS SET ZOMBIES ABLAZE"},
	Weapon.SNIPER: {"name": "DEADEYE", "desc": "HEADSHOTS KILL OUTRIGHT"},
	Weapon.ROCKET: {"name": "SHOCKWAVE", "desc": "HUGE BLAST THAT SPARES YOU"},
	Weapon.KNIFE: {"name": "BLOODLUST", "desc": "EVERY HIT HEALS YOU"},
}
const SPARK_CHANCE := {Weapon.HANDGUN: 0.4, Weapon.SMG: 0.22}   # a hit's chance to arc
const SPARK_JUMPS := 3          # zombies an arc reaches
const SPARK_RANGE := 7.0
const SPARK_SHARE := 0.6        # of the hit's damage, on each
const FROST_TIME := 2.5
const FROST_SLOW := 0.45        # speed x this (the boss x FROST_BOSS)
const FROST_BOSS := 0.75
const FIRE_TIME := 3.0
const FIRE_SHARE := 1.5         # burn a second, x the hit's damage (the strongest hit sets it)
const DEADEYE_BOSS := 2.0       # a boss's headshot x this instead
const SHOCK_SPLASH := 1.75      # blast radius x this (4 m -> 7 m), the shooter spared, zombies thrown off balance
const BLOOD_HEAL := 0.08        # of the wielder's health, a hit
## What the Mystery Box can roll (the original arsenal, minus the start kit and the enemy-only Engi
## tracer weapon_068), with weights: the alien energy guns, the hero weapons and the BEAM BAY are rarer.
const BOX_POOL := {
	"weapon_001": 3.0, "weapon_003": 3.0, "weapon_004": 2.5, "weapon_005": 2.0, "weapon_006": 3.0,
	"weapon_008": 2.5, "weapon_009": 2.0, "weapon_010": 1.5, "weapon_011": 2.0, "weapon_013": 2.0,
	"weapon_017": 1.5, "weapon_051": 1.2, "weapon_053": 1.2, "weapon_055": 1.2, "weapon_060": 0.8,
	"weapon_064": 1.2, "weapon_014": 1.0, "weapon_015": 1.0, "weapon_067": 0.8, "weapon_070": 1.2,
	"weapon_072": 1.2, "weapon_073": 1.2,
}

## Z7: what each weapon is worth in Zombies, as damage a second on one zombie (body shots, reloads and
## recharges counted, before the Power Forge). The original numbers are built for fighters with 200
## health: a TARGET RIFLE did 287 a second, a STINGER LAUNCHER 97, so past round 10 (1000+ health)
## even a twice-upgraded gun struggled. Here every weapon has a part to play (README_AR Z7):
##   the start pistol                   260   rounds 1-3
##   wall guns (500-2000)               450-700, dearer is stronger
##   Mystery Box guns                   600-800
##   launchers (splash 4 m, a crowd)    700-900 on the one it hits, as much again around it
##   alien energy guns, BEAM BAY        750-1000 (the MAGMA SPITTER's three bolts were 1500 already: kept)
##   blades                             the knife stays 200 (for the early rounds); the box blades 350-500
const ZDPS := {
	"weapon_002": 260.0, "weapon_007": 200.0,
	"weapon_006": 450.0, "weapon_001": 550.0, "weapon_003": 520.0, "weapon_004": 650.0, "weapon_008": 700.0,
	"weapon_013": 650.0, "weapon_072": 600.0, "weapon_070": 600.0, "weapon_017": 600.0, "weapon_073": 750.0,
	"weapon_005": 900.0, "weapon_009": 700.0, "weapon_011": 800.0,
	"weapon_051": 750.0, "weapon_053": 800.0, "weapon_055": 1500.0, "weapon_060": 1000.0, "weapon_064": 750.0,
	"weapon_010": 350.0, "weapon_014": 450.0, "weapon_015": 400.0, "weapon_067": 500.0,
}
## The same, measured on the bench with the weapons' own numbers (tools/zombies_weapon_bench.gd, two
## runs averaged): the Zombies damage of a weapon is its own times ZDPS / RAW_DPS (zombie_mul).
const RAW_DPS := {
	"weapon_002": 200.0, "weapon_007": 199.0,
	"weapon_006": 346.0, "weapon_001": 221.0, "weapon_003": 229.0, "weapon_004": 372.0, "weapon_008": 327.0,
	"weapon_013": 299.0, "weapon_072": 264.0, "weapon_070": 240.0, "weapon_017": 145.0, "weapon_073": 478.0,
	"weapon_005": 108.0, "weapon_009": 54.0, "weapon_011": 144.0,
	"weapon_051": 396.0, "weapon_053": 412.0, "weapon_055": 1520.0, "weapon_060": 435.0, "weapon_064": 267.0,
	"weapon_010": 193.0, "weapon_014": 304.0, "weapon_015": 326.0, "weapon_067": 327.0,
}

static var _camo_mats := {}   # tier -> its shared camo material

## Z7: the Zombies damage of weapon `id` is its own times this (1 for anything not in the table).
static func zombie_mul(id: String) -> float:
	if not ZDPS.has(id) or not RAW_DPS.has(id): return 1.0
	return float(ZDPS[id]) / maxf(1.0, float(RAW_DPS[id]))

## Z7: what `id` is worth in Zombies (damage a second, before the Forge); 0 for an unknown one.
static func zdps(id: String) -> float:
	return float(ZDPS.get(id, 0.0))

static func name_of(id: String) -> String:
	return String(DB.WEAPONS[id].get("TextName", id)).to_upper() if DB.WEAPONS.has(id) else id

static func is_knife_id(id: String) -> bool:
	return DB.WEAPONS.has(id) and int(DB.WEAPONS[id].Type) == Weapon.KNIFE

## Rounds kept in reserve: about eight magazines (ten for the small ones), at least 20. Energy guns
## (Z5): the same count of charges, drawn by the recharge.
static func reserve_for(w) -> int:
	if w.mag <= 0 or w.protoss: return -1
	var k := 10 if w.mag <= 5 else (8 if w.mag <= 12 else 6)
	return maxi(w.mag * k, 20)

static func init_weapon(w) -> void:
	w.reserve_max = reserve_for(w)
	w.reserve = w.reserve_max

static func refill(w) -> void:
	if w.mag > 0 and not w.protoss: w.ammo = w.mag
	if w.reserve_max >= 0: w.reserve = w.reserve_max

static func full(w) -> bool:
	return (w.reserve_max < 0 or w.reserve >= w.reserve_max) and (w.mag <= 0 or w.ammo >= w.mag)

## The Power Forge tier of `w`: 0 to MAX_PAP.
static func pap_level(w) -> int:
	return int(w.get_meta("pap", 0))

static func is_pap(w) -> bool:
	return pap_level(w) >= 1

## How much the Power Forge has multiplied the damage of `w` (1 when not upgraded).
static func power(w) -> float:
	return [1.0, PAP_DAMAGE, PAP_DAMAGE * PAP2_DAMAGE, PAP_DAMAGE * PAP2_DAMAGE * PAP3_DAMAGE][clampi(pap_level(w), 0, MAX_PAP)]

## Z8: the third tier.
static func is_ascended(w) -> bool:
	return w != null and pap_level(w) >= 3

## The gift of an Ascended weapon (by its kind), or {}.
static func gift(w) -> Dictionary:
	return ASCEND.get(w.type, {}) if is_ascended(w) else {}

## The price of the next Power Forge tier for `w` (-1: fully upgraded).
static func forge_cost(w, base: int) -> int:
	var lv := pap_level(w)
	return -1 if lv >= MAX_PAP else base * (1 << lv)

static func owned(actor, id: String):
	for w in actor.weapons:
		if w.id == id and not w.is_queued_for_deletion(): return w
	return null

## The run's starting kit, replacing the loadout the match gave the player.
static func start_kit(actor) -> void:
	actor.loadout_ids = START.duplicate()
	actor.equip(START[0])
	for w in actor.weapons:
		w.apply_talents()
		init_weapon(w)

static func guns(actor) -> Array:
	return actor.weapons.filter(func(w): return w.type != Weapon.KNIFE)

## The slot weapon `id` goes into: a knife takes the knife slot, a gun a free gun slot (-1: a new one
## in front of the knife), else it replaces the gun in hand (or the first gun when the knife is out).
static func give_slot(actor, id: String) -> int:
	var idx := -1
	if is_knife_id(id):
		for i in actor.weapons.size():
			if actor.weapons[i].type == Weapon.KNIFE: idx = i
	else:
		var g := guns(actor)
		if g.size() >= MAX_GUNS:
			idx = actor.slot if actor.weapon.type != Weapon.KNIFE else actor.weapons.find(g[0])
	return idx

## Puts weapon `id` in the player's hands, in slot `idx` (-2: give_slot decides; N2: the host's choice).
static func give(actor, id: String, idx := -2):
	if idx == -2: idx = give_slot(actor, id)
	var w = actor.give_weapon(id, idx)
	init_weapon(w)
	# keep guns before the knife, so the switch button cycles gun, gun, knife
	if idx == -1 and not is_knife_id(id):
		for i in actor.weapons.size():
			if actor.weapons[i].type == Weapon.KNIFE and i < actor.weapons.size() - 1:
				var k = actor.weapons[i]
				actor.weapons.remove_at(i)
				actor.weapons.append(k)
				actor.slot = actor.weapons.find(w)
				break
	return w

## Pack-a-Punch: the next tier (a blade only gains damage).
static func pap(w) -> void:
	var lv := pap_level(w) + 1
	if lv > MAX_PAP: return
	w.set_meta("pap", lv)
	w.upgrade_mul *= [1.0, PAP_DAMAGE, PAP2_DAMAGE, PAP3_DAMAGE][lv]
	if w.type != Weapon.KNIFE and w.mag > 0 and not w.protoss:
		var mm: float = [1.0, PAP_MAG, PAP2_MAG, PAP3_MAG][lv]
		w.mag = int(ceil(w.mag * mm))
		if w.energy: w.energy_regen *= mm
		if w.reserve_max >= 0: w.reserve_max = int(ceil(w.reserve_max * [1.0, PAP_RESERVE, PAP2_RESERVE, PAP3_RESERVE][lv]))
	w.shot_tint = PAP_TINT[lv]
	if w._beam: w._beam.recolor(w.shot_tint)   # BEAM BAY: the laser itself
	if lv == 3 and w.type == Weapon.ROCKET:   # SHOCKWAVE
		w.splash_mul = SHOCK_SPLASH
		w.blast_safe = true
	refill(w)
	camo(w)

static func camo_material(lv := 1) -> ShaderMaterial:
	lv = clampi(lv, 1, MAX_PAP)
	if not _camo_mats.has(lv):
		var m := ShaderMaterial.new()
		if lv == 3:
			m.shader = CAMO3   # its own look: not a tint over the gun, a new finish
		else:
			m.shader = CAMO
			var c: Dictionary = PAP_CAMO[lv]
			m.set_shader_parameter("col_a", c.a)
			m.set_shader_parameter("col_b", c.b)
			m.set_shader_parameter("strength", c.strength)
			m.set_shader_parameter("speed", c.speed)
		_camo_mats[lv] = m
	return _camo_mats[lv]

static func camo(w) -> void:
	if w.model == null or not is_pap(w): return
	for g in w.model.find_children("*", "GeometryInstance3D", true, false):
		if g is MeshInstance3D: g.material_overlay = camo_material(pap_level(w))
	if is_ascended(w) and w.model.get_node_or_null("AscendAura") == null: w.model.add_child(aura(w.model))

static var _aura_mat: StandardMaterial3D
static var _aura_mesh: QuadMesh

## Z8: embers of gold and blue rising off an Ascended weapon (one cheap CPU emitter, local to the gun).
static func aura(model: Node3D) -> Node3D:
	var box := AABB()
	var first := true
	for g in model.find_children("*", "MeshInstance3D", true, false):
		if g.mesh == null: continue
		var bb: AABB = model.global_transform.affine_inverse() * g.global_transform * g.mesh.get_aabb() if model.is_inside_tree() else g.transform * g.mesh.get_aabb()
		box = bb if first else box.merge(bb)
		first = false
	if first: box = AABB(Vector3(-0.1, -0.05, -0.3), Vector3(0.2, 0.1, 0.6))
	if _aura_mat == null:
		_aura_mat = StandardMaterial3D.new()
		_aura_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		_aura_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		_aura_mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
		_aura_mat.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
		_aura_mat.vertex_color_use_as_albedo = true
		_aura_mat.albedo_texture = load("res://game/fx/flash_star.png")
		_aura_mat.no_depth_test = false
		_aura_mesh = QuadMesh.new()
		_aura_mesh.size = Vector2(0.05, 0.05)
		_aura_mesh.material = _aura_mat
	var p := CPUParticles3D.new()
	p.name = "AscendAura"
	p.mesh = _aura_mesh
	p.amount = 18
	p.lifetime = 0.9
	p.local_coords = true
	p.emission_shape = CPUParticles3D.EMISSION_SHAPE_BOX
	p.position = box.get_center()
	p.emission_box_extents = box.size * 0.5
	p.direction = Vector3.UP
	p.spread = 25.0
	p.gravity = Vector3(0, 0.25, 0)
	p.initial_velocity_min = 0.04
	p.initial_velocity_max = 0.12
	p.scale_amount_min = 0.5
	p.scale_amount_max = 1.2
	var g := Gradient.new()
	g.set_color(0, Color(1.0, 0.85, 0.35, 0.0))
	g.add_point(0.2, Color(1.0, 0.8, 0.3, 1.0))
	g.add_point(0.6, Color(0.4, 0.75, 1.0, 0.8))
	g.set_color(g.get_point_count() - 1, Color(0.3, 0.6, 1.0, 0.0))
	p.color_ramp = g
	p.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return p

## A weighted random weapon for the box, never one the player already carries.
static func roll(actor, exclude := []) -> String:
	var total := 0.0
	var ids: Array = []
	for id in BOX_POOL:
		if owned(actor, id) != null or id in exclude: continue
		ids.append(id)
		total += float(BOX_POOL[id])
	var r := randf() * total
	for id in ids:
		r -= float(BOX_POOL[id])
		if r <= 0.0: return id
	return ids.back() if not ids.is_empty() else "weapon_001"

## Z3c: everything weapon `ids` need, loaded while the match is built under the loading screen
## (the playtest: the first BAZOOKA / COURTROOM / PIRATE CUTLASS from the box froze the game for
## 175-275 ms on a desktop, building its effects and loading its model). The effect templates stay
## with UnityFX; the models' scenes are returned for the caller to hold (a scene nobody holds leaves
## the cache).
static func warm(ids: Array) -> Array:
	var held := []
	for id in ids:
		if not DB.WEAPONS.has(id): continue
		var p := Game.prefab_path("weapons", DB.WEAPONS[id].Model)
		if p != "": held.append(load(p))
		Weapon.warm_fx_of(id, "weapons/" + p.get_file().get_slice(".prefab", 0) if p != "" else "")
	return held

## Every weapon a run can give: the start kit, the wall guns, the Mystery Box.
static func run_ids(walls: Array) -> Array:
	var out: Array = START.duplicate()
	for id in walls + BOX_POOL.keys():
		if not out.has(id): out.append(id)
	return out

## A weapon prefab to show (wall boards, the box): no sounds, no shadows.
static func display_model(id: String) -> Node3D:
	if not DB.WEAPONS.has(id): return null
	var p := Game.prefab_path("weapons", DB.WEAPONS[id].Model)
	if p == "": return null
	var n: Node3D = load(p).instantiate()
	for a in n.find_children("*", "AudioStreamPlayer3D", true, false): a.queue_free()
	for g in n.find_children("*", "GeometryInstance3D", true, false):
		g.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	for c in n.find_children("*", "", true, false):
		if c is GPUParticles3D or c is CPUParticles3D: c.queue_free()
	return n
