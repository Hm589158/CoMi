extends Node3D
## G25 Zombies (Z2): the buy stations of a zombies map, from its layout JSON. ZombieMode asks
## prompts(player) for what can be bought within reach and pays for it.
##   wall buys   a lit board with a gun on it: the gun, then ammo for it (half price; 2500 once
##               it has been through the Power Forge)
##   perks       drink machines: Titan Brew (double health), Rapid Reload (reload twice as fast),
##               Fleet Foot (+15 % speed), Overclock (shoot a third faster), Second Wind (get back
##               up once when downed); no limit on how many (Z5), all lost when Second Wind is used
##   Power Forge the weapon upgrader (Pack-a-Punch), guns and blades (Z5): 5000 points, three
##               seconds inside the machine, double damage, bigger magazine and reserve, violet camo;
##               a second time for 10000: +60 % damage, more ammo, a crimson camo; Z8: a third time
##               for 20000, ASCENDED: +50 % damage, more ammo, a gold-and-obsidian finish with embers
##               and a gift by the weapon's kind (ZombieArsenal.ASCEND)
## Props from tools/blender/zombie_props.py; icons are the original talent / skill icons.
## Z4: every squad member buys for himself (prompts(pos, who)); the bots' perks are kept here too.

const ARS := preload("res://mods/comi_zombies/zombie_arsenal.gd")
const PERK_MODEL := preload("res://mods/comi_zombies/models/perk_machine.glb")
const FORGE_MODEL := preload("res://mods/comi_zombies/models/pap_machine.glb")
const RACK_MODEL := preload("res://mods/comi_zombies/models/wall_rack.glb")
const FONT := "res://game/ui/fonts/BN Elements.ttf"
const STATION_LAYER := 8   # the player bumps into stations; zombies walk through (they hug the walls)

const PERKS := {
	"titan": {"name": "TITAN BREW", "cost": 2500, "icon": "PICAOROUHOU-2", "desc": "DOUBLE HEALTH",
		"color": Color(0.72, 0.1, 0.08), "glow": Color(1.0, 0.42, 0.25)},
	"reload": {"name": "RAPID RELOAD", "cost": 3000, "icon": "KUAISHOU-2", "desc": "RELOAD TWICE AS FAST",
		"color": Color(0.1, 0.55, 0.22), "glow": Color(0.45, 1.0, 0.45)},
	"fleet": {"name": "FLEET FOOT", "cost": 2000, "icon": "FENGXIWU-2", "desc": "MOVE FASTER",
		"color": Color(0.9, 0.48, 0.06), "glow": Color(1.0, 0.75, 0.3)},
	"overclock": {"name": "OVERCLOCK", "cost": 2000, "icon": "JIASHICHUANZJING-2", "desc": "SHOOT FASTER",
		"color": Color(0.85, 0.72, 0.08), "glow": Color(1.0, 0.95, 0.4)},
	"second_wind": {"name": "SECOND WIND", "cost": 500, "icon": "JIASI-2", "desc": "GET BACK UP ONCE, REVIVE FASTER",
		"color": Color(0.08, 0.32, 0.75), "glow": Color(0.35, 0.8, 1.0)},
}
const SECOND_WIND_MAX := 3     # Second Wind can be bought three times a run
const TITAN_HP := 2.0
const RELOAD_MUL := 0.5
const FLEET_SPEED := 1.15
const OVERCLOCK_FIRE := 0.75
const DRINK_TIME := 1.2        # the player cannot shoot while drinking
const FORGE_COST := 5000
const FORGE_TIME := 3.0
const FORGE_SCALE := 1.25
const PAP_AMMO_COST := 2500
const REACH := 2.2
const LEVEL := 0.97          # floor normal.y below this is a ramp

var zm                          # ZombieMode
var player
var perks: Array = []           # owned perk ids, in order of purchase
var second_wind_bought := 0
var stations: Array = []        # {kind, id, node, pos, face, reach, ...}
var _base_hp := 0.0
var forge_busy := 0.0
var _forge_w = null
var _forge_who = null           # whose gun is in the Forge
var _forge_show: Node3D
var _crew := {}                 # Z4: bot -> {perks, sw (Second Winds bought), base_hp}

func setup(mode, lay: Dictionary) -> void:
	zm = mode
	player = zm.player
	_base_hp = player.max_hp
	player.collision_mask |= STATION_LAYER
	if zm.squad:
		for a in zm.squad.mates():   # N2: the other LAN players keep their perks here too
			_crew_of(a)
			a.collision_mask |= STATION_LAYER
	for wb in lay.get("wall_buys", []): _add_wall_buy(wb)
	for pk in lay.get("perks", []): _add_perk(pk)
	if lay.has("forge"): _add_forge(lay.forge)

