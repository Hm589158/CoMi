extends SceneTree
## Modding M12: the SDK's six example mods (sdk/examples) in the real game, installed the way a
## player installs them: each is packed into a flat .zip and IMPORTed through the Mod Manager's
## code, the script mods are TRUSTed, and the Mods autoload restarts on a temporary folder.
##   neon_arsenal (content)       weapons, a suit, a patch, its own icon
##   neon_arsenal_plus (data)     depends on neon_arsenal ^1.0 (optional: hardcore), builds on its entries
##   vampire_rules (overhaul)     a rules mode played in a real match
##   hardcore (script, system)    damage, shields, rewards; "replaces": ["damage_rules"]
##   streak_hud (script, UI)      an overlay during matches
##   veteran_ranks (script)       progression; installed as 1.0.0, then updated to 1.1.0 (save migrated)
## Then: parking of the player's items when a mod is off, missing and circular dependencies, a
## "replaces" conflict and the player's order, corrupt packages / manifests / saves, safe mode,
## disabling, a run with no mods (tables as before), costs. With a display (xvfb) it also saves
## screenshots to log/QA_mods/.
##   godot --headless --path . --script tools/modding_examples_test.gd

const TestState = preload("res://tools/test_state.gd")
const DIR := "user://modding_examples_test"
const EX := "res://sdk/examples"
const IDS := ["neon_arsenal", "neon_arsenal_plus", "vampire_rules", "hardcore", "streak_hud", "veteran_ranks"]
const CODE := ["vampire_rules", "hardcore", "streak_hud", "veteran_ranks"]
const VETERAN_V1 := """extends RefCounted
## Veteran Ranks 1.0.0 (save_version 1): only counts kills.
var ctx
var kills := 0
func _mod_init(c) -> void:
	ctx = c
	kills = int(c.save.load_slot("state", {}).get("kills", 0))
	c.on("actor.died", func(p): if p.killer != null and p.killer == c.api.player.actor() and p.actor != p.killer: kills += 1)
func _mod_shutdown() -> void:
	ctx.save.save_slot({"kills": kills})
"""
var failures := 0
var shots := false

func check(ok: bool, what: String) -> void:
	print(("PASS " if ok else "FAIL ") + what)
	if not ok: failures += 1

