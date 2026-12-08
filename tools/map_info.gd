extends SceneTree
func _init():
	var root = load(OS.get_cmdline_user_args()[0]).instantiate()
	get_root().add_child(root)
	await process_frame
	var nr = root.get_node_or_null("NavigationRegion3D"); print("nav ", nr.navigation_mesh if nr else null)
	var we: WorldEnvironment = root.get_node_or_null("WorldEnvironment"); if we: print("env amb src ", we.environment.ambient_light_source, " col ", we.environment.ambient_light_color, " e ", we.environment.ambient_light_energy, " bg ", we.environment.background_mode)
	var lm = root.get_node_or_null("LightmapGI"); if lm: print("lm data ", lm.light_data)
	var dl = root.get_node_or_null("DirectionalLight3D"); if dl: print("dl ", dl.light_energy, " ", dl.visible, " ", dl.rotation_degrees)
	for g in root.find_children("PlayerRespawnPoint*", "", true, false):
		if g.get_child_count() == 0: print(g.get_parent().name, "/", g.name, " ", g.global_position)
	var n := 0; var aabb := AABB(); var f := true
	for s in root.find_children("*", "CollisionShape3D", true, false):
		n += 1
	print("shapes ", n)
	quit()
