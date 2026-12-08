extends SceneTree
## G14 economy: the original EndUIMain match rewards per mode, the level-up reward, the capped
## experience tail, the BANK, and a progression estimate from level 1 to the last level.
## godot --headless --path . --script tools/economy_g14_test.gd
var failures := 0

func check(ok: bool, message: String) -> void:
	print(("PASS " if ok else "FAIL ") + message)
	if not ok: failures += 1

func _init() -> void:
	await process_frame
	var prof = root.get_node("Profile")
	var user_state = load("res://tools/test_state.gd").new(self)
	user_state.reset_fixture()

	# ---------------- match rewards (EndUIMain.UpdateEndData, finished battle)
	var r: Dictionary = prof.match_reward("Team Deathmatch", 7, true)
	check(r.gold == 200 + 150 + 7 * 20 and r.exp == 200 + 7 * 10 and r.crystal == 3, "TDM win: 200 + 150 + kills x 20 gold, 200 + kills x 10 exp, 3 crystals (%s)" % [r])
	r = prof.match_reward("Team Deathmatch", 4, false)
	check(r.gold == 200 + 4 * 20 and r.exp == 240 and r.crystal == 1, "TDM loss: no winner bonus, 1 crystal (%s)" % [r])
	r = prof.match_reward("Duel", 5, true, 5)
	check(r.gold == 100 + 5 * 50 + 5 * 20 and r.crystal == 1, "Duel: base 100 + 50 per head taken, crystal 1 / 0 (%s)" % [r])
	check(prof.match_reward("Duel", 2, false, 2).crystal == 0 and prof.match_reward("Duel", 9, true, 9).gold == 100 + 250 + 180, "Duel: a loser gets no crystal; heads cap at 5")
	r = prof.match_reward("King of the Hill", 3, true)
	check(r.gold == 200 + 60 and r.crystal == 3 and prof.match_reward("Drop the Bomb", 0, false).gold == 200, "KOH / BOMB: base 200 (bags and scorer gold come during the match)")

	# ---------------- apply_match, level-ups and their reward
	prof.level = 1; prof.exp = 0; prof.gold = 0; prof.crystal = 0
	var res: Dictionary = prof.apply_match(10, 3, true, "Team Deathmatch", 20)
	check(res.gold == 550 and res.exp == 300 and res.levels == 1 and prof.level == 2, "a won TDM with 10 kills pays 550 gold / 300 exp and reaches level 2 (%s)" % [res])
	var lu: Dictionary = prof.pay_level_ups(2)
	check(lu.gold == 1000 and lu.crystal == 10 and prof.gold == 550 + 1000 and prof.crystal == 3 + 10, "each level gained pays 500 gold and 5 crystals (EndUIMain)")
	check(prof.pay_level_ups(0).gold == 0, "no level, no level-up reward")

	# ---------------- the experience tail
	prof.level = 19
	check(prof.exp_to_next() == 25000, "level 19 -> 20 keeps the original 25000")
	prof.level = 20
	check(prof.exp_to_next() == prof.LEVEL_EXP_CAP, "level 20 -> 21 costs %d instead of the original 40000" % prof.LEVEL_EXP_CAP)
	prof.level = 30
	check(prof.exp_to_next() == prof.LEVEL_EXP_CAP, "level 30 -> 31 costs %d instead of 800000" % prof.LEVEL_EXP_CAP)
	prof.level = prof.max_player_level()
	check(prof.exp_to_next() == 0, "the last level has no next level")
	# progression estimate: an average match (7 kills, every other one won, TDM)
	var avg_exp: float = (prof.match_reward("Team Deathmatch", 7, true).exp + prof.match_reward("Team Deathmatch", 7, false).exp) / 2.0
	var total := 0
	for lv in range(1, prof.max_player_level()):
		prof.level = lv
		total += prof.exp_to_next()
	var matches: float = total / avg_exp
	print("  experience to the last level: %d (%.0f average matches)" % [total, matches])
	check(matches > 1000 and matches < 2000, "the last level takes about 1000-2000 matches, not ~10000 (%.0f)" % matches)

	# ---------------- BANK
	prof.crystal = 40; prof.gold = 0
	check(prof.bank_exchange(0) and prof.crystal == 10 and prof.gold == 9000, "BANK: 30 crystals -> 9000 gold")
	check(not prof.bank_exchange(1) and prof.crystal == 10 and prof.gold == 9000, "BANK: 300 -> 150000 needs 300 crystals")
	prof.crystal = 300
	check(prof.bank_exchange(1) and prof.crystal == 0 and prof.gold == 159000, "BANK: 300 crystals -> 150000 gold")

	# ---------------- G14b: shop prices by power
	var shop: Array = prof.shop_weapons() + prof.shop_avatars()
	var missing := shop.filter(func(id): return not prof.SHOP_PRICE.has(id))
	check(missing.is_empty(), "every shop weapon and armour has a G14b level and price %s" % [missing])
	var one_currency := true
	for id in prof.SHOP_PRICE:
		var e: Array = prof.SHOP_PRICE[id]
		if int(e[0]) < 1 or int(e[0]) > prof.max_player_level() or (int(e[1]) > 0 and int(e[2]) > 0): one_currency = false
	check(one_currency, "each item opens at a level 1-%d and costs gold or crystals, not both" % prof.max_player_level())
	# along each line, a later item costs more and is not weaker (armour: HP + shield, 10 % sidegrade slack)
	var lines_ok := true
	for cur in [1, 2]:
		for kind in ["w", "a"]:
			var ids: Array = prof.SHOP_PRICE.keys().filter(func(id): return int(prof.SHOP_PRICE[id][cur]) > 0 and (prof.is_weapon(id) == (kind == "w")))
			ids.sort_custom(func(x, y): return int(prof.SHOP_PRICE[x][0]) < int(prof.SHOP_PRICE[y][0]))
			for i in range(1, ids.size()):
				if int(prof.SHOP_PRICE[ids[i]][cur]) <= int(prof.SHOP_PRICE[ids[i - 1]][cur]): lines_ok = false; print("  price not rising: ", ids[i - 1], " -> ", ids[i])
				if kind == "a":
					var d0: Dictionary = prof.item_data(ids[i - 1]); var d1: Dictionary = prof.item_data(ids[i])
					if float(d1.HP) + float(d1.Shield) < 0.9 * (float(d0.HP) + float(d0.Shield)): lines_ok = false; print("  armour weaker: ", ids[i])
	check(lines_ok, "on the gold and crystal lines a later item costs more, and armour does not get weaker")
	check(prof.price("epuip_009", 0)[0] > prof.price("epuip_005", 0)[0] and prof.unlock_level("epuip_007") > prof.unlock_level("epuip_018"), "Drillmaster costs more than HEAVY; SANGUINECHAOS (700) comes after SNOW MAN (650)")
	# upgrades: rising gold for 1 -> 5 (1.4 x the item's value), the last step in obsidian (G14c)
	var up_ok := true
	for id in ["weapon_001", "weapon_004", "epuip_007"]:
		var up_total := 0
		for lv in range(1, prof.MAX_LEVEL_ITEM - 1):
			var pr: Array = prof.price(id, lv)
			if pr[1] != 0 or (lv > 1 and pr[0] <= prof.price(id, lv - 1)[0]): up_ok = false
			up_total += pr[0]
		if absf(up_total - 1.4 * prof.item_value(id)) > 500.0: up_ok = false
		var last: Array = prof.price(id, prof.MAX_LEVEL_ITEM - 1)
		if last[0] != 0 or last[1] != 0 or prof.price_obsidian(last) != prof.FINAL_STEP_OBSIDIAN_BASE + roundi(prof.item_value(id) / float(prof.FINAL_STEP_OBSIDIAN_PER)): up_ok = false
		print("  %s: value %d, upgrades %d gold + %d obsidian for max level" % [id, prof.item_value(id), up_total, prof.price_obsidian(last)])
	check(up_ok and prof.price_total(prof.price("weapon_001", prof.MAX_LEVEL_ITEM)) == 0, "upgrades 1-5 cost rising gold (1.4 x value), max level costs obsidian; none past it")
	# affordability: with an average match (TDM 7 kills, every other one won), the daily mission left out,
	# every gold item is affordable within two levels of opening, buying all of them along the way
	var avg_gold: float = (prof.match_reward("Team Deathmatch", 7, true).gold + prof.match_reward("Team Deathmatch", 7, false).gold) / 2.0
	var earned := float(prof.START_GOLD)
	var spent := 0
	var afford_ok := true
	for lv in range(1, prof.max_player_level() + 1):
		for id in prof.SHOP_PRICE:
			if int(prof.SHOP_PRICE[id][0]) == lv - 2: spent += int(prof.SHOP_PRICE[id][1])
		if earned < spent: afford_ok = false; print("  short at level %d: earned %.0f, gold items %d" % [lv, earned, spent])
		prof.level = lv
		if prof.exp_to_next() > 0: earned += prof.exp_to_next() / avg_exp * avg_gold + prof.LEVEL_UP_GOLD
	print("  gold earned to the last level %.0f; all gold items %d" % [earned, spent])
	check(afford_ok, "every gold item is affordable two levels after it opens, buying them all")

	# ---------------- G14c: obsidian
	prof.level = 10; prof.gold = 10000000; prof.crystal = 100000; prof.obsidian = 0
	check(prof.prof_price("4") == [0, 0, 500] and prof.prof_price("5") == [0, 0, 500], "Sarutobi and Engi whisperer cost 500 obsidian (BuyObsidian), no longer free")
	check(prof.buy_profession("4") == "Not enough obsidian" and not prof.has_profession("4"), "without obsidian the hero cannot be bought")
	prof.obsidian = 520
	check(prof.buy_profession("4") == "" and prof.obsidian == 20 and prof.crystal == 100000, "with 500 obsidian it is bought, crystals untouched")
	check(prof.prop_price("30") == [0, 0, 40] and prof.prop_price("24") == [0, 0, 150], "Warrior Mask 40 / Death Mask 150 obsidian, as in PropsConfig")
	prof.obsidian = 40
	check(prof.buy_prop("30") == "" and prof.obsidian == 0 and prof.buy_prop("24") == "Not enough obsidian", "accessories are paid in obsidian")
	check(prof.skill_price("8", 0) == [0, 0, 100], "HealingMachine costs 100 obsidian (SkillConfig)")
	check(prof.price_icon([0, 0, 40]) == "HYS" and prof.price_icon([0, 99]) == "SJ" and prof.price_icon([500, 0]) == "JB" and prof.price_value([0, 0, 40]) == 40, "shop cells show the obsidian icon (HYS) and amount")
	prof.weapons["weapon_001"] = 5; prof.obsidian = 0
	check(prof.upgrade("weapon_001") == "Not enough obsidian" and prof.item_level("weapon_001") == 5, "max level needs obsidian")
	prof.obsidian = 100
	var need: int = prof.price_obsidian(prof.price("weapon_001", 5))
	check(prof.upgrade("weapon_001") == "" and prof.item_level("weapon_001") == 6 and prof.obsidian == 100 - need, "and then reaches level 6 (%d obsidian)" % need)
	# Daily Challenge: the first 5 wins a day, 2 .. 20 obsidian by level
	prof.challenge_day = ""; prof.challenge_wins = 0; prof.obsidian = 0
	prof.level = 1
	check(prof.challenge_reward() == 2, "Daily Challenge pays 2 obsidian a win at levels 1-3")
	prof.level = 10
	check(prof.challenge_reward() == 8, "8 at level 10")
	prof.level = prof.max_player_level()
	check(prof.challenge_reward() == 20, "20 at the top (GuildConfig's highest guild level)")
	var paid := []
	for i in 7: paid.append(prof.pay_challenge())
	check(paid == [20, 20, 20, 20, 20, 0, 0] and prof.obsidian == 100 and prof.challenge_left() == 0, "only the first 5 wins of the day pay (%s)" % [paid])
	prof.challenge_day = "2000-01-01"
	check(prof.challenge_left() == 5 and prof.pay_challenge() == 20, "a new day opens 5 more")
	# progression: a hero (500) takes about two weeks of challenges at level 10 (8 x 5 = 40 a day)
	prof.crystal = 100; prof.obsidian = 0
	check(prof.bank_exchange(2) and prof.obsidian == 5 and prof.crystal == 0, "BANK: 100 crystals -> 5 obsidian (the guild's crystal price)")

	# ---------------- G14d: skills, EVOLVE, heroes, event accessories
	var sk_total := 0
	for lv in range(1, prof.MAX_LEVEL_SKILL):
		var sp: Array = prof.skill_price("3", lv)
		if sp[1] != 0 or prof.price_obsidian(sp) != 0: sk_total = -999999
		sk_total += sp[0]
	check(sk_total == 20100 and prof.price_obsidian(prof.skill_price("3", 6)) == 11 and prof.skill_price("3", 0) == [5000, 0, 0], "Grenade: buy 5000, upgrades 20100 gold (was 117000) + 11 obsidian for level 6 (%d)" % sk_total)
	var cl: Array = prof.skill_price("6", 1)
	check(prof.skill_price("6", 0) == [0, 150, 0] and cl[0] == 2200 and cl[1] == 0, "Cloaking: bought for 150 crystals, upgraded with gold (24 crystals -> %d gold)" % cl[0])
	var ev := 0
	prof.evolve["1001"] = 0
	for lv in range(0, 20):
		prof.evolve["1001"] = lv
		ev += prof.evolve_price("1001")
	prof.evolve["1001"] = 20
	check(ev > 100000 and ev < 115000 and prof.evolve_price("1001") == 0, "EVOLVE: 20 levels cost ~109000 gold (was 727000): %d" % ev)
	# hero upgrades keep each hero's original table, scaled: most heroes 90000 + 98 obsidian; Fireowl
	# Assault's suit is all gold in ProfessionConfig (153000 + 49), heroes 9 / 10 are cheaper (78000 / 84000)
	var hero_totals := {}
	var no_crystal := true
	for h in ["1", "2", "3", "4", "5", "6", "7", "8", "9", "10"]:
		prof.professions[h] = {"a": 0, "w": 0}
		var hero_g := 0; var hero_o := 0
		for part in ["a", "w"]:
			for lv in range(0, prof.MAX_LEVEL_PROF):
				prof.professions[h][part] = lv
				var hp: Array = prof.prof_upgrade_price(h, part)
				if hp[1] != 0: no_crystal = false
				hero_g += hp[0]; hero_o += prof.price_obsidian(hp)
		hero_totals[h] = [hero_g, hero_o]
	print("  hero upgrade totals: %s" % [hero_totals])
	check(no_crystal and hero_totals["7"] == [90000, 98] and hero_totals["1"] == [90000, 98] and hero_totals["2"] == [153000, 49] and hero_totals["9"] == [78000, 98] and hero_totals["10"] == [84000, 98], "hero upgrades: no crystals; standard heroes 90000 gold + 98 obsidian (was 150000 + 296 crystals), Fireowl Assault / heroes 9-10 keep their original table's shape")
	check(prof.prop_price("33") == [prof.PROP_FALLBACK_GOLD, 0, 0] and prof.prop_price("46")[1] == 299 and prof.prop_price("5")[1] == 199, "event head/body pieces cost gold; pets and ranking wings keep crystals")

	user_state.restore()
	print("ECONOMY G14 TEST: %s (%d failures)" % ["PASS" if failures == 0 else "FAIL", failures])
	quit(1 if failures else 0)
