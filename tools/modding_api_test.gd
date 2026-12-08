extends SceneTree
## Modding M3-M5: the game's API, hook points, events and content registries with real mods in a
## real match. Two mods are written to a temporary folder and the Mods autoload is rebooted on it:
##   laser_pack (data): a weapon inheriting weapon_005, a patch of weapon_001, a new map (the
##                      Map010 scene under a mod id), a level threshold, a loading tip file
##   iron_skin (script, depends on laser_pack): every hook point and event, settings, its save
## (Tool scripts must not name the Actor type: it compiles before the autoloads exist.)
## Then a match is played on the mod's map, the shop lists the mod weapon, and shutting the mods
## down puts every table back as it was.
##   godot --headless --path . --script tools/modding_api_test.gd

const TestState = preload("res://tools/test_state.gd")
const DIR := "user://modding_api_test"
var failures := 0

func check(ok: bool, what: String) -> void:
	print(("PASS " if ok else "FAIL ") + what)
	if not ok: failures += 1

const IRON_SKIN := """extends RefCounted
var ctx
var deaths := 0
var seen := {}
func _mod_init(c) -> void:
	ctx = c
	var api = c.api
	c.modify("actor.max_hp", func(v, a): return v + float(c.setting("hp_bonus")), 0, {"is_player": true})
	c.before("combat.damage_taken", func(a): if a.weapon == "immune_test": a.cancel = true)
	c.modify("combat.damage_taken", func(v, a): return v * 0.5 if a.target.is_player else v)
	c.modify("combat.damage_dealt", func(v, a): return v * 2.0 if a.attacker.is_player else v)
	c.modify("actor.speed", func(v, a): return v * 1.5 if a.actor.is_player else v)
	c.modify("weapon.stats", func(d, a):
		d["AttrRPM"] = 600
		return d, 0, {"id": "weapon_001"})
	c.before("match.bot_spawn", func(a): a.name = "MOD " + a.name)
	c.modify("match.rewards", func(r, a):
		r.gold += 1000
		return r)
	c.modify("progression.exp_gain", func(v, a): return v + 7)
	c.modify("shop.price", func(p, a): return [1, 0], 0, func(a): return a.id == "laser_pack:laser")
	for e in ["match.started", "match.ended", "actor.spawned", "actor.damaged", "weapon.fired", "screen.opened", "game.ready", "profile.changed"]:
		c.on(e, func(p): seen[e] = seen.get(e, 0) + 1)
	c.on("actor.died", func(p): deaths += 1)
	api.input.add_action(c, "boost", [api.input.key(KEY_G)])
	c.register("explosions", "big", {"damage": 500.0, "max_range": 9.0})
	api.content.add_loading_tip(c, "Iron skin is on.")
func _mod_shutdown() -> void:
	ctx.save.save_slot({"deaths": deaths})
"""

