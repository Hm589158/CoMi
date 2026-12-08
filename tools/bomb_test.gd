extends SceneTree
## G10 Drop the Bomb: loads every BOMB map, checks the original rules on the real match scene
## (deterministic: bots frozen, the bomb stepped by hand), then lets the bots play.
## godot --headless --path . --script tools/bomb_test.gd [-- ar]
var failures := 0
var BM   # res://game/core/bomb_mode.gd, loaded after the autoloads

func check(ok: bool, message: String) -> void:
	print(("PASS " if ok else "FAIL ") + message)
	if not ok: failures += 1

func _init() -> void:
	await process_frame
	BM = load("res://game/core/bomb_mode.gd")
	seed(10)
	if OS.get_cmdline_user_args().has("ar"):
		TranslationServer.set_locale("ar")
		root.set_layout_direction(Window.LAYOUT_DIRECTION_RTL)
	var game = root.get_node("Game")
	var prof = root.get_node("Profile")
	var user_state = load("res://tools/test_state.gd").new(self)
	var saved_guides: int = prof.bomb_guide_times
	prof.bomb_guide_times = 0   # the guide has its own check below
	game.settings.bots_per_team = 4
	game.settings.mode = "Drop the Bomb"
	for entry in game.BOMB_MAPS:
		if OS.has_environment("BOMB_ONLY") and OS.get_environment("BOMB_ONLY") != entry.id: continue
		game.settings.map = entry.id
		change_scene_to_file("res://game/match.tscn")
		await scene_changed
		for i in 30: await physics_frame
		var m = current_scene
		var b = m.bomb
		check(not m.over and m.is_bomb and b != null and game.settings.mode == "Drop the Bomb", entry.id + " starts as Drop the Bomb")
		if b == null: continue
		check(b.holds.size() == 2 and b.base_of(0) != null and b.base_of(1) != null, entry.id + " both strongholds")
		check(b.holds.all(func(h): return h.points.size() == 7), entry.id + " 7 BombExplode points per base")
		check(b._anim != null and b._anim.has_animation("open") and b._anim.has_animation("idle"), entry.id + " bomb animations")
		check(b.state == BM.IDLE and b.pickable() and b.bomb.global_position.distance_to(b.born.global_position) < 0.01, entry.id + " bomb waits at BombBornPos")
		check(m.time_left > 238.0 and m.time_left <= 240.0 and m.kill_limit == 3, entry.id + " 240 s, first to 3")
		var hud = m.hud
		check(hud.view.nodes[hud.view.find_path("TopCenterInfo_KOH")].visible and not hud.view.nodes[hud.view.find_path("TopCenterInfo")].visible, entry.id + " HUD shows the bomb score panel")
		var coins: Array = [hud._koh_paths.Image_Blue_Coin, hud._koh_paths.Image_Red_Coin]
		check(coins.all(func(p): return p != "" and not hud.view.nodes[p].visible and hud.view.widgets[p].texture == hud.view.sprite_tex("GameUI", "zhadan_icon")),
			entry.id + " HUD bomb icons: zhadan_icon, hidden while nobody carries the bomb")
		# blue base near the blue spawns: you carry the bomb to the far side
		var blue_base: Vector3 = b.base_of(1).global_position
		check(blue_base.distance_to(m.spawns[1][0].global_position) < blue_base.distance_to(m.spawns[0][0].global_position), entry.id + " each base is on its own team's side")
		var ray := PhysicsRayQueryParameters3D.create(b.born.global_position + Vector3.UP, b.born.global_position + Vector3.DOWN * 8.0, 1 | 4)
		check(not m.player.get_world_3d().direct_space_state.intersect_ray(ray).is_empty(), entry.id + " floor under the bomb")
		var map: RID = m.player.get_world_3d().navigation_map
		var np: Vector3 = NavigationServer3D.map_get_closest_point(map, b.born.global_position)
		check(np.distance_to(b.born.global_position) < 4.0, entry.id + " bots can reach the bomb (%.1f m)" % np.distance_to(b.born.global_position))
		# standing on the floor right under it, an actor's capsule touches the bomb's trigger sphere
		var floor_hit: Dictionary = m.player.get_world_3d().direct_space_state.intersect_ray(ray)
		var probe = m.player
		var keep: Vector3 = probe.global_position
		probe.global_position = floor_hit.position
		check(b.touches(probe), entry.id + " the bomb is reachable from the floor under it (%.2f m up)" % (b.born.global_position.y - floor_hit.position.y))
		probe.global_position = keep
		for h in b.holds:
			var hp: Vector3 = NavigationServer3D.map_get_closest_point(map, h.node.global_position)
			check(hp.distance_to(h.node.global_position) < h.radius + b.bomb_radius + 1.5, entry.id + " bots can reach base %d (%.1f m)" % [h.team, hp.distance_to(h.node.global_position)])
		if entry.id == "Map015_Net_ModeBOMB": await _rules(m, b, prof)
		else: await _bots(m, b, entry.id, 120.0)
	await _guide(game, prof)
	# G11 can change EXP/mode tasks and Game stats/results too. Restore all caller
	# fields and both save files without changing the fixture's RNG/initial state.
	user_state.restore()
	check(prof.bomb_guide_times == saved_guides and game.settings == user_state.settings, "settings and profile restored")
	check(game.stats == user_state.stats and game.last_result == user_state.last_result and prof.exp == user_state.profile_values.exp and prof.mode_tasks == user_state.profile_values.mode_tasks, "caller stats, result, EXP and mode tasks restored")
	print("BOMB TEST: %s (%d failures)" % ["PASS" if failures == 0 else "FAIL", failures])
	quit(1 if failures else 0)

