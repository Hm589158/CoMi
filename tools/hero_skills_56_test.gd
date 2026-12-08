extends SceneTree
## G7c-3 hero skills, heroes 5-6 (Engi whisperer, Pumpkin knight): weapons, hover, every active skill
## and passive in a real match against frozen bots.
## No static class types (handoff lesson 9). godot --headless --path . --script tools/hero_skills_56_test.gd [-- ar]
var failures := 0
var game
var prof
var m
var p

func check(ok: bool, message: String) -> void:
	print(("PASS " if ok else "FAIL ") + message)
	if not ok: failures += 1

func wait(t: float) -> void:
	await create_timer(t).timeout

func start_match(hero: String, lvl: int, skill := "") -> void:
	prof.reset()
	prof.level = 20
	prof.professions[hero] = {"a": lvl, "w": 0}
	prof.hero_sets[0] = {"prof": hero, "skill": skill}
	if skill != "": prof.skills[skill] = 0
	prof.set_battle_set(1)
	game.settings.map = "Map012_Net"; game.settings.mode = "Team Deathmatch"; game.settings.bots_per_team = 3; game.settings.kill_limit = 999
	game.settings.loadout = prof.battle_loadout(); game.settings.weapon = prof.battle_loadout()[0]; game.settings.secondary = ""
	game.settings.avatar = prof.battle_avatar()
	change_scene_to_file("res://game/match.tscn")
	await scene_changed
	for i in 20: await physics_frame
	m = current_scene
	p = m.player
	for x in get_nodes_in_group("actors"):
		var c = x.get_node_or_null("Controller")
		if c: c.set_physics_process(false)
		x.invuln = 0.0
	p.invuln = 0.0

func enemies() -> Array:
	return get_nodes_in_group("actors").filter(func(x): return x.team != p.team)

## Puts an enemy `dist` m in front of the player (frozen, full health).
func place(e, dist: float, side := 0.0) -> void:
	var fwd := Vector3(-sin(p.aim_yaw), 0, -cos(p.aim_yaw))
	var right := fwd.cross(Vector3.UP)
	e.alive = true; e.hp = e.max_hp; e.shield = e.max_shield; e.invuln = 0.0
	e.collision_layer = 2
	e.rig.revive(); e.visible = true
	e.global_position = p.global_position + fwd * dist + right * side
	e.velocity = Vector3.ZERO
	e.set_physics_process(false)

func park_all() -> void:
	var k := 0
	for e in enemies():
		e.set_physics_process(false)
		e.global_position = p.global_position + Vector3(200 + k * 5, 0, 200)
		k += 1

func total(e) -> float: return e.hp + e.shield

## Turns the player towards a facing where every spot ([dist, side]) has open ground and a clear line
## from the chest and both shoulders (the ghost pumpkins' start points) to the enemy's chest. The
## random spawn, plus the Flame dash's 10 m, sometimes left the player facing a wall: the pumpkin
## then rightly burst on the wall and the check failed (G24).
func face_open(spots: Array) -> void:
	var space = p.get_world_3d().direct_space_state
	var base: float = p.aim_yaw
	for n in 16:
		var yaw: float = base + n * TAU / 16.0
		var fwd := Vector3(-sin(yaw), 0, -cos(yaw))
		var right := fwd.cross(Vector3.UP)
		var ok := true
		for s in spots:
			var spot: Vector3 = p.global_position + fwd * s[0] + right * s[1]
			for from in [p.global_position + Vector3.UP * 1.2, p.global_position + Basis(Vector3.UP, yaw) * Vector3(-1.8, 1.7, -0.55),
					p.global_position + Basis(Vector3.UP, yaw) * Vector3(1.78, 1.82, -0.12)]:
				if world_hit(space, from, spot + Vector3.UP): ok = false
			if not world_hit(space, spot + Vector3.UP, spot + Vector3.DOWN * 1.5): ok = false   # ground below
			if not ok: break
		if ok:
			p.aim_yaw = yaw; p.rotation.y = yaw
			return
	print("NOTE no open facing found; keeping the spawn facing")

## A ray against the map only (fighters and their hit boxes skipped).
func world_hit(space, from: Vector3, to: Vector3) -> bool:
	var q := PhysicsRayQueryParameters3D.create(from, to)
	var ex: Array[RID] = []
	for i in 12:
		q.exclude = ex
		var hit: Dictionary = space.intersect_ray(q)
		if hit.is_empty(): return false
		var c = hit.collider
		if c.is_in_group("actors") or c.get("actor") != null:
			ex.append(hit.rid); continue
		return true
	return false

func aim_at(e) -> void:
	p.aim_from = p.eye(); p.aim_to = e.global_position + Vector3.UP

