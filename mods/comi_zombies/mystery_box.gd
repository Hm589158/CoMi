extends Node3D
## G25 Zombies (Z2): the Mystery Box. 950 points: the lid opens and weapons from the original
## arsenal flicker over it (to the lucky wheel's spin sound), slowing down until one stays; the
## player has OFFER_TIME to take it. After a few uses a roll may come up as a skull instead: the
## points come back and the box moves to another of the map's box spots (a light beam marks where it
## stands). Weapons are weighted (zombie_arsenal.gd BOX_POOL) and never one the player carries.
## N2 LAN: the host rolls, lands and moves it; a player's machine plays the same show from its events
## (net_event) and waits for the host's word where the dice fall.

const ARS := preload("res://mods/comi_zombies/zombie_arsenal.gd")
const ST := preload("res://mods/comi_zombies/zombie_stations.gd")
const MODEL := preload("res://mods/comi_zombies/models/mystery_box.glb")
const BEAM_SHADER := preload("res://mods/comi_zombies/box_beam.gdshader")
const COST := 950
const ROLL_TIME := 4.2
const OFFER_TIME := 9.0
const MOVE_TIME := 3.0
const MIN_USES_BEFORE_MOVE := 4
const REACH := 2.3
const SKULL := "skull"
const MARK_TIME := 12.0

enum {IDLE, ROLLING, OFFER, MOVING, HIDDEN}

var zm
var spots: Array = []           # [{pos, yaw}]
var spot_i := 0
var state := IDLE
var t := 0.0
var uses := 0                   # since the last move
var total_uses := 0
var result := ""
var _box: Node3D
var _lid: Node3D
var _show: Node3D               # the weapon models shown above the box
var _models := {}
var _skull: Sprite3D
var _beam: MeshInstance3D
var _shown := ""
var _flick := 0.0
var _spin: AudioStreamPlayer3D
var _force_skull := false       # tests
var buyer = null                # Z4: who paid for this roll (only he can take the weapon)
var mark_t := 0.0               # Z7: the HUD points at it for this long after it lands somewhere new

func setup(mode, lay: Dictionary, stations) -> void:
	zm = mode
	spots = start_spots(mode, lay)
	var all: Array = lay.get("box", [])
	spot_i = maxi(0, spots.find(all[clampi(int(lay.get("box_start", 0)), 0, all.size() - 1)])) if not all.is_empty() else 0
	_box = MODEL.instantiate()
	add_child(_box)
	ST.tint(_box, Color.WHITE, Color(0.35, 0.85, 1.0))
	_lid = _box.find_child("Lid", true, false)
	for side in [1.0, -1.0]:
		var q := ST.label("?", 150, Color(0.45, 0.9, 1.0))
		q.position = Vector3(0, 0.33, 0.43 * side)
		q.rotation.y = 0.0 if side > 0 else PI
		_box.add_child(q)
	var body := StaticBody3D.new()
	body.collision_layer = ST.STATION_LAYER
	body.collision_mask = 0
	var cs := CollisionShape3D.new()
	var b := BoxShape3D.new(); b.size = Vector3(1.8, 1.0, 0.85)
	cs.shape = b; cs.position.y = 0.5
	body.add_child(cs)
	_box.add_child(body)
	_show = Node3D.new()
	_show.position = Vector3(0, 0.75, 0)
	_box.add_child(_show)
	_skull = ST.icon_sprite("Equipments", "SHALU-2", 0.7)
	_skull.billboard = BaseMaterial3D.BILLBOARD_FIXED_Y
	_skull.visible = false
	_show.add_child(_skull)
	_beam = MeshInstance3D.new()
	var cm := CylinderMesh.new()
	cm.top_radius = 0.55; cm.bottom_radius = 0.75; cm.height = 40.0; cm.cap_top = false; cm.cap_bottom = false
	cm.radial_segments = 12; cm.rings = 1
	_beam.mesh = cm
	var bm := ShaderMaterial.new(); bm.shader = BEAM_SHADER
	_beam.material_override = bm
	_beam.position.y = 20.0
	_beam.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_box.add_child(_beam)
	_place(spot_i, stations)

