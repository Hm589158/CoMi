extends SceneTree
## G25 Zombies Z9 (Extended edition, Map011 Spaceport): THE OVERLORD, the final boss of round 20 the
## owner asked for. The Engi hero as a crimson flying demon (Blender parts on its bones, a recoloured
## skin), three phases with their own attacks (bolts and dives; bolt fans, meteors, summons; a
## sweeping laser and shockwave rings), immune while it rises and changes phase, not killed by
## Insta-Kill or the Nuke; its fall does not end the run, and makes everyone in the squad its slayer:
## each run then starts with 30000 points and every perk, kept (but Second Wind) on going down.
## No static class types (handoff lesson 9).
##   godot --headless --path . --script tools/zombies_z9_test.gd
var failures := 0
var m
var zm
var p
var ov
var prof

func check(ok: bool, message: String) -> void:
	print(("PASS " if ok else "FAIL ") + message)
	if not ok: failures += 1

func wait(t: float) -> void:
	await create_timer(t).timeout

func start_match(squad: int) -> bool:
	var game = root.get_node("Game")
	game.settings.zombie_squad = squad
	game.settings.map = "Map011_Net"; game.settings.mode = "Zombies"
	game.settings.loadout = prof.battle_loadout(); game.settings.weapon = prof.battle_loadout()[0]; game.settings.secondary = ""
	game.settings.avatar = prof.battle_avatar()
	change_scene_to_file("res://game/match.tscn")
	await scene_changed
	for i in 20: await physics_frame
	m = current_scene
	zm = m.zombies
	if zm == null: return false
	p = m.player
	ov = zm.overlord
	return true

## The player's health as a big pool (a hit takes at most 80 % of the max: Zombie.hit_on).
func sturdy() -> void:
	p.invuln = 0.0
	p.max_hp = 1e5; p.hp = 1e5
	p.shield = 0.0   # (its armour would soak the small hits)

