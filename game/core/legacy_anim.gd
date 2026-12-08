class_name LegacyAnim
extends RefCounted
## G18: the legacy Unity Animation components (Animation.Play / CrossFade by clip name). Unidot
## imports each one as an empty AnimationPlayer named "Animation" and every clip as a 1 s Animation
## (the real length is its last key) whose tracks follow the Unity transform path; the material
## curves (texture scrolling) are dropped, and so are the renderer materials past the mesh's
## sub-mesh count. game/data/legacy_anims.json (tools/gen_legacy_anims.py) lists them; this class
## rebuilds the players of the prefabs in DRESS, registered under the clips' own m_Name:
##   LegacyAnim.dress(inst, "props/Prop_HalloweenPet")   # on the imported prefab instance
##   LegacyAnim.restart(node)                             # playAutomatically on (re)activation
##   LegacyAnim.play(node, "Attack")                      # animation.CrossFade("Attack")
## Prefabs whose clips the code already drives (KOH tower, bomb, portal, aircraft...) stay out.

## Unity Animation.CrossFade default fade length.
const FADE := 0.3
## Prefabs dressed on build (UnityFX._build, hero_skills._prefab).
const DRESS := ["props/Prop_Ninja_Wing", "props/Prop_MechanicalEye", "props/Prop_HalloweenPet",
	"props/Prop_Christmas2014Pet", "propseffect/Prop_Death_Head", "propseffect/Prop_Frankenstein_Head",
	"propseffect/Prop_BlackAngel", "misc/Energy_shield", "misc/Energy_shield_Disappear",
	"weapons/Weapon_060", "skilleffect/FeiXingQi", "misc/Pickup_KOHBag_1", "misc/Pickup_KOHBag_2"]
## Clips a script sets to WrapMode.Loop (MechanicalEyeIdleState, Christmas2014PetScript, the heads'
## Animation["Idle"] in DeathSickleScript / FrankensteinLiquidScript).
const LOOPED := {"props/Prop_MechanicalEye": ["Idle", "Move"], "props/Prop_HalloweenPet": ["Idle", "Move"],
	"props/Prop_Christmas2014Pet": ["Idle", "Move"], "propseffect/Prop_Death_Head": ["Idle"],
	"propseffect/Prop_Frankenstein_Head": ["Idle"]}
const CLIP_DIR := "res://Assets/AnimationClip/%s.anim"

static var _data: Dictionary = {}
static var _clips: Dictionary = {}   # file -> Animation with its real length

static func data() -> Dictionary:
	if _data.is_empty():
		var d = JSON.parse_string(FileAccess.get_file_as_string("res://game/data/legacy_anims.json"))
		_data = d if d is Dictionary else {"prefabs": {}, "uv_clips": {}, "uv_maps": {}, "materials": {}}
	return _data

## The imported clip `file` with its real length (the last key; Unidot leaves m_StopTime's 1 s).
## Shared: duplicate it before changing tracks.
static func clip(file: String) -> Animation:
	if _clips.has(file): return _clips[file]
	var src := load(CLIP_DIR % file) as Animation if ResourceLoader.exists(CLIP_DIR % file) else null
	var a: Animation = null
	if src:
		a = src.duplicate(true)
		var last := 0.0
		for i in a.get_track_count():
			var n := a.track_get_key_count(i)
			if n > 0: last = maxf(last, a.track_get_key_time(i, n - 1))
		var uv: Dictionary = data().uv_clips.get(file, {})
		last = maxf(last, float(uv.get("length", 0.0)))
		if last > 0.0: a.length = last
	_clips[file] = a
	return a

static func loop_mode(wrap: int) -> int:
	match wrap:
		2: return Animation.LOOP_LINEAR
		8: return Animation.LOOP_PINGPONG
	return Animation.LOOP_NONE   # 0 default/once, 1 once, 4 clamp forever

# ------------------------------------------------------------------ dressing