func _freeze(m) -> void:
	for a in get_nodes_in_group("actors"):
		var c = a.get_node_or_null("Controller")
		if c: c.set_physics_process(false)
		a.set_physics_process(false)
		a.invuln = 0.0

func _steps(b, sec: float) -> void:
	for i in int(round(sec * 20.0)): b._physics_process(0.05)

func _rules(m, b, prof) -> void:
	_freeze(m)
	b.set_physics_process(false)
	var p = m.player
	var enemies := get_nodes_in_group("actors").filter(func(a): return a.team != p.team)
	var far: Vector3 = m.spawns[1 - p.team][0].global_position
	for e in enemies: e.global_position = far + Vector3(randf_range(-2, 2), 0, randf_range(-2, 2))
	for a in get_nodes_in_group("actors"):
		if a.team == p.team and a != p: a.global_position = m.spawns[p.team][0].global_position
	# pickup: sphere (0.9) vs the actor's capsule (radius 0.38) - just outside does nothing
	var reach: float = b.bomb_radius + BM.ACTOR_RADIUS
	p.global_position = b.born.global_position - Vector3.UP * 0.9 + Vector3(reach + 0.05, 0, 0)
	_steps(b, 0.05)
	check(b.state == BM.IDLE and b.carrier == null, "just outside the trigger (%.2f m) does not pick it up" % (reach + 0.05))
	p.global_position = b.born.global_position - Vector3.UP * 0.9 + Vector3(reach - 0.05, 0, 0)
	_steps(b, 0.05)
	check(b.state == BM.CARRIED and b.carrier == p, "touching the bomb picks it up")
	check(not b.can_attack, "the bomb cannot shoot while it opens")
	_steps(b, 1.9)
	check(b.can_attack and b._anim.current_animation == "open_idle", "open after 1.8 s, then Open_idle")
	check(b.bomb.global_position.distance_to(p.global_transform * BM.CARRY_OFFSET) < 0.01, "the bomb floats beside the carrier")
	# shooting: one enemy in the open, 10 m away
	var e = enemies[0]
	# an open spot 10 m from the bomb with a clear line of fire (the arenas have pillars)
	var space = p.get_world_3d().direct_space_state
	var dir := Vector3.ZERO
	for k in 16:
		var d := Vector3(cos(k * TAU / 16.0), 0, sin(k * TAU / 16.0))
		var q := PhysicsRayQueryParameters3D.create(b.fire_point(), p.global_position + d * 10.0 + Vector3.UP, 1)
		if space.intersect_ray(q).is_empty(): dir = d; break
	check(dir != Vector3.ZERO, "an open line of fire exists near the bomb")
	e.global_position = p.global_position + dir * 10.0
	e.hp = e.max_hp; e.shield = 0.0; e.max_shield = 0.0   # no regenerating shield to absorb part of a shot
	await physics_frame   # the physics server picks up the teleport on its next step
	var hp0: float = e.hp
	_steps(b, 0.3)
	check(e.hp < hp0 and is_equal_approx(fmod(hp0 - e.hp, BM.BOMB_DAMAGE), 0.0), "the bomb shoots the nearest enemy for 58 (%.0f -> %.0f)" % [hp0, e.hp])
	var hp1: float = e.hp
	_steps(b, 0.25)
	check(hp1 - e.hp <= BM.BOMB_DAMAGE + 0.01, "one shot per 0.25 s")
	e.global_position = p.global_position + dir * 31.5 + Vector3.UP * 5.0   # out of range (floating is fine, it is frozen)
	e.hp = e.max_hp
	_steps(b, 1.0)
	check(e.hp == e.max_hp, "no shots beyond 30 m")
	e.global_position = far
	# own base does not score
	p.global_position = b.base_of(p.team).global_position
	_steps(b, 0.1)
	check(b.state == BM.CARRIED and b.points == [0, 0], "the carrier's own base does not score")
	# carrier dies -> dropped, reset after 12 s
	p.global_position = b.born.global_position + Vector3(6, -0.9, 0)
	_steps(b, 0.05)
	var drop_at: Vector3 = b.bomb.global_position
	p.invuln = 0.0
	p.take_damage(9999.0, e, false, "weapon_001")
	await process_frame   # Actor.died reaches the match deferred
	check(b.state == BM.DROPPED and b.carrier == null, "the carrier's death drops the bomb")
	_steps(b, 1.0)
	check(b.bomb.global_position.distance_to(drop_at) < 0.01, "a dropped bomb stays where it fell")
	_steps(b, 11.2)
	check(b.state == BM.IDLE and b.bomb.global_position.distance_to(b.born.global_position) < 0.01, "it returns to its base after 12 s")
	# an enemy may take a dropped bomb
	b._pickup(p)
	b._drop()
	e.global_position = b.bomb.global_position - Vector3.UP * 0.9
	_steps(b, 0.05)
	check(b.carrier == e, "anyone can pick up a dropped bomb")
	b._idle(0.0)
	e.global_position = far
	# respawn the player and score
	m._place(p)
	p.global_position = b.born.global_position - Vector3.UP * 0.9
	_steps(b, 0.05)
	var gold0: int = prof.gold
	var enemy_base: Node3D = b.base_of(1 - p.team)
	p.global_position = enemy_base.global_position - Vector3.UP * 1.0
	_steps(b, 0.05)
	check(b.points[p.team] == 1 and b.state == BM.EXPLODING, "the enemy base scores +1 (%s)" % [b.points])
	check(prof.gold - gold0 == 350, "the scorer earns 200 gold + 3 vouchers (as 150 gold): +%d" % (prof.gold - gold0))
	check(b._name.visible and b._name.text == "3", "countdown 3-2-1 over the bomb (%s)" % b._name.text)
	check(b.bomb.global_position.distance_to(enemy_base.global_position + Vector3.UP) < 0.01, "the bomb sits on the base while it goes off")
	var uniq := {}
	for n in b._explode_seq: uniq[n] = true
	check(b._explode_seq.size() == 7 and uniq.size() == 7, "the 7 bursts use each BombExplode point once (RandomPoints)")
	await create_timer(BM.TRANSFER_DELAY + BM.TRANSFER_TIME + 0.1).timeout   # the transfer timer runs on the tree
	check(p.global_position.distance_to(enemy_base.global_position) > 20.0, "the scorer is sent back to a spawn point")
	_steps(b, 3.7)
	check(b.state == BM.IDLE and b.wait_left > 3.5 and b.wait_left < 4.5 and not b.pickable(), "back at its base behind the shield for the rest of 8 s (%.1f s)" % b.wait_left)
	check(b._shield != null, "Energy_shield while it waits")
	for i in 2: await process_frame   # process_frame fires before the nodes' _process of that frame
	check(m.hud.bomb_wait_view.visible, "BombWaittingTimerPanel counts down")
	p.global_position = b.born.global_position - Vector3.UP * 0.9
	_steps(b, 0.5)
	check(b.carrier == null, "nobody can take it while the shield is up")
	_steps(b, 4.5)
	check(b.carrier == p and b._shield == null, "after the shield it can be taken again")
	check(not m.over, "the match goes on at 1 point")
	# two more scores end the match
	for k in 2:
		if b.carrier != p: b._pickup(p)
		p.global_position = enemy_base.global_position - Vector3.UP * 1.0
		_steps(b, 0.05)
		if k == 0:
			_steps(b, 8.0)
	check(b.points[p.team] == 3 and m.over, "the third bomb wins the match (%s)" % [b.points])
	var game = root.get_node("Game")
	check(game.last_result.won and game.last_result.mode == "Drop the Bomb", "the end screen gets the BOMB win")
	await create_timer(3.2).timeout

