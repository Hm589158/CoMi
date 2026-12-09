class_name UnityFX
extends Node3D
## Original Unity effect prefabs (weapon bullets, hit particles, shells...) rebuilt for Godot.
## Unidot imports their GameObjects and transforms but leaves the Shuriken ParticleSystems and
## TrailRenderers as empty nodes; game/data/fx.json (tools/gen_fx.py) holds their data and this
## class turns every ParticleSystem into CPUParticles3D emitters (one for the emission rate, one
## per burst) and every TrailRenderer into a UnityTrail.
##   var fx := UnityFX.create("weaponbullethitparticles/Weapon_001_BulletHitParticle")
##   world.add_child(fx); fx.global_position = p; fx.play()      # frees itself when finished

const SHADER_ADD := preload("res://game/fx/unity_particle_add.gdshader")
const SHADER_MIX := preload("res://game/fx/unity_particle_mix.gdshader")
const GRAVITY := 9.81

static var _data: Dictionary = {}
static var _templates: Dictionary = {}
static var _mats: Dictionary = {}
static var _recolored: Dictionary = {}   # "<material id>|<colour>" -> its recoloured copy
static var spawn_count: Dictionary = {}   # key -> effects started (tests)
## Perf: particle count multiplier (low 0.5, medium 0.75, high 1); templates are built per density.
static var density := 1.0
## G18: finished gun-fire and hit effects wait here for their next use instead of being freed and
## duplicated again (a duplicate costs ~0.45 ms, a recycle ~0.05 ms; every shot spawns both).
## Only effects without trails (trails detach into the world) and whose callers keep no reference.
static var _pool: Dictionary = {}   # template key -> Array[UnityFX] out of the tree
const POOL_MAX := 16

@export var auto_free := true
@export var duration := 0.0      # when the last particle is gone (-1: loops until stop())
## The root ParticleSystem's duration: WeaponPlayer.ShowGunFire destroys the clone and
## HitParticlePool deactivates it after that time even if a child loops. -1 for bullets,
## which stop when they land.
@export var owner_life := -1.0
var _t := 0.0
var _playing := false
var _stopped := false
var _fly_dir := Vector3.ZERO
var _fly_speed := 0.0
var _fly_left := 0.0
var _emitter_nodes := []
var _emitters_ready := false
var _pool_key := ""              # set on pooled instances: returned to _pool when finished

# ------------------------------------------------------------------ public API

static func has_fx(key: String) -> bool:
	_load_data()
	return _data.has(key) or _scene_path(key) != ""

## A new, not yet playing instance of the effect prefab `folder/Name`, or null if unknown.
## `sub` builds only that child of the prefab (e.g. a weapon's "GunFire"), keeping its local
## transform so the effect can be added under the live model's matching parent.
## `pooled`: the caller drops the instance once it is playing (it comes from and returns to _pool).
static func create(key: String, sub := "", pooled := false) -> UnityFX:
	var ck := template_key(key, sub)
	if not _templates.has(ck):
		_templates[ck] = _build(key, sub)
	var tpl: UnityFX = _templates[ck]
	if tpl == null: return null
	if pooled:
		var parked: Array = _pool.get(ck, [])
		while not parked.is_empty():
			var old: UnityFX = parked.pop_back()
			if is_instance_valid(old) and not old.is_inside_tree():
				old._reset_from(tpl)
				return old
	var fx := tpl.duplicate() as UnityFX
	# A duplicate must discover its own children, including when the template was
	# queried before cloning. Emitter topology is fixed after prefab construction.
	fx._emitter_nodes = []
	fx._emitters_ready = false
	if pooled:
		if not tpl.has_meta("trails"): tpl.set_meta("trails", tpl.find_children("*", "UnityTrail", true, false).size())
		if int(tpl.get_meta("trails")) == 0: fx._pool_key = ck
	return fx

## Free every parked effect (a match ends; the density changed).
static func clear_pool() -> void:
	for ck in _pool:
		for fx in _pool[ck]:
			if is_instance_valid(fx) and not fx.is_inside_tree(): fx.free()
	_pool.clear()

## Free the templates and the pool, drop the shared materials (the game is quitting).
static func release_all() -> void:
	clear_pool()
	for ck in _templates:
		if is_instance_valid(_templates[ck]): _templates[ck].free()
	_templates.clear()
	_mats.clear()
	_recolored.clear()

