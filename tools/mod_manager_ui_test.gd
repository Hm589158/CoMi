extends SceneTree
## Modding M9: the Mod Manager screen (the MODS card of the main map) on a test mods folder: the
## card and its badge, the list and its states, the details (dependencies, errors, the no-sandbox
## warning), settings of a loaded and of a not-loaded mod, ENABLE/DISABLE and order (the change
## waits for APPLY here: tests turn the automatic apply off), TRUST & ENABLE through its
## confirmation (no restart offer), IMPORT of a .zip, APPLY in the session,
## profiles, DELETE (to .trash, data kept), SAFE MODE request, back to the map, and the layout in
## Arabic (RTL locales mirrored the screen: the trust button was off screen).
##   godot --headless --path . --script tools/mod_manager_ui_test.gd [-- ar]
##   xvfb-run godot --path . --script tools/mod_manager_ui_test.gd -- --shots=log/QA_mods [ar]   (pictures)

const TestState = preload("res://tools/test_state.gd")
const DIR := "user://mod_ui_test"
var failures := 0
var shots := ""

func check(ok: bool, what: String) -> void:
	print(("PASS " if ok else "FAIL ") + what)
	if not ok: failures += 1

func _init() -> void:
	await process_frame
	var ar := OS.get_cmdline_user_args().has("ar")
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--shots="): shots = a.substr(8)
	var locale0 := TranslationServer.get_locale()
	if ar: TranslationServer.set_locale("ar")
	if shots != "":
		root.size = Vector2i(2576, 1189)
		DirAccess.make_dir_recursive_absolute(shots)
	var state := TestState.new(self)
	state.reset_fixture()
	var mods = root.get_node("Mods")
	var game = root.get_node("Game")
	var mgr: ModManager = mods.manager
	var user0 := mgr.user_dir
	var data0 := mgr.data_dir
	var builtin0 := mgr.builtin_dir
	_rm(DIR)
	_write_mods()
	mgr.builtin_dir = DIR + "/builtin"   # the game ships no built-in mods: the test brings one
	await _reboot(mgr, DIR + "/mods", DIR + "/data")
	# ---- the main map has the MODS card beside BASE; OPTIONS no longer has the entry
	change_scene_to_file("res://game/ui/screens/options.tscn")
	for i in 6: await process_frame
	check(current_scene.get_node_or_null("ModsButton") == null, "OPTIONS has no MODS button any more")
	change_scene_to_file("res://game/ui/screens/lobby.tscn")
	for i in 8: await process_frame
	var lobby = current_scene
	var card: String = lobby.view.find_path(lobby.MODS_CARD)
	var base: String = lobby.view.find_path("MainMap/MainGroup/Button_Shop")
	check(card != "" and lobby.view.node(card).is_visible_in_tree(), "the map shows the MODS card")
	check((lobby.view.widgets[card + "/Label"] as Label).text == "MODS" and (lobby.view.widgets[card + "/Background"] as TextureRect).texture.resource_path.ends_with("mods_card.png"), "...with its label and art")
	var cr: Rect2 = (lobby.view.widgets[card + "/Background"] as Control).get_global_rect()
	var br: Rect2 = (lobby.view.widgets[base + "/Background"] as Control).get_global_rect()
	check(absf(cr.position.y - br.position.y) < 2.0 and cr.position.x > br.end.x and cr.position.x - br.end.x < br.size.x * 0.6, "...beside BASE, in its row (%s vs %s)" % [cr, br])
	check(lobby.mods_badge() == "!" and lobby._mods_badge != null and lobby._mods_badge.text == "!", "...with a \"!\" badge while a code mod waits for trust")
	check(lobby._mods_badge.get_global_rect().intersects(cr), "...the badge sits on the card (%s)" % lobby._mods_badge.get_global_rect())
	if lobby._badge:   # the EVENT card's FREE badge was mirrored off its card in Arabic too
		var er: Rect2 = (lobby.view.widgets[lobby.view.find_path("MainMap/MainGroup/Button_Event") + "/Background"] as Control).get_global_rect()
		check(lobby._badge.get_global_rect().intersects(er), "the EVENT card's FREE badge sits on its card")
	await _shot("1_map_card")
	lobby._on_click(lobby.MODS_CARD, card)
	for i in 10: await process_frame
	var scr = current_scene
	check(scr.scene_file_path.ends_with("mods.tscn"), "the MODS card opens the Mod Manager")
	# ---- the layout stays left-to-right and on screen, also in Arabic
	var vp := Rect2(Vector2.ZERO, scr.get_viewport_rect().size)
	var lr: Rect2 = scr._list_scroll.get_global_rect()
	var pr: Rect2 = scr._primary.get_global_rect()
	check(lr.end.x < pr.position.x and vp.encloses(lr) and vp.encloses(pr), "%s: list on the left, the main action on the right, both on screen (%s, %s)" % [TranslationServer.get_locale(), lr, pr])
	var mirrored := false
	for c in scr._ui.find_children("*", "Control", true, false):
		if (c as Control).is_layout_rtl(): mirrored = true
	check(not mirrored, "no control of the screen is laid out right-to-left")
	# ---- the list
	var rows: Array = scr._list.get_children().filter(func(c): return c is Button)
	check(rows.size() == mgr.registry.size() and mgr.registry.size() == 6, "one card per mod, in a scrolling list (%d cards, %d mods)" % [rows.size(), mgr.registry.size()])
	var chip: Control = rows[0].get_node("State")
	check(rows[0].get_global_rect().encloses(chip.get_global_rect()), "the state tag sits inside its card")
	check(scr.entries()[0].id == "house_rules" or mgr.registry.get_entry(scr.entries()[0].id).load_index == 0, "listed in load order")
	var states := {}
	for e: ModEntry in scr.entries(): states[e.id] = e.state_name()
	check(states.get("glow_hud") == "needs trust" and states.get("lonely") == "blocked" and states.get("broken") == "invalid" and states.get("big_guns") == "ready",
		"states shown: %s" % str(states))
	check(scr._status.text.contains("MODS") or scr._status.text.contains("SAVE"), "status line: %s" % scr._status.text)
	# ---- details
	scr._select("glow_hud")
	await process_frame
	var t: String = scr._detail.text
	check(scr._head_name.text == "Glow HUD" and t.contains("Requires: big_guns ^1") and t.contains("not sandboxed"), "details: name, dependency, the honest no-sandbox warning")
	check(not t.to_lower().contains("sandboxed: yes") and not t.to_lower().contains("safe to run"), "no claim that code is isolated")
	check(scr._notice_box.visible and scr._notice.text.contains("Needs your trust") and scr._notice.text.contains("not sandboxed"), "a code mod says it needs trust, honestly")
	check(scr._primary.text == "TRUST & ENABLE" and scr._primary.visible, "...and its main action is TRUST & ENABLE")
	scr._select("lonely")
	await process_frame
	check(scr._notice.text.contains("not installed") and scr._notice.text.contains("Blocked"), "a blocked mod says why: %s" % scr._notice.text.get_slice("•", 1).strip_edges())
	scr._select("broken")
	await process_frame
	check(scr._notice.text.contains("[color=#ff6a5a]") and scr._primary.text == "CANNOT LOAD" and scr._primary.disabled, "an invalid mod lists its errors and cannot be turned on")
	await _shot("2_list_errors")
	# ---- settings: a mod that is not loaded keeps them for its next start
	scr._select("glow_hud")
	await process_frame
	await process_frame
	var setting_rows: int = scr._settings.get_children().filter(func(c): return c is HBoxContainer).size()
	check(setting_rows == 4, "four setting controls (bool, float, enum, color): %d" % setting_rows)
	check(mgr.set_setting("glow_hud", "scale", 9.0) and is_equal_approx(float(mgr.setting_values("glow_hud").scale), 2.0), "inactive mod: setting clamped and stored")
	check(mgr.set_setting("glow_hud", "tint", Color.RED) and str(mgr.setting_values("glow_hud").tint) == "ff0000ff", "colour kept as text")
	check(not mgr.set_setting("glow_hud", "style", "nope") and not mgr.set_setting("glow_hud", "nothing", 1), "bad value / unknown key refused")
	check(FileAccess.file_exists(DIR + "/data/glow_hud/settings.json"), "stored in the mod's data folder")
	await _shot("3_settings_trust")
	# ---- TRUST & ENABLE through the confirmation
	mgr.set_enabled("glow_hud", false)
	mgr.restart_required = false
	scr._refresh()
	check(scr._primary.text == "TRUST & ENABLE", "a code mod offers TRUST & ENABLE (even when off)")
	scr._primary.pressed.emit()
	await process_frame
	var pop := _popup(scr)
	check(pop != null and not mgr.config.trust.has("glow_hud"), "TRUST & ENABLE asks first")
	await _shot("4_trust_confirm")
	if pop: pop._on_btn("Button_Yes", "")
	await process_frame
	await process_frame
	check(mgr.config.trust.has("glow_hud") and mgr.config.is_enabled("glow_hud", true) and mgr.restart_required, "trusted and on after YES; the change waits")
	check(scr._status.text.contains("PRESS APPLY") and scr._restart_tw != null, "the banner says PRESS APPLY and the APPLY button pulses")
	pop = _popup(scr)
	check(pop == null, "...and no restart is offered")
	await _shot("4b_apply_waits")
	while pop:
		pop.free()
		pop = _popup(scr)
	scr._refresh()
	check(scr._primary.text == "DISABLE" and _action(scr, "UNTRUST") != null and scr.state_label(mgr.registry.get_entry("glow_hud")) == "PENDING", "a trusted mod waiting for APPLY: DISABLE, UNTRUST, tag PENDING")
	# ---- loaded mod's settings go through its context
	scr._select("big_guns")
	await process_frame
	check(mgr.set_setting("big_guns", "damage_mul", 1.5) and float(mgr.context_of("big_guns").setting("damage_mul")) == 1.5, "loaded mod: setting applied at once")
	# ---- ON/OFF and order
	check(scr._primary.text == "DISABLE", "an active mod's main action is DISABLE")
	scr._primary.pressed.emit()
	await process_frame
	check(mgr.config.enabled.get("big_guns") == false, "DISABLE saved for the next start")
	check(scr._primary.text == "ENABLE" and scr._notice.text.contains("APPLY to load the change"), "...the button now reads ENABLE, and the mod says APPLY to load the change")
	var full: Array = mgr.config.order.duplicate()
	for other in mgr.load_order + mgr.registry.ids():
		if not other in full: full.append(other)
	var before: int = full.find("big_guns")
	_action(scr, "DOWN").pressed.emit()
	await process_frame
	check(_order(mgr).find("big_guns") == before + 1, "DOWN moves it in the player's order %s" % str(mgr.config.order))
	# ---- IMPORT a .zip
	var z := _make_zip()
	var res: Dictionary = scr.import_file(ProjectSettings.globalize_path(z))
	check(res.get("ok", false) and res.get("id") == "zipped" and (DirAccess.dir_exists_absolute(DIR + "/mods/zipped") or FileAccess.file_exists(DIR + "/mods/zipped.zip")), "IMPORT installs a .zip: %s" % str(res.get("message")))
	check(not FileAccess.file_exists(DIR + "/mods/.staging/incoming.zip"), "the staging copy is removed")
	var bad: Dictionary = scr.import_file(ProjectSettings.globalize_path(DIR + "/nothing.zip"))
	check(not bad.get("ok", true), "IMPORT of a missing file fails cleanly: %s" % str(bad.get("message")))
	var said := _popup(scr)
	check(said != null, "...and says so")
	while said:
		said.free()
		said = _popup(scr)
	var dup: Dictionary = mgr.import_mod(DIR + "/builtin/house_rules")
	check(not dup.get("ok", true) and str(dup.get("message")).contains("built into the game"), "a built-in mod cannot be replaced")
	await process_frame
	var pop2 := _popup(scr)
	check(pop2 == null and mgr.restart_required and not mgr.is_active("zipped"), "an imported data mod waits for APPLY, no restart offered (popup %s, waits %s, active %s)" % [pop2 != null, mgr.restart_required, mgr.is_active("zipped")])
	while pop2:
		pop2.free()
		pop2 = _popup(scr)
	# ---- APPLY: the waiting changes load in this session
	scr._on_restart()
	check(scr._status.text.contains("APPLYING"), "APPLY: the banner says it is applying")
	await mods.changes_applied
	scr._refresh()
	var gh: ModEntry = mgr.registry.get_entry("glow_hud")
	check(mgr.is_active("zipped") and not mgr.is_active("big_guns") and not mgr.restart_required and not scr._status.text.contains("APPLY"),
		"applied in the session: the imported mod runs, the disabled one is off")
	check(not mgr.is_active("glow_hud") and "\n".join(gh.errors).contains("big_guns"), "the trusted mod that needs it waits for it, and says why")
	var news := _popup(scr)
	check(news != null and _popup_text(news).contains("glow_hud") and not _popup_text(news).contains("broken"),
		"the apply names what newly could not load, not the mods that were broken already (%s)" % (_popup_text(news) if news else "no message"))
	while news:
		news.free()
		news = _popup(scr)
	await _shot("4c_applied")
	# ---- profiles
	scr._toggle_profiles()
	await process_frame
	check(scr._profile_box != null, "PROFILES panel opens")
	mgr.save_profile("pvp")
	mgr.set_enabled("big_guns", true)
	check(mgr.apply_profile("pvp") and mgr.config.enabled.get("big_guns") == false, "a profile brings back its on/off set")
	scr._toggle_profiles()
	scr._toggle_profiles()
	await process_frame
	await _shot("5_profiles")
	scr._toggle_profiles()
	# ---- DELETE: to .trash, data kept
	scr._select("zipped")
	await process_frame
	await _reboot(mgr, DIR + "/mods", DIR + "/data")
	check(mgr.registry.has("zipped"), "the imported mod is found on the next start")
	scr._select("zipped")
	scr._refresh()
	await process_frame
	var del := _action(scr, "DELETE")
	check(del != null and _action(scr, "DELETE") != null, "a player's mod offers DELETE")
	del.pressed.emit()
	await process_frame
	pop = _popup(scr)
	if pop: pop._on_btn("Button_Yes", "")
	await process_frame
	check(not FileAccess.file_exists(DIR + "/mods/zipped.zip") and not DirAccess.dir_exists_absolute(DIR + "/mods/zipped"), "DELETE removes it from the mods folder")
	check(DirAccess.dir_exists_absolute(DIR + "/mods/.trash"), "...into .trash (recoverable)")
	scr._select("house_rules")
	await process_frame
	check(_action(scr, "DELETE") == null, "a built-in mod cannot be deleted")
	# ---- SAFE MODE (the request only; the restart is not run in a test)
	mgr.request_safe_mode()
	var cfg := ConfigFile.new()
	cfg.load(DIR + "/mods/mods.cfg")
	check(cfg.get_value("boot", "safe_mode_next", false) == true, "SAFE MODE is kept for the next start")
	await _reboot(mgr, DIR + "/mods", DIR + "/data")
	check(mgr.safe_mode and not mgr.is_active("big_guns") and mgr.is_active("house_rules"), "the next start runs without the player's mods, built-in ones stay")
	scr._refresh()
	check(scr._status.text.contains("SAFE MODE"), "the screen says SAFE MODE")
	await _shot("6_safe_mode")
	check(scr.has_method("_on_restart") and mods.has_method("restart"), "APPLY is wired; Mods.restart stays as a last resort")
	# ---- back
	scr.on_back()
	for i in 8: await process_frame
	check(current_scene.scene_file_path.ends_with("lobby.tscn"), "BACK returns to the map")
	# ---- clean up
	mgr.builtin_dir = builtin0
	await _reboot(mgr, user0, data0)
	game.refresh_maps()
	state.restore()
	TranslationServer.set_locale(locale0)
	_rm(DIR)
	print("MOD MANAGER UI TEST: %s (%d failures)" % ["PASS" if failures == 0 else "FAIL", failures])
	Edition.force(-1)
	quit(1 if failures else 0)