## Uncontested navigation: take the bomb within `sec`, then observe at least 30 s for a 10 m gain.
## Combat survival is not a navigation guarantee; carrier death is tested above.
func _bots(m, b, id: String, sec: float) -> void:
	m.player.invuln = 999.0
	m.player.global_position = m.spawns[m.player.team][0].global_position
	# Keep the real 4v4 roster, geometry and movement, but park the opponents out
	# of combat range so a valid carrier death cannot fail the path assertion.
	var opponents := 0
	for a in get_nodes_in_group("actors"):
		if a.team != m.player.team:
			a.get_node("Controller").set_physics_process(false)
			a.set_physics_process(false)
			a.global_position = Vector3(200.0 + opponents * 5.0, 10.0, 200.0)
			opponents += 1
	check(opponents == 4, id + " navigation fixture isolates four opponents")
	var taken := false
	var best_gain := 0.0
	var start_d := {}   # carrier -> distance to the enemy base when he took the bomb
	var t := 0.0
	var deadline := sec
	var first_pickup := -1.0
	while t < deadline and not m.over:
		await physics_frame
		t += 1.0 / Engine.physics_ticks_per_second
		var c = b.carrier
		if c != null and not c.is_player:
			if not taken:
				first_pickup = t
				# A pickup at 118 s must not leave only 2 s for the navigation
				# assertion. Extend once, by at most 30 s beyond the search deadline.
				deadline = maxf(sec, t + 30.0)
			taken = true
			var d: float = c.global_position.distance_to(b.base_of(1 - c.team).global_position)
			if not start_d.has(c): start_d[c] = d
			best_gain = maxf(best_gain, start_d[c] - d)
		elif c == null: start_d.clear()
		if b.points[0] + b.points[1] > 0: best_gain = maxf(best_gain, 10.0); break
	check(taken, id + " a bot takes the bomb")
	check(best_gain >= 10.0, id + " a carrier bot heads for the enemy base (best gain %.1f m)" % best_gain)
	print("  %s after %.0f s: score %s, state %d; first pickup %.1f s, observed %.1f s" % [id, t, b.points, b.state, first_pickup, t - first_pickup if taken else 0.0])