## G25 Zombies: the effect in colour `c` (a Power Forge weapon's bullets): every emitter and trail
## gets a copy of its material with the shader's recolor set, cached per material and colour.
## Not for pooled effects: the copy would stay on the instance when it is reused.
func recolor(c: Color) -> void:
	for g in find_children("*", "GeometryInstance3D", true, false):
		var m = g.material_override
		if not (m is ShaderMaterial) or (m.shader != SHADER_ADD and m.shader != SHADER_MIX): continue
		var key := "%d|%s" % [m.get_instance_id(), c.to_html()]
		var t = _recolored.get(key)
		if t == null:
			t = m.duplicate()
			t.set_shader_parameter("recolor", c)
			_recolored[key] = t
		g.material_override = t

## A parked instance back to the template's state: clock, flight, transform, emitter schedule.
func _reset_from(tpl: UnityFX) -> void:
	_t = 0.0; _playing = false; _stopped = false
	_fly_dir = Vector3.ZERO; _fly_speed = 0.0; _fly_left = 0.0
	duration = tpl.duration
	owner_life = tpl.owner_life
	transform = tpl.transform
	var src := tpl.find_children("*", "CPUParticles3D", true, false)
	var mine := _emitters()
	for i in mini(src.size(), mine.size()):
		mine[i].set_meta("fx_start", src[i].get_meta("fx_start", 0.0))

## A finished pooled effect leaves the tree and waits for its next use.
func _park() -> void:
	var parked: Array = _pool.get_or_add(_pool_key, [])
	if parked.size() >= POOL_MAX or not is_inside_tree():
		queue_free(); return
	for e in _emitters(): e.emitting = false
	get_parent().remove_child(self)
	parked.append(self)

## The template cache key: one template per prefab, child and particle density.
static func template_key(key: String, sub := "") -> String:
	return key + "#" + sub + "#" + str(density)

## Create, add to `world` at `xf` and play.
static func spawn(world: Node, key: String, xf: Transform3D) -> UnityFX:
	var fx := create(key)
	if fx == null: return null
	world.add_child(fx)
	fx.global_transform = xf
	fx.play()
	return fx

## WeaponBulletScript: a bullet visual flies from where it is to `to` at `speed` m/s along its +Z
## and stops (trails fade out) on arrival. For hitscan guns this is purely cosmetic.
static func bullet(world: Node, name: String, from: Vector3, to: Vector3, speed: float) -> UnityFX:
	var fx := create("weaponbullets/" + name)
	if fx == null: return null
	fx.owner_life = -1.0
	world.add_child(fx)
	fx.global_position = from
	fx.fly(to, speed)
	fx.play()
	return fx

## BulletHitParticleManager.CreateHitParticle: the weapon's hit effect at the hit point, unrotated.
static func hit(world: Node, name: String, pos: Vector3) -> UnityFX:
	if name == "": return null
	var fx := create("weaponbullethitparticles/" + name, "", true)
	if fx == null: return null
	world.add_child(fx)
	fx.global_transform = Transform3D(Basis.IDENTITY, pos)
	fx.play()
	return fx

## Build the templates now so the first shot does not stall.
static func warm(key: String, sub := "") -> void:
	var fx := create(key, sub)
	if fx: fx.free()

func fly(to: Vector3, speed: float) -> void:
	var d := to - global_position
	_fly_left = d.length()
	if _fly_left < 0.001: return
	_fly_dir = d / _fly_left
	_fly_speed = speed
	global_basis = Basis.looking_at(-_fly_dir, Vector3.UP if absf(_fly_dir.y) < 0.99 else Vector3.RIGHT)

func play() -> void:
	var k: String = get_meta("fx_key", "")
	spawn_count[k] = int(spawn_count.get(k, 0)) + 1
	_t = 0.0; _playing = true; _stopped = false
	for e in _emitters():
		e.emitting = false
		e.restart()
		e.emitting = false
		e.set_meta("fx_started", false)
	if has_meta("legacy_players"): LegacyAnim.restart(self)   # Animation.playAutomatically on activation
	# Callers add the effect to the world, then place it, then play it. A trail starts here, where the
	# effect really is: it recorded its first point when it entered the tree (the world origin before
	# the move), and physics interpolation would draw the move itself. Without this every bullet's
	# trail ran from the origin of the map to the gun for its first 0.1 s, a second line from each
	# shot (most visible on the machine guns).
	var trails := find_children("*", "UnityTrail", true, false)
	if not trails.is_empty():
		reset_physics_interpolation()
		for tr in trails: tr.restart()
	set_process(true)
	_process(0.0)