func _init() -> void:
	await process_frame
	shots = DisplayServer.get_name() != "headless"
	var state := TestState.new(self)
	state.reset_fixture()
	var mods = root.get_node("Mods")
	var game = root.get_node("Game")
	var profile = root.get_node("Profile")
	var mgr: ModManager = mods.manager
	var user0 := mgr.user_dir
	var data0 := mgr.data_dir
	var edition = load("res://game/core/edition.gd")
	edition.force(0)   # Classic: the edition without Zombies, where the mods' modes take its card
	_rm(DIR)
	DirAccess.make_dir_recursive_absolute(DIR + "/in")
	# ---- a run with no player mods: the reference tables
	await _reboot(mgr, DIR + "/mods", DIR + "/data")
	check(mgr.active_ids() == ["comi_zombies"] and mgr.fingerprint() == "none", "no player mods: only the built-in Zombies %s" % str(mgr.active_ids()))
	var base := _tables(mods)
	# ---- install: every example as a flat .zip through IMPORT; veteran_ranks first as 1.0.0
	for id in IDS:
		var mf := {}
		var files := {}
		if id == "veteran_ranks":
			mf = {"version": "1.0.0", "save_version": 1}
			files = {"main.gd": VETERAN_V1}
		var zp := DIR + "/in/%s.zip" % id
		check(_zip_example(id, zp, mf, files) == OK, "%s packed into a flat zip" % id)
		var r: Dictionary = mgr.import_mod(ProjectSettings.globalize_path(zp))
		check(r.ok and not r.updated, "IMPORT %s: %s" % [id, r.message])
	check(mgr.restart_required, "imports ask for a restart")
	await _reboot(mgr, DIR + "/mods", DIR + "/data")
	for id in IDS:
		var want := "needs trust" if id in CODE else "ready"
		check(_state(mgr, id) == want, "%s after the restart: %s (%s)" % [id, _state(mgr, id), _why(mgr, id)])
	for id in CODE: mgr.set_trusted(id, true)
	await _reboot(mgr, DIR + "/mods", DIR + "/data")
	check(IDS.all(func(id): return _state(mgr, id) == "ready"), "all six ready once trusted %s" % str(IDS.map(func(id): return _state(mgr, id))))
	# ---- veteran_ranks 1.0.0 plays, then the 1.1.0 update migrates its save
	var v1 = mgr.registry.get_entry("veteran_ranks").instance
	v1.kills = 30
	mgr.shutdown_all()   # 1.0.0 saves {"kills": 30} at save version 1
	var raw = JSON.parse_string(FileAccess.get_file_as_string(DIR + "/data/veteran_ranks/state.json"))
	check(raw is Dictionary and int(raw.get("save_version", 0)) == 1 and int(raw.data.kills) == 30, "veteran_ranks 1.0.0 saved at save version 1 %s" % str(raw))
	var zp11 := DIR + "/in/veteran_ranks-1.1.0.zip"
	_zip_example("veteran_ranks", zp11)
	var up: Dictionary = mgr.import_mod(ProjectSettings.globalize_path(zp11))
	check(up.ok and up.updated and up.previous == "1.0.0" and up.message.contains("1.0.0 -> 1.1.0"), "update: %s" % up.message)
	check(_files(DIR + "/mods/.backup").any(func(f): return f.begins_with("veteran_ranks-1.0.0")), "the old version is kept in .backup %s" % str(_files(DIR + "/mods/.backup")))
	await _reboot(mgr, DIR + "/mods", DIR + "/data")
	check(_state(mgr, "veteran_ranks") == "needs trust", "changed code needs the player's trust again (%s)" % _state(mgr, "veteran_ranks"))
	mgr.set_trusted("veteran_ranks", true)
	await _reboot(mgr, DIR + "/mods", DIR + "/data")
	var vr = mgr.registry.get_entry("veteran_ranks").instance
	check(mgr.registry.get_entry("veteran_ranks").version() == "1.1.0" and int(vr.state.kills) == 30 and int(vr.state.rank) == 1 and vr.state.paid == [1], "1.1.0 migrated the 1.0.0 save: %s" % str(vr.state))
	check(FileAccess.file_exists(DIR + "/data/veteran_ranks/state.json.premigrate"), "the save before the migration is kept (.premigrate)")
	# ---- order, dependencies, LAN
	var lo := mgr.load_order
	check(lo.find("neon_arsenal") < lo.find("neon_arsenal_plus") and lo.find("hardcore") < lo.find("neon_arsenal_plus"), "dependency and optional dependency load first %s" % str(lo))
	check(mgr.network_mods() == ["hardcore@1.0.0", "neon_arsenal@1.0.0", "neon_arsenal_plus@1.0.0"], "LAN: only network \"content\" mods split rooms %s" % str(mgr.network_mods()))
	# ---- content
	var pc: Dictionary = DB.WEAPONS.get("neon_arsenal:plasma_carbine", {})
	var mk2: Dictionary = DB.WEAPONS.get("neon_arsenal_plus:plasma_carbine_mk2", {})
	check(pc.get("TextName") == "PLASMA CARBINE" and int(pc.get("AttrDMG", 0)) == 46 and pc.get("Type") == DB.WEAPONS.weapon_001.Type, "content: the carbine inherits the MARAUDER row")
	check(int(pc.get("AttrRPM", 0)) == 500 and int(mk2.get("AttrDMG", 0)) == 52 and mk2.get("TextName") == "PLASMA CARBINE MK2" and mk2.get("Model") == pc.get("Model"), "dependency: the Plus pack patches and builds on Neon Arsenal's carbine")
	check(int(DB.WEAPONS.weapon_001.AttrACC) == 74 and DB.AVATARS.get("neon_arsenal:neon_suit", {}).get("TextName") == "NEON SUIT", "content: patch of an original weapon, new suit")
	var icon := ModContext.load_raw(mgr.registry.get_entry("neon_arsenal").package.path.path_join("icon.png"))
	check(icon is Texture2D and icon.get_width() == 64, "the content mod's own icon loads from the raw PNG")
	check("neon_arsenal:plasma_carbine" in profile.shop_weapons(), "the shop lists the mod weapon")
	# ---- the gameplay mode in the lobby and in a match
	check(GameModes.rules_modes() == ["Vampire Deathmatch"] and GameModes.available("Vampire Deathmatch"), "Classic: the rules mode is offered %s" % str(GameModes.rules_modes()))
	var lobby = load("res://game/ui/screens/lobby.gd").new()
	check(lobby._mode_of("Button_FightForCash") == "Vampire Deathmatch" and lobby._ported("Vampire Deathmatch"), "the lobby's Fight for Cash card plays it")
	lobby.free()
	await _match(mods, game, profile, mgr)
	# ---- the player's items when a mod is off: parked, then given back
	mods.api.inventory.give("neon_arsenal:plasma_carbine")
	mods.api.inventory.give("neon_arsenal_plus:plasma_carbine_mk2")
	mods.api.inventory.give("neon_arsenal:neon_suit")
	mods.api.inventory.equip_weapon("neon_arsenal:plasma_carbine", 0)
	mods.api.inventory.equip_avatar("neon_arsenal:neon_suit")
	profile.save_data()
	mgr.set_enabled("neon_arsenal", false)
	await _reboot(mgr, DIR + "/mods", DIR + "/data")
	check(_state(mgr, "neon_arsenal") == "disabled" and _state(mgr, "neon_arsenal_plus") == "blocked" and _why(mgr, "neon_arsenal_plus").contains("neon_arsenal"), "turned off: the mod that needs it is blocked: %s" % _why(mgr, "neon_arsenal_plus"))
	profile.load_data()
	check(not DB.WEAPONS.has("neon_arsenal:plasma_carbine") and profile.equip[0] == "weapon_001" and profile.avatar == "epuip_002", "its content is gone, the slots fall back to the starters")
	check(profile.parked.get("weapons", {}).has("neon_arsenal:plasma_carbine") and profile.parked.get("weapons", {}).has("neon_arsenal_plus:plasma_carbine_mk2") and profile.parked.get("avatar") == "neon_arsenal:neon_suit", "the items are parked, not deleted %s" % str(profile.parked))
	check(mods.missing_mods().has("neon_arsenal") and mods.missing_mods().has("neon_arsenal_plus"), "the Mod Manager names the missing mods %s" % str(mods.missing_mods().keys()))
	mgr.set_enabled("neon_arsenal", true)
	await _reboot(mgr, DIR + "/mods", DIR + "/data")
	profile.load_data()
	check(profile.weapons.has("neon_arsenal_plus:plasma_carbine_mk2") and profile.equip[0] == "neon_arsenal:plasma_carbine" and profile.avatar == "neon_arsenal:neon_suit" and profile.parked.is_empty(), "turned on again: items and slots come back")
	# ---- missing dependency: uninstalled, its data kept, installed again
	check(mgr.uninstall("neon_arsenal"), "uninstall neon_arsenal")
	await _reboot(mgr, DIR + "/mods", DIR + "/data")
	check(mgr.registry.get_entry("neon_arsenal") == null and _state(mgr, "neon_arsenal_plus") == "blocked" and _why(mgr, "neon_arsenal_plus").contains("not installed"), "missing dependency: %s" % _why(mgr, "neon_arsenal_plus"))
	check(_files(DIR + "/mods/.trash").any(func(f): return f.begins_with("neon_arsenal-1.0.0")), "the removed mod goes to .trash, not deleted")
	check(mgr.import_mod(ProjectSettings.globalize_path(DIR + "/in/neon_arsenal.zip")).ok, "installed again")
	# ---- conflicts, circular dependencies, a broken manifest
	_write(DIR + "/mods/soft_rules/mod.json", JSON.stringify({"id": "soft_rules", "name": "Soft Rules", "version": "1.0.0", "type": "data",
		"game_version": ">=0.19", "api_version": "^1", "replaces": ["damage_rules"]}))
	for pair in [["cyc_x", "cyc_y"], ["cyc_y", "cyc_x"]]:
		_write(DIR + "/mods/%s/mod.json" % pair[0], JSON.stringify({"id": pair[0], "name": pair[0], "version": "1.0.0", "type": "data",
			"game_version": ">=0.19", "api_version": "^1", "dependencies": {pair[1]: "*"}}))
	_write(DIR + "/mods/broken_one/mod.json", "{ \"id\": \"broken_one\", ")
	mgr.set_order(["hardcore", "soft_rules"])
	await _reboot(mgr, DIR + "/mods", DIR + "/data")
	check(_state(mgr, "hardcore") == "ready" and _state(mgr, "soft_rules") == "blocked" and _why(mgr, "soft_rules").contains("damage_rules"), "\"replaces\" conflict: the later one is blocked: %s" % _why(mgr, "soft_rules"))
	check(_state(mgr, "cyc_x") == "blocked" and _state(mgr, "cyc_y") == "blocked" and _why(mgr, "cyc_x").contains("circular"), "circular dependency: %s" % _why(mgr, "cyc_x"))
	check(_state(mgr, "broken_one") == "invalid" and _state(mgr, "neon_arsenal") == "ready" and _state(mgr, "neon_arsenal_plus") == "ready", "a broken mod.json: that mod is invalid (%s), the others load" % _why(mgr, "broken_one").left(60))
	mgr.set_order(["soft_rules", "hardcore"])
	await _reboot(mgr, DIR + "/mods", DIR + "/data")
	check(_state(mgr, "soft_rules") == "ready" and _state(mgr, "hardcore") == "blocked" and _state(mgr, "neon_arsenal_plus") == "ready", "the player's order decides which of the two loads; an optional dependency missing does not block")
	mgr.set_order(["veteran_ranks", "streak_hud"])
	for id in ["soft_rules", "cyc_x", "cyc_y", "broken_one"]: ModManager._remove_tree(DIR + "/mods/" + id)
	await _reboot(mgr, DIR + "/mods", DIR + "/data")
	check(mgr.load_order.find("veteran_ranks") < mgr.load_order.find("streak_hud") and IDS.all(func(id): return _state(mgr, id) == "ready"), "the player's order (UP / DOWN) %s" % str(mgr.load_order))
	# ---- corrupt files
	var good := FileAccess.get_file_as_bytes(DIR + "/in/hardcore.zip")
	var cut := FileAccess.open(DIR + "/in/cut.zip", FileAccess.WRITE)
	cut.store_buffer(good.slice(0, good.size() / 2))
	cut.close()
	var bad: Dictionary = mgr.import_mod(ProjectSettings.globalize_path(DIR + "/in/cut.zip"))
	check(not bad.ok and bad.get("message", "") != "", "a truncated zip is refused: %s" % bad.get("message", ""))
	vr = mgr.registry.get_entry("veteran_ranks").instance
	vr.save()   # a second write: the first one is now state.json.bak1
	_write(DIR + "/data/veteran_ranks/state.json", "\u0000garbage{")
	await _reboot(mgr, DIR + "/mods", DIR + "/data")
	vr = mgr.registry.get_entry("veteran_ranks").instance
	check(int(vr.state.kills) >= 30, "a damaged mod save is read from its backup (kills %d)" % int(vr.state.kills))
	# ---- disabling one mod, safe mode
	mgr.set_enabled("streak_hud", false)
	await _reboot(mgr, DIR + "/mods", DIR + "/data")
	check(_state(mgr, "streak_hud") == "disabled" and mods.api.ui.layer().get_node_or_null("StreakHud") == null, "turned off: its overlay is gone")
	mgr.set_enabled("streak_hud", true)
	mgr.request_safe_mode()
	await _reboot(mgr, DIR + "/mods", DIR + "/data")
	check(mgr.safe_mode and mgr.active_ids() == ["comi_zombies"] and not DB.WEAPONS.has("neon_arsenal:plasma_carbine") and GameModes.rules_modes().is_empty(), "safe mode: none of the player's mods (%s)" % mgr.safe_reason)
	await _reboot(mgr, DIR + "/mods", DIR + "/data")
	check(not mgr.safe_mode and IDS.all(func(id): return _state(mgr, id) == "ready"), "the next start is normal again")
	# ---- costs
	var boot_ms := mgr.boot_usec / 1000.0
	check(boot_ms < 1000.0, "boot with the six examples: %.1f ms" % boot_ms)
	var t0 := Time.get_ticks_usec()
	for i in 10000: mods.hooks.modify("combat.damage_taken", 40.0, {"target": null, "attacker": null, "amount": 40.0})
	var per := (Time.get_ticks_usec() - t0) / 10000.0
	check(per < 20.0, "combat.damage_taken through Hardcore Rules: %.2f us a hit" % per)
	if shots: await _manager_shot(game)
	# ---- no mods again: every table as it was
	await _reboot(mgr, DIR + "/empty", DIR + "/data")
	var after := _tables(mods)
	for k in base: check(base[k] == after[k], "no mods again: %s as before" % k)
	await _reboot(mgr, user0, data0)
	profile.parked = {}
	state.restore()
	_rm(DIR)
	Edition.force(-1)
	print("MODDING EXAMPLES TEST: %s (%d failures)" % ["PASS" if failures == 0 else "FAIL", failures])
	quit(1 if failures else 0)