func _order(mgr: ModManager) -> Array:
	return mgr.config.order

func _action(scr, text: String) -> Button:
	for b in scr._actions.get_children() + [scr._primary]:
		if b is Button and b.text == text and b.visible and not b.is_queued_for_deletion(): return b
	return null

func _popup(scr) -> Node:
	for c in scr.get_children():
		if c is NPopup and not c.is_queued_for_deletion(): return c
	return null

func _popup_text(p: NPopup) -> String:
	var l = p.widgets.get(p.find_path("CommonPopPanel/Label_Desc"))
	return str(l.text) if l else ""

func _shot(name: String) -> void:
	if shots == "": return
	for i in 4: await process_frame
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png(shots.path_join("mods_%s.png" % name))

func _reboot(mgr: ModManager, user_dir: String, data_dir: String) -> void:
	mgr.shutdown_all()
	mgr.user_dir = user_dir
	mgr.data_dir = data_dir
	mgr.boot(PackedStringArray())
	await process_frame
	await process_frame

func _write_mods() -> void:
	var base := {"game_version": ">=0.19", "api_version": "^1"}
	_json(DIR + "/builtin/house_rules/mod.json", base.merged({"id": "house_rules", "name": "House Rules", "version": "1.0.0", "type": "data",
		"description": "A built-in mod (a game that ships one lists it first)."}, true))
	_json(DIR + "/mods/big_guns/mod.json", base.merged({"id": "big_guns", "name": "Big Guns", "version": "1.1.0", "type": "data",
		"description": "A heavier rifle.", "authors": ["Test"], "license": "CC0-1.0", "data": ["content.json"],
		"settings": [{"key": "damage_mul", "type": "float", "default": 1.0, "min": 0.5, "max": 3.0, "label": "Damage"}]}, true))
	_json(DIR + "/mods/big_guns/content.json", [{"registry": "weapons", "entries": {"heavy": {"base": "weapon_005", "TextName": "HEAVY RIFLE"}}}])
	_json(DIR + "/mods/glow_hud/mod.json", base.merged({"id": "glow_hud", "name": "Glow HUD", "version": "0.3.0", "type": "script",
		"entry": "main.gd", "dependencies": {"big_guns": "^1"}, "network": "client", "settings": [
			{"key": "on", "type": "bool", "default": true, "label": "Glow"},
			{"key": "scale", "type": "float", "default": 1.0, "min": 0.5, "max": 2.0, "label": "Size"},
			{"key": "style", "type": "enum", "options": ["soft", "sharp"], "default": "soft", "label": "Style"},
			{"key": "tint", "type": "color", "default": "#66ccffff", "label": "Colour"}]}, true))
	_text(DIR + "/mods/glow_hud/main.gd", "extends RefCounted\nfunc _mod_init(c) -> void:\n\tpass\n")
	_json(DIR + "/mods/lonely/mod.json", base.merged({"id": "lonely", "name": "Lonely", "version": "1.0.0", "type": "data", "dependencies": {"friend_mod": "^1"}}, true))
	_json(DIR + "/mods/old_one/mod.json", base.merged({"id": "old_one", "name": "Old One", "version": "1.0.0", "type": "data"}, true))
	_text(DIR + "/mods/broken/mod.json", "{\"id\": \"broken\", \"version\": \"one\"")

func _make_zip() -> String:
	var p := DIR + "/zipped.zip"
	var zp := ZIPPacker.new()
	zp.open(p)
	zp.start_file("mod.json")
	zp.write_file(JSON.stringify({"id": "zipped", "name": "Zipped", "version": "2.0.0", "type": "data", "game_version": "*", "api_version": "*"}).to_utf8_buffer())
	zp.close_file()
	zp.close()
	return p

func _json(p: String, v: Variant) -> void:
	_text(p, JSON.stringify(v))

func _text(p: String, text: String) -> void:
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