## Stop emitting (looping effects, a bullet that arrived). Live particles and trails fade out.
func stop() -> void:
	_stopped = true
	for e in _emitters():
		e.emitting = false
	for tr in find_children("*", "UnityTrail", true, false):
		tr.detach(get_parent())
	if auto_free:
		var left := 0.0
		for e in _emitters(): left = maxf(left, e.lifetime / maxf(0.01, e.speed_scale))
		_t = 0.0
		duration = left
		_playing = true

func _process(delta: float) -> void:
	if not _playing: return
	_t += delta
	if _fly_speed > 0.0 and not _stopped:
		var step := minf(_fly_speed * delta, _fly_left)
		global_position += _fly_dir * step
		_fly_left -= step
		if _fly_left <= 0.0: stop()
	if not _stopped:
		for e in _emitters():
			var start: float = e.get_meta("fx_start", 0.0)
			var stop_at: float = e.get_meta("fx_stop", -1.0)
			var every: float = e.get_meta("fx_repeat", -1.0)
			if not e.get_meta("fx_started", false) and _t >= start:
				e.set_meta("fx_started", true)
				e.restart()
				e.emitting = true
			elif every > 0.0 and e.one_shot and _t >= start + every:
				e.set_meta("fx_start", start + every)
				e.restart()
				e.emitting = true
			if stop_at >= 0.0 and _t >= stop_at and not e.one_shot:
				e.emitting = false
	if auto_free and not _stopped and owner_life > 0.0 and _fly_speed <= 0.0 and _t > owner_life:
		stop()   # looping children end with their owner; live particles fade out
		return
	if auto_free and duration >= 0.0 and _t > duration + 0.05 and (_fly_speed <= 0.0 or _stopped):
		_playing = false
		if _pool_key != "": _park.call_deferred()
		else: queue_free()

## Step the effect by `dt` seconds outside the normal clock (screenshots with Engine.time_scale = 0).
func advance(dt: float) -> void:
	_process(dt)
	for e in _emitters(): e.request_particles_process(dt)
	for tr in find_children("*", "UnityTrail", true, false): tr._process(dt)

func _emitters() -> Array:
	if not _emitters_ready:
		_emitter_nodes = find_children("*", "CPUParticles3D", true, false)
		_emitters_ready = true
	return _emitter_nodes

# ------------------------------------------------------------------ building

static func _load_data() -> void:
	if not _data.is_empty(): return
	var f := FileAccess.open("res://game/data/fx.json", FileAccess.READ)
	if f: _data = JSON.parse_string(f.get_as_text())
	if _data == null: _data = {}

static func _scene_path(key: String) -> String:
	var p := "res://Assets/Resources/%s.prefab.scn" % key
	return p if ResourceLoader.exists(p) else ""