## Build the Animation players of prefab `key` on its imported instance `inst` (or on the sub-tree
## of it that UnityFX built, which keeps the GameObject names), and add the renderer materials
## Unidot dropped. `top` (default `inst`) keeps the list of players for restart() / play().
static func dress(inst: Node, key: String, top: Node = null) -> void:
	var root := top if top else inst
	_extra_materials(inst, key)
	if not key in DRESS: return
	var players := []
	for e in data().prefabs.get(key, []):
		var go := _go(inst, e.node)
		if go == null: continue
		var ap := go.get_node_or_null("Animation") as AnimationPlayer
		if ap == null:
			ap = AnimationPlayer.new(); ap.name = "Animation"
			go.add_child(ap)
			ap.owner = inst.owner if inst.owner else inst
		ap.root_node = NodePath("..")
		ap.playback_default_blend_time = FADE
		for l in ap.get_animation_library_list(): ap.remove_animation_library(l)
		var lib := AnimationLibrary.new()
		var looped: Array = LOOPED.get(key, [])
		for c in e.clips:
			var a := _retarget(c[0], go, inst)
			if a == null: continue
			a.loop_mode = Animation.LOOP_LINEAR if c[1] in looped else loop_mode(int(c[2]))
			if not lib.has_animation(c[1]): lib.add_animation(c[1], a)
		if lib.get_animation_list().is_empty(): continue
		ap.add_animation_library("", lib)
		ap.set_meta("legacy_default", e.default if e.auto and lib.has_animation(e.default) else "")
		players.append(root.get_path_to(ap))
	if players.is_empty(): return
	root.set_meta("legacy_players", players)
	if _has_uv(key): root.set_meta("legacy_own_mats", true)

## Animation.playAutomatically: every dressed player under `n` starts its default clip again.
static func restart(n: Node) -> void:
	if n.has_meta("legacy_own_mats"):
		own_materials(n)
	for p in _players_of(n):
		var c: String = p.get_meta("legacy_default", "")
		if c == "": continue
		p.stop()
		p.play(c, 0.0)

## animation.CrossFade(clip) on the dressed player under `n` that has it. False if none has.
static func play(n: Node, clip_name: String, fade := FADE) -> bool:
	for p in _players_of(n):
		if p.has_animation(clip_name):
			p.play(clip_name, fade)
			return true
	return false

## The loop the pets return to (MechanicalEyeIdleState: "Idle" in the shop, else "Move";
## Christmas2014PetScript.Update: Move once the owner is set): plays it now and after every
## one-shot clip (Attack, Skill).
static func rest(n: Node, clip_name: String) -> void:
	for p in _players_of(n):
		if not p.has_animation(clip_name): continue
		for a in p.get_animation_list():
			if a != clip_name and p.get_animation(a).loop_mode == Animation.LOOP_NONE:
				p.animation_set_next(a, clip_name)
		p.set_meta("legacy_default", clip_name)
		p.play(clip_name)

## AnimationState.speed of every dressed player under `n` (Ninja flag: 2 while running).
static func set_speed(n: Node, speed: float) -> void:
	for p in _players_of(n): p.speed_scale = speed

static func _players_of(n: Node) -> Array:
	var out := []
	if not n.has_meta("legacy_players"): return out
	for path in n.get_meta("legacy_players"):
		var p := n.get_node_or_null(path) as AnimationPlayer
		if p: out.append(p)
	return out

## Unity Renderer.material on an animated material: the instance scrolls its own copy.
static func own_materials(n: Node) -> void:
	n.remove_meta("legacy_own_mats")
	for p in _players_of(n):
		var go: Node = p.get_node(p.root_node)
		var done := {}
		for a in p.get_animation_list():
			var an: Animation = p.get_animation(a)
			for i in an.get_track_count():
				var path := String(an.track_get_path(i))
				if not path.ends_with(":shader_parameter/main_st"): continue
				var node_path := path.get_slice(":", 0)
				var prop := path.get_slice(":", 1)
				if done.has(node_path + prop): continue
				done[node_path + prop] = true
				var mi := go.get_node_or_null(node_path) as GeometryInstance3D
				if mi == null: continue
				var m = mi.get(prop)
				if m is Material: _own(mi, prop, m.duplicate())

## Drops the renderer's own material copies just before the renderer is freed: a MeshInstance3D
## that releases the last reference to its surface material in its destructor leaves the rendering
## server reading the freed material ("Parameter material is null" at
## material_get_instance_shader_parameters on unload).
class MatRelease extends Node:
	var props: Array = []
	func _notification(what: int) -> void:
		if what == NOTIFICATION_PREDELETE and get_parent():
			for p in props: get_parent().set(p, null)

