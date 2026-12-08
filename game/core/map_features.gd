class_name MapFeatures
extends Node
## G15 map fixes from the Unity scene data (game/data/map_fixes.json):
## - "decor": colliders on Unity's Default layer. The original physics matrix lets neither the player
##   (layer 11) nor bullets (LayerMasks_BulletHit) touch Default, so grass tufts, the Map013 door
##   volumes, the Map014 portal boxes and the KOH sphere never blocked anything. They keep their
##   shape (doors/portals use it as a bounds check) but lose their collision layer.
## - "hide": meshes whose GameObject is inactive in Unity (Map013 Collider_01..22, the untextured
##   helper blocks that showed as white walls).
## At run time it also drives PathDoor (Map013 sliding doors) and ScenePortalScript (Map014).

const DOOR_SLIDE := 10.45          # PathDoor: open x = close x ± 10.45 (10.5 vs 0.05)
const DOOR_LERP := 0.2             # Vector3.Lerp(..., 0.2f) per frame (60 fps)
const PORTAL_EXIT := 2.0           # ScenePortalScript.ExitRadius
const PORTAL_DELAY := 0.3          # Player.OnPortal: 0.3 s before the jump

static var _db = null

static func fixes(map_id: String) -> Dictionary:
	if _db == null:
		_db = JSON.parse_string(FileAccess.get_file_as_string("res://game/data/map_fixes.json"))
		if not (_db is Dictionary): _db = {}
	return _db.get(map_id, {})

static func _bodies(n: Node) -> Array:
	var out: Array = [n] if n is CollisionObject3D else []
	out.append_array(n.find_children("*", "CollisionObject3D", true, false))
	return out

## Static part, shared by the match and tools/bake_nav.gd.
static func apply_static(root: Node, map_id: String) -> void:
	var f := fixes(map_id)
	for p in f.get("decor", []):
		var n := root.get_node_or_null(NodePath(p))
		if n == null: continue
		for b in _bodies(n):
			b.collision_layer = 0
			b.collision_mask = 0
	for p in f.get("hide", []):
		var n := root.get_node_or_null(NodePath(p))
		if n is Node3D: n.visible = false

## World-space box of a node's first box/any collision shape (Collider.bounds).
static func bounds_of(n: Node) -> AABB:
	for s in n.find_children("*", "CollisionShape3D", true, false):
		if s.shape is BoxShape3D:
			var sz: Vector3 = s.shape.size
			return s.global_transform * AABB(-sz * 0.5, sz)
	if n is Node3D: return AABB((n as Node3D).global_position - Vector3.ONE, Vector3.ONE * 2.0)
	return AABB()

static func _mesh_center_x(n: Node3D) -> float:
	var box := AABB()
	var first := true
	for m in n.find_children("*", "MeshInstance3D", true, false) + ([n] if n is MeshInstance3D else []):
		var b: AABB = m.global_transform * m.get_aabb()
		box = b if first else box.merge(b)
		first = false
	return box.get_center().x if not first else n.global_position.x

var doors := []     # {check: AABB, parts: [{node, closed, open}], open: bool}
var portals := []   # {box: AABB, out: Node3D}
var _just_out := {} # actor -> Out portal it arrived at (no re-entry until 2 m away)
var _busy := {}     # actor -> true while the 0.3 s jump runs

func setup(root: Node, map_id: String) -> void:
	name = "MapFeatures"
	# PathDoor: GameData_Map013/DoorN/Cube is m_colliderCheck; the two nearest meng_* slide apart
	var megs: Array = root.find_children("meng_0*", "Node3D", true, false)
	for d in root.find_children("Door*", "Node3D", true, false):
		var cube := d.get_node_or_null("Cube")
		if cube == null: continue
		var box := bounds_of(cube)
		var c := box.get_center()
		megs.sort_custom(func(a, b): return absf(a.global_position.z - c.z) < absf(b.global_position.z - c.z))
		var pair: Array = megs.slice(0, 2)
		if pair.size() < 2 or absf(pair[1].global_position.z - c.z) > 6.0: continue
		megs = megs.slice(2)
		pair.sort_custom(func(a, b): return _mesh_center_x(a) < _mesh_center_x(b))
		var parts := []
		for i in 2:
			var n: Node3D = pair[i]
			var dir := -1.0 if i == 0 else 1.0
			parts.append({"node": n, "closed": n.global_position, "open": n.global_position + Vector3(dir * DOOR_SLIDE, 0, 0)})
		doors.append({"check": box, "parts": parts, "open": false})
	# ScenePortalScript: Portals/Start/Portal_Scene_In_N -> Portals/End/Portal_Scene_Out_(N+1)
	for p in root.find_children("Portal_Scene_In_*", "Node3D", true, false):
		var id := int(String(p.name).get_slice("_", 3))
		var out := root.find_child("Portal_Scene_Out_%d" % (id + 1), true, false) as Node3D
		if out: portals.append({"box": bounds_of(p), "out": out})

func _physics_process(delta: float) -> void:
	var actors: Array = get_tree().get_nodes_in_group("actors").filter(func(a): return a.alive)
	var k := 1.0 - pow(1.0 - DOOR_LERP, delta * 60.0)
	for d in doors:
		var inside := actors.any(func(a): return d.check.has_point(a.global_position))
		d.open = inside      # PathDoor: opens while someone is in the volume, closes when it empties
		for p in d.parts:
			var n: Node3D = p.node
			n.global_position = n.global_position.lerp(p.open if d.open else p.closed, k)
	for a in actors:
		if _busy.has(a): continue
		if _just_out.has(a):
			if a.global_position.distance_to(_just_out[a].global_position) > PORTAL_EXIT: _just_out.erase(a)
			continue
		for p in portals:
			if p.box.has_point(a.global_position):
				_jump(a, p.out)
				break

func _jump(a, out: Node3D) -> void:
	_busy[a] = true
	Sfx.play3d(self, "sfx_portal_out", a.global_position, -2.0)
	await get_tree().create_timer(PORTAL_DELAY, false).timeout
	_busy.erase(a)
	if not is_instance_valid(a) or not a.alive: return
	a.global_position = out.global_position + Vector3.UP * 0.5
	a.velocity = Vector3.ZERO
	_just_out[a] = out

func door_open(i: int) -> bool:
	return doors[i].open if i < doors.size() else false