static func _build(key: String, sub := "") -> UnityFX:
	_load_data()
	var path := _scene_path(key)
	if path == "" and not _data.has(key): return null
	var root := UnityFX.new()
	root.name = (sub if sub != "" else key).get_file()
	root.set_meta("fx_key", key + ("#" + sub if sub != "" else ""))
	var inst: Node3D = load(path).instantiate() if path != "" else Node3D.new()
	var nodes: Dictionary = _data.get(key, {})
	if sub != "":
		var part := inst.get_node_or_null(NodePath(sub)) as Node3D
		if part == null:
			part = _flattened_part(inst, nodes, sub)
		else:
			part.get_parent().remove_child(part)
		inst.free()
		if part == null:
			root.free(); return null
		inst = part
	elif inst.position != Vector3.ZERO:
		# Object.Instantiate(prefab, pos, rot) places the root where it is spawned; some prefabs were
		# saved at their scene position (Weapon_053_Bullet sits 25 m away at y 10025).
		inst.position = Vector3.ZERO
	_strip_physics(inst)
	root.add_child(inst)
	LegacyAnim.dress(inst, key, root)   # G18: the prefab's legacy Animation clips and dropped materials
	var life := 0.0
	var root_dur := -1.0
	var any_dur := 0.0
	for full in nodes:
		var p: String = full
		if sub != "":
			if full != sub and not full.begins_with(sub + "/"): continue
			p = full.substr(sub.length() + 1) if full != sub else ""
		var go: Node3D = inst if p == "" else inst.get_node_or_null(NodePath(p)) as Node3D
		if go == null and p != "": go = inst.find_child(p.get_file(), true, false) as Node3D   # skinned prefabs: bone attachments
		if go == null and p != "" and path == "" and nodes[full].has("xf"):
			# G24: a prefab with no imported scene (misc/RevivalEffect): its child systems sit where
			# gen_fx recorded them (relative to the root) instead of all being dropped.
			var x: Array = nodes[full].xf
			go = Node3D.new()
			go.name = p.replace("/", "_")
			go.transform = Transform3D(Vector3(x[0], x[1], x[2]), Vector3(x[3], x[4], x[5]), Vector3(x[6], x[7], x[8]), Vector3(x[9], x[10], x[11]))
			inst.add_child(go)
		if go == null: continue
		for c in go.get_children():
			if c.get_class() == "Node" and (c.name.begins_with("ParticleSystem") or c.name.begins_with("TrailRenderer")):
				go.remove_child(c); c.free()
		var n: Dictionary = nodes[full]
		if n.has("ps") and n.has("pr"):
			var l := _build_particles(go, n.ps, n.pr, key.begins_with("weapons/") or key.begins_with("weaponbullets/"))
			life = -1.0 if l < 0.0 or life < 0.0 else maxf(life, l)
			var dur := float(n.ps.duration) + _avg(n.ps.delay)
			any_dur = maxf(any_dur, dur)
			if p == "": root_dur = dur
		if n.has("trail") and n.trail.enabled:
			var tr := UnityTrail.new()
			tr.name = "Trail"
			tr.set_meta("trail", n.trail)
			tr.material_override = _material(n.trail.material, 3, Vector2i.ONE)
			go.add_child(tr)
	root.duration = life
	root.owner_life = (root_dur if root_dur > 0.0 else any_dur) if life < 0.0 else -1.0
	# a plain copy: duplicate() must not re-instantiate the imported scene we have edited
	inst.scene_file_path = ""
	for n in inst.find_children("*", "", true, false):
		n.scene_file_path = ""
		n.owner = root
	inst.owner = root
	return root

## Skinned prefabs (hero weapons) come in as one Skeleton3D whose GameObjects are flat
## BoneAttachment3D siblings. Rebuild the sub-tree `sub` as plain nodes at the same placement.
static func _flattened_part(inst: Node3D, nodes: Dictionary, sub: String) -> Node3D:
	var top := inst.find_child(sub.get_file(), true, false) as Node3D
	if top == null: return null
	var part := Node3D.new()
	part.name = sub.get_file()
	part.transform = _rel(top, inst)
	for full in nodes:
		if not full.begins_with(sub + "/"): continue
		var src := inst.find_child(full.get_file(), true, false) as Node3D
		if src == null: continue
		var n := Node3D.new()
		n.name = full.get_file()
		n.transform = part.transform.affine_inverse() * _rel(src, inst)
		part.add_child(n)
	return part

static func _rel(n: Node3D, top: Node3D) -> Transform3D:
	var t := Transform3D.IDENTITY
	var c: Node = n
	while c != null and c != top:
		if c is Node3D: t = (c as Node3D).transform * t
		c = c.get_parent()
	return t

static func _strip_physics(n: Node) -> void:
	for c in n.get_children(): _strip_physics(c)
	if n is CollisionShape3D or n is AudioStreamPlayer3D or n is AudioStreamPlayer:
		n.get_parent().remove_child(n); n.free(); return
	if n is RigidBody3D:
		n.freeze = true
	if n is CollisionObject3D:
		n.collision_layer = 0; n.collision_mask = 0
		if n is Area3D: n.monitoring = false; n.monitorable = false

## Unity MinMaxCurve value range (min, max) at the start of the curve.
static func _range(m: Dictionary) -> Vector2:
	var s := float(m.get("scalar", 0.0))
	var mx: Array = m.get("max", [])
	var mn: Array = m.get("min", [])
	match int(m.get("mode", 0)):
		1: return Vector2.ONE * s * (float(mx[0][1]) if mx.size() > 0 else 1.0)
		2, 3:
			var a := s * (float(mn[0][1]) if mn.size() > 0 else 0.0)
			var b := s * (float(mx[0][1]) if mx.size() > 0 else 1.0)
			return Vector2(minf(a, b), maxf(a, b))
	return Vector2(s, s)

