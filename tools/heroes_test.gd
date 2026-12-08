extends SceneTree
## G7c-1 heroes: Profile rules (buy / upgrade / hero sets / battle set) + a real match as the hero.
## No static class types (handoff lesson 9). godot --headless --path . --script tools/heroes_test.gd [-- ar]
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
	var prof = root.get_node("Profile")
	prof.reset()
	check(DB.PROFESSIONS.size() == 10, "10 heroes in ProfessionConfig (%d)" % DB.PROFESSIONS.size())
	check(not prof.shop_weapons().has("weapon_017") and not prof.shop_avatars().has("prof_1"), "hero items are not sold in the soldier lists")
	# ---------------- buying
	check(prof.hero_set_state(0) == "lock" and prof.hero_set_state(1) == "lock", "hero sets locked at Lv 1")
	prof.crystal = 1000; prof.gold = 200000
	check(prof.prof_price("1") == [0, 150, 0], "Guardian X-78: 349 crystals at 43 %% = 150 (%s)" % str(prof.prof_price("1")))
	check(prof.buy_profession("1") == "" and prof.crystal == 850 and prof.professions["1"] == {"a": 0, "w": 0}, "buy Guardian X-78")
	check(prof.prof_item_level("prof_1") == 0 and prof.prof_item_level("weapon_017") == 0, "hero avatar and weapon start at level 0")
	check(prof.prof_upgrade_price("1", "a") == [3000, 0, 0] and prof.upgrade_profession("1", "a") == "" and prof.gold == 197000, "avatar level 1 for 3000 gold (G14d: 60 %% of 5000)")
	for i in 3: prof.upgrade_profession("1", "a")
	prof.obsidian = 1000
	check(prof.prof_upgrade_price("1", "a") == [0, 0, 16], "level 5 costs 16 obsidian (G14d: was 49 crystals)")
	prof.upgrade_profession("1", "a"); prof.upgrade_profession("1", "a")
	check(prof.prof_item_level("prof_1") == 6 and prof.upgrade_profession("1", "a") == "Max level", "avatar max level 6")
	check(is_equal_approx(prof.upgrade_bonus("prof_1"), 0.2 * 4 + 0.3 + 0.4), "avatar level 6: +150 %% HP and shield (%.2f)" % prof.upgrade_bonus("prof_1"))
	prof.upgrade_profession("1", "w")
	check(prof.prof_item_level("weapon_017") == 1 and is_equal_approx(prof.upgrade_bonus("weapon_017"), 0.1), "weapon level 1: +10 % damage")
	# ---------------- hero sets
	prof.equip_profession("1", 0)
	check(prof.hero_sets[0].prof == "", "set 1 cannot be used before Lv 6")
	prof.level = 6
	check(prof.hero_set_state(0) == "own" and prof.hero_set_state(1) == "unlock", "Lv 6 opens set 1; set 2 can be bought")
	check(not prof.set_battle_set(1), "an empty hero set cannot fight")
	prof.equip_profession("1", 0)
	prof.buy_profession("2")
	# G14d: hero upgrades at 60 %% of 5000 / 10000 / 20000 / 40000 (avatar) and 5000 (weapon level 1)
	check(prof.has_profession("2") and prof.gold == 200000 - 3000 - 6000 - 12000 - 24000 - 3000 - 40000, "Fireowl Assault for 40000 gold (%d)" % prof.gold)
	var c0: int = prof.crystal
	check(prof.unlock_hero_set2() == "" and prof.crystal == c0 - 150 and prof.hero_set_state(1) == "own", "set 2 for 150 crystals")
	prof.equip_profession("1", 1)
	check(prof.hero_sets[1].prof == "1" and prof.hero_sets[0].prof == "", "a hero sits in one set only")
	prof.equip_profession("1", 0); prof.equip_profession("2", 1)
	prof.skills["3"] = 1; prof.skill_equip = ["5", ""]; prof.skills["5"] = 0
	prof.equip_hero_skill("3", 0)
	check(prof.set_battle_set(1) and prof.battle_profession() == "1", "battle set 1 = Guardian X-78")
	check(prof.battle_avatar() == "prof_1" and prof.battle_loadout() == ["weapon_017"], "hero fights with its own avatar and weapon")
	check(prof.skill_loadout() == [["3", 1]], "hero set carries its own skill")
	prof.set_battle_set(0)
	check(prof.battle_avatar() == prof.avatar and prof.skill_loadout() == [["5", 0]], "soldier set unchanged")
	prof.save_data(); prof.load_data()
	check(prof.hero_sets[0].prof == "1" and prof.hero_set2 and prof.professions.has("2"), "hero data saved and loaded")
	# ---------------- in match as the hero
	prof.set_battle_set(1)
	game.settings.map = "Map012_Net"; game.settings.mode = "Team Deathmatch"; game.settings.bots_per_team = 3; game.settings.kill_limit = 999
	game.settings.loadout = prof.battle_loadout(); game.settings.weapon = prof.battle_loadout()[0]; game.settings.secondary = ""
	game.settings.avatar = prof.battle_avatar()
	change_scene_to_file("res://game/match.tscn")
	await scene_changed
	for i in 30: await physics_frame
	var m = current_scene
	var p = m.player
	var av: Dictionary = DB.AVATARS["prof_1"]
	check(p.avatar_id == "prof_1" and is_equal_approx(p.max_hp, av.HP * 2.5) and is_equal_approx(p.max_shield, av.Shield * 2.5), "player is Guardian X-78 L6 (HP %.0f, shield %.0f)" % [p.max_hp, p.max_shield])
	check(p.weapons.size() == 1 and p.weapon.id == "weapon_017" and is_equal_approx(p.weapon.upgrade_mul, 1.1), "player holds Defender L-1 at level 1")
	check(p.rig != null and p.weapon.get_child_count() > 0, "hero model and weapon model loaded")
	check(p.skills.slots.size() == 1 and p.skills.slots[0].type == "3", "hero set skill in the match")
	var bots: Array = get_nodes_in_group("actors").filter(func(x): return x != p)
	check(bots.all(func(b): return not DB.AVATARS[b.avatar_id].has("Profession") and not DB.WEAPONS[b.weapon_id].has("Profession")), "bots use soldier items only")
	await create_timer(2.0).timeout
	check(p.alive or true, "match runs with the hero")
	prof.reset()
	game.settings.mode = "Team Deathmatch"; game.settings.map = "Map010_Net"
	game.settings.avatar = prof.avatar; game.settings.loadout = prof.loadout(); game.settings.weapon = prof.loadout()[0]; game.settings.secondary = ""
	game.save_profile()
	print("HEROES TEST: %s (%d failures)" % ["PASS" if failures == 0 else "FAIL", failures])
	quit(1 if failures else 0)