## A match of Vampire Deathmatch with Hardcore Rules, Streak HUD and Veteran Ranks running.
func _match(mods, game, profile, mgr: ModManager) -> void:
	game.settings.mode = "Vampire Deathmatch"
	game.settings.map = GameModes.maps("Vampire Deathmatch")[0].id
	game.settings.bots_per_team = 4
	game.settings.kill_limit = 100
	change_scene_to_file("res://game/match.tscn")
	await scene_changed
	for i in 5: await physics_frame
	var m = current_scene
	var mode = m.get_node_or_null("ModMode")
	check(m.mod_mode != null and mode != null and mode.ctx != null, "the match runs the mode's controller")
	var p = m.player
	var bots: Array = mods.api.entity.actors().filter(func(a): return not a.is_player)
	for a in [p] + bots: a.invuln = 0.0
	bots = bots.filter(func(a): return a.team != p.team)   # the player's kills (no friendly fire)
	check(bots.size() == 4, "four enemy bots")
	var hud: Control = mods.api.ui.layer().get_node_or_null("StreakHud")
	check(hud != null and hud.visible and hud.get_child(0).text.begins_with("STREAK 0"), "UI: the streak panel shows in the match")
	# Hardcore Rules: damage x1.5, shields off by setting
	var before: float = p.hp + p.shield
	p.take_damage(40.0, null, false, "test")
	check(is_equal_approx(before - (p.hp + p.shield), 60.0), "system: Hardcore Rules makes a 40 hit cost %.1f" % (before - (p.hp + p.shield)))
	check(mgr.set_setting("hardcore", "no_shields", true) and is_equal_approx(float(mods.hooks.modify("actor.max_shield", 150.0, {"actor": p, "avatar": "", "is_player": true})), 0.0), "system: the No shields setting applies at once")
	mgr.set_setting("hardcore", "no_shields", false)
	# Vampire Deathmatch: a kill heals 60; a hit drains 25% of what it did
	mgr.set_setting("vampire_rules", "lifesteal", 0.0)
	p.hp = 50.0
	mods.api.combat.kill(bots[0], p)
	check(is_equal_approx(p.hp, 110.0), "gameplay: a kill heals the killer by 60 (hp %.1f)" % p.hp)
	mgr.set_setting("vampire_rules", "lifesteal", 0.25)
	p.hp = 50.0
	var b = bots[1]
	var bb: float = b.hp + b.shield
	mods.api.combat.damage(b, 40.0, p)
	check(is_equal_approx(bb - (b.hp + b.shield), 60.0) and is_equal_approx(p.hp, 65.0), "gameplay: the 60 hit (Hardcore x1.5) drains 15 back (hp %.1f)" % p.hp)
	# Veteran Ranks: the fourth kill reaches VETERAN (100 kills): crystals once, more experience
	var vr = mgr.registry.get_entry("veteran_ranks").instance
	var cr0: int = profile.crystal
	var ups := []
	mgr.context_of("hardcore").on("veteran_ranks.rank_up", func(e): ups.append(e.name))
	vr.state.kills = 97
	mods.api.combat.kill(b, p)
	mods.api.combat.kill(bots[2], p)
	check(int(vr.state.kills) == 99 and int(vr.state.rank) == 1, "progression: kills counted (%d)" % int(vr.state.kills))
	mods.api.combat.kill(bots[3], p)
	check(int(vr.state.rank) == 2 and profile.crystal == cr0 + 10 and ups == ["VETERAN"], "progression: VETERAN, +10 crystals, event veteran_ranks.rank_up %s" % str(ups))
	check(hud.get_child(0).text.begins_with("STREAK 4"), "UI: STREAK 4 (%s)" % hud.get_child(0).text)
	if shots: await _shot("examples_match")
	mgr.set_setting("streak_hud", "corner", "top_left")
	check(hud.get_global_rect().position.x < 200.0, "UI: the corner setting moves the panel at once")
	mods.api.combat.kill(p, b)
	check(hud.get_child(0).text.begins_with("STREAK 0") and hud.get_child(0).text.contains("BEST 4"), "UI: a death resets the streak, the best stays (%s)" % hud.get_child(0).text)
	# the end: Hardcore +50% gold for a win, Veteran +10% experience at rank 2
	m.score = [0, 0]
	m.score[p.team] = 5
	m._end()
	var base_r: Dictionary = profile.match_reward("Vampire Deathmatch", p.kills, true, 5)
	var r: Dictionary = game.last_result.rewards
	check(int(r.gold) == int(base_r.gold * 1.5) and int(r.exp) == int(base_r.exp) + int(round(int(base_r.exp) * 2 * 0.05)), "rewards: gold %d (base %d), exp %d (base %d)" % [r.gold, base_r.gold, r.exp, base_r.exp])
	check(not hud.visible, "UI: the panel hides when the match ends")
	m.queue_free()
	await process_frame
	await process_frame
	check(not mods.events.has_listeners("actor.damaged"), "the mode's listeners left with the match")
	check(FileAccess.file_exists(DIR + "/data/streak_hud/best.json") and int(vr.state.kills) == 100, "the UI and progression mods saved their data")
	mgr.set_setting("streak_hud", "corner", "top_center")

