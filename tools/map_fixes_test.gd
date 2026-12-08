extends SceneTree
## G15 map fixes in real matches: grass / door volumes / portal boxes / KOH sphere no longer block
## the player or bullets, Map013 helper walls hidden, PathDoor doors open and close, Map014 portals
## teleport, every spawn lands on a floor with room for the capsule.
## godot --headless --path . --script tools/map_fixes_test.gd
var fails := 0
var game
var prof
var m
var p

func expect(c: bool, w: String) -> void:
	print(("  ok   " if c else "  FAIL ") + w)
	if not c: fails += 1

func start(map: String) -> void:
	prof.reset()
	game.settings.map = map; game.settings.mode = "Team Deathmatch"; game.settings.bots_per_team = 2; game.settings.kill_limit = 999
	game.settings.loadout = prof.battle_loadout(); game.settings.weapon = prof.battle_loadout()[0]; game.settings.secondary = ""
	game.settings.avatar = prof.battle_avatar()
	change_scene_to_file("res://game/match.tscn")
	await scene_changed
	for i in 10: await physics_frame
	m = current_scene
	p = m.player
	for x in get_nodes_in_group("actors"):
		var c = x.get_node_or_null("Controller")
		if c: c.set_physics_process(false)
		x.invuln = 999.0
		x.move_input = Vector3.ZERO
	for x in get_nodes_in_group("actors"):   # bots out of the way
		if x != p: x.global_position = Vector3(0, -5000, 0); x.set_physics_process(false)

func floor_at(pos: Vector3) -> Vector3:
	var q := PhysicsRayQueryParameters3D.create(pos + Vector3.UP * 3.0, pos + Vector3.DOWN * 10.0, 1)
	var h: Dictionary = m.get_world_3d().direct_space_state.intersect_ray(q)
	return h.position if not h.is_empty() else pos

## Walk the player 4 m straight through `pos`; returns how far past it they got (along the line).
func walk_through(pos: Vector3, dir: Vector3) -> float:
	var start_pos := floor_at(pos - dir * 2.5) + Vector3.UP * 0.1
	p.global_position = start_pos
	p.velocity = Vector3.ZERO
	for i in 4: await physics_frame
	p.move_input = dir
	for i in 90: await physics_frame
	p.move_input = Vector3.ZERO
	return (p.global_position - pos).dot(dir)