# ---------------------------------------------------------------- placement
## A station spot on the floor, its back against the wall behind it when there is one. The edges
## of a sunken plaza are ramps, not walls: a spot on a slope moves forward onto the level floor at
## its foot, so the station stands upright with the ramp rising behind it. `placed_on_wall` tells
## the caller whether a wall is behind it (a wall-buy board needs its own stand otherwise).
var placed_on_wall := false

func place(xz: Array, yaw_deg: float, depth: float) -> Transform3D:
	var base: float = zm.layout.get("base_y", 0.0)
	var yaw := deg_to_rad(yaw_deg)
	var face := Vector3(sin(yaw), 0.0, cos(yaw))
	var p := Vector3(float(xz[0]), base, float(xz[1]))
	placed_on_wall = false
	var hit := _floor(p)
	if hit.is_empty():
		return Transform3D(Basis(Vector3.UP, yaw), p)
	p = hit.position
	if hit.normal.y < LEVEL:
		var steps := 0
		while not hit.is_empty() and hit.normal.y < LEVEL and steps < 24:
			p += face * 0.25
			hit = _floor(p)
			steps += 1
		if not hit.is_empty(): p = hit.position
		p += face * (depth * 0.5 + 0.05)
		return Transform3D(Basis(Vector3.UP, yaw), p)
	var space: PhysicsDirectSpaceState3D = zm.m.get_world_3d().direct_space_state
	var q := PhysicsRayQueryParameters3D.create(p + Vector3.UP * 1.0, p + Vector3.UP * 1.0 - face * 3.0, 1)
	var w: Dictionary = space.intersect_ray(q)
	if not w.is_empty() and absf(w.normal.y) < 0.3:
		var wp: Vector3 = w.position
		p = Vector3(wp.x, p.y, wp.z) + face * (depth * 0.5 + 0.03)
		placed_on_wall = true
	return Transform3D(Basis(Vector3.UP, yaw), p)

func _floor(p: Vector3) -> Dictionary:
	var space: PhysicsDirectSpaceState3D = zm.m.get_world_3d().direct_space_state
	var from := Vector3(p.x, zm.layout.get("base_y", 0.0) + 6.0, p.z)
	return space.intersect_ray(PhysicsRayQueryParameters3D.create(from, from + Vector3.DOWN * 12.0, 1))

func _body(parent: Node3D, size: Vector3, y: float) -> void:
	var body := StaticBody3D.new()
	body.collision_layer = STATION_LAYER
	body.collision_mask = 0
	var cs := CollisionShape3D.new()
	var b := BoxShape3D.new(); b.size = size
	cs.shape = b
	cs.position.y = y
	body.add_child(cs)
	parent.add_child(body)

static func label(text: String, size: int, col: Color) -> Label3D:
	var l := Label3D.new()
	l.text = text
	l.font = NGUIView.font(FONT)
	l.font_size = size
	l.pixel_size = 0.004
	l.outline_size = maxi(4, size / 5)
	l.modulate = col
	l.outline_modulate = Color(0.05, 0.02, 0.0)
	l.double_sided = false
	return l

static func icon_sprite(atlas: String, sprite: String, width_m: float) -> Sprite3D:
	var at := NGUIView.sprite_tex(atlas, sprite)
	var s := Sprite3D.new()
	if at == null: return s
	s.texture = at.atlas
	s.region_enabled = true
	s.region_rect = at.region
	s.pixel_size = width_m / maxf(1.0, at.region.size.x)
	s.shaded = false
	s.double_sided = false
	s.alpha_cut = SpriteBase3D.ALPHA_CUT_DISABLED
	return s

## Recolours the prop's named Blender materials (Body, Glow) for this station.
static func tint(root: Node, body: Color, glow: Color) -> void:
	for mi in root.find_children("*", "MeshInstance3D", true, false):
		var mesh: Mesh = mi.mesh
		if mesh == null: continue
		for i in mesh.get_surface_count():
			var src = mesh.surface_get_material(i)
			if not src is StandardMaterial3D: continue
			var nm: String = src.resource_name
			if nm != "Body" and nm != "Glow" and nm != "Glass": continue
			var m: StandardMaterial3D = src.duplicate()
			if nm == "Glass":   # Z8: see-through (the Forge's core chamber, a perk bottle)
				m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
				m.albedo_color = Color(glow.lerp(Color(0.7, 0.9, 1.0), 0.5), 0.28)
				m.emission_enabled = true
				m.emission = glow * 0.35
				m.metallic_specular = 0.9
				m.roughness = 0.05
				m.cull_mode = BaseMaterial3D.CULL_DISABLED
			elif nm == "Body":
				m.albedo_color = body
			else:
				m.albedo_color = glow
				m.emission_enabled = true
				m.emission = glow
				m.emission_energy_multiplier = 2.2
			mi.set_surface_override_material(i, m)
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF

func _station(kind: String, id: String, root: Node3D, reach := REACH) -> Dictionary:
	var st := {"kind": kind, "id": id, "node": root, "pos": root.global_position,
		"face": root.global_basis.z, "reach": reach}
	stations.append(st)
	return st

# ---------------------------------------------------------------- wall buys
func _add_wall_buy(d: Dictionary) -> void:
	var id: String = d.weapon
	if not DB.WEAPONS.has(id): return
	var root := Node3D.new()
	root.name = "WallBuy_%s" % id
	add_child(root)
	root.global_transform = place(d.pos, float(d.get("yaw", 0.0)), 0.12)
	var rack: Node3D = RACK_MODEL.instantiate()
	rack.position.y = 1.55
	root.add_child(rack)
	var stand := rack.find_child("Stand", true, false)
	if stand: stand.visible = not placed_on_wall
	tint(rack, Color.WHITE, Color(1.0, 0.7, 0.25))
	var gun := ARS.display_model(id)
	if gun:
		var holder := Node3D.new()
		holder.position = Vector3(0, 1.62, 0.16)
		holder.rotation = Vector3(0, PI * 0.5, 0)   # barrel to the side, along the board
		holder.scale = Vector3.ONE * 1.25
		holder.add_child(gun)
		root.add_child(holder)
	var cost := int(d.cost)
	var l := label("%s\n%d" % [ARS.name_of(id), cost], 56, Color(1.0, 0.85, 0.45))
	l.position = Vector3(0, 2.35, 0.1)
	root.add_child(l)
	var st := _station("wall", id, root)
	st["cost"] = cost

func _wall_prompt(st: Dictionary, who = null) -> Dictionary:
	if who == null: who = player
	var id: String = st.id
	var w = ARS.owned(who, id)
	if w == null:
		return {"text": "BUY " + ARS.name_of(id), "cost": st.cost, "ok": zm.purse(who) >= st.cost, "buy": _buy_wall.bind(id, who),
			"key": "wall:" + id}
	if ARS.full(w): return {}
	var c: int = PAP_AMMO_COST if ARS.is_pap(w) else int(st.cost) / 2
	return {"text": "AMMO " + ARS.name_of(id), "cost": c, "ok": zm.purse(who) >= c, "buy": _buy_ammo.bind(id, who),
		"key": "ammo:" + id}

func _buy_wall(id: String, who = null) -> void:
	if who == null: who = player
	zm.give_weapon(who, id)

func _buy_ammo(id: String, who = null) -> void:
	if who == null: who = player
	var w = ARS.owned(who, id)
	if w: ARS.refill(w)
	zm.send("ammo", [who.net_index, id])
	Sfx.play3d(who.world, "Weap_mg_reload_change", who.global_position, -2.0, 20.0)

# ---------------------------------------------------------------- perks
func _add_perk(d: Dictionary) -> void:
	var id: String = d.id
	if not PERKS.has(id): return
	var p: Dictionary = PERKS[id]
	var root := Node3D.new()
	root.name = "Perk_%s" % id
	add_child(root)
	root.global_transform = place(d.pos, float(d.get("yaw", 0.0)), 0.8)
	var mach: Node3D = PERK_MODEL.instantiate()
	root.add_child(mach)
	tint(mach, p.color, p.glow)
	var ic := icon_sprite("Equipments", p.icon, 0.62)
	ic.position = Vector3(0, 1.42, 0.43)
	ic.modulate = p.glow.lightened(0.4)
	root.add_child(ic)
	var l := label(p.name, 44, Color(1, 1, 1))
	l.outline_modulate = p.color.darkened(0.6)
	l.position = Vector3(0, 2.33, 0.34)
	root.add_child(l)
	var c := label(str(int(p.cost)), 40, Color(1.0, 0.86, 0.38))
	c.position = Vector3(0, 0.95, 0.43)
	root.add_child(c)
	_body(root, Vector3(1.15, 2.6, 0.8), 1.3)
	_station("perk", id, root)

func _crew_of(a) -> Dictionary:
	if not _crew.has(a): _crew[a] = {"perks": [], "sw": 0, "base_hp": a.max_hp}
	return _crew[a]

## The perks of member `who` (the player's by default; the HUD shows those).
func perks_of(who = null) -> Array:
	if who == null or who == player: return perks
	return _crew_of(who).perks