static func _own(mi: GeometryInstance3D, prop: String, m: Material) -> void:
	mi.set(prop, m)
	var r = mi.get_node_or_null("LegacyMatRelease")
	if r == null:
		r = MatRelease.new()
		r.name = "LegacyMatRelease"
		mi.add_child(r)
	if not prop in r.props: r.props.append(prop)

# ------------------------------------------------------------------ building

static func _go(inst: Node, go_name: String) -> Node:
	if inst.name == go_name: return inst
	return inst.find_child(go_name, true, false)

static func _has_uv(key: String) -> bool:
	for e in data().prefabs.get(key, []):
		for c in e.clips:
			if data().uv_clips.has(c[0]): return true
	return false

## The clip `file` for the GameObject `go`: transform tracks onto its nodes or skeleton bones (by
## leaf name), material curves as main_st tracks; tracks with no target are dropped.
static func _retarget(file: String, go: Node, inst: Node) -> Animation:
	var src := clip(file)
	if src == null: return null
	var a := src.duplicate(true) as Animation
	var bones := {}
	for sk in inst.find_children("*", "Skeleton3D", true, false):
		for b in sk.get_bone_count():
			var bn: String = sk.get_bone_name(b)
			if not bones.has(bn): bones[bn] = "%s:%s" % [go.get_path_to(sk), bn]
	if inst is Skeleton3D:
		for b in inst.get_bone_count(): bones[inst.get_bone_name(b)] = "%s:%s" % [go.get_path_to(inst), inst.get_bone_name(b)]
	for i in range(a.get_track_count() - 1, -1, -1):
		var path := String(a.track_get_path(i)).get_slice(":", 0)
		var leaf := path.get_file()
		if path == "":
			a.track_set_path(i, NodePath("."))
		elif bones.has(leaf):
			a.track_set_path(i, NodePath(bones[leaf]))
		else:
			var n := go.find_child(leaf, true, false)
			if n is Node3D: a.track_set_path(i, go.get_path_to(n))
			else: a.remove_track(i)
	_uv_tracks(a, data().uv_clips.get(file, {}), go)
	if a.get_track_count() == 0: return null
	return a

## Material offset curves -> one main_st value track per (renderer, material). Godot's V runs the
## other way (apply_materials.unity_st): main_st.w = 1 - tiling.y - offset.y.
static func _uv_tracks(a: Animation, uv: Dictionary, go: Node) -> void:
	if uv.is_empty(): return
	var groups := {}
	for c in uv.curves:
		var k := "%s|%d" % [c[0], int(c[1])]
		if not groups.has(k): groups[k] = {"path": c[0], "mat": int(c[1]), "x": [], "y": []}
		groups[k][c[2]] = c[3]
	for k in groups:
		var g: Dictionary = groups[k]
		var owner_go := go if g.path == "" else go.get_node_or_null(NodePath(g.path))
		if owner_go == null: continue
		var mi := _mesh_of(owner_go)
		if mi == null: continue   # particle renderers (wing_a, wine_03_a): not converted
		var prop := _mat_prop(mi, g.mat)
		var m = mi.get(prop)
		if not m is ShaderMaterial: continue
		var st = m.get_shader_parameter("main_st")
		var base: Vector4 = st if st is Vector4 else Vector4(1, 1, 0, 0)
		var times := {}
		for ax in ["x", "y"]:
			for key in g[ax]: times[float(key[0])] = true
		var t := a.add_track(Animation.TYPE_VALUE)
		a.track_set_path(t, NodePath("%s:%s:shader_parameter/main_st" % [go.get_path_to(mi), prop]))
		a.value_track_set_update_mode(t, Animation.UPDATE_CONTINUOUS)
		var ts := times.keys()
		ts.sort()
		for time in ts:
			var v := base
			if not g.x.is_empty(): v.z = _eval(g.x, time)
			if not g.y.is_empty(): v.w = 1.0 - base.y - _eval(g.y, time)
			a.track_insert_key(t, time, v)

## The MeshInstance3D Unidot made for the GameObject's MeshRenderer.
static func _mesh_of(go: Node) -> GeometryInstance3D:
	if go is MeshInstance3D: return go
	var mr := go.get_node_or_null("MeshRenderer") as GeometryInstance3D
	if mr: return mr
	for c in go.get_children():
		if c is MeshInstance3D: return c
	return null

