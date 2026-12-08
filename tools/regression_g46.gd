extends SceneTree
## Run against source OR exported PCK (external --script absolute path).
## Validates exported dependencies, map geometry, floor, respawn and scaled UI.
var failures := 0

func check(ok: bool, message: String) -> void:
	print(("PASS " if ok else "FAIL ") + message)
	if not ok: failures += 1

func _init() -> void:
	await process_frame
	if OS.get_cmdline_user_args().has("ar"):
		TranslationServer.set_locale("ar")
		root.set_layout_direction(Window.LAYOUT_DIRECTION_RTL)
	var game = root.get_node("Game")
	var foliage := load("res://Assets/Material/cao.material") as StandardMaterial3D
	check(foliage != null and foliage.transparency == BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR, "foliage keeps texture transparency")
	game.settings.bots_per_team = 1
	game.settings.kill_limit = 100
	for entry in game.MAPS:
		game.settings.map = entry.id
		change_scene_to_file("res://game/match.tscn")
		await scene_changed
		for i in 5: await physics_frame
		var m = current_scene
		check(not m.over and m.player != null, entry.id + " starts")
		if m.player == null: continue
		var meshes: Array = m.map_root.find_children("*", "MeshInstance3D", true, false)
		var shapes: Array = m.map_root.find_children("*", "CollisionShape3D", true, false)
		check(meshes.size() > 10 and shapes.size() > 10, entry.id + " geometry/collisions %d/%d" % [meshes.size(), shapes.size()])
		check(m.spawns[0].size() > 0 and m.spawns[1].size() > 0, entry.id + " team spawns")
		var actor = m.player
		var ray := PhysicsRayQueryParameters3D.create(actor.global_position + Vector3.UP * 2.0, actor.global_position + Vector3.DOWN * 12.0, 1 | 4)   # G5: walkable InvisibleObstacle floors live on layer 3
		check(not actor.get_world_3d().direct_space_state.intersect_ray(ray).is_empty(), entry.id + " floor under player")
		actor.invuln = 0.0
		actor.take_damage(999999.0, null, false, "test")
		check(not actor.alive and m.respawn_in(actor) > 0.0, entry.id + " death schedules respawn")
		m._respawn[actor] = 0.0
		m._process(0.016)
		check(actor.alive and not m._respawn.has(actor), entry.id + " respawn succeeds")
	change_scene_to_file("res://game/ui/screens/shop.tscn")
	await scene_changed
	for i in 6: await process_frame
	var shop = current_scene
	for kind in ["weapon", "avatar"]:
		shop._show(kind)
		for i in 3: await process_frame
		check(shop._list_items.size() > 5, kind + " list populated")
		var list_path: String = shop.view.find_path(("ShopWeapon" if kind == "weapon" else "ShopAvatar") + "/ScrollList")
		var scroll: Dictionary = shop.view.scrolls[list_path]
		var binding = shop.view._clip_bindings.filter(func(e): return e.panel == list_path)[0]
		var local_size: Vector2 = binding.item.material.get_shader_parameter("clip_size")
		check(local_size == scroll.clip.size, kind + " panel-local clip coordinates")
		var bounds: Rect2 = scroll.clip.get_global_rect()
		var first: String = shop._list_items.keys()[0]
		check(shop.view._inside_clips(first, bounds.get_center()), kind + " visible cells receive input")
		check(not shop.view._inside_clips(first, bounds.position - Vector2.ONE), kind + " clipped cells reject input")
		shop.view._scroll_by(list_path, -10000.0)
		shop._fill_list()
		check(is_equal_approx(shop.view.scrolls[list_path].content.position.y, scroll.base), kind + " rebuild resets scroll")
	# G9.1: one uniform scale (sharp art and text); the frame, not the art, takes the extra width
	check(is_equal_approx(shop.view.canvas.scale.x, shop.view.canvas.scale.y), "front-end scales uniformly (no horizontal stretch)")
	var vis: Vector2 = shop.get_viewport().get_visible_rect().size
	check(is_equal_approx(shop.view.vw, maxf(1136.0, vis.x / vis.y * 720.0)), "virtual width: 720 height, never narrower than the 1136 design")
	shop.currency_strip.set_amounts(0, 1234567890, 987654321)
	var gold: Label = shop.currency_strip.get_node("Gold/Value")
	check(gold.size.x <= 96.0, "large gold balance fits its reserved width")
	shop.refresh_top()
	print("G4.6 REGRESSION: %s (%d failures)" % ["PASS" if failures == 0 else "FAIL", failures])
	quit(1 if failures else 0)