static func _avg(m: Dictionary) -> float:
	var r := _range(m)
	return (r.x + r.y) * 0.5

## Over-lifetime curve (size): the curve (mode 1), the mean of two curves (2) or a constant.
static func _curve(m: Dictionary) -> Curve:
	var s := float(m.get("scalar", 1.0))
	var keys: Array = []
	match int(m.get("mode", 0)):
		1: keys = m.get("max", [])
		2:
			var a: Array = m.get("max", [])
			var b: Array = m.get("min", [])
			if a.size() == b.size():
				for i in a.size(): keys.append([a[i][0], (float(a[i][1]) + float(b[i][1])) * 0.5, (float(a[i][2]) + float(b[i][2])) * 0.5, (float(a[i][3]) + float(b[i][3])) * 0.5])
			else: keys = a
		_: keys = [[0.0, 1.0, 0.0, 0.0], [1.0, 1.0, 0.0, 0.0]]; s = _avg(m) if int(m.get("mode", 0)) == 3 else s
	var c := Curve.new()
	var lo := 0.0
	var hi := 1.0
	for k in keys:
		lo = minf(lo, float(k[1]) * s); hi = maxf(hi, float(k[1]) * s)
	c.min_value = lo; c.max_value = hi
	for k in keys:
		c.add_point(Vector2(clampf(float(k[0]), 0.0, 1.0), float(k[1]) * s), float(k[2]) * s, float(k[3]) * s)
	return c

static func _gradient(g) -> Gradient:
	if g == null: return null
	var times := {}
	for k in g.c: times[float(k[0])] = true
	for k in g.a: times[float(k[0])] = true
	var ts := times.keys()
	ts.sort()
	var gr := Gradient.new()
	var offs := PackedFloat32Array()
	var cols := PackedColorArray()
	for t in ts:
		var rgb := _lerp_keys(g.c, t, 3)
		var a := _lerp_keys(g.a, t, 1)
		offs.append(t)
		cols.append(Color(rgb[0], rgb[1], rgb[2], a[0]))
	gr.offsets = offs
	gr.colors = cols
	return gr

static func _lerp_keys(keys: Array, t: float, n: int) -> Array:
	if keys.is_empty(): return [1.0, 1.0, 1.0].slice(0, n)
	if t <= float(keys[0][0]): return keys[0].slice(1, n + 1)
	for i in range(1, keys.size()):
		if t <= float(keys[i][0]):
			var t0 := float(keys[i - 1][0])
			var f := 0.0 if float(keys[i][0]) - t0 <= 0.0 else (t - t0) / (float(keys[i][0]) - t0)
			var out := []
			for j in n: out.append(lerpf(float(keys[i - 1][j + 1]), float(keys[i][j + 1]), f))
			return out
	return keys[-1].slice(1, n + 1)

static func _color_of(c: Array) -> Color:
	return Color(c[0], c[1], c[2], c[3])

static func _material(m, mode: int, tiles: Vector2i, length_scale := 2.0, vel_len := 0.0) -> ShaderMaterial:
	if m == null: return null
	var key := "%s|%d|%s|%.3f|%.3f" % [m.name, mode, tiles, length_scale, vel_len]
	if _mats.has(key): return _mats[key]
	var sm := ShaderMaterial.new()
	sm.shader = SHADER_ADD if m.add else SHADER_MIX
	if m.tex != "": sm.set_shader_parameter("tex", load(m.tex))
	sm.set_shader_parameter("tint", _color_of(m.color))
	sm.set_shader_parameter("mul", float(m.mul))
	sm.set_shader_parameter("tex_st", Vector4(m.st[0], m.st[1], m.st[2], m.st[3]))
	sm.set_shader_parameter("mode", mode)
	sm.set_shader_parameter("h_frames", tiles.x)
	sm.set_shader_parameter("v_frames", tiles.y)
	sm.set_shader_parameter("length_scale", length_scale)
	sm.set_shader_parameter("velocity_length", vel_len)
	_mats[key] = sm
	return sm

