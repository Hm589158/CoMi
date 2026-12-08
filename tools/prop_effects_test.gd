extends SceneTree
## G9b accessory effects in a match (Player.KillOther, set bonuses, Death Scythe / acid marks,
## JingJu, pets, kill-combo window). Time is stepped by calling the effect ticks directly.
##   godot --headless --path . --script tools/prop_effects_test.gd
var fails := 0
var p
var e
var out_dir := ""

func shot(name: String) -> void:
	if out_dir == "" or DisplayServer.get_name() == "headless": return
	for i in 8: await process_frame
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png(out_dir + name)
	print("shot ", name)

func expect(c: bool, w: String) -> void:
	print(("PASS " if c else "FAIL ") + w)
	if not c: fails += 1

## Wear `list` as if it had been equipped from the start (fresh stacks, base max HP).
func wear(list: Array) -> void:
	var fx = p.prop_fx
	fx.on_death()
	p.props = list
	fx.props = list
	fx.clown_roll = -1
	p.alive = true; p.hp = p.max_hp; p.shield = p.max_shield; p.invuln = 0.0

func step(fx, secs: float) -> void:
	var t := 0.0
	while t < secs:
		fx._physics_process(0.1); t += 0.1

func revive_enemy(at: Vector3) -> void:
	e.alive = true; e.max_hp = 1000.0; e.hp = 1000.0; e.shield = 100.0; e.max_shield = 100.0; e.invuln = 0.0
	e.rig.revive(); e.visible = true
	e.set_physics_process(false)
	e.global_position = at