func _init():
	await process_frame
	game = root.get_node("Game"); prof = root.get_node("Profile")
	var user_state = load("res://tools/test_state.gd").new(self)   # AGENTS: leave the caller's save as found
	var fx = load("res://game/core/map_features.gd")
	# --- Map010: grass ---
	await start("Map010_Net")
	var decor: Array = fx.fixes("Map010_Net").decor
	expect(decor.size() == 56, "Map010 lists the 56 Default-layer grass tufts")
	var solid := 0
	for path in decor:
		var n = m.map_root.get_node_or_null(NodePath(path))
		for b in n.find_children("*", "CollisionObject3D", true, false) + ([n] if n is CollisionObject3D else []):
			if b.collision_layer != 0: solid += 1
	expect(solid == 0, "no grass tuft keeps a collision layer (%d solid)" % solid)
	var passed := 0; var tried := 0
	for path in decor.slice(0, 8):
		var n: Node3D = m.map_root.get_node(NodePath(path))
		var c: Vector3 = fx.bounds_of(n).get_center() if n.find_children("*", "CollisionShape3D", true, false).size() > 0 else n.global_position
		c = floor_at(c)
		tried += 1
		if await walk_through(c, Vector3(1, 0, 0)) > 0.8: passed += 1
	expect(passed >= tried - 1, "player walks through grass tufts (%d/%d)" % [passed, tried])
	var wall_grass = m.map_root.find_child("gress59", true, false)
	if wall_grass:
		var bodies: Array = wall_grass.find_children("*", "CollisionObject3D", true, false)
		expect(bodies.any(func(b): return b.collision_layer != 0), "Wall-layer tuft gress59 still blocks (as in Unity)")
	var g0: Node3D = m.map_root.get_node(NodePath(decor[0]))
	var gc: Vector3 = floor_at(g0.global_position) + Vector3.UP * 0.4
	var no_ex: Array[RID] = []
	var h = load("res://game/core/weapon.gd").cast(m, gc + Vector3(-3, 0, 0), gc + Vector3(3, 0, 0), no_ex, -1)
	expect(h.is_empty() or (h.position - gc).length() > 0.6, "bullets pass through a tuft")
	# --- KOH010 sphere ---
	await start("Map010_Net_ModeKOH")
	var sph = m.map_root.get_node_or_null("Sphere")
	expect(sph != null and sph.find_children("*", "CollisionObject3D", true, false).all(func(b): return b.collision_layer == 0) \
		and (not (sph is CollisionObject3D) or sph.collision_layer == 0), "KOH010 invisible 9 m sphere on the hill is not solid")
	# --- Map013: hidden helper walls + PathDoor ---
	await start("Map013_Net")
	var hidden: Array = fx.fixes("Map013_Net").hide
	expect(hidden.size() == 22 and hidden.all(func(x): return not m.map_root.get_node(NodePath(x)).is_visible_in_tree()),
		"Map013 Collider_01..22 (inactive in Unity, untextured) are hidden")
	var feats = m.get_node("MapFeatures")
	expect(feats.doors.size() == 2, "Map013 has two PathDoors (%d)" % feats.doors.size())
	if feats.doors.size() == 2:
		var d: Dictionary = feats.doors[0]
		var part: Dictionary = d.parts[0]
		expect(part.node.global_position.distance_to(part.closed) < 0.05, "door starts closed")
		var cc: Vector3 = d.check.get_center()
		p.global_position = floor_at(Vector3(cc.x, cc.y, cc.z + (6.0 if cc.z < 0 else -6.0))) + Vector3.UP * 0.1
		for i in 60: await physics_frame
		expect(d.open and part.node.global_position.distance_to(part.open) < 0.3, "walking into the door volume slides it open")
		var through := await walk_through(Vector3(0, floor_at(cc).y, d.parts[0].closed.z), Vector3(0, 0, -signf(cc.z) if cc.z != 0 else 1.0))
		expect(through > 0.8, "player passes through the open middle door (%.1f m past)" % through)
		p.global_position = Vector3(0, -5000, 0)
		for i in 90: await physics_frame
		expect(not d.open and part.node.global_position.distance_to(part.closed) < 0.1, "door closes again when the volume is empty")
	# --- Map014: portals ---
	await start("Map014_Net")
	feats = m.get_node("MapFeatures")
	expect(feats.portals.size() == 4, "Map014 has 4 scene portals (%d)" % feats.portals.size())
	if feats.portals.size() > 0:
		var pt: Dictionary = feats.portals[0]
		p.global_position = pt.box.get_center()
		for i in 40: await physics_frame
		expect(p.global_position.distance_to(pt.out.global_position) < 2.0, "portal In -> Out teleport")
	# --- spawns on every map ---
	for map in ["Map010_Net", "Map011_Net", "Map012_Net", "Map013_Net", "Map014_Net", "Map018_Net",
			"Map010_Net_ModeKOH", "Map011_Net_ModeKOH", "Map013_Net_ModeKOH",
			"Map015_Net_ModeBOMB", "Map016_Net_ModeBOMB", "Map017_Net_ModeBOMB"]:
		await start(map)
		var bad := 0
		for team in 2:
			for s in m.spawns[team]:
				if not m.spawn_ok(s.global_position): bad += 1
		var off := 0
		for i in 24:
			p.alive = false
			m._place(p)
			await physics_frame
			var q := PhysicsRayQueryParameters3D.create(p.global_position + Vector3.UP * 0.5, p.global_position + Vector3.DOWN * 3.0, 1)
			if m.get_world_3d().direct_space_state.intersect_ray(q).is_empty(): off += 1
		p.alive = true
		expect(bad == 0 and off == 0, "%s: all %d spawn points clear, 24 placements on a floor (bad %d, off %d)" % [map, m.spawns[0].size() + m.spawns[1].size(), bad, off])
	user_state.restore()
	print("MAP FIXES TEST: %s (%d failures)" % ["PASS" if fails == 0 else "FAIL", fails])
	quit(1 if fails else 0)