## One Shuriken ParticleSystem -> CPUParticles3D emitters. Returns how long the effect lives.
## `aimed`: the effect is oriented by what carries it (a gun's GunFire, a flying bullet), so its cones
## keep their own direction (see _shape).
static func _build_particles(go: Node3D, ps: Dictionary, pr: Dictionary, aimed := false) -> float:
	var mods: Dictionary = ps.modules
	var life := _range(ps.lifetime)
	var speed := _range(ps.start_speed)
	var size := _range(ps.start_size)
	var delay := _avg(ps.delay)
	var dur := float(ps.duration)
	var rmode := int(pr.mode)
	var tiles := Vector2i.ONE
	if mods.has("uv"): tiles = Vector2i(int(mods.uv.tiles[0]), int(mods.uv.tiles[1]) if int(mods.uv.type) == 0 else 1)
	var vel_len := float(pr.velocity_scale) * (speed.x + speed.y) * 0.5
	var src_mesh: Mesh = null
	if rmode == 4 and str(pr.mesh) != "":
		var mp := "res://Assets/Mesh/%s.mesh" % str(pr.mesh).get_basename()
		if ResourceLoader.exists(mp): src_mesh = load(mp)
	var mat := _material(pr.material, 3 if src_mesh else {0: 0, 1: 1, 2: 2}.get(rmode, 0), tiles, float(pr.length_scale), vel_len)
	if mat == null: return 0.0
	var emit := []   # [amount, start, stop, one_shot, repeat]
	var rate := _avg(ps.rate)
	if rate > 0.0:
		emit.append([maxi(1, ceili(rate * life.y)), delay, -1.0 if ps.looping else delay + dur, false, -1.0])
	for b in ps.bursts:
		emit.append([maxi(1, maxi(int(b[1]), int(b[2]))), delay + float(b[0]), -1.0, true, dur if ps.looping else -1.0])
	var end := 0.0
	var idx := 0
	for e in emit:
		var cp := CPUParticles3D.new()
		cp.name = "Shuriken%d" % idx
		idx += 1
		cp.emitting = false
		cp.amount = e[0] if density >= 1.0 or e[0] <= 2 else maxi(2, roundi(e[0] * density))
		cp.one_shot = e[3]
		cp.explosiveness = 1.0 if e[3] else 0.0
		cp.local_coords = ps.local
		cp.lifetime = maxf(0.01, life.y)
		cp.lifetime_randomness = clampf(1.0 - life.x / maxf(0.0001, life.y), 0.0, 1.0)
		cp.speed_scale = float(ps.speed_mul)
		cp.fixed_fps = 0
		cp.draw_order = CPUParticles3D.DRAW_ORDER_INDEX
		if src_mesh:   # Mesh render mode: the particle draws its own geometry
			cp.mesh = src_mesh
		else:
			var q := QuadMesh.new()
			q.size = Vector2.ONE
			if rmode == 2: q.orientation = PlaneMesh.FACE_Z
			cp.mesh = q
		cp.material_override = mat
		cp.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		cp.extra_cull_margin = 8.0
		if rmode == 1: cp.particle_flag_align_y = true
		cp.scale_amount_min = size.x
		cp.scale_amount_max = size.y
		var rot := _range(ps.start_rot)
		cp.angle_min = rad_to_deg(rot.x)
		cp.angle_max = rad_to_deg(rot.y)
		cp.initial_velocity_min = speed.x
		cp.initial_velocity_max = speed.y
		_shape(cp, ps.shape, aimed)
		cp.gravity = Vector3(0, -GRAVITY * float(ps.gravity), 0)
		# start colour
		var sc: Dictionary = ps.start_color
		match int(sc.mode):
			0: cp.color = _color_of(sc.maxc)
			2:
				var g := Gradient.new()
				g.set_color(0, _color_of(sc.minc)); g.set_color(1, _color_of(sc.maxc))
				cp.color_initial_ramp = g
			_: cp.color_initial_ramp = _gradient(sc.max)
		if mods.has("color"):
			var cm: Dictionary = mods.color
			cp.color_ramp = _gradient(cm.max) if int(cm.mode) != 0 else null
			if int(cm.mode) == 0: cp.color = cp.color * _color_of(cm.maxc)
		if mods.has("size"): cp.scale_amount_curve = _curve(mods.size)
		if mods.has("rotation"):
			var av := _range(mods.rotation)
			cp.angular_velocity_min = rad_to_deg(av.x)
			cp.angular_velocity_max = rad_to_deg(av.y)
		if mods.has("velocity"):
			var v := Vector3(_avg(mods.velocity.x), _avg(mods.velocity.y), _avg(mods.velocity.z))
			if v.length() > 0.001:
				var base := cp.direction.normalized() * (speed.x + speed.y) * 0.5 + v
				cp.direction = base.normalized()
				cp.initial_velocity_min = base.length() * (speed.x / maxf(0.001, speed.y) if speed.y > 0.0 else 1.0)
				cp.initial_velocity_max = base.length()
		if mods.has("force"):
			cp.gravity += Vector3(_avg(mods.force.x), _avg(mods.force.y), _avg(mods.force.z))
		if mods.has("limit"):
			var lim := _avg(mods.limit.magnitude)
			var excess := maxf(0.0, (speed.x + speed.y) * 0.5 - lim)
			cp.damping_min = excess * float(mods.limit.dampen) * 10.0
			cp.damping_max = cp.damping_min
		if mods.has("uv"):
			var uv: Dictionary = mods.uv
			var fr := _range(uv.frame)
			if int(uv.frame.mode) == 1 or int(uv.frame.mode) == 2:
				cp.anim_speed_min = float(uv.cycles)
				cp.anim_speed_max = float(uv.cycles)
			else:
				cp.anim_offset_min = fr.x
				cp.anim_offset_max = fr.y
			var st := _range(uv.start)
			if st.y > 0.0:
				cp.anim_offset_min = st.x / float(tiles.x * tiles.y)
				cp.anim_offset_max = st.y / float(tiles.x * tiles.y)
		cp.set_meta("fx_start", e[1])
		cp.set_meta("fx_stop", e[2])
		cp.set_meta("fx_repeat", e[4])
		go.add_child(cp)
		var last: float = (e[1] if e[3] else (e[2] if e[2] >= 0.0 else -1.0))
		if last < 0.0 or e[4] > 0.0: end = -1.0
		elif end >= 0.0: end = maxf(end, (last + life.y) / maxf(0.01, float(ps.speed_mul)))
	return end