func _place(i: int, stations) -> void:
	if spots.is_empty(): return
	spot_i = i
	var s: Dictionary = spots[i]
	_box.global_transform = stations.place(s.pos, float(s.get("yaw", 0.0)), 0.85)

## Z8: the box's spots: the layout's, kept only where they stand in the start zone (open from the
## first second, no barrier in the way). Z7 let it move only into zones the squad had opened, so with
## the doors shut it never moved, and once someone (a bot, even) opened one it went off to a far wing
## and to the player it was gone. Now it moves among these fixed spots at random, doors or no doors.
static func start_spots(mode, lay: Dictionary) -> Array:
	var all: Array = lay.get("box", [])
	var start := str(lay.get("start", ""))
	var out: Array = []
	for s in all:
		var p: Array = s.pos
		if start == "" or mode.zone_at(Vector3(float(p[0]), float(lay.get("base_y", 0.0)) + 1.0, float(p[1]))) == start: out.append(s)
	if out.is_empty() and not all.is_empty():
		push_warning("Zombies: no Mystery Box spot in the start zone '%s'; using the first" % start)
		out.append(all[0])
	return out

## The other spots (the box moves to one of these).
func open_spots() -> Array:
	var other: Array = []
	for i in spots.size():
		if i != spot_i: other.append(i)
	return other

func _spot_zone(i: int) -> String:
	var p: Array = spots[i].pos
	return zm.zone_at(Vector3(float(p[0]), zm.layout.get("base_y", 0.0) + 1.0, float(p[1])))

## Somewhere to go (two spots at least): else the skull never comes up and the box stays.
func can_move() -> bool:
	return spots.size() >= 2

func _next_spot() -> int:
	var other := open_spots()
	return other[randi() % other.size()] if not other.is_empty() else spot_i

## The name of the zone the box stands in ("EAST WING"), for the HUD.
func zone_name() -> String:
	var zid := _spot_zone(spot_i)
	return String(zm.layout.zones[zid].get("name", zid)).to_upper() if zm.layout.get("zones", {}).has(zid) else ""

func pos() -> Vector3:
	return _box.global_position

func _process(delta: float) -> void:
	mark_t = maxf(0.0, mark_t - delta)
	if state == IDLE: return
	t -= delta
	match state:
		ROLLING:
			_flick -= delta
			if _flick <= 0.0:
				var left := clampf(t / ROLL_TIME, 0.0, 1.0)
				_flick = lerpf(0.32, 0.06, left)
				_display(ARS.roll(_who(), [_shown]))
			_show.position.y = lerpf(0.75, 1.15, 1.0 - clampf(t / ROLL_TIME, 0.0, 1.0))
			if t <= 0.0 and not zm.net_view: _land()
		OFFER:
			_show.rotation.y += delta * 1.2
			if t <= 0.0: _close()
		MOVING:
			_box.position.y += delta * 2.5
			_box.rotation.y += delta * 4.0
			if t <= 0.0:
				state = HIDDEN; t = 1.0
				_box.visible = false
		HIDDEN:
			if t <= 0.0 and not zm.net_view: _reappear()

func _display(id: String) -> void:
	_shown = id
	for k in _models: _models[k].visible = false
	_skull.visible = id == SKULL
	if id == SKULL: return
	if not _models.has(id):
		var holder := Node3D.new()
		var mdl := ARS.display_model(id)
		if mdl: holder.add_child(mdl)
		holder.rotation.y = PI * 0.5
		holder.scale = Vector3.ONE * 1.2
		_show.add_child(holder)
		_models[id] = holder
	_models[id].visible = true

func _who():
	return buyer if is_instance_valid(buyer) else zm.player