func _init() -> void:
	await process_frame
	seed(909)
	var user_state = load("res://tools/test_state.gd").new(self)
	user_state.reset_fixture()
	prof = root.get_node("Profile")
	load("res://game/core/edition.gd").force(1)
	prof.zombie_overlord = false
	if not await start_match(1):
		check(false, "Zombies did not start"); _finish(user_state); return
	p.invuln = 1e9
	p.get_node("Controller").process_mode = Node.PROCESS_MODE_DISABLED
	var KINDS = zm.KINDS
	# ---------------- the body
	check(ov != null and ov == zm.zombies[-1] and not ov in zm._pool and not ov.alive and ov.kind != "boss",
		"THE OVERLORD is made at setup, last of the zombies, out of the pool, parked")
	check(zm.points == zm.START_POINTS and zm.stations.perks.is_empty(), "no slayer yet: %d points, no perks" % zm.points)
	var rig = ov.rig
	check(rig.model == "Role20" and rig.suffix == "_Protoss", "it is the Engi (Role20) and plays its _Protoss clips")
	var red := 0
	for mi in rig.skeleton.get_children():
		if mi is MeshInstance3D and mi.material_override is ShaderMaterial and String(mi.material_override.get_shader_parameter("main_tex").resource_path).ends_with("_overlord.png"): red += 1
	check(red >= 2, "%d of its meshes wear the crimson skin" % red)
	var on := {}
	for part in rig.parts: on[String(part.get_parent().bone_name)] = int(on.get(String(part.get_parent().bone_name), 0)) + 1
	check(rig.parts.size() >= 30 and int(on.get("Bip01 Head", 0)) >= 20 and on.has("Bip01 L UpperArm") and on.has("Bip01 R UpperArm") and on.has("Bip01 Spine1"),
		"%d monster parts ride its bones %s" % [rig.parts.size(), on])
	var halo = rig.parts.filter(func(q): return q.name == "Head_HaloGem")
	var head_y: float = rig.skeleton.get_bone_global_pose(rig.skeleton.find_bone("Bip01 Head")).origin.y
	check(not halo.is_empty() and (rig.skeleton.global_transform.affine_inverse() * halo[0].global_transform * halo[0].mesh.get_aabb().get_center()).y > head_y + 0.4,
		"the thorned halo crowns its head")
	check(rig.parts.filter(func(q): return String(q.name).begins_with("Head_Horn") or String(q.name).begins_with("Head_Fang")).is_empty(),
		"no horns or white fangs (the owner's reference)")
	# ---------------- round 20
	zm.round_no = KINDS.OVERLORD_ROUND - 1
	zm.state = zm.BREAK; zm.state_t = 0.0
	await physics_frame
	await process_frame
	check(zm.round_no == KINDS.OVERLORD_ROUND and zm._bosses_left == 0 and zm._overlord_t > 0.0 and zm.to_spawn == int(zm.crew_count(20) * zm.OVERLORD_HORDE),
		"round 20: no BEHEMOTHs, half the horde (%d), THE OVERLORD due in %.1f s" % [zm.to_spawn, zm._overlord_t])
	zm.to_spawn = 0
	zm._overlord_t = 0.01
	await wait(0.2)
	check(ov.alive and ov.kind == "overlord" and zm.boss() == ov, "it rises, and the HUD bar is its own")
	check(is_equal_approx(ov.max_hp, KINDS.overlord_hp(20) * zm.boss_scale()) and ov.max_hp > KINDS.boss_hp(20) * zm.boss_scale() * 5.0,
		"its health: %.0f (x%.0f a BEHEMOTH's)" % [ov.max_hp, ov.max_hp / (KINDS.boss_hp(20) * zm.boss_scale())])
	check(KINDS.KINDS.overlord.size == ov.BIG and ov.BIG >= 2.5 and is_equal_approx(ov.rig.scale.x, ov.size) and ov.size >= ov.MIN_SIZE,
		"it is a giant (x%.2f, %.1f m tall)" % [ov.size, ov.size * ov.TALL])
	var hp0: float = ov.hp
	ov.take_damage(5000.0, p, false, "weapon_001")
	check(ov.immune() and ov.hp == hp0, "immune while it rises")
	await wait(ov.RISE + 1.5)
	var above: float = ov.global_position.y - ov._floor_y
	check(above > 0.6 and not ov.is_on_floor(), "it flies: feet %.2f m over the floor (altitude %.2f)" % [above, ov.altitude()])
	# Z10: under a low ceiling it hunches, its head under it; back in a hall it grows again
	var fy: float = ov._floor_y
	ov._ceil_y = fy + 5.0
	for i in 240: ov._fit(1.0 / 60.0)
	var low: float = ov.size
	check(low < ov.BIG - 0.15 and low >= ov.MIN_SIZE and fy + ov.altitude() + ov.TALL * low < fy + 5.0,
		"under a 5 m ceiling it hunches to x%.2f (head %.2f m up)" % [low, ov.altitude() + ov.TALL * low])
	ov._ceil_y = fy + 30.0
	for i in 240: ov._fit(1.0 / 60.0)
	check(is_equal_approx(ov.size, ov.BIG) and is_equal_approx(ov.rig.scale.x, ov.BIG), "back in a hall it is x%.2f again" % ov.size)
	ov._probe = 0
	var hud = zm.hud_node
	await process_frame
	check(hud._boss_name.visible and hud._boss_name.text.begins_with(KINDS.OVERLORD_NAME) and hud._boss_name.text.ends_with("PHASE 1"), "HUD: %s" % hud._boss_name.text)
	# ---------------- not a pushover
	zm.powerups.timers["insta"] = 10.0
	check(zm.damage_to_zombie(ov, 100.0, "weapon_001") < ov.hp, "Insta-Kill does not kill it")
	zm.powerups.timers["insta"] = 0.0
	zm.nuke(0)
	await wait(1.2)
	check(ov.alive, "nor does the Nuke")
	ov._next = 1e9   # the test drives its attacks
	ov._end_act()
	# ---------------- phase 1: bolts, dive
	sturdy()
	ov.target = p
	ov._start("bolts", p)
	await wait(2.0)
	check(p.hp < 1e5, "bolts: it shoots the player (%.0f)" % (1e5 - p.hp))
	sturdy()
	ov._start("dive", p)
	await wait(3.5)
	check(p.hp < 1e5, "dive: it swoops and slams (%.0f)" % (1e5 - p.hp))
	var pcn = p.get_node("Controller")
	pcn.shake(0.0)
	ov._slam_fx(p.global_position)
	check(pcn._shake > 0.5, "the slam shakes the player's view (%.2f)" % pcn._shake)
	# ---------------- phase 2
	ov.hp = ov.max_hp * 0.6 + 10.0
	ov.take_damage(50.0, p, false, "weapon_001")
	check(ov.phase == 2 and ov.immune() and ov._shift > 0.0, "below 66 %%: phase 2, immune while it changes (%s)" % ov.PHASE_NAMES[1])
	var hp2: float = ov.hp
	ov.take_damage(5000.0, p, false, "weapon_001")
	check(ov.hp == hp2, "no damage during the change")
	await wait(ov.SHIFT + 0.5)
	check(not ov.immune(), "then it can be hurt again")
	ov._next = 1e9; ov._end_act()
	sturdy()
	ov._start("meteors", p)
	await wait(0.6)
	var marks: int = ov._marks.size()
	await wait(ov.METEOR_WAIT + 1.5)
	check(marks >= 5 and ov._marks.is_empty() and p.hp < 1e5, "meteors: %d marks, they land on the player (%.0f)" % [marks, 1e5 - p.hp])
	var before: int = zm.alive_count()
	var left: int = zm.to_spawn
	ov._summon_cd = 0.0
	ov._start("summon", p)
	await wait(1.4)
	check(zm.alive_count() > before and zm.to_spawn == left, "summon: it calls %d of the dead (not counted against the round)" % (zm.alive_count() - before))
	for z in zm.zombies:
		if z.alive and z != ov: z.take_damage(z.hp + 1.0, null, false, "test")
	sturdy()
	ov._start("fan", p)
	await wait(2.0)
	check(p.hp < 1e5, "bolt fans (%.0f)" % (1e5 - p.hp))
	# ---------------- phase 3
	ov.hp = ov.max_hp * 0.3
	ov.take_damage(10.0, p, false, "weapon_001")
	check(ov.phase == 3 and ov.move_speed > ov.SPEED[0], "below 33 %: phase 3, faster")
	await wait(ov.SHIFT + 0.5)
	await wait(0.5)
	ov._next = 1e9; ov._end_act()
	for z in zm.zombies:
		if z.alive and z != ov: z.take_damage(z.hp + 1.0, null, false, "test")
	sturdy()
	ov._start("laser", p)
	check(not ov._laser.is_empty(), "laser: it charges")
	await wait(ov.LASER_CHARGE + ov.LASER_TIME + 0.4)
	check(p.hp < 1e5 and ov._act == "", "the laser sweeps across the player (%.0f)" % (1e5 - p.hp))
	sturdy()
	ov._start("nova", p)
	await wait(4.0)
	check(p.hp < 1e5, "shockwave rings (%.0f)" % (1e5 - p.hp))
	# a jump clears a ring
	var rg := {"c": p.global_position + Vector3(3, 0, 0), "r": 3.0, "wait": 0.0, "node": null, "hit": {}, "dmg": 50.0}
	p.global_position += Vector3.UP * 2.0
	var hpj: float = p.hp
	ov._rings.append(rg)
	await physics_frame
	await physics_frame
	check(p.hp == hpj, "a fighter in the air jumps the ring")
	ov._rings.clear()
	for i in 30: await physics_frame
	# ---------------- its fall: the run goes on
	p.invuln = 1e9
	ov._end_act()
	var pts0: int = zm.points
	ov.hp = 10.0
	ov.take_damage(1000.0, p, false, "weapon_001")
	await wait(0.3)
	check(not ov.alive and zm.overlord_slain and prof.zombie_overlord, "slain: the player is THE OVERLORD's slayer (saved)")
	check(zm.points >= pts0 + zm.OVERLORD_BONUS, "+%d points" % (zm.points - pts0))
	check(zm.state != zm.OVER and not m.over, "the run goes on")
	check(zm.powerups.drops.any(func(d): return d.kind == "max_ammo"), "a Max Ammo drops where it fell")
	zm.hud_node._on_round_ended(20)   # (the round's end while its fall is on the banner)
	check(String(zm.hud_node._banner.text).begins_with(KINDS.OVERLORD_NAME) and not zm.hud_node._held.is_empty(),
		"HUD: its fall stays on the banner (%s), the round's end waits" % zm.hud_node._banner.text)
	zm.hud_node._hold_t = 0.0
	await wait(0.1)
	check(zm.hud_node._banner_sub.text == "SURVIVED", "then the round's end shows")
	await wait(2.6)
	check(ov._booms == 7, "its fall: blasts over its body, then a great one where it lands (%d)" % ov._booms)
	await wait(1.0)
	for z in zm.zombies:
		if z.alive: z.take_damage(z.hp + 1.0, null, false, "test")
	zm.to_spawn = 0
	await wait(0.5)
	check(zm.state == zm.BREAK, "round 20 ends")
	zm.state_t = 0.0
	await wait(0.2)
	check(zm.round_no == 21 and zm._overlord_t < 0.0, "round 21 starts, no OVERLORD")
	zm.round_no = 39; zm.state = zm.BREAK; zm.state_t = 0.0
	await wait(0.2)
	check(zm.round_no == 40 and zm._overlord_t < 0.0 and zm._bosses_left == 2, "it comes once a run (round 40: BEHEMOTHs)")
	await wait(ov.CORPSE_TIME + 5.0)
	check(not ov.visible and ov.process_mode == Node.PROCESS_MODE_DISABLED and not ov in zm._pool, "its corpse is parked, never pooled")
	# ---------------- the reward: the next run
	check(await start_match(2), "a new run, with a bot")
	if zm != null:
		var bot = zm.squad.members[1]
		check(zm.points == zm.CHAMP_POINTS, "a slayer starts with %d points" % zm.points)
		var all: Array = zm.stations.PERKS.keys()
		check(all.all(func(id): return zm.stations.has_perk(id, p)), "and every perk %s" % [zm.stations.perks])
		check(is_equal_approx(p.max_hp, zm.stations._base_hp * zm.stations.TITAN_HP), "Titan Brew works (%.0f health)" % p.max_hp)
		await process_frame
		check(zm.hud_node._perk_row.get_child_count() == all.size(), "HUD: the %d perks show from the start" % zm.hud_node._perk_row.get_child_count())
		check(zm.purse(bot) == zm.START_POINTS and zm.stations.perks_of(bot).is_empty(), "the bot is not a slayer")
		zm._on_member_died(p, null, "", false)   # Second Wind gets him up
		var kept: Array = zm.stations.perks.duplicate()
		check(p.alive and not "second_wind" in kept and kept.size() == all.size() - 1, "Second Wind used: the other perks stay %s" % [kept])
		p.hp = 0.0
		p.alive = false
		zm._on_member_died(p, null, "", false)   # down
		check(zm.squad.is_down(p) and zm.stations.perks.size() == all.size() - 1, "down: the perks stay")
		zm.squad.revive(p, bot)
		check(p.alive and zm.stations.perks.size() == all.size() - 1, "revived: still %s" % [zm.stations.perks])
		# a fighter who is not a slayer loses them
		zm.stations._buy_perk("fleet", bot)
		bot.hp = 0.0; bot.alive = false
		zm._on_member_died(bot, null, "", false)
		check(zm.stations.perks_of(bot).is_empty(), "the bot loses his")
	# ---------------- LAN: the slayer's mark travels in the roster
	var net = root.get_node("Net")
	check(net.PROTOCOL >= 6 and bool(net.my_info().champ) and bool(net._clean_info({"champ": true}).champ) and not bool(net._clean_info({}).champ),
		"LAN: the player's info carries it (protocol %d)" % net.PROTOCOL)
	_finish(user_state)

func _finish(user_state) -> void:
	load("res://game/core/edition.gd").force(-1)
	user_state.restore()
	print("ZOMBIES Z9 TEST: %s (%d failures)" % ["PASS" if failures == 0 else "FAIL", failures])
	quit(1 if failures > 0 else 0)