## Material index `i` of the Unity renderer: a surface, or the overlay for one past the sub-meshes.
static func _mat_prop(mi: GeometryInstance3D, i: int) -> String:
	var surfaces: int = mi.mesh.get_surface_count() if mi is MeshInstance3D and mi.mesh else 1
	if i >= surfaces: return "material_overlay"
	if mi.get_surface_override_material(i) == null:
		mi.set_surface_override_material(i, mi.get_active_material(i))
	return "surface_material_override/%d" % i

static func _eval(keys: Array, t: float) -> float:
	if t <= float(keys[0][0]): return float(keys[0][1])
	for k in range(1, keys.size()):
		var t1 := float(keys[k][0])
		if t <= t1:
			var t0 := float(keys[k - 1][0])
			var f := (t - t0) / maxf(0.0001, t1 - t0)
			return lerpf(float(keys[k - 1][1]), float(keys[k][1]), f)
	return float(keys[-1][1])

## Unity draws a renderer's materials past its mesh's sub-meshes over the last sub-mesh again
## (Energy_shield_02 on the bomb shield, weapon_060_02 on the BEAM BAY beam); Godot's overlay
## material does the same. A repeat of a material already drawn adds nothing for opaque ones.
static func _extra_materials(inst: Node, key: String) -> void:
	for row in data().materials.get(key, []):
		var go := _go(inst, row[0])
		if go == null: continue
		var mi := _mesh_of(go)
		if mi == null or mi.material_overlay != null: continue
		var surfaces: int = mi.mesh.get_surface_count() if mi is MeshInstance3D and mi.mesh else 1
		var names: Array = row[1]
		if names.size() <= surfaces: continue
		var extra: String = names[surfaces]
		if extra == "" or extra in names.slice(0, surfaces): continue
		var path := "res://Assets/Material/%s.material" % extra
		if ResourceLoader.exists(path): mi.material_overlay = load(path)

# ------------------------------------------------------------------ maps (iUVAnim)

## iUVAnim.Update on the map's objects: offset += m_nInvert * dt * 0.05 on the first material, as a
## looping track over one texture repeat (seamless), one player per speed. Objects scrolling the same
## material at the same speed share one copy and one track (iUVAnim takes Renderer.materials, a copy
## per renderer; identical here). Returns the players.
static func map_uv(map_root: Node, map_name: String) -> Array:
	var anims := {}    # speed -> Animation
	var copies := {}
	for row in data().uv_maps.get(map_name, []):
		var speed := float(row[3])
		if is_zero_approx(speed): continue
		var go := map_root.find_child(row[0], true, false)
		if go == null: continue
		var mi := _mesh_of(go)
		if mi == null: continue
		var prop := _mat_prop(mi, int(row[1]))
		var m = mi.get(prop)
		if not m is ShaderMaterial: continue
		var ck := "%d|%s|%f" % [m.get_instance_id(), row[2], speed]
		var shared := copies.has(ck)
		if not shared: copies[ck] = m.duplicate()
		_own(mi, prop, copies[ck])
		if shared: continue   # the copy already has its track
		var st = m.get_shader_parameter("main_st")
		var base: Vector4 = st if st is Vector4 else Vector4(1, 1, 0, 0)
		var sk := absf(speed)
		if not anims.has(sk):
			anims[sk] = Animation.new()
			anims[sk].length = 1.0 / sk
			anims[sk].loop_mode = Animation.LOOP_LINEAR
		var a: Animation = anims[sk]
		var path := NodePath("%s:%s:shader_parameter/main_st" % [map_root.get_path_to(mi), prop])
		var t := a.add_track(Animation.TYPE_VALUE)
		a.track_set_path(t, path)
		var end := base
		if row[2] == "x": end.z += signf(speed)
		else: end.w -= signf(speed)   # Godot V is flipped
		a.track_insert_key(t, 0.0, base)
		a.track_insert_key(t, a.length, end)
	var out := []
	for sk in anims:
		var p := AnimationPlayer.new()
		p.name = "MapUVAnim%d" % out.size()
		map_root.add_child(p)
		p.root_node = p.get_path_to(map_root)
		var lib := AnimationLibrary.new()
		lib.add_animation("uv", anims[sk])
		p.add_animation_library("", lib)
		p.play("uv")
		out.append(p)
	return out