## ShapeModule -> emission shape; Unity emits along the GameObject's +Z.
## `aimed`: a cone on an oriented effect (gun muzzle flash, bullet) ignores randomDirection. The
## original's gun flames depend on it: a stretched flame with speed 0.01 is laid along the barrel
## by its cone's +Z (weapon_01_04, weapon_08_01_03...), and the muzzle sparks have tuned cone
## angles (22.33, 25.88 degrees). With a random direction each shot drew the flame back along the
## gun or down at the floor, as if the gun fired two ways. Hit particles, spawned with no
## orientation, keep the random direction.
static func _shape(cp: CPUParticles3D, s: Dictionary, aimed := false) -> void:
	cp.direction = Vector3(0, 0, 1)
	cp.spread = 0.0
	if not s.enabled:
		cp.emission_shape = CPUParticles3D.EMISSION_SHAPE_POINT
		return
	var r := float(s.radius)
	match int(s.type):
		0, 1:
			cp.emission_shape = CPUParticles3D.EMISSION_SHAPE_SPHERE if int(s.type) == 0 else CPUParticles3D.EMISSION_SHAPE_SPHERE_SURFACE
			cp.emission_sphere_radius = r
			cp.spread = 180.0
		2, 3:
			cp.emission_shape = CPUParticles3D.EMISSION_SHAPE_SPHERE if int(s.type) == 2 else CPUParticles3D.EMISSION_SHAPE_SPHERE_SURFACE
			cp.emission_sphere_radius = r
			cp.spread = 90.0
		5, 15, 16:
			cp.emission_shape = CPUParticles3D.EMISSION_SHAPE_BOX
			cp.emission_box_extents = Vector3(s.box[0], s.box[1], s.box[2]) * 0.5
		_:   # cones (4, 7, 8, 9) and anything else
			if r > 0.05:
				cp.emission_shape = CPUParticles3D.EMISSION_SHAPE_RING
				cp.emission_ring_axis = Vector3(0, 0, 1)
				cp.emission_ring_radius = r
				cp.emission_ring_inner_radius = r if int(s.type) == 7 or int(s.type) == 9 else 0.0
				cp.emission_ring_height = 0.0
			else:
				cp.emission_shape = CPUParticles3D.EMISSION_SHAPE_POINT
			cp.spread = clampf(float(s.angle), 0.0, 180.0)
	if s.random_dir and not (aimed and int(s.type) in [4, 7, 8, 9]): cp.spread = 180.0