func _init() -> void:
	await process_frame
	for a in OS.get_cmdline_user_args(): if a.ends_with("/"): out_dir = a
	if out_dir != "" and not out_dir.begins_with("/"): out_dir = ProjectSettings.globalize_path("res://" + out_dir)
	if out_dir != "": DirAccess.make_dir_recursive_absolute(out_dir)
	if OS.get_cmdline_user_args().has("ar"):
		TranslationServer.set_locale("ar")
		root.set_layout_direction(Window.LAYOUT_DIRECTION_RTL)
	var prof = root.get_node("Profile")
	var game = root.get_node("Game")
	# keep the real saved profile: the test resets it, and puts it back byte for byte at the end
	var had_save := FileAccess.file_exists(prof.PATH)
	var save_bytes: PackedByteArray = FileAccess.get_file_as_bytes(prof.PATH) if had_save else PackedByteArray()
	var saved := {}
	for k in ["map", "mode", "bots_per_team", "kill_limit", "loadout", "weapon", "secondary", "avatar"]: saved[k] = game.settings.get(k)
	prof.reset()
	prof.crystal = 9999
	prof.buy_prop("2"); prof.equip_prop("2", 0)
	game.settings.map = "Map012_Net"; game.settings.mode = "Team Deathmatch"; game.settings.bots_per_team = 1; game.settings.kill_limit = 999
	game.settings.loadout = ["weapon_001"]; game.settings.weapon = "weapon_001"; game.settings.avatar = "epuip_002"
	change_scene_to_file("res://game/match.tscn")
	await scene_changed
	for i in 20: await physics_frame
	var m = current_scene
	p = m.player
	for x in get_nodes_in_group("actors"):
		var c = x.get_node_or_null("Controller")
		if c: c.set_physics_process(false)
		if x != p: e = x
	var fx = p.prop_fx
	expect(fx != null and e.prop_fx == null, "the player with an accessory gets PropEffects, the bot none")
	var base_hp: float = p.max_hp
	var base_crit: float = p.crit_chance()

	# ---------------------------------------------------------------- kill stacks
	wear(["2"])
	for i in 3: p.on_kill(null)
	expect(is_equal_approx(fx.damage_mul(), 1.15) and is_equal_approx(p.crit_chance(), base_crit + 0.03), "Scary Mask: 3 kills -> damage x1.15, crit +3 %")
	expect(is_equal_approx(p.out_damage_mul(), 1.15 * (1.0 + p.tv("1002") if p.shield <= 0.0 else 1.0)), "the stacks reach every weapon through out_damage_mul")
	fx.on_death()
	expect(fx.damage_mul() == 1.0 and is_equal_approx(p.crit_chance(), base_crit), "death clears the stacks")
	wear(["24"])
	for i in 3: p.on_kill(null)
	expect(fx.damage_mul() == 1.0, "Death Mask alone: stacks gather but do not count (not in the original lists)")
	wear(["9"])
	p.on_kill(null)
	expect(fx.damage_mul() == 1.0 and is_equal_approx(p.crit_chance(), base_crit + 0.01), "Mime: crit stacks only (CalcCritProbability list)")

	# ---------------------------------------------------------------- set bonuses
	wear(["35", "36"])
	p.hp = 100.0
	for i in 6: p.on_kill(null)
	expect(is_equal_approx(p.max_hp, base_hp + 350.0), "Devil suit: +70 max HP per kill, capped at +350 (%.0f)" % (p.max_hp - base_hp))
	expect(p.hp > 100.0 + 69.0, "Devil suit heals 70 per kill")
	fx.on_death()
	expect(is_equal_approx(p.max_hp, base_hp), "death removes the Devil max HP")
	wear(["20", "42"])
	p.on_kill(null)
	expect(is_equal_approx(p.max_hp, base_hp + 50.0), "Bear suit: +50 max HP per kill")
	wear(["33", "34"])
	var rolls := {}
	for i in 30:
		p.hp = 10.0
		p.on_kill(null)
		rolls[fx.clown_roll] = true
		if fx.clown_roll == 0 and is_equal_approx(p.hp, 10.0 + 0.2 * p.max_hp): rolls["healed"] = true
	expect(rolls.has(0) and rolls.has(1) and rolls.has(2), "Clown suit rolls heal / damage / speed")
	expect(rolls.has("healed"), "Clown heal roll: +20 % of max HP")
	wear(["33", "34"])
	while fx.clown_roll != 2: p.on_kill(null)
	expect(is_equal_approx(fx.speed_mul(), 1.5), "Clown speed roll: +50 % move speed")
	step(fx, 5.1)
	expect(fx.speed_mul() == 1.0, "...for 5 s")
	wear(["39", "40"])
	p.on_kill(null)
	expect(is_equal_approx(fx.crit_bonus(), 0.3 + 0.01), "Pirate suit: crit +30 % after a kill")
	step(fx, 6.1)
	expect(is_equal_approx(fx.crit_bonus(), 0.01), "...for 6 s")
	wear(["22", "43"])
	p.on_kill(null)
	expect(is_equal_approx(fx.damage_mul(), 1.05 * 1.3), "Xmas tree suit: damage +30 % for 6 s")
	wear(["44", "45"])
	p.on_kill(null)
	var hp0: float = p.hp + p.shield
	p.take_damage(100.0, e, false, "weapon_001")
	expect(is_equal_approx(hp0 - (p.hp + p.shield), 20.0), "Yeti suit: damage taken x0.2 for 5 s (%.0f)" % (hp0 - p.hp - p.shield))
	wear(["37", "38"])
	revive_enemy(p.global_position + Vector3(0, 0, -5))
	p.on_kill(null)
	p.hp = 100.0
	e.take_damage(p.handle_hit(80.0, false)[0], p, false, "weapon_001")
	expect(is_equal_approx(p.hp, 100.0 + 80.0 * (1.0 + fx.dmg_stack)), "Ghost suit: heals by the damage dealt (with its kill stack) for 6 s")
	step(fx, 6.1)
	p.hp = 100.0
	e.take_damage(p.handle_hit(80.0, false)[0], p, false, "weapon_001")
	expect(is_equal_approx(p.hp, 100.0), "...and stops after 6 s")

	# ---------------------------------------------------------------- JingJu
	wear(["47", "48"])
	fx.on_spawn()
	step(fx, 6.9)
	expect(fx.damage_mul() == 1.0, "JingJu: nothing during the 7 s revival protection")
	step(fx, 0.2)
	expect(is_equal_approx(fx.damage_mul(), 2.0) and is_equal_approx(p.max_hp, base_hp + 300.0), "JingJu suit: damage +100 % and max HP +300 when it ends")
	step(fx, 5.1)
	expect(fx.damage_mul() == 1.0 and is_equal_approx(p.max_hp, base_hp), "...for 5 s")

	# ---------------------------------------------------------------- marks on the body
	wear(["24", "25"])
	revive_enemy(p.global_position + Vector3(4, 0, 0))
	p.on_kill(e)
	var marks = p.world.find_children("*", "PropMark", true, false)
	expect(marks.size() == 1 and marks[0].kind == "death", "Death suit: a Death Scythe hangs on the body")
	if out_dir != "":
		marks[0].global_position = p.global_position + (-p.global_basis.z) * 4.0 + Vector3.UP * 1.2
		await shot("prop_death_mark.png")
	p.hp = 100.0
	marks[0].global_position = p.global_position + Vector3.UP * 0.7
	marks[0]._physics_process(0.1)
	expect(is_equal_approx(p.hp, 100.0 + p.max_hp * 0.1) and is_equal_approx(fx.damage_mul(), 1.3), "touching it heals 10 % and gives +30 % damage")
	await process_frame
	wear(["26", "27"])
	revive_enemy(p.global_position + Vector3(4, 0, 0))
	p.on_kill(e)
	marks = p.world.find_children("*", "PropMark", true, false).filter(func(x): return x.kind == "acid")
	expect(marks.size() == 1, "Franken suit: an acid bomb hangs on the body")
	if out_dir != "":
		e.global_position = p.global_position + Vector3(0, -60, 0)   # out of the bomb's reach while the frames run
		marks[0].global_position = p.global_position + (-p.global_basis.z) * 4.0 + Vector3.UP * 1.2
		await shot("prop_acid_mark.png")
	revive_enemy(marks[0].global_position - Vector3.UP * 0.7)
	marks[0]._physics_process(0.1)
	expect(is_equal_approx(e.hp, 800.0) and is_equal_approx(e.shield, 100.0), "an enemy touching it takes 20 %% of max HP through the shield (%.0f)" % e.hp)
	wear(["32"])
	p.on_kill(e)
	expect(p.world.find_children("*", "PropMark", true, false).any(func(x): return x.kind == "angel"), "Mighty wings: the tombstone drops on the body")

	# ---------------------------------------------------------------- pets
	prof.buy_prop("23")
	wear(["23"])
	p.rig.mount_props(["23"])
	revive_enemy(p.global_position + Vector3(0, 0, -8))
	var before: int = p.world.find_children("*", "Projectile", true, false).size()
	fx._pet_tick(4.9)
	expect(p.world.find_children("*", "Projectile", true, false).size() == before, "Wasp Detector waits 5 s")
	fx._pet_tick(0.2)
	var shots = p.world.find_children("*", "Projectile", true, false)
	expect(shots.size() == before + 1 and shots[shots.size() - 1].damage == 200.0, "then shoots the nearest enemy within 30 m for 200")
	var e_hp: float = e.hp + e.shield
	await shot("prop_pet_shot.png")
	for i in 40: await physics_frame
	expect(is_equal_approx(e_hp - (e.hp + e.shield), 200.0), "the robot's bullet hits for a flat 200 (%.0f)" % (e_hp - e.hp - e.shield))
	wear(["46"])
	p.rig.mount_props(["46"])
	p.hp = 100.0
	fx._elf_tick(5.1)
	expect(is_equal_approx(p.hp, 100.0 + p.max_hp * 0.15), "Santa's Helper heals 15 % every 5 s")

	# ---------------------------------------------------------------- Codex review fixes
	# Ghost heals from the outgoing damage, before the target's own reductions (cloak x0.3 here)
	wear(["37", "38"])
	revive_enemy(p.global_position + Vector3(0, 0, -5))
	p.on_kill(null)
	e.cloaked = true
	p.hp = 100.0
	e.take_damage(p.handle_hit(80.0, false)[0], p, false, "weapon_001")
	e.cloaked = false
	expect(is_equal_approx(p.hp, 100.0 + 80.0 * (1.0 + fx.dmg_stack)), "Ghost heals the full outgoing hit on a cloaked target (%.0f)" % (p.hp - 100.0))
	fx._buff("dmg", 1.0, 5.0)
	p.hp = 100.0
	e.take_damage(p.handle_hit(80.0, false)[0], p, false, "weapon_001")
	expect(is_equal_approx(p.hp, 100.0 + 80.0 * (1.0 + fx.dmg_stack)), "Ghost heals before the temporary x2 buff, after the kill stack (%.0f)" % (p.hp - 100.0))
	# ...only on its own weapon hits (HandleHitInfo): not bleed, pets or skills; and also on a hit the
	# target dodges or is protected from, since HandleHitInfo runs before the target's OnHit
	fx._buffs.clear()
	p.hp = 100.0
	for w in ["weapon_014_bleed", "prop_pet", "skill_3"]: e.take_damage(50.0, p, false, w)
	expect(is_equal_approx(p.hp, 100.0), "Ghost: no healing from bleed, pet or skill damage")
	# a hitscan shot runs HandleHitInfo on the shooter before the target's OnHit, so a hit on an
	# invulnerable target still heals; a rocket splashing several enemies heals once
	e.invuln = 1.0
	p.weapon._apply_hit({"collider": e, "position": e.global_position + Vector3.UP * 0.5, "normal": Vector3.UP}, 50.0)
	e.invuln = 0.0
	expect(p.hp > 100.0, "Ghost: a weapon hit on a protected target still heals (%.0f)" % (p.hp - 100.0))
	p.hp = 100.0
	var rk2 = load("res://game/core/projectile.gd").new()
	rk2.shooter = p; rk2.damage = 60.0; rk2.splash = 4.0; rk2.weapon_id = "weapon_005"
	p.world.add_child(rk2)
	rk2.snap()
	var once: float = p.hp - 100.0
	var crowd = []
	for x in get_nodes_in_group("actors"): if x.team != p.team: crowd.append(x)
	rk2._explode(e.global_position + Vector3.UP * 0.7, Vector3.UP, null)
	expect(once >= 60.0 and is_equal_approx(p.hp - 100.0, once), "Ghost: a rocket heals once at launch, not per splash victim (%.0f)" % once)
	# the accessory damage buffs reach the knife and splash damage too
	wear(["47", "48"])
	fx._buff("dmg", 1.0, 5.0)
	p.loadout_ids = ["weapon_007"]
	p.equip("weapon_007")
	for i in 3: await physics_frame
	revive_enemy(p.global_position + (-p.global_basis.z) * 1.5)
	var kw = p.weapon
	var top: float = float(kw.data.AttrDMG) * kw.upgrade_mul * (1.0 + float(kw.data.DMGMaxRangePer))
	var k_hp: float = e.hp + e.shield
	kw._melee()
	expect(k_hp - (e.hp + e.shield) > top, "knife hit under x2 beats the best unbuffed roll (%.0f > %.0f)" % [k_hp - e.hp - e.shield, top])
	revive_enemy(p.global_position + Vector3(0, 0, -6))
	var pr = load("res://game/core/projectile.gd").new()
	pr.shooter = p; pr.damage = 100.0; pr.splash = 3.0; pr.weapon_id = "weapon_005"
	p.world.add_child(pr)
	var s_hp: float = e.hp + e.shield
	pr._explode(e.global_position + Vector3.UP * 0.7, Vector3.UP, null)
	expect(is_equal_approx(s_hp - (e.hp + e.shield), 200.0), "splash doubled by the damage buff (%.0f)" % (s_hp - e.hp - e.shield))
	var bp = load("res://game/core/projectile.gd").new()
	bp.shooter = p; bp.damage = 100.0; bp.weapon_id = "weapon_053"; bp.time_bomb = true
	p.world.add_child(bp)
	var wall := StaticBody3D.new()
	p.world.add_child(wall)
	bp._explode(p.global_position + Vector3(0, 0, -30), Vector3.UP, wall)
	var bombs = p.world.find_children("*", "TimeBomb", true, false)
	expect(bombs.size() > 0 and is_equal_approx(bombs[bombs.size() - 1].damage, 200.0), "COURTROOM bomb keeps the damage buff from when it was planted")
	for b in bombs: b.queue_free()
	# Ghost + bomb: HandleHitInfo heals once, pre-buff, when the bomb is planted; the explosion only
	# hurts (OnHit). A damage buff expiring or starting between planting and the blast changes nothing.
	for expire in [true, false]:
		wear(["37", "38"])
		fx.ghost_t = 6.0
		if expire: fx._buff("dmg", 1.0, 0.1)
		revive_enemy(p.global_position + Vector3(0, 0, -30))
		p.hp = 100.0
		var gb = load("res://game/core/projectile.gd").new()
		gb.shooter = p; gb.damage = 100.0; gb.weapon_id = "weapon_053"; gb.time_bomb = true
		p.world.add_child(gb)
		gb._explode(e.global_position + Vector3.UP * 0.7, Vector3.UP, wall)
		var tb = p.world.find_children("*", "TimeBomb", true, false).back()
		tb.set_physics_process(false)
		var planted: float = p.hp - 100.0
		if expire: step(fx, 0.2)
		else: fx._buff("dmg", 1.0, 5.0)
		fx.ghost_t = 6.0
		tb.explode()
		expect(is_equal_approx(planted, 100.0) and is_equal_approx(p.hp - 100.0, 100.0) and e.hp + e.shield < 1100.0,
			"Ghost + COURTROOM bomb: heals 100 once when planted (buff %s after planting), not again at the blast (%.0f / %.0f, enemy %.0f)" % ["expiring" if expire else "starting", planted, p.hp - 100.0, e.hp + e.shield])
	# a COURTROOM shot that expires in the air runs no HandleHitInfo (no Ghost heal)
	wear(["37", "38"])
	fx.ghost_t = 6.0
	p.hp = 100.0
	var air = load("res://game/core/projectile.gd").new()
	air.shooter = p; air.damage = 100.0; air.weapon_id = "weapon_053"; air.time_bomb = true
	p.world.add_child(air)
	air._expired = true
	air._explode(p.global_position + Vector3(0, 30, 0), Vector3.UP, null)
	expect(is_equal_approx(p.hp, 100.0), "COURTROOM shot into the sky: no Ghost heal")
	wall.queue_free()
	# projectile weapons roll the (accessory-boosted) crit when they fire, like HandleHitInfo
	wear(["2"])
	fx.crit_stack = 1.0
	p.loadout_ids = ["weapon_005"]; p.equip("weapon_005")
	for i in 3: await physics_frame
	p.weapon._spawn_projectile(-p.global_basis.z)
	var rk = p.world.find_children("*", "Projectile", true, false).back()
	expect(is_equal_approx(rk.crit_mul, 1.0 + p.crit_ratio()), "rocket rolls the crit at launch with crit stacks (x%.2f)" % rk.crit_mul)
	rk.queue_free()
	# ...and keep the buffs they left with: a damage buff ending in flight changes nothing
	fx._buff("dmg", 1.0, 5.0)
	p.weapon._spawn_projectile(-p.global_basis.z)
	var rk3 = p.world.find_children("*", "Projectile", true, false).back()
	var at_launch: float = rk3.snap_damage
	fx._buffs.clear()
	expect(is_equal_approx(at_launch, rk3.damage * rk3.crit_mul * 2.0 * (1.0 + fx.dmg_stack)) and rk3.snap_damage == at_launch, "rocket damage is fixed at launch (x2 buff kept after it ends)")
	rk3.queue_free()
	# the Engi volley shares one HandleHitInfo
	p.loadout_ids = ["weapon_068"]; p.equip("weapon_068")
	for i in 3: await physics_frame
	var pw = p.weapon
	pw.ammo = 3
	var tm := Timer.new()
	p.add_child(tm)
	var before_v: int = p.world.find_children("*", "Projectile", true, false).size()
	pw._protoss_shoot(tm, pw._attack_id)
	var vol = p.world.find_children("*", "Projectile", true, false).slice(before_v)
	expect(vol.size() == 3 and vol.all(func(x): return x.snap_damage == vol[0].snap_damage and x.crit_mul == 1.0 + p.crit_ratio()), "Engi volley: one crit roll (100 %) shared by all charges")
	for x in vol: x.queue_free()
	# ordinary knives roll the crit too
	p.loadout_ids = ["weapon_007"]; p.equip("weapon_007")
	for i in 3: await physics_frame
	revive_enemy(p.global_position + (-p.global_basis.z) * 1.5)
	var kw2 = p.weapon
	var low: float = float(kw2.data.AttrDMG) * kw2.upgrade_mul * (1.0 + float(kw2.data.DMGMinRangePer)) * (1.0 + p.crit_ratio())
	var kh: float = e.hp + e.shield
	kw2._melee()
	expect(kh - (e.hp + e.shield) >= low * 0.999, "knife hit crits with 100 %% crit stacks (%.0f >= %.0f)" % [kh - e.hp - e.shield, low])
	fx.crit_stack = 0.0
	p.loadout_ids = ["weapon_001"]; p.equip("weapon_001")
	# suit HP scales with the Death-Resistant max-HP talent like CalcMaxHp
	var tal: Dictionary = p.talents.duplicate()
	p.talents = {"1001": 10}
	var sc: float = p.max_hp_scale()
	wear(["35", "36"])
	var mh: float = p.max_hp
	p.on_kill(null)
	expect(sc > 1.0 and is_equal_approx(p.max_hp - mh, 70.0 * sc), "Devil +70 scaled by Death-Resistant (+%.1f)" % (p.max_hp - mh))
	fx.on_death()
	expect(is_equal_approx(p.max_hp, mh), "...and removed exactly on death")
	p.talents = tal

	# ---------------------------------------------------------------- kill combo window
	expect(p.kill_break_time() == 9.0, "combo window 9 s")
	p.props = ["1"]
	expect(p.kill_break_time() == 14.0, "Flame Mask: +5 s")
	p.props = ["1", "30", "31"]
	expect(p.kill_break_time() == 19.0, "Warrior suit: +5 s more")
	p.props = []
	p.streak = 0; p.combo_left = 0.0
	m._on_died(e, p, "weapon_001", false); e.alive = true
	m._on_died(e, p, "weapon_001", false); e.alive = true
	expect(p.streak == 2, "two kills inside the window: double kill")
	p.combo_left = 0.0
	m._on_died(e, p, "weapon_001", false)
	expect(p.streak == 1, "a kill after the window starts a new streak")

	prof.reset()   # leave the saved profile and settings as they were
	if had_save:
		var f := FileAccess.open(prof.PATH, FileAccess.WRITE)
		f.store_buffer(save_bytes)
		f.close()
		prof.load_data()
	elif FileAccess.file_exists(prof.PATH):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(prof.PATH))   # there was no save before
	for k in saved: game.settings.set(k, saved[k])
	print("PROP EFFECTS TEST: %s (%d failures)" % ["PASS" if fails == 0 else "FAIL", fails])
	quit(1 if fails else 0)