func open(who = null) -> void:
	buyer = who if who != null else zm.player
	zm.send("box", ["open", buyer.net_index])
	state = ROLLING
	t = ROLL_TIME
	uses += 1; total_uses += 1
	_flick = 0.0
	_show.rotation = Vector3.ZERO
	_tween_lid(true)
	_spin = AudioStreamPlayer3D.new()
	_spin.stream = Sfx.stream("UI_bonus_spin_lp")
	_spin.max_distance = 30.0
	_spin.bus = "SFX" if AudioServer.get_bus_index("SFX") != -1 else "Master"
	_box.add_child(_spin)
	_spin.position = Vector3.UP
	_spin.play()

func _land() -> void:
	if is_instance_valid(_spin): _spin.queue_free()
	var move_chance := 0.0 if spots.size() < 2 or uses < MIN_USES_BEFORE_MOVE else 0.15 + 0.07 * (uses - MIN_USES_BEFORE_MOVE)
	if (_force_skull or randf() < move_chance) and can_move():
		_force_skull = false
		zm.add_points(COST, false, _who())   # refunded
		_land_as(SKULL)
		return
	_land_as(ARS.roll(_who()))

## The roll comes up `res` (a weapon, or the skull: the box moves). N2: the host sends it.
func _land_as(res: String) -> void:
	if is_instance_valid(_spin): _spin.queue_free()
	zm.send("box", ["land", res])
	if res == SKULL:
		result = SKULL
		_display(SKULL)
		_show.position.y = 1.4      # over the lid, which shuts as the box lifts off
		_tween_lid(false)
		state = MOVING
		t = MOVE_TIME
		uses = 0
		zm.voice_line("Vox_death", 0.6)
		zm.box_moving()
		return
	result = res
	_display(result)
	state = OFFER
	t = OFFER_TIME
	Sfx.play3d(zm.m, "UI_bonus_get", _box.global_position + Vector3.UP, 0.0, 30.0)

func take() -> void:
	if state != OFFER: return
	var id := result
	var who = _who()
	zm.send("box", ["take"])
	_close()
	zm.give_weapon(who, id)

func _close() -> void:
	state = IDLE
	result = ""
	for k in _models: _models[k].visible = false
	_skull.visible = false
	_tween_lid(false)

func _reappear() -> void:
	_reappear_at(_next_spot())

func _reappear_at(i: int) -> void:
	zm.send("box", ["spot", i])
	_close()
	_box.visible = true
	_box.rotation = Vector3.ZERO
	_place(i, zm.stations)
	Sfx.play3d(zm.m, "sfx_portal_out", _box.global_position + Vector3.UP, 0.0, 40.0)
	mark_t = MARK_TIME
	zm.box_landed(zone_name())

func _tween_lid(up: bool) -> void:
	if _lid == null: return
	var tw := _lid.create_tween()
	tw.tween_property(_lid, "rotation:x", -1.75 if up else 0.0, 0.35).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)

func prompts(pp: Vector3, who = null) -> Array:
	if who == null: who = zm.player
	if state == MOVING or state == HIDDEN or state == ROLLING: return []
	var off: Vector3 = pp - _box.global_position
	if absf(off.y) > 2.2: return []
	var d := Vector2(off.x, off.z).length()
	if d > REACH: return []
	if state == OFFER:
		if who != _who(): return []
		return [{"text": "TAKE " + ARS.name_of(result), "cost": -1, "ok": true, "buy": take, "dist": d, "key": "take", "id": result}]
	return [{"text": "MYSTERY BOX", "cost": COST, "ok": zm.purse(who) >= COST, "buy": open.bind(who), "dist": d, "key": "box"}]

## N2, a player's machine: the host's box ["open", buyer] | ["land", weapon or skull] | ["take"] |
## ["spot", i].
func net_event(d: Array) -> void:
	match str(d[0]):
		"open":
			var who = zm._actor(d[1])
			if state != IDLE: _close()
			open(who if who != null else zm.player)
		"land":
			if state == ROLLING: _land_as(str(d[1]))
		"take": _close()
		"spot":
			state = IDLE
			_reappear_at(int(d[1]))