func _init() -> void:
	await process_frame
	var state := TestState.new(self)
	state.reset_fixture()
	var mods = root.get_node("Mods")
	var game = root.get_node("Game")
	var profile = root.get_node("Profile")
	var mgr: ModManager = mods.manager
	var user_dir0 := mgr.user_dir
	var data_dir0 := mgr.data_dir
	_rm(DIR)
	var w001: Dictionary = DB.WEAPONS.weapon_001.duplicate(true)
	var lv2: int = DB.LEVEL_EXP["2"]
	var tips0: int = DB.LOADING_TIPS.size()
	_write_mods()
	# ---- boot on the test folder: the data mod loads, the script mod waits for trust
	await _reboot(mgr, DIR + "/mods", DIR + "/data")
	check(mgr.registry.get_entry("laser_pack").state_name() == "ready" or mgr.registry.get_entry("laser_pack").state_name() == "loaded", "data mod loaded (%s)" % mgr.registry.get_entry("laser_pack").state_name())
	check(mgr.registry.get_entry("iron_skin").state_name() == "needs trust", "script mod waits for the player's trust")
	mgr.set_trusted("iron_skin", true)
	await _reboot(mgr, DIR + "/mods", DIR + "/data")
	check(mgr.load_order.find("laser_pack") >= 0 and mgr.load_order.find("laser_pack") < mgr.load_order.find("iron_skin"), "load order follows the dependency %s" % str(mgr.load_order))
	check(mgr.registry.get_entry("iron_skin").state_name() == "ready", "script mod ready (%s)" % "\n".join(mgr.registry.get_entry("iron_skin").errors))
	var inst = mgr.registry.get_entry("iron_skin").instance
	# ---- content registries
	var laser: Dictionary = DB.WEAPONS.get("laser_pack:laser", {})
	check(laser.get("TextName") == "LASER RIFLE" and laser.get("Name") == "laser_pack:laser" and laser.get("Type") == DB.WEAPONS.weapon_005.Type and int(laser.get("AttrDMG")) == 77, "weapon registered in the mod's namespace, inheriting weapon_005")
	check(DB.WEAPONS.weapon_001.TextName == "PATCHED MARAUDER" and DB.WEAPONS.weapon_001.AttrDMG == w001.AttrDMG, "original weapon patched (one field)")
	check(DB.LEVEL_EXP["2"] == 100, "levels registry patched the experience table")
	check(DB.EXPLOSIONS.has("iron_skin:big") and float(DB.EXPLOSIONS["iron_skin:big"].min_percent) == 0.4, "script mod registered an explosion (schema defaults)")
	check(DB.LOADING_TIPS.size() == tips0 + 1, "loading tip added")
	game.refresh_maps()
	check(game.MAPS.any(func(m): return m.id == "laser_pack:arena" and m.name == "Laser Arena") and game.MAPS[0].id == "Map010_Net", "mod map listed after the original maps")
	check(GameRegistries.map_scene("laser_pack:arena") == "res://Assets/Scenes/CoMHalo_Map010_Net.scn" and GameRegistries.map_scene("Map011_Net") == "res://Assets/Scenes/CoMHalo_Map011_Net.scn", "map scenes from the registry")
	check(mods.api.content.ids_of("weapons", "laser_pack") == ["laser_pack:laser"] and mods.api.content.get_entry("weapons", "laser_pack:laser").TextName == "LASER RIFLE", "api.content reads registries")
	check(InputMap.has_action("iron_skin.boost"), "api.input: the mod's action exists")
	check(profile.price("laser_pack:laser", 0) == [1, 0] and profile.price("weapon_003", 0) != [1, 0], "hook shop.price (conditional)")
	check(inst.seen.get("game.ready", 0) == 1, "event game.ready")
	# ---- the shop lists the mod weapon
	change_scene_to_file("res://game/ui/screens/shop.tscn")
	await scene_changed
	for i in 4: await process_frame
	var shop = current_scene
	shop._show("weapon")
	for i in 3: await process_frame
	check("laser_pack:laser" in profile.shop_weapons(), "the shop offers the mod weapon")
	check(inst.seen.get("screen.opened", 0) >= 1, "event screen.opened")
	check(mods.api.inventory.give("laser_pack:laser") and profile.owned("laser_pack:laser"), "api.inventory.give a mod item")
	# ---- a match on the mod's map
	game.settings.map = "laser_pack:arena"
	game.settings.mode = "Team Deathmatch"
	game.settings.bots_per_team = 2
	game.settings.kill_limit = 100
	change_scene_to_file("res://game/match.tscn")
	await scene_changed
	for i in 5: await physics_frame
	var m = current_scene
	check(m.player != null and m.map_root != null and m.spawns[0].size() > 0, "a match runs on the mod's map")
	check(mods.api.world.map_id() == "laser_pack:arena" and mods.api.world.in_match() and mods.api.player.actor() == m.player, "api.world / api.player in the match")
	check(inst.seen.get("match.started", 0) == 1 and inst.seen.get("actor.spawned", 0) >= 4, "events match.started, actor.spawned (%s)" % str(inst.seen))
	var bots: Array = mods.api.entity.actors().filter(func(a): return not a.is_player)
	check(bots.size() == 3 and bots.all(func(a): return a.display_name.begins_with("MOD ")), "hook match.bot_spawn renamed the bots %s" % str(bots.map(func(a): return a.display_name)))
	var p = m.player
	var base_hp: float = float(DB.AVATARS[p.avatar_id].HP) * (1.0 + p.item_bonus(p.avatar_id))
	check(is_equal_approx(p.max_hp, base_hp + 50.0), "hook actor.max_hp (+50 from the mod's setting) %.1f" % p.max_hp)
	check(bots.all(func(b): return b.max_hp < b.max_hp + 1.0) and not is_equal_approx(bots[0].max_hp, float(DB.AVATARS[bots[0].avatar_id].HP) * (1.0 + bots[0].item_bonus(bots[0].avatar_id)) + 50.0), "hook condition: bots keep their health")
	p.invuln = 0.0
	var before: float = p.hp + p.shield
	p.take_damage(40.0, null, false, "test")
	check(is_equal_approx(before - (p.hp + p.shield), 20.0), "hook combat.damage_taken halves the player's damage (%.1f)" % (before - (p.hp + p.shield)))
	before = p.hp + p.shield
	p.take_damage(40.0, null, false, "immune_test")
	check(is_equal_approx(before, p.hp + p.shield), "hook combat.damage_taken: BEFORE cancels a hit")
	check(inst.seen.get("actor.damaged", 0) == 1, "event actor.damaged once (the cancelled hit sends none)")
	check(is_equal_approx(p.handle_hit(10.0, false)[0], 20.0 * p.out_damage_mul()), "hook combat.damage_dealt doubles the player's hits")
	check(is_equal_approx(p.speed(), p.WALK_SPEED * p.weapon.move_factor() * p.mode_speed * 1.5), "hook actor.speed")
	var w1 = p.weapons.filter(func(w): return w.id == "weapon_001")
	check(not w1.is_empty() and is_equal_approx(w1[0].interval, 0.1) and DB.WEAPONS.weapon_001.AttrRPM == w001.AttrRPM, "hook weapon.stats changes the weapon instance, not the table")
	var b0 = bots.filter(func(b): return b.team != p.team)[0]
	b0.invuln = 0.0
	mods.api.combat.kill(b0, p)
	check(not b0.alive and inst.deaths == 1, "api.combat.kill; event actor.died")
	var b1 = bots.filter(func(b): return b.team != p.team and b.alive)[0]
	b1.invuln = 0.0
	b1.global_position = p.global_position + Vector3(3, 0, 0)
	var hit: int = mods.api.combat.blast(p.global_position + Vector3(3, 0.7, 0), 50.0, 2.0, p)
	check(hit >= 1 and b1.hp + b1.shield < b1.max_hp + b1.max_shield, "api.combat.blast hurts enemies, not the shooter")
	mods.api.ui.notify("hello")
	check(mods.api.ui.hud() == m.hud, "api.ui in a match")
	# ---- the end: rewards and experience hooks
	var lvl0: int = profile.level
	var exp0: int = profile.exp
	m.score = [0, 0]
	m.score[p.team] = 5
	m._end()
	var base_r: Dictionary = profile.match_reward("Team Deathmatch", p.kills, true, 5)
	var r: Dictionary = game.last_result.rewards
	check(int(r.gold) == int(base_r.gold) + 1000 and int(r.exp) == int(base_r.exp) + 7, "hooks match.rewards (+1000 gold) and progression.exp_gain (+7 exp)")
	check(inst.seen.get("match.ended", 0) == 1, "event match.ended")
	check(profile.level > lvl0 or profile.exp > exp0, "rewards paid")
	m.queue_free()
	await process_frame
	# ---- settings and the mod's saved data
	var ctx: ModContext = mgr.context_of("iron_skin")
	check(ctx.set_setting("hp_bonus", 500) and ctx.setting("hp_bonus") == 200, "setting clamped to the manifest's max")
	check(FileAccess.file_exists(DIR + "/data/iron_skin/settings.json"), "setting saved in the mod's data folder")
	# ---- shutdown: every change undone
	mgr.shutdown_all()
	var undone: bool = not DB.WEAPONS.has("laser_pack:laser") and DB.WEAPONS.weapon_001 == w001 and DB.LEVEL_EXP["2"] == lv2 \
		and not DB.EXPLOSIONS.has("iron_skin:big") and DB.LOADING_TIPS.size() == tips0 and not InputMap.has_action("iron_skin.boost")
	check(undone, "shutting the mods down restores every table and removes the action")
	var hooks_left := GameHooks.POINTS.keys().filter(func(h): return mods.hooks.active(h))
	check(hooks_left.is_empty() and not mods.events.has_listeners("actor.died"), "no hook or listener left %s" % str(hooks_left))
	game.refresh_maps()
	check(not game.MAPS.any(func(mm): return mm.id == "laser_pack:arena"), "mod map gone from the lists")
	check(ModSaveStore.new(DIR + "/data", "iron_skin", "1.0.0", 1).load_slot().get("deaths") == 1, "the mod saved its state on shutdown")
	# ---- back to the player's own mods
	await _reboot(mgr, user_dir0, data_dir0)
	game.refresh_maps()
	state.restore()
	_rm(DIR)
	print("MODDING API TEST: %s (%d failures)" % ["PASS" if failures == 0 else "FAIL", failures])
	Edition.force(-1)
	quit(1 if failures else 0)

