extends SceneTree
## G23: the lucky wheel (Profile.wheel_*, screens/wheel, lobby EVENT card).
##  - eight slots a day in five tiers, drawn once per day, the same all day, new the next day;
##  - item slots hold unowned shop items of their tier (worth in gold; every hero legendary), all
##    different; an owned item leaves the wheel for another of its tier, then the tier's currency;
##  - one free spin a day, then 5 crystals; without them nothing is spent; the prize is paid;
##  - the odds follow the tier weights; a paid spin never returns its crystals' bank worth;
##  - the screen: the wheel lands on the slot paid, the prize pops up (the top bar waits for it),
##    the item won leaves the wheel, FREE SPIN turns into SPIN 5; the lobby EVENT card opens it
##    and wears a FREE badge while the free spin is unused; the wheel survives a save / load.
##   godot --headless --path . --script tools/wheel_test.gd
var failures := 0

func check(ok: bool, message: String) -> void:
	print(("PASS " if ok else "FAIL ") + message)
	if not ok: failures += 1

func _init() -> void:
	await process_frame
	var state = load("res://tools/test_state.gd").new(self)
	state.reset_fixture()
	var P = root.get_node("Profile")
	var game = root.get_node("Game")
	var today := Time.get_date_string_from_system()
	var LW = load("res://game/ui/lucky_wheel.gd")   # not by class name: it reads the Profile autoload

	# ---- daily slots
	var slots: Array = P.wheel_today()
	check(slots.size() == 8 and P.wheel_day == today, "eight slots drawn for today")
	var tiers_ok := true
	for i in 8: tiers_ok = tiers_ok and slots[i].tier == P.WHEEL_LAYOUT[i]
	check(tiers_ok, "each slot keeps its tier from the layout")
	check(P.wheel_today() == slots, "the same slots all day")
	var seen := {}
	var items_ok := true
	for s in slots:
		if s.kind in ["weapon", "avatar", "prop", "hero"]:
			var key: String = s.kind + s.id
			items_ok = items_ok and not seen.has(key) and not P.wheel_slot_owned(s)
			seen[key] = true
			var tier: String = "legendary" if s.kind == "hero" else P.wheel_tier_of(P.prop_value(s.id) if s.kind == "prop" else P.item_value(s.id))
			items_ok = items_ok and tier == s.tier
	check(items_ok and seen.size() == 4, "the 4 item slots hold different unowned items of their tier (%d)" % seen.size())
	var cur_ok := true
	for i in [0, 2, 4, 6]: cur_ok = cur_ok and slots[i].kind in ["gold", "crystal", "obsidian"] and int(slots[i].amount) > 0
	check(cur_ok, "common and uncommon slots pay currency")
	check(P.wheel_tier_of(1500) == "rare" and P.wheel_tier_of(16000) == "epic" and P.wheel_tier_of(114000) == "legendary"
		and P.wheel_tier_of(P.prop_value("24")) == "legendary", "tiers by worth: HW-45 rare, BLACK MAMBA epic, BEAM BAY / Death Mask legendary")
	P.wheel_day = "2000-01-01"
	var other: Array = P.wheel_today()
	check(P.wheel_day == today and other.size() == 8, "a new day draws a new wheel")
	var diff := 0
	for d in 6:
		P.wheel_date_override = "2001-01-%02d" % (d + 1)
		var day_slots: Array = P.wheel_today()
		if day_slots != other: diff += 1
		other = day_slots
	P.wheel_date_override = ""
	check(diff >= 5, "the items change from day to day (%d/6 days differ)" % diff)

	# ---- owned items leave the wheel
	slots = P.wheel_today()
	var rare_i := 1
	var was: Dictionary = slots[rare_i].duplicate()
	P._wheel_grant(was)   # the player gets it elsewhere (shop)
	var now: Dictionary = P.wheel_today()[rare_i]
	check(not (now.kind == was.kind and now.id == was.id) and now.tier == "rare" and not P.wheel_slot_owned(now),
		"an owned item leaves the wheel for another unowned one of its tier (%s -> %s)" % [was.id, now.id])
	for e in P.wheel_pool("rare"): P._wheel_grant(e)
	slots = P.wheel_today()
	check(slots[1].kind in ["gold", "crystal"] and slots[5].kind in ["gold", "crystal"], "with the whole tier owned, its slots pay currency")
	check(P.wheel_pool("legendary").any(func(e): return e.kind == "hero"), "heroes are legendary prizes")

	# ---- spins, cost and prizes
	P.wheel_free_day = ""
	P.crystal = 7
	var g0: int = P.gold
	var r: Dictionary = P.wheel_spin(0)
	check(r.free and P.crystal == 7 and not P.wheel_free(), "the first spin of the day is free")
	check(P.gold == g0 + int(r.prize.amount) and r.prize.kind == "gold", "the prize is paid (+%d gold)" % int(r.prize.amount))
	r = P.wheel_spin(4)
	check(not r.free and P.crystal == 2, "the next spin costs %d crystals" % P.WHEEL_SPIN_CRYSTAL)
	var spins: int = P.wheel_spins
	r = P.wheel_spin()
	check(r.has("error") and P.crystal == 2 and P.wheel_spins == spins, "without the crystals nothing is spent or spun")
	P.crystal = 50
	slots = P.wheel_today()
	var item_i := 7
	var won: Dictionary = slots[item_i].duplicate()
	r = P.wheel_spin(item_i)
	check(P.wheel_slot_owned(won) and r.prize == won, "an item prize is owned (%s %s)" % [won.kind, won.id])
	check(not P.wheel_today().any(func(s): return s.kind == won.kind and s.id == won.id), "the item won leaves the wheel")
	P.wheel_free_day = "2000-01-01"
	check(P.wheel_free(), "a new day brings a new free spin")

	# ---- odds and economy
	var total := 0.0
	for i in 8: total += P.wheel_chance(i)
	check(absf(total - 1.0) < 0.0001 and is_equal_approx(P.wheel_chance(7), 1.0 / 116.0), "the odds add up; legendary 1 in 116")
	var hits := [0, 0, 0, 0, 0, 0, 0, 0]
	for k in 46400: hits[P._wheel_roll()] += 1
	var odds_ok := true
	for i in 8: odds_ok = odds_ok and absf(hits[i] / 46400.0 - P.wheel_chance(i)) < 0.012
	check(odds_ok, "rolls follow the weights %s" % str(hits))
	var gold_ev := 0.0
	var crystal_ev := 0.0
	for i in 8:
		var opts: Array = P.WHEEL_CURRENCY[P.WHEEL_LAYOUT[i]]
		for o in opts:
			var v: float = float(o[1]) * {"gold": 1, "crystal": P.CRYSTAL_GOLD, "obsidian": P.OBSIDIAN_GOLD}[o[0]]
			gold_ev += P.wheel_chance(i) * v / opts.size()
			if o[0] == "crystal": crystal_ev += P.wheel_chance(i) * float(o[1]) / opts.size()
	check(gold_ev < P.WHEEL_SPIN_CRYSTAL * P.CRYSTAL_GOLD and crystal_ev < P.WHEEL_SPIN_CRYSTAL,
		"a paid spin of currency returns less than it costs (%d gold worth, %.2f crystals)" % [gold_ev, crystal_ev])

	# ---- save / load
	P.wheel_spins = 41
	var keep: Array = P.wheel_today().duplicate(true)
	P.save_data()
	P.wheel_slots = []; P.wheel_spins = 0; P.wheel_day = ""
	P.load_data()
	check(P.wheel_spins == 41 and P.wheel_slots == keep and P.wheel_day == today, "the wheel is saved and loaded")

	# ---- lobby and screen
	state.reset_fixture()
	P.wheel_free_day = ""
	game.goto("lobby")
	await scene_changed
	for i in 3: await process_frame
	var badge = current_scene.get("_badge")
	check(badge != null and badge.is_visible_in_tree(), "the lobby EVENT card wears a FREE badge")
	var ev: String = current_scene.view.find_path("Button_Event")
	current_scene._on_click("Button_Event", ev)
	await scene_changed
	for i in 3: await process_frame
	var s = current_scene
	check(s.scene_file_path == "res://game/ui/screens/wheel.tscn", "EVENT opens the lucky wheel")
	check(s.spin_button.text == "FREE SPIN" and s.wheel.hub_text == "FREE", "the free spin is offered")
	check(s.odds_box.get_child_count() == 5, "today's odds list the five tiers")
	s.spin_time = 0.6
	var c0: int = P.crystal
	var shown_gold: int = P.gold
	s._spin()
	check(s.busy and s.spin_button.disabled and s.wheel.spinning, "spinning locks the button")
	var held: Array = s._held_top.duplicate()
	check(held.size() == 3 and held[1] == shown_gold and held[2] == c0, "the top bar keeps the old balances until the prize shows")
	var idx: int = s._pending.index
	var prize: Dictionary = s._pending.prize
	while s.wheel.spinning: await process_frame
	check(s.wheel.segment_at(s.wheel.angle) == idx, "the wheel lands on the slot paid (%d)" % idx)
	while s.prize_popup == null: await process_frame
	await process_frame
	var name_l: Label = s.prize_popup.find_child("Name", true, false)
	check(name_l != null and name_l.text == LW.prize_name(prize) and name_l.size.x > 100.0, "the prize pops up: %s" % LW.prize_name(prize))
	check(s._held_top.is_empty(), "the top bar shows the prize with it")
	s._close_prize()
	await process_frame
	check(not s.busy and s.spin_button.text.begins_with("SPIN") and s.spin_button.icon != null, "then a spin costs crystals: %s" % s.spin_button.text)
	if not LW.is_currency(prize):
		check(not s.wheel.slots.any(func(x): return x.kind == prize.kind and x.id == prize.id), "the item won left the wheel")
	P.crystal = 1
	s._refresh()
	s._spin()
	await process_frame
	check(not s.busy and P.crystal == 1 and s.find_children("*", "NPopup", true, false).size() == 1, "without crystals a message, no spin")
	# leaving while it turns: the prize is already paid, nothing runs on the freed screen
	P.crystal = 20
	s._refresh()
	s.spin_time = 0.3
	s._spin()
	var paid: Dictionary = s._pending.prize
	await create_timer(0.5).timeout   # landed, inside the pause before the pop-up
	game.goto("lobby")
	await scene_changed
	await create_timer(1.0).timeout
	# 20 - 5 for the spin, plus the prize when it is crystals itself (G24: the check failed on a 3-crystal prize)
	var want: int = 15 + (int(paid.amount) if str(paid.kind) == "crystal" else 0)
	check(P.crystal == want and (LW.is_currency(paid) or P.wheel_slot_owned(paid)), "leaving mid-spin keeps the paid prize (%s %s, crystals %d / %d)" % [paid.kind, paid.get("amount", ""), P.crystal, want])
	for i in 3: await process_frame
	check(current_scene.get("_badge") == null, "no FREE badge once the free spin is used")

	state.restore()
	await process_frame
	print("WHEEL TEST: %s (%d failures)" % ["PASS" if failures == 0 else "FAIL", failures])
	quit(1 if failures else 0)