func _init() -> void:
	await process_frame
	if OS.get_cmdline_user_args().has("ar"):
		TranslationServer.set_locale("ar")
		root.set_layout_direction(Window.LAYOUT_DIRECTION_RTL)
	game = root.get_node("Game")
	prof = root.get_node("Profile")
	# ---------------- Engi whisperer
	await start_match("5", 6)
	park_all()
	check(p.hero.count() == 2 and p.hero.slots[0].type == "108" and p.hero.slots[1].type == "109", "Engi Lv 6: Assault (button 2) + Transform (button 3)")
	var w = p.weapon
	check(w.protoss and w.mag == 5 and w.ammo <= 1, "Engi tracer: 5 charges, starts empty (%d)" % w.ammo)
	w.ammo = 0; w._restore_t = 0.0
	await wait(0.9)
	check(w.ammo == 1, "one charge every 0.8 s")
	var e = enemies()[0]
	face_open([[14.0, 0.0]])
	place(e, 14.0)
	aim_at(e)
	w._lock_frame = 0
	await wait(0.4)
	check(w.lock_target == e, "the aimed enemy is locked")
	w.ammo = 5
	var t0: float = total(e)
	p.trigger = true
	await wait(0.1)
	p.trigger = false
	await wait(0.4)
	check(w.ammo == 0, "one shot fires every stored charge")
	await wait(1.2)
	var dealt: float = t0 - total(e)
	check(dealt >= 110.0 * 4.0 or not e.alive, "5 homing bullets hit the target with the Lv 2 stack (%.0f)" % dealt)
	# Assault
	w.ammo = 0; w._restore_t = 0.0
	p.shield = p.max_shield
	check(p.use_skill_button(1), "Assault used")
	check(p.shield == 0.0, "Assault breaks the own shield")
	await wait(0.75)
	check(w.ammo >= 4, "energy six times faster (%d charges in 0.75 s)" % w.ammo)
	# hover
	var y0: float = p.global_position.y
	p.jump_request = true
	await wait(1.2)
	check(p.hero.hover == "glide" and p.global_position.y > y0 + 3.0, "jump: rises and glides (%.1f m up)" % (p.global_position.y - y0))
	var y1: float = p.global_position.y
	await wait(1.0)
	check(absf(p.global_position.y - y1) < 0.05, "gliding holds altitude")
	check(not p.hero.can_use(1), "hero skills blocked while gliding")
	p.jump_request = true
	await wait(2.0)
	check(p.hero.hover == "" and p.is_on_floor(), "second press lands")
	# Transform (not while Assault's 5 s run)
	while p.hero.assault_t > 0.0: await wait(0.1)
	p.hero._t += 30.0
	park_all()
	e = enemies()[1]
	face_open([[9.0, 0.0], [12.0, 0.0]])
	place(e, 9.0)
	aim_at(e)
	await wait(0.1)
	var hp0: float = p.hp
	check(p.use_skill_button(2), "Transform used")
	p.shield = 0.0
	p.take_damage(100.0, e, false, "test")
	check(is_equal_approx(p.hp, hp0), "Transform: immune to damage")
	check(p.hero.blocks_fire(), "cannot fire while transformed")
	t0 = total(e)
	await wait(3.0 + 0.47 + 2.0)   # thrown at 3.47 s, bursts 0.5 / 1.5 s later at 4 / 12 m
	check(t0 - total(e) > 300.0 or not e.alive, "energy cannon bursts hit the enemy (%.0f)" % (t0 - total(e)))
	# ---------------- Pumpkin knight
	await start_match("6", 6)
	park_all()
	check(p.hero.count() == 2 and p.hero.slots[0].type == "110" and p.hero.slots[1].type == "111", "Pumpkin knight Lv 6: Flame dash + Pumpkin Missile")
	e = enemies()[0]
	face_open([[12.0, 0.0]])
	place(e, 12.0)
	await wait(0.1)   # let the physics server see the moved enemy before the doll's ray
	var start: Vector3 = p.global_position
	t0 = total(e)
	check(p.use_skill_button(1), "Flame dash used")
	await wait(1.5)
	var moved: float = Vector2(p.global_position.x - start.x, p.global_position.z - start.z).length()
	check(moved > 8.0 and p.rig.visible and p.hero.busy == "", "dashed %.1f m to the doll and reappeared" % moved)
	check(t0 - total(e) > 100.0 or not e.alive, "doll explosion (type 8) hit the enemy (%.0f)" % (t0 - total(e)))
	# missiles
	park_all()
	var es: Array = enemies()
	face_open([[8.0, -3.0], [9.0, 3.0]])
	place(es[0], 8.0, -3.0)
	place(es[1], 9.0, 3.0)
	var a0: float = total(es[0]); var b0: float = total(es[1])
	p.hero._t += 30.0
	check(p.use_skill_button(2), "Pumpkin Missile used")
	check(p.hero.pumpkins.size() == 2, "two ghost pumpkins")
	await wait(1.0 + 1.2 + 1.5)
	check(a0 - total(es[0]) > 100.0 or not es[0].alive, "pumpkin 1 exploded on enemy 1 (%.0f)" % (a0 - total(es[0])))
	check(b0 - total(es[1]) > 100.0 or not es[1].alive, "pumpkin 2 exploded on enemy 2 (%.0f)" % (b0 - total(es[1])))
	p.hero.slots[0].last = p.hero._t
	p.on_kill()
	check(p.hero.ready(0), "Pumpkin knight Lv 6: a kill resets the hero skills")
	prof.reset()
	game.settings.mode = "Team Deathmatch"; game.settings.map = "Map010_Net"
	game.settings.avatar = prof.avatar; game.settings.loadout = prof.loadout(); game.settings.weapon = prof.loadout()[0]; game.settings.secondary = ""
	game.save_profile()
	print("HERO SKILLS 5-6 TEST: %s (%d failures)" % ["PASS" if failures == 0 else "FAIL", failures])
	quit(1 if failures else 0)
