extends SceneTree
## Real NavigationAgent3D path events and CharacterBody movement, not a timing benchmark.
var failures := 0
var path_changes := 0
class TestWorld extends Node3D:
	var kill_y := -100.0
	var koh = null
	var spawns := [[], []]
func check(ok: bool, message: String) -> void:
	print(("PASS " if ok else "FAIL ") + message)
	if not ok: failures += 1
func _init() -> void:
	await process_frame
	var world := TestWorld.new(); root.add_child(world)
	var region := NavigationRegion3D.new()
	var mesh := NavigationMesh.new()
	mesh.vertices = PackedVector3Array([Vector3(-50,0,-50),Vector3(-50,0,50),Vector3(50,0,50),Vector3(50,0,-50)])
	mesh.add_polygon(PackedInt32Array([0,1,2,3]))
	region.navigation_mesh = mesh; world.add_child(region)
	var floor_body := StaticBody3D.new(); world.add_child(floor_body)
	var shape := CollisionShape3D.new(); var box := BoxShape3D.new()
	box.size = Vector3(100,1,100); shape.shape = box; floor_body.add_child(shape)
	floor_body.position.y = -0.5
	var actor = load("res://game/core/actor.gd").new(); world.add_child(actor)
	actor.setup(0,"Navigation bot","epuip_002","weapon_001",world)
	actor.position.y = 0.1; actor.set_physics_process(false)
	var bot = load("res://game/core/bot_controller.gd").new(); actor.add_child(bot)
	bot.set_physics_process(false)
	for i in 6: await physics_frame
	var nav_map := world.get_world_3d().navigation_map
	# A nonzero iteration can describe an empty map before the new region is synced.
	# Wait for this region's actual polygon, including on a slow software renderer.
	for i in 60:
		if NavigationServer3D.map_get_closest_point_owner(nav_map,Vector3.ZERO) == region.get_rid(): break
		await process_frame; await physics_frame
	check(NavigationServer3D.map_get_closest_point_owner(nav_map,Vector3.ZERO) == region.get_rid(), "real navmesh is synchronized")
	bot.agent.path_changed.connect(func(): path_changes += 1)
	bot.state = bot.CHASE; bot._think = 999.0
	bot._last_seen = Vector3(0,0,-20)
	for i in 60:
		bot._physics_process(1.0/60.0)
		await physics_frame
	print("STATIONARY CHASE PATH CHANGES: ",path_changes)
	check(path_changes <= 2, "one stationary pursuit goal does not rebuild a path every tick")
	check(actor.move_input.z < -0.9, "stationary pursuit still steers toward its destination")
	var previous := path_changes
	bot._last_seen = Vector3(12,0,-20)
	bot._physics_process(1.0/60.0); await physics_frame
	check(bot.agent.target_position.is_equal_approx(bot._last_seen) and path_changes > previous, "a changed destination requests a path immediately")
	var path: PackedVector3Array = bot.agent.get_current_navigation_path()
	check(not path.is_empty() and path[-1].distance_to(bot._last_seen) < 0.1, "real path ends at the changed goal")
	var start: Vector3 = actor.global_position
	bot._stuck_t = 0.0
	for i in 30:
		bot._physics_process(1.0/60.0); actor._physics_process(1.0/60.0)
		await physics_frame
	check(actor.global_position.distance_to(start) > 2.0, "bot continues real collision-aware movement along its path")
	# The agent must still repath naturally when its map or current path changes.
	var map_version := NavigationServer3D.map_get_iteration_id(nav_map)
	previous = path_changes
	region.navigation_mesh = mesh.duplicate(true)
	for i in 60:
		if NavigationServer3D.map_get_iteration_id(nav_map) > map_version: break
		await process_frame; await physics_frame
	bot._physics_process(1.0/60.0); await physics_frame
	check(NavigationServer3D.map_get_iteration_id(nav_map) > map_version and path_changes > previous, "navigation-map changes still recalculate the unchanged destination")
	previous = path_changes
	actor.position.x += 10.0
	bot._physics_process(1.0/60.0); await physics_frame
	check(path_changes > previous and actor.move_input.length() > 0.9, "displacement off the current path still requests a fresh route")
	# Zero is a valid destination: a new agent must receive its first request even at its default.
	var other = load("res://game/core/actor.gd").new(); world.add_child(other)
	other.setup(0,"Origin bot","epuip_002","weapon_001",world)
	other.position = Vector3(10,0.1,0); other.set_physics_process(false)
	var initial = load("res://game/core/bot_controller.gd").new(); other.add_child(initial)
	initial.set_physics_process(false)
	for i in 3: await physics_frame
	initial.state = initial.CHASE; initial._think = 999.0; initial._last_seen = Vector3.ZERO
	initial._physics_process(1.0/60.0)
	check(other.move_input.x < -0.9 and not initial.agent.get_current_navigation_path().is_empty(), "first goal at origin remains a real navigation request")
	# Far combat targets use the same navigation agent as lost-target pursuit.
	other.position = Vector3(30,0.1,-30)
	bot.target = other; bot.state = bot.FIGHT
	previous = path_changes
	for i in 30:
		bot._physics_process(1.0/60.0)
		await physics_frame
	print("STATIONARY FIGHT PATH CHANGES: ",path_changes - previous)
	check(path_changes - previous <= 2 and actor.move_input.length() > 0.9, "combat approach retains movement without identical path rebuilds")
	previous = path_changes
	other.position.x += 0.001
	bot._physics_process(1.0/60.0); await physics_frame
	check(bot.agent.target_position == other.global_position and path_changes > previous, "even a tiny moving-target change updates combat navigation immediately")
	# Death invalidates the cached request; the same destination after respawn is refreshed.
	actor._die(null,"",false)
	bot._physics_process(1.0/60.0)
	actor.spawn_at(Transform3D(Basis.IDENTITY,start))
	bot._think = 999.0; bot.state = bot.CHASE; bot._last_seen = other.global_position
	previous = path_changes
	bot._physics_process(1.0/60.0); await physics_frame
	check(path_changes > previous and actor.move_input.length() > 0.9, "respawn requests a fresh path even when its destination is unchanged")
	world.queue_free(); await process_frame
	print("BOT NAVIGATION POLISH: %s (%d failures)" % ["PASS" if failures == 0 else "FAIL",failures])
	quit(1 if failures else 0)