## BombGuidePanel: opens on the first BOMB match only, OK after 2 s.
func _guide(game, prof) -> void:
	prof.bomb_guide_times = 1
	game.settings.map = "Map016_Net_ModeBOMB"
	change_scene_to_file("res://game/match.tscn")
	await scene_changed
	for i in 5: await process_frame
	var hud = current_scene.hud
	check(hud.bomb_guide_open(), "the bomb guide opens the first match")
	var btn: String = hud.bomb_guide_view.find_path("Image Button")
	check(not hud.bomb_guide_view.node(btn).visible, "its OK button waits 2 s")
	var pics: Array = hud.bomb_guide_view.find_children("*", "TextureRect", true, false).filter(func(t): return t.texture and t.texture.resource_path.ends_with("zhadan_jiaoxue.png"))
	var hud_top := 0
	for w in hud.view.widgets.values(): hud_top = maxi(hud_top, w.z_index)
	for w in hud.sniper_view.widgets.values(): hud_top = maxi(hud_top, w.z_index)
	check(pics.size() == 1 and not pics[0].z_as_relative and pics[0].z_index > hud_top, "the guide picture draws above the HUD and the scope (z %d > %d)" % [pics[0].z_index if pics.size() else -1, hud_top])
	for i in 150: await process_frame
	check(hud.bomb_guide_view.node(btn).visible, "OK appears")
	hud._on_bomb_guide_click("Image Button", btn)
	check(not hud.bomb_guide_open() and prof.bomb_guide_times == 0, "OK closes it for good")