func has_perk(id: String, who = null) -> bool:
	return id in perks_of(who)

func _sw_bought(who) -> int:
	return second_wind_bought if who == player else int(_crew_of(who).sw)

func _perk_prompt(st: Dictionary, who = null) -> Dictionary:
	if who == null: who = player
	var id: String = st.id
	var p: Dictionary = PERKS[id]
	var mine := perks_of(who)
	if id in mine: return {}
	if id == "second_wind" and _sw_bought(who) >= SECOND_WIND_MAX:
		return {"text": "SECOND WIND  (SOLD OUT)", "cost": -1, "ok": false, "buy": Callable(), "key": "perk:" + id}
	return {"text": "DRINK %s  -  %s" % [p.name, p.desc], "cost": int(p.cost), "ok": zm.purse(who) >= int(p.cost),
		"buy": _buy_perk.bind(id, who), "key": "perk:" + id}

func _buy_perk(id: String, who = null) -> void:
	if who == null: who = player
	perks_of(who).append(id)
	if id == "second_wind":
		if who == player: second_wind_bought += 1
		else: _crew_of(who).sw += 1
	apply_perks(true, who)
	zm.send("perk", [who.net_index, id])
	who._switch_t = DRINK_TIME
	who.weapon.cancel()
	Sfx.play3d(who.world, "sfx_amour_heal", who.global_position, 0.0, 20.0)
	if who == player: zm.perks_changed.emit(perks)

## The perks' effects on member `who` (the player by default; also after losing them).
func apply_perks(heal_up := false, who = null) -> void:
	if who == null: who = player
	var base: float = _base_hp if who == player else float(_crew_of(who).base_hp)
	var old_max: float = who.max_hp
	who.max_hp = base * (TITAN_HP if has_perk("titan", who) else 1.0)
	if heal_up and who.max_hp > old_max: who.hp += who.max_hp - old_max
	who.hp = minf(who.hp, who.max_hp)
	who.mode_reload = RELOAD_MUL if has_perk("reload", who) else 1.0
	who.mode_speed = FLEET_SPEED if has_perk("fleet", who) else 1.0
	who.mode_fire = OVERCLOCK_FIRE if has_perk("overclock", who) else 1.0

## Down (or back up with Second Wind): the perks go. Z9 `keep` (an OVERLORD slayer): all but Second
## Wind stay.
func lose_perks(who = null, keep := false) -> void:
	if who == null: who = player
	if keep: perks_of(who).erase("second_wind")
	else: perks_of(who).clear()
	apply_perks(false, who)
	zm.send("noperks", [who.net_index, keep])
	if who == player: zm.perks_changed.emit(perks)

## Z9: every perk at once, no drinking (an OVERLORD slayer at the start of a run).
func grant_all(who = null) -> void:
	if who == null: who = player
	var mine := perks_of(who)
	for id in PERKS:
		if not id in mine: mine.append(id)
	apply_perks(true, who)
	if who == player: zm.perks_changed.emit(perks)

# ---------------------------------------------------------------- Power Forge (Pack-a-Punch)
func _add_forge(d: Dictionary) -> void:
	var root := Node3D.new()
	root.name = "PowerForge"
	add_child(root)
	root.global_transform = place(d.pos, float(d.get("yaw", 0.0)), 1.5 * FORGE_SCALE)
	var mach: Node3D = FORGE_MODEL.instantiate()
	mach.scale = Vector3.ONE * FORGE_SCALE
	root.add_child(mach)
	tint(mach, Color(0.34, 0.33, 0.4), Color(0.8, 0.42, 1.0))   # Z8: gunmetal, the light violet
	# the core in its glass chamber throbs and its band turns
	var core := mach.find_child("Core", true, false) as Node3D
	if core:
		var tw := core.create_tween().set_loops()
		tw.tween_property(core, "scale", Vector3.ONE * 1.18, 0.7).set_trans(Tween.TRANS_SINE)
		tw.tween_property(core, "scale", Vector3.ONE * 0.9, 0.7).set_trans(Tween.TRANS_SINE)
	var band := mach.find_child("CoreBand", true, false) as Node3D
	if band:
		var tb := band.create_tween().set_loops()
		tb.tween_property(band, "rotation:y", TAU, 2.5).as_relative()
	var l := label("POWER FORGE", 64, Color(0.95, 0.8, 1.0))
	l.outline_modulate = Color(0.15, 0.0, 0.25)
	l.position = Vector3(0, 3.62, 0.2) * FORGE_SCALE
	root.add_child(l)
	var c := label("UPGRADE  %d / %d / %d" % [FORGE_COST, FORGE_COST * 2, FORGE_COST * 4], 40, Color(1.0, 0.86, 0.38))
	c.position = Vector3(0, 1.6, 0.69) * FORGE_SCALE
	root.add_child(c)
	_body(root, Vector3(2.6, 2.8, 1.5) * FORGE_SCALE, 1.4 * FORGE_SCALE)
	_station("forge", "forge", root, 3.2)

