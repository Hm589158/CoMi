extends SceneTree
# Pre-bakes a NavigationMesh per map from its static colliders, clipped to the play area
# (team spawn points + margin). Output: res://game/maps/<map>_nav.res
# G25 Z5: `<map>:zombies` bakes the Zombies layout's whole area instead (its zones, every pod and
# the Power Forge room beyond the deathmatch area): res://mods/comi_zombies/maps/<map>_nav.res
# (a working copy of the mod from CoMI-Mod-Registry, sources/comi_zombies, copied into mods/)
func _init():
	for arg in OS.get_cmdline_user_args():
		var map: String = arg.get_slice(":", 0)
		var zombies: bool = arg.ends_with(":zombies")
		var root: Node3D = load("res://Assets/Scenes/CoMHalo_%s.scn" % map).instantiate()
		get_root().add_child(root)
		await process_frame
		# G15: the same decor / hidden fixes as the match, and the PathDoor doors baked open (they
		# slide open whenever anyone walks into their volume)
		MapFeatures.apply_static(root, map)
		var feats := MapFeatures.new()
		feats.setup(root, map)
		for d in feats.doors:
			for p in d.parts: p.node.global_position = p.open
		feats.free()
		await physics_frame
		var pts := []
		for g in root.find_children("PlayerRespawnPoint*", "", true, false):
			if g.get_child_count() == 0: pts.append(g.global_position)
		for g in root.find_children("EnemySpawnPt*", "", true, false): pts.append(g.global_position)
		var box := AABB(pts[0], Vector3.ZERO)
		for p in pts: box = box.expand(p)
		box = box.grow(25.0)
		box.position.y -= 15.0; box.size.y += 25.0
		if zombies:
			var lay: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://mods/comi_zombies/maps/%s.json" % map))
			var base: float = lay.get("base_y", 0.0)
			var band: Array = lay.get("y_band", [-15.0, 10.0])
			var zb := AABB()
			var first := true
			for zid in lay.zones:
				for r in lay.zones[zid].rects:
					var rb := AABB(Vector3(r[0], base + float(band[0]), r[1]), Vector3(r[2] - r[0], float(band[1]) - float(band[0]), r[3] - r[1]))
					zb = rb if first else zb.merge(rb)
					first = false
			box = zb.grow(2.0)
		var nm := NavigationMesh.new()
		nm.agent_radius = 0.45; nm.agent_height = 1.6; nm.agent_max_climb = 0.55; nm.agent_max_slope = 46.0
		nm.cell_size = 0.25; nm.cell_height = 0.2
		nm.geometry_parsed_geometry_type = NavigationMesh.PARSED_GEOMETRY_STATIC_COLLIDERS
		nm.filter_baking_aabb = box
		nm.region_min_size = 8.0
		var src := NavigationMeshSourceGeometryData3D.new()
		NavigationServer3D.parse_source_geometry_data(nm, src, root)
		var t := Time.get_ticks_msec()
		NavigationServer3D.bake_from_source_geometry_data(nm, src)
		print(map, " polys=", nm.get_polygon_count(), " verts=", nm.get_vertices().size(), " ms=", Time.get_ticks_msec() - t, " box=", box)
		ResourceSaver.save(nm, ("res://mods/comi_zombies/maps/%s_nav.res" if zombies else "res://game/maps/%s_nav.res") % map)
		root.queue_free()
		await process_frame
	quit()