func _manager_shot(game) -> void:
	change_scene_to_file("res://game/ui/screens/mods.tscn")
	await scene_changed
	for i in 6: await process_frame
	await _shot("examples_manager")

func _shot(name: String) -> void:
	await process_frame
	await RenderingServer.frame_post_draw
	DirAccess.make_dir_recursive_absolute("res://log/QA_mods")
	root.get_texture().get_image().save_png("res://log/QA_mods/%s.png" % name)

func _tables(mods) -> Dictionary:
	return {"weapons": JSON.stringify(DB.WEAPONS, "", true), "avatars": JSON.stringify(DB.AVATARS, "", true),
		"levels": JSON.stringify(DB.LEVEL_EXP, "", true), "modes": str(GameModes.table.keys()), "tips": DB.LOADING_TIPS.size(),
		"hooks": str(GameHooks.POINTS.keys().filter(func(h): return mods.hooks.active(h)))}

func _state(mgr: ModManager, id: String) -> String:
	var e := mgr.registry.get_entry(id)
	return e.state_name() if e else "missing"

func _why(mgr: ModManager, id: String) -> String:
	var e := mgr.registry.get_entry(id)
	return "; ".join(PackedStringArray(e.errors)) if e else ""

## Packs sdk/examples/<id> as a player gets it: a flat zip (raw files, no .import), with mod.json
## fields and files replaced if asked.
func _zip_example(id: String, out: String, manifest := {}, replace := {}) -> Error:
	var src := EX.path_join(id)
	var zp := ZIPPacker.new()
	var err := zp.open(out)
	if err != OK: return err
	for rel in ModExporter.list_files(src):
		if rel.ends_with(".import"): continue
		var bytes := FileAccess.get_file_as_bytes(src.path_join(rel))
		if rel == "mod.json" and not manifest.is_empty():
			var d: Dictionary = JSON.parse_string(bytes.get_string_from_utf8())
			d.merge(manifest, true)
			bytes = JSON.stringify(d, "  ").to_utf8_buffer()
		if replace.has(rel): bytes = str(replace[rel]).to_utf8_buffer()
		zp.start_file(rel)
		zp.write_file(bytes)
		zp.close_file()
	return zp.close()

func _reboot(mgr: ModManager, user_dir: String, data_dir: String) -> void:
	mgr.shutdown_all()
	mgr.user_dir = user_dir
	mgr.data_dir = data_dir
	mgr.boot(PackedStringArray())
	await process_frame
	await process_frame

## Files and folders in `p` (a folder mod is backed up / trashed as a folder).
func _files(p: String) -> Array:
	if not DirAccess.dir_exists_absolute(p): return []
	return Array(DirAccess.get_files_at(p)) + Array(DirAccess.get_directories_at(p))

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