func _forge_prompt(_st: Dictionary, who = null) -> Dictionary:
	if who == null: who = player
	if forge_busy > 0.0: return {}
	var w = who.weapon
	var c: int = ARS.forge_cost(w, FORGE_COST)
	if c < 0: return {"text": "%s  (FULLY UPGRADED)" % ARS.name_of(w.id), "cost": -1, "ok": false, "buy": Callable(), "key": "forge"}
	var verb := "ASCEND %s" if ARS.pap_level(w) == ARS.MAX_PAP - 1 else ("UPGRADE %s AGAIN" if ARS.is_pap(w) else "UPGRADE %s")
	return {"text": verb % ARS.name_of(w.id), "cost": c, "ok": zm.purse(who) >= c,
		"buy": _forge_start.bind(w, who), "key": "forge"}

## The gun goes into the machine for FORGE_TIME (the player cannot shoot or switch meanwhile).
func _forge_start(w, who = null) -> void:
	if who == null: who = player
	_forge_who = who
	zm.send("forge", [who.net_index, who.weapons.find(w)])
	var st: Dictionary = {}
	for s in stations:
		if s.kind == "forge": st = s
	forge_busy = FORGE_TIME
	_forge_w = w
	w.cancel()
	w.visible = false
	who._switch_t = FORGE_TIME + 0.2
	_forge_show = ARS.display_model(w.id)
	if _forge_show and not st.is_empty():
		var root: Node3D = st.node
		root.add_child(_forge_show)
		_forge_show.position = Vector3(0, 1.0, 1.4) * FORGE_SCALE
		_forge_show.rotation.y = PI * 0.5
		_forge_show.scale = Vector3.ONE * 1.3
		var tw := _forge_show.create_tween()
		tw.tween_property(_forge_show, "position", Vector3(0, 1.0, 0.2) * FORGE_SCALE, 0.8).set_trans(Tween.TRANS_SINE)
	Sfx.play3d(who.world, "MechaSmith_Skill_Lv2", who.global_position, 0.0, 30.0)

func _process(delta: float) -> void:
	if forge_busy <= 0.0: return
	forge_busy -= delta
	var who = _forge_who if is_instance_valid(_forge_who) else player
	if who.alive: who._switch_t = maxf(who._switch_t, 0.05)
	if forge_busy > 0.0: return
	var w = _forge_w
	_forge_w = null
	if is_instance_valid(_forge_show): _forge_show.queue_free()
	if w == null or not is_instance_valid(w) or w.is_queued_for_deletion(): return
	ARS.pap(w)
	w.visible = who.weapon == w
	who._switch_t = 0.0
	Sfx.play3d(who.world, "metal_turret_done", who.global_position, 0.0, 30.0)
	if ARS.is_ascended(w): _ascend_burst()
	if who == player: zm.notify_weapon(w.id, true)

## Z8: a weapon came out Ascended: a burst of gold light off the machine.
func _ascend_burst() -> void:
	for st in stations:
		if st.kind != "forge": continue
		var at: Vector3 = st.node.global_position + Vector3.UP * 1.4 * FORGE_SCALE
		FX.explosion(zm.m, at, 2.4)
		for i in 10:
			var dir := Vector3(randf_range(-1, 1), randf_range(0.2, 1.2), randf_range(-1, 1)).normalized()
			FX.tracer(zm.m, at, at + dir * randf_range(1.5, 3.0), Color(1.0, 0.8, 0.3, 1.0), 0.04)
		Sfx.play3d(zm.m, "UI_unlock", at, 2.0, 40.0)

# ---------------------------------------------------------------- prompts
func prompts(pp: Vector3, who = null) -> Array:
	if who == null: who = player
	var out: Array = []
	for st in stations:
		var off: Vector3 = pp - st.pos
		if absf(off.y) > 2.2: continue
		var d := Vector2(off.x, off.z).length()
		if d > st.reach: continue
		var p: Dictionary
		match st.kind:
			"wall": p = _wall_prompt(st, who)
			"perk": p = _perk_prompt(st, who)
			"forge": p = _forge_prompt(st, who)
		if p.is_empty(): continue
		p["dist"] = d
		out.append(p)
	return out