func _reboot(mgr: ModManager, user_dir: String, data_dir: String) -> void:
	mgr.shutdown_all()
	mgr.user_dir = user_dir
	mgr.data_dir = data_dir
	mgr.boot(PackedStringArray())
	await process_frame
	await process_frame

func _write_mods() -> void:
	var lp := DIR + "/mods/laser_pack"
	_write(lp + "/mod.json", JSON.stringify({"id": "laser_pack", "name": "Laser Pack", "version": "1.2.0", "type": "data",
		"game_version": ">=0.19", "api_version": "^1", "data": ["data/content.json"]}))
	_write(lp + "/data/content.json", JSON.stringify([
		{"registry": "weapons", "entries": {"laser": {"base": "weapon_005", "TextName": "LASER RIFLE", "AttrDMG": 77}},
			"patches": {"weapon_001": {"TextName": "PATCHED MARAUDER"}}},
		{"registry": "maps", "entries": {"arena": {"name": "Laser Arena", "modes": ["tdm"], "scene": "res://Assets/Scenes/CoMHalo_Map010_Net.scn", "base_map": "Map010_Net", "art": "loading_d"}}},
		{"registry": "levels", "patches": {"2": {"exp": 100}}}]))
	var ir := DIR + "/mods/iron_skin"
	_write(ir + "/mod.json", JSON.stringify({"id": "iron_skin", "name": "Iron Skin", "version": "1.0.0", "type": "script",
		"game_version": ">=0.19", "api_version": "^1", "entry": "main.gd", "dependencies": {"laser_pack": "^1.2"},
		"settings": [{"key": "hp_bonus", "type": "int", "default": 50, "min": 0, "max": 200}]}))
	_write(ir + "/main.gd", IRON_SKIN)

func _write(p: String, text: String) -> void:
	DirAccess.make_dir_recursive_absolute(p.get_base_dir())
	var f := FileAccess.open(p, FileAccess.WRITE)
	f.store_string(text)
	f.close()

func _rm(p: String) -> void:
	var d := DirAccess.open(p)
	if d == null: return
	d.include_hidden = true
	for f in d.get_files(): d.remove(f)
	for s in d.get_directories(): _rm(p.path_join(s))
	DirAccess.remove_absolute(p)
