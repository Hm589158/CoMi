extends SceneTree
## G13 hit registration and crosshair: bone hitboxes from the original Player prefab (body box on
## Bip01, head sphere on HeadNub), shots through allies and corpses, typed hit markers and the
## original per-weapon crosshair, with real shots fired through the player's camera ray.
## godot --headless --path . --script tools/hit_system_test.gd [-- ar]  (Vulkan: -- ar log/QA_G13/)
var failures := 0

func check(ok: bool, message: String) -> void:
	print(("PASS " if ok else "FAIL ") + message)
	if not ok: failures += 1

func _init() -> void:
	await process_frame
	seed(13)
	if OS.get_cmdline_user_args().has("ar"):
		TranslationServer.set_locale("ar")
		root.set_layout_direction(Window.LAYOUT_DIRECTION_RTL)
	var game = root.get_node("Game")
	var user_state = load("res://tools/test_state.gd").new(self)
	user_state.reset_fixture()
	var W = load("res://game/core/weapon.gd")
	game.settings.map = "Map010_Net"
	game.settings.mode = "Team Deathmatch"
	game.settings.bots_per_team = 2
	change_scene_to_file("res://game/match.tscn")
	await scene_changed
	for i in 20: await physics_frame
	var m = current_scene
	var p = m.player
	var hud = m.hud
	var bots: Array = get_nodes_in_group("actors").filter(func(a): return a != p)
	var enemies: Array = bots.filter(func(a): return a.team != p.team)
	var mates: Array = bots.filter(func(a): return a.team == p.team)
	var e = enemies[0]

	# ---------------- hitboxes on the bones
	var sk: Skeleton3D = e.rig.skeleton
	check(e.hitboxes.size() == 2 and e.hitboxes[0].collision_layer == 32 and e.hitboxes[1].head and e.collision_layer == 0, "each fighter has a body box and a head sphere on layer 6; the capsule is movement only")
	var box: BoxShape3D = e.hitboxes[0].get_child(0).shape
	var sph: SphereShape3D = e.hitboxes[1].get_child(0).shape
	check(box.size == Vector3(1, 1.2, 1) and is_equal_approx(sph.radius, 0.5), "sizes from Player.prefab: Bip01 box 1 x 1.2 x 1, HeadNub sphere r 0.5")
	# moving: the head sphere keeps its offset from HeadNub while the animation runs
	var nub := sk.find_bone("Bip01 HeadNub")
	var drift := 0.0
	var off0 := Vector3.INF
	for i in 30:
		await physics_frame
		var nubp: Vector3 = sk.global_transform * sk.get_bone_global_pose(nub).origin
		var off: Vector3 = e.hitboxes[1].global_position - nubp
		if off0 == Vector3.INF: off0 = off
		drift = maxf(drift, (off - off0).length())
	check(drift < 0.12, "the head hitbox follows the head bone through the animation (drift %.3f m)" % drift)

	# freeze everyone for the shooting checks
	# (stopped first: a bot frozen mid-stride keeps its run pose, whose Bip01 rides 0.12 m higher and
	# lifts the body box off the feet; which stride frame it froze on depended on frame timing)
	for a in get_nodes_in_group("actors"):
		var c = a.get_node_or_null("Controller")
		if c and a != p:
			c.set_physics_process(false); c.set_process(false)
			a.move_input = Vector3.ZERO; a.trigger = false
	for i in 45: await physics_frame
	for a in get_nodes_in_group("actors"):
		if a != p: a.set_physics_process(false)
		a.invuln = 0.0
	var space = p.get_world_3d().direct_space_state
	# ---------------- coverage: points on the visible body, old capsule vs new hitboxes
	e.global_position = p.global_position + Vector3(0, 0, -30)
	e.rotation.y = 0.0
	for i in 3: await physics_frame
	var base: Vector3 = e.global_position
	var bone_y := func(n: String) -> float: return (sk.global_transform * sk.get_bone_global_pose(sk.find_bone(n)).origin).y - base.y
	var head_c: Vector3 = e.hitboxes[1].global_position - base
	var top: float = bone_y.call("Bip01 HeadNub")
	var pts := {"head centre": [Vector3(head_c.x, head_c.y, 0), true], "head top": [Vector3(head_c.x, top - 0.12, 0), true],
		"head left": [Vector3(head_c.x - 0.36, head_c.y, 0), true], "head right": [Vector3(head_c.x + 0.36, head_c.y, 0), true],
		"chest": [Vector3(0, bone_y.call("Bip01 Spine1"), 0), false], "pelvis": [Vector3(0, bone_y.call("Bip01 Pelvis"), 0), false],
		"knees": [Vector3(0, 0.3, 0), false], "feet": [Vector3(0, 0.06, 0), false]}
	var new_ok := 0; var old_ok := 0
	var ex: Array[RID] = p.shot_exclude()
	for name in pts:
		var at: Vector3 = base + pts[name][0]
		var hit: Dictionary = W.cast(p, at + Vector3(0, 0, 12), at - Vector3(0, 0, 3), ex, p.team)
		var ok: bool = not hit.is_empty() and hit.collider == e and hit.get("head", false) == pts[name][1]
		check(ok, "%s registers%s" % [name, " as a head hit" if pts[name][1] else " as a body hit"])
		if ok: new_ok += 1
		var lp: Vector3 = pts[name][0]   # the old 0.38 x 1.45 capsule from the feet
		var ccy := clampf(lp.y, 0.38, 1.45 - 0.38)
		if lp.y >= 0.0 and lp.y <= 1.45 and Vector2(lp.x, lp.y - ccy).length() <= 0.38: old_ok += 1
	print("  coverage: new hitboxes %d / %d, old capsule %d / %d" % [new_ok, pts.size(), old_ok, pts.size()])
	var over: Vector3 = base + Vector3(head_c.x, top + 0.45, 0)
	check(W.cast(p, over + Vector3(0, 0, 12), over - Vector3(0, 0, 3), ex, p.team).is_empty(), "a shot clearly above the head misses")

	# ---------------- real shots through the camera ray
	var cam: Camera3D = p.get_viewport().get_camera_3d()
	var pc = p.get_node("Controller")
	var shot := {"n": 0, "head": false, "amount": 0.0}
	e.damaged.connect(func(amount, attacker, head): if attacker == p:
		shot.n += 1; shot.head = head; shot.amount += amount)
	var fire_at := func(target, aim_point_local: Vector3) -> void:
		for i in 2: await physics_frame
		var fwd: Vector3 = -cam.global_basis.z
		target.global_position = cam.global_position + fwd * 6.0 - aim_point_local
		target.hp = target.max_hp; target.shield = 0.0; target.invuln = 0.0
		shot.n = 0; shot.amount = 0.0
		p.weapon.ammo = p.weapon.mag; p.weapon.reloading = false
		p.weapon.bloom = 0.0
		for i in 3: await physics_frame
		p.weapon._fire()
		for i in 2: await process_frame
	p.weapon.bloom = 0.0
	await fire_at.call(e, head_c)
	check(shot.n == 1 and shot.head and shot.amount > 0.0, "a shot at the head through the crosshair deals head damage (%.0f)" % shot.amount)
	check(hud._hit_t > 0.0 and hud._hit_kind == "head", "and shows the orange head marker")
	await fire_at.call(e, pts["chest"][0])
	check(shot.n == 1 and not shot.head and shot.amount > 0.0, "a shot at the chest deals body damage (%.0f, hits %d, head %s)" % [shot.amount, shot.n, shot.head])
	await _shot("hit_marker_body.png")
	# shield absorbs: cyan marker
	await fire_at.call(e, pts["chest"][0])
	e.shield = e.max_shield
	hud._hit_t = 0.0
	p.weapon._fire()
	for i in 2: await process_frame
	check(hud._hit_kind == "shield", "a hit the shield soaks shows the cyan shield marker (%s, shield %.0f)" % [hud._hit_kind, e.shield])
	# a hit that breaks the last of the shield, even on the head, still reads as a shield hit
	await fire_at.call(e, pts["head centre"][0])
	e.shield = 1.0
	hud._hit_t = 0.0
	p.weapon._fire()
	for i in 2: await process_frame
	check(hud._hit_kind == "shield" and e.shield <= 0.0, "a headshot that breaks the shield shows the shield marker (%s, shield %.0f)" % [hud._hit_kind, e.shield])
	# spawn protection: the hit is reported as IMMUNE instead of nothing
	e.invuln = 2.0
	hud._hit_t = 0.0
	p.weapon._fire()
	for i in 2: await process_frame
	check(hud._hit_t > 0.0 and hud._hit_kind == "immune", "a hit on spawn protection shows IMMUNE")
	await _shot("hit_marker_immune.png")
	e.invuln = 0.0
	# an ally in the line of fire: the bullet passes through to the enemy
	var mate = mates[0] if mates.size() else null
	if mate:
		var mate_hits := [0]
		mate.damaged.connect(func(a2, att, h): if att == p: mate_hits[0] += 1)
		var fwd: Vector3 = -cam.global_basis.z
		await fire_at.call(e, head_c)
		mate.global_position = cam.global_position + fwd * 4.0 - head_c
		for i in 2: await physics_frame
		shot.n = 0
		p.weapon._fire()
		for i in 2: await process_frame
		check(shot.n == 1 and mate_hits[0] == 0, "a teammate in the way neither soaks nor takes the shot")
		mate.global_position = Vector3(300, 50, 300)
	# a corpse in the way: hitboxes are off when dead
	var e2 = enemies[1] if enemies.size() > 1 else null
	if e2:
		await fire_at.call(e, head_c)
		var fwd2: Vector3 = -cam.global_basis.z
		e2.global_position = cam.global_position + fwd2 * 4.0 - head_c
		e2.take_damage(99999.0, null, false, "fall")
		for i in 3: await physics_frame
		check(not e2.alive and e2.hitboxes.all(func(h): return h.collision_layer == 0), "a dead fighter's hitboxes are switched off")
		shot.n = 0
		p.weapon._fire()
		for i in 2: await process_frame
		check(shot.n == 1, "a corpse in the way does not stop the bullet")
	# the kill marker
	await fire_at.call(e, head_c)
	e.hp = 1.0; e.shield = 0.0
	p.weapon._fire()
	for i in 2: await process_frame
	check(hud._hit_kind == "kill" and hud._hit_len > hud.HIT_TIME, "the killing shot shows the bigger red kill marker")
	await _shot("hit_marker_kill.png")
	# projectile hits use the head sphere too
	var pr = load("res://game/core/projectile.gd").new()
	check("_direct_head" in pr, "projectiles carry the head flag of the hitbox they hit")
	pr.free()

	# ---------------- the original crosshair (Hola_GameUI_ForUser.UpdateCrosshair)
	await create_timer(0.6).timeout
	e.global_position = Vector3(300, 50, 300)
	for i in 4: await physics_frame
	var cn: Control = hud.view.nodes[hud.p.cross]
	var bad := []
	for id in ["weapon_001", "weapon_002", "weapon_003", "weapon_005", "weapon_008", "weapon_009", "weapon_051", "weapon_053", "weapon_055", "weapon_060", "weapon_004", "weapon_006"]:
		if not DB.WEAPONS.has(id): continue
		p.loadout_ids = [id, "weapon_002"]
		p.equip(id)
		for i in 4: await process_frame
		var want: String = DB.WEAPONS[id].Crosshair + "-0"
		var cw: Control = hud.view.widgets[hud.p.cross]
		var nat: Vector2 = NGUIView.sprite_tex("GameUI", want).get_size()
		if not (cn.visible and hud._cross_sprite == want and cw.size == nat): bad.append("%s %s %s" % [id, hud._cross_sprite, cw.size])
	check(bad.is_empty(), "every weapon shows its own original crosshair at its native size (Magma Spitter uses weapon_051) %s" % [bad])
	check(not hud.has_node("AdsButton") and not "ads" in p, "no ADS button or ADS state: the original has none")
	var knife := ""
	for id in DB.WEAPONS:
		if int(DB.WEAPONS[id].Type) == W.KNIFE and not DB.WEAPONS[id].has("Profession"): knife = id; break
	if knife != "":
		p.loadout_ids = [knife, "weapon_002"]
		p.equip(knife)
		for i in 4: await process_frame
		check(not cn.visible, "a knife has no crosshair (no Crosshair in its config)")
	# over an enemy: the red -1 sprite; each shot pulses it (the kill-marker check left e dead: bring it back)
	e.spawn_at(Transform3D(Basis(), Vector3(300, 50, 300)))
	e.set_physics_process(false)
	e.invuln = 0.0
	p.loadout_ids = ["weapon_001", "weapon_002"]
	p.equip("weapon_001")
	for i in 4: await process_frame
	await fire_at.call(e, head_c)
	for i in 3: await process_frame
	check(cn.visible and hud._cross_sprite == "weapon_001-1", "over an enemy the crosshair switches to its red sprite (%s)" % hud._cross_sprite)
	await _shot("crosshair_enemy.png")
	await create_timer(0.6).timeout   # let any earlier pulse settle
	p.weapon._fire()
	for i in 2: await process_frame   # process_frame resumes before the HUD's own _process
	var s1: float = cn.scale.x
	for i in 20:
		p.weapon._fire()
		await process_frame
	var s_many: float = cn.scale.x
	await create_timer(0.7).timeout
	check(s1 > 1.0 and s1 <= 1.0 + hud.CROSS_ADD + 0.001 and s_many <= hud.CROSS_MAX + 0.001 and s_many > s1 and is_equal_approx(cn.scale.x, 1.0), "each shot pulses it (%.3f, then %.2f capped at 1.8) and it settles back to 1" % [s1, s_many])
	# a teammate on the ray: the green -2 sprite
	if mate:
		e.global_position = Vector3(300, 50, 300)
		mate.global_position = cam.global_position + (-cam.global_basis.z) * 6.0 - head_c
		for i in 4: await physics_frame
		for i in 2: await process_frame
		check(hud._cross_sprite == "weapon_001-2", "over a teammate it switches to the green sprite (%s)" % hud._cross_sprite)
		# an enemy behind the teammate: the first fighter on the ray decides, so it stays green
		e.spawn_at(Transform3D(Basis(), cam.global_position + (-cam.global_basis.z) * 10.0 - head_c))   # the pulse burst killed it
		e.set_physics_process(false)
		e.invuln = 0.0
		for i in 4: await physics_frame
		for i in 2: await process_frame
		check(hud._cross_sprite == "weapon_001-2" and hud.aim_target == e, "a teammate in front of an enemy keeps it green (%s)" % hud._cross_sprite)
		mate.global_position = Vector3(300, 50, 300)
		e.global_position = Vector3(300, 50, 300)
	# Engi tracer (ProtossZhunXin): the two-bar frame, and the mark on the locked enemy only
	if DB.WEAPONS.has("weapon_068"):
		p.loadout_ids = ["weapon_068", "weapon_002"]
		p.equip("weapon_068")
		for i in 4: await process_frame
		var frame: Control = hud.view.nodes[hud.view.find_path("Image_Hud_Center_protoss")]
		p.weapon.lock_target = null
		for i in 2: await process_frame
		var no_mark: bool = frame.visible and not cn.visible
		p.set_physics_process(false)   # hold the lock steady: the actor's tick refreshes it every 10 frames
		p.weapon.lock_target = e
		e.global_position = cam.global_position + (-cam.global_basis.z) * 8.0 + cam.global_basis.x * 1.5 - head_c
		for i in 3: await process_frame
		var at: Vector2 = cam.unproject_position(e.global_position + Vector3.UP)
		check(no_mark and cn.visible and hud._cross_sprite == "ProtossZhunXin-2" and cn.global_position.distance_to(at) < 2.0, "Engi tracer: frame always, the mark only on the locked enemy and at its position")
		p.weapon.lock_target = null
		p.set_physics_process(true)
		e.global_position = Vector3(300, 50, 300)
	# sniper: red over an enemy inside the scope too
	var sniper := ""
	for id in DB.WEAPONS:
		if int(DB.WEAPONS[id].Type) == W.SNIPER and not DB.WEAPONS[id].has("Profession"): sniper = id; break
	if sniper != "":
		p.loadout_ids = [sniper, "weapon_002"]
		p.equip(sniper)
		for i in 5: await process_frame
		check(p.weapon.spread_deg() == 0.0, "a sniper keeps zero spread")
		await fire_at.call(e, head_c)   # fire_at shoots once: a sniper round may kill, so bring it back
		e.spawn_at(Transform3D(Basis(), cam.global_position + (-cam.global_basis.z) * 6.0 - head_c))
		e.set_physics_process(false)
		e.invuln = 0.0
		hud.fire_held = true
		for i in 30: await physics_frame
		for i in 2: await process_frame
		# G16: the drawn scope reticle replaces the small sprite; its centre is red on the body, gold on the head
		for i in 20: await process_frame
		var sc: Color = hud._scope_mat.get_shader_parameter("state")
		var want: Color = hud.SCOPE_HEAD if hud.aim_head else hud.SCOPE_ENEMY
		check(p.zoomed and hud.sniper_view.visible and not cn.visible and sc.is_equal_approx(want) and p.get_node("Controller").cam.fov < 16.0, "in the sniper scope the reticle centre turns %s over an enemy, deep zoom (fov %.1f)" % ["gold on the head" if hud.aim_head else "red", p.get_node("Controller").cam.fov])
		await _shot("crosshair_sniper_scope.png")
		hud.fire_held = false
		for i in 10: await physics_frame
	await _shot("crosshair_normal.png")

	# ---------------- a crowd of teammates on an oblique ray (6v6): each mate crosses both of its
	# hitboxes, which once spent the cast's pass budget before the enemy behind them was reached.
	game.settings.bots_per_team = 6
	change_scene_to_file("res://game/match.tscn")
	await scene_changed
	for i in 5: await physics_frame
	var m6 = current_scene
	var p6 = m6.player
	for a in get_nodes_in_group("actors"):
		if a.has_node("Controller"): a.get_node("Controller").set_physics_process(false)
		if a != p6: a.set_physics_process(false)
		a.rig.set_process(false); a.rig.set_physics_process(false)
		a.invuln = 0.0
	var allies6: Array = get_nodes_in_group("actors").filter(func(a): return a != p6 and a.team == p6.team)
	var foe6 = get_nodes_in_group("actors").filter(func(a): return a.team != p6.team)[0]
	var dir6 := Vector3(0, -0.8, -1).normalized()
	var o6 := Vector3(0, 110, 0)   # above the map, so only fighters are on the ray
	var crowd_ok := true
	for drop in [1.1, 1.15, 1.2, 1.25]:
		for i in allies6.size(): allies6[i].global_position = o6 + dir6 * (4.0 + i * 4.0) - Vector3.UP * drop
		foe6.global_position = o6 + dir6 * 28.0 - Vector3.UP * drop
		for i in 4: await physics_frame
		var crossed := 0
		var ex6: Array[RID] = []
		var sp6 = p6.get_world_3d().direct_space_state
		for i in 40:
			var q6 := PhysicsRayQueryParameters3D.create(o6, o6 + dir6 * 35.0, W.HIT_MASK, ex6)
			q6.collide_with_areas = true
			var r6: Dictionary = sp6.intersect_ray(q6)
			if r6.is_empty() or not "actor" in r6.collider or r6.collider.actor == foe6: break
			crossed += 1; ex6.append(r6.collider.get_rid())
		var h6: Dictionary = W.cast(p6, o6, o6 + dir6 * 35.0, p6.shot_exclude(), p6.team)
		if h6.get("collider") != foe6: crowd_ok = false
		print("  crowd drop %.2f: %d teammate hitboxes on the ray, cast hit %s" % [drop, crossed, h6.get("collider")])
	check(allies6.size() == 5 and crowd_ok, "five teammates on an oblique ray do not hide the enemy behind them")

	# ---------------- every suit gets both hitboxes (G16: Role17 Santa had no HeadNub, so no hitboxes)
	var no_hit := []
	var avatars: Dictionary = load("res://game/data/db.gd").AVATARS
	for av_id in avatars:
		var rg = load("res://game/core/rig.gd").new()
		root.add_child(rg); rg.setup(avatars[av_id].Model)
		if rg.skeleton.find_bone("Bip01") < 0 or rg.skeleton.find_bone("Bip01 HeadNub") < 0: no_hit.append(av_id)
		rg.free()
	check(no_hit.is_empty(), "every suit's skeleton has Bip01 and Bip01 HeadNub for the hitboxes (missing: %s)" % [no_hit])
	var pz = current_scene.player
	var santa = get_nodes_in_group("actors").filter(func(a): return a != pz and a.team != pz.team)[0]
	santa.alive = false
	santa.change_equipment("equip_017", [santa.weapon_id], [])
	santa.alive = true; santa.set_hitboxes(true)
	for i in 3: await physics_frame
	var sh = null; var sb = null
	for h in santa.hitboxes:
		if h.head: sh = h
		else: sb = h
	var s_ok: bool = santa.hitboxes.size() == 2 and sh != null and sb != null
	if s_ok:
		var shooter_at: Vector3 = sb.global_position + Vector3(0, 0, 6)
		var hb: Dictionary = W.cast(pz, shooter_at, sb.global_position, pz.shot_exclude(), pz.team)
		var hh: Dictionary = W.cast(pz, sh.global_position + Vector3(0, 0, 6), sh.global_position, pz.shot_exclude(), pz.team)
		s_ok = hb.get("collider") == santa and not hb.get("head", true) and hh.get("collider") == santa and hh.get("head", false)
		print("  santa: body hit %s head hit %s" % [hb.get("collider"), hh.get("head")])
	check(s_ok, "SANTA CLAUS (Role17) gets a body box and a head sphere, and shots hit both")

	user_state.restore()
	print("HIT SYSTEM TEST: %s (%d failures)" % ["PASS" if failures == 0 else "FAIL", failures])
	quit(1 if failures else 0)

func _shot(name: String) -> void:
	var args := OS.get_cmdline_user_args()
	if DisplayServer.get_name() == "headless" or args.is_empty() or not args[-1].ends_with("/"): return
	DirAccess.make_dir_recursive_absolute(args[-1])
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png(args[-1].path_join(name))
