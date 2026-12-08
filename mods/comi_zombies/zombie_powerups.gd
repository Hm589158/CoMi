extends Node3D
## G25 Zombies (Z2): power-ups. A zombie the player kills may drop one (DROP_CHANCE, at most
## MAX_PER_ROUND a round), dealt from a shuffled deck so all four come round in turn. It floats
## over the floor for LIFETIME (blinking at the end) and is taken by walking into it.
##   Max Ammo      every weapon's magazine and reserve full
##   Double Points 30 s of double points
##   Insta-Kill    30 s in which any hit kills
##   Nuke          every zombie on the map dies (no points for them), +400 points
## The icons are the original talent / skill icons on a green glow.
## N2 LAN: the host drops and hands them out (each drop has an id); a player's machine shows them.

const ST := preload("res://mods/comi_zombies/zombie_stations.gd")
const GLOW_SHADER := preload("res://mods/comi_zombies/powerup_glow.gdshader")
const KINDS := {
	"max_ammo": {"name": "MAX AMMO", "icon": "DANJIAKUORONG-2"},
	"double": {"name": "DOUBLE POINTS", "icon": ""},
	"insta": {"name": "INSTA-KILL", "icon": "siwang"},
	"nuke": {"name": "NUKE", "icon": "zhizhulei_baozha"},
}
const DROP_CHANCE := 0.03
const MAX_PER_ROUND := 4
const LIFETIME := 26.0
const BLINK := 6.0
const PICK_RANGE := 1.5
const TIMED := 30.0
const NUKE_POINTS := 400

var zm
var drops: Array = []           # {kind, node, t}
var timers := {}                # kind -> seconds left (double, insta)
var dropped_this_round := 0
var _deck: Array = []
var _glow_mat: ShaderMaterial
var _next_id := 0

func setup(mode) -> void:
	zm = mode
	_glow_mat = ShaderMaterial.new()
	_glow_mat.shader = GLOW_SHADER

func new_round() -> void:
	dropped_this_round = 0

func active(kind: String) -> bool:
	return timers.get(kind, 0.0) > 0.0

func points_mul() -> int:
	return 2 if active("double") else 1

## A zombie the player killed: maybe a drop where it fell.
func on_kill(pos: Vector3) -> void:
	if dropped_this_round >= MAX_PER_ROUND or randf() >= DROP_CHANCE: return
	spawn(_deal(), pos)

func _deal() -> String:
	if _deck.is_empty():
		_deck = KINDS.keys()
		_deck.shuffle()
	return _deck.pop_back()

func spawn(kind: String, pos: Vector3, id := -1) -> void:
	if id < 0:
		_next_id += 1
		id = _next_id
	zm.send("pu", ["spawn", kind, pos, id])
	dropped_this_round += 1
	var root := Node3D.new()
	root.name = "PowerUp_%s" % kind
	add_child(root)
	root.global_position = pos + Vector3.UP * 1.0
	var glow := MeshInstance3D.new()
	var q := QuadMesh.new(); q.size = Vector2(1.6, 1.6)
	glow.mesh = q
	glow.material_override = _glow_mat
	glow.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	root.add_child(glow)
	var k: Dictionary = KINDS[kind]
	if k.icon != "":
		var s := ST.icon_sprite("Equipments", k.icon, 0.85)
		s.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		s.no_depth_test = false
		s.render_priority = 1
		root.add_child(s)
	else:
		var l := ST.label("x2", 190, Color(1.0, 0.92, 0.4))
		l.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		l.outline_modulate = Color(0.05, 0.25, 0.0)
		l.render_priority = 1
		root.add_child(l)
	drops.append({"kind": kind, "node": root, "t": LIFETIME, "id": id})
	Sfx.play3d(zm.m, "sfx_portal_out", root.global_position, -2.0, 35.0)

func _process(delta: float) -> void:
	for k in timers.keys():
		timers[k] = maxf(0.0, timers[k] - delta)
	if drops.is_empty(): return
	var who: Array = zm.targets()   # Z4: any member standing picks it up
	for d in drops.duplicate():
		d.t -= delta
		var n: Node3D = d.node
		n.position.y += sin(Time.get_ticks_msec() * 0.004 + n.get_instance_id()) * delta * 0.3
		n.visible = d.t > BLINK or fmod(d.t, 0.4) > 0.15
		var got := false
		for p in (who if not zm.net_view else []):   # N2: the host says who took it
			var off: Vector3 = p.global_position - n.global_position
			if Vector2(off.x, off.z).length() < PICK_RANGE and absf(off.y + 1.0) < 2.0:
				got = true
				break
		if got:
			_take(d)
		elif d.t <= 0.0:
			drops.erase(d)
			n.queue_free()

func _take(d: Dictionary) -> void:
	drops.erase(d)
	d.node.queue_free()
	var kind: String = d.kind
	zm.send("pu", ["take", int(d.get("id", -1)), kind])
	_taken(kind)
	if kind == "nuke": zm.nuke(NUKE_POINTS)

## What everyone sees and gets of power-up `kind` (the host's Nuke does the killing).
func _taken(kind: String) -> void:
	match kind:
		"max_ammo": zm.max_ammo()
		"double", "insta": timers[kind] = TIMED
		"nuke": if zm.net_view: zm.nuke_fx()
	zm.powerup_taken.emit(kind, KINDS[kind].name)
	Sfx.play2d(self, "UI_daily_get", 0.0)

func clear() -> void:
	for d in drops: d.node.queue_free()
	drops.clear()
	timers.clear()

## N2, a player's machine: ["spawn", kind, pos, id] | ["take", id, kind].
func net_event(d: Array) -> void:
	match str(d[0]):
		"spawn": spawn(str(d[1]), d[2], int(d[3]))
		"take":
			for x in drops:
				if int(x.get("id", -1)) == int(d[1]):
					drops.erase(x)
					x.node.queue_free()
					break
			_taken(str(d[2]))
