extends SceneTree
## Real countdown UI -> Profile selection -> Match respawn; preserve fighter/camera identity.
var failures := 0
var game
var prof
var m
var hud
var player
func check(ok: bool, message: String) -> void:
	print(("PASS " if ok else "FAIL ") + message)
	if not ok: failures += 1
func settle() -> void:
	for i in 4: await process_frame
func choose(index: int, touch_only := false) -> void:
	var path: String = hud.hero_view.find_path("Select_Equip%d" % (index + 1))
	var hit: Control = hud.hero_view.nodes[path].get_node("_hit")
	var pos := root.get_final_transform() * hit.get_global_rect().get_center()
	var emulate: bool = ProjectSettings.get_setting("input_devices/pointing/emulate_mouse_from_touch", true)
	if touch_only: ProjectSettings.set_setting("input_devices/pointing/emulate_mouse_from_touch", false)
	for down in [true,false]:
		var e: InputEvent
		if touch_only:
			e = InputEventScreenTouch.new(); e.index = 4
		else:
			e = InputEventMouseButton.new(); e.button_index = MOUSE_BUTTON_LEFT
		e.position = pos; e.pressed = down
		root.push_input(e)
	ProjectSettings.set_setting("input_devices/pointing/emulate_mouse_from_touch", emulate)
func capture(name: String) -> void:
	if DisplayServer.get_name() == "headless" or OS.get_cmdline_user_args().is_empty(): return
	await settle(); await RenderingServer.frame_post_draw
	check(root.get_texture().get_image().save_png(OS.get_cmdline_user_args()[0].path_join(name+".png")) == OK,"saved "+name)
func die() -> void:
	player.invuln = 0.0; player.take_damage(999999, null, false, "fall")
	hud._process(0.0)
func respawn() -> void:
	m._process(6.0); await settle()
	player.get_node("Controller")._update_camera(1.0)
	hud._process(0.0)
func _init() -> void:
	await process_frame
	game = root.get_node("Game"); prof = root.get_node("Profile")
	var settings: Dictionary = game.settings.duplicate(true)
	var saved := {}
	for p in prof.get_property_list():
		if p.usage & PROPERTY_USAGE_SCRIPT_VARIABLE:
			var v = prof.get(p.name)
			saved[p.name] = v.duplicate(true) if v is Dictionary or v is Array else v
	var had_save := FileAccess.file_exists(prof.PATH)
	var bytes := FileAccess.get_file_as_bytes(prof.PATH) if had_save else PackedByteArray()
	var mouse := Input.mouse_mode; var layout := root.get_layout_direction(); var locale := TranslationServer.get_locale()
	root.set_layout_direction(Window.LAYOUT_DIRECTION_RTL); TranslationServer.set_locale("ar")
	prof.reset(); prof.level = 31; prof.hero_set2 = true
	prof.professions = {"10":{"a":6,"w":3},"7":{"a":6,"w":2}}
	prof.hero_sets = [{"prof":"10","skill":"6"},{"prof":"7","skill":"3"}]
	prof.skills = {"3":0,"6":0}; prof.skill_equip = ["3", ""]
	prof.weapons["weapon_005"] = 1; prof.equip = ["weapon_005","weapon_002",""]
	prof.slot_unlocked = [true,true,false]
	prof.props = {"37":1,"38":1,"1":1}; prof.prop_sets = [["1"],["37","38"],[]]
	prof.battle_set = 0
	var gold: int = prof.gold; var crystal: int = prof.crystal
	game.settings.map = "Map010_Net"; game.settings.mode = "Team Deathmatch"
	game.settings.bots_per_team = 1; game.settings.kill_limit = 999; game.settings.time_limit = 300
	game.settings.avatar = prof.battle_avatar(); game.settings.loadout = prof.battle_loadout()
	game.settings.weapon = game.settings.loadout[0]; game.settings.secondary = "weapon_002"
	change_scene_to_file("res://game/match.tscn"); await scene_changed
	for i in 6: await physics_frame
	m = current_scene; hud = m.hud; player = m.player
	m.set_process(false); hud.set_process(false)
	for a in get_nodes_in_group("actors"):
		a.set_physics_process(false); a.get_node("Controller").set_physics_process(false)
	var actor_id: int = player.get_instance_id()
	var controller = player.get_node("Controller")
	var cam = controller.cam
	player.kills = 7
	check(not m.select_battle_set(1) and not hud.hero_view.visible, "alive players cannot change hero or open countdown selection")
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	var bullet = load("res://game/core/projectile.gd").new()
	bullet.shooter = player; bullet.damage = 100.0; bullet.speed = 0.0; bullet.life = 100.0
	m.add_child(bullet); bullet.launch(player.eye(), Vector3.UP); bullet.snap()
	bullet.set_physics_process(false); bullet.visible = false
	var launch_damage: float = bullet.snap_damage
	var placed = load("res://game/core/skill_item.gd").new()
	m.add_child(placed); placed.setup_item(player,100)
	die()
	check(not player.alive and hud.hero_view.visible and m.respawn_in(player) == 5.0, "death opens the original selector during the five-second countdown")
	var digit_path: String = hud.hero_view.find_path("Image_Revive_CountDown1")
	check(hud.hero_view.widgets.has(digit_path) and hud.hero_view.widgets[digit_path].texture != null, "numeric-looking original countdown sprites load correctly")
	check(hud.view.widgets[hud.p.countdown].text == "", "legacy respawn text does not overlap the original selection cards")
	for seconds in [4,3,2]:
		m._respawn[player] = float(seconds); hud._process(0.0)
		check(hud.hero_view.widgets[digit_path].texture.region == load("res://game/ui/ngui_view.gd").sprite_tex("GameUI",str(seconds)).region, "countdown shows original digit %d" % seconds)
	m._respawn[player] = 5.0; hud._process(0.0)
	m.on_app_paused()
	check(paused and not hud.hero_view.visible and m.respawn_in(player) == 5.0, "focus loss pauses countdown and hides the chooser")
	m.toggle_pause(); hud._process(0.0)
	check(not paused and hud.hero_view.visible, "resuming a death countdown restores the chooser")
	choose(1, true)
	check(prof.battle_set == 1 and player.hero == null and not player.alive, "countdown screen touch selects hero without an immediate revival")
	await capture("hero_countdown_2576_ar")
	# Last-second lock follows Halo_RevivePopPanel.UpdateTime.
	m._respawn[player] = 0.8; hud._process(0.0)
	choose(2)
	check(prof.battle_set == 1 and not m.select_battle_set(2), "last countdown second locks selection")
	await respawn()
	check(player.alive and not hud.hero_view.visible and player.hero.prof == "10", "revival applies the selected sniper hero and closes selector")
	check(player.weapon_id == prof.prof_data("10").weapon and player.weapon.upgrade_mul > 1.0, "hero weapon and its upgrades are equipped")
	check(not is_instance_valid(placed) or placed.dead, "changing sets removes the previous set's placed skill items")
	check(player.props == ["37","38"] and player.prop_fx != null and player.skills.slots[0].type == "6", "hero set accessories and common skill are applied")
	check(player.get_instance_id() == actor_id and player.get_node("Controller") == controller and controller.cam == cam, "actor, input controller and camera identities survive changing sets")
	check(player.kills == 7 and player.deaths == 1 and m.score == [1,0], "score and deaths are preserved")
	check(player.hp == player.max_hp and player.shield == player.max_shield and player.invuln == 2.0, "new set receives normal respawn health/shield/protection")
	await capture("hero_sniper_respawn_2576_ar")
	# Switch the second hero, then deploy a remote unit before returning to the soldier.
	die(); choose(2); await respawn()
	check(player.hero.prof == "7" and player.prop_fx == null and player.props.is_empty(), "second hero clears the previous set accessories")
	player.hero._aircraft()
	var unit = player.hero.remote
	check(is_instance_valid(unit), "fixture has the mecha hero's remote aircraft")
	die(); choose(0); await respawn()
	check(player.hero == null and player.weapon_id == "weapon_005" and player.weapons.size() == 2, "soldier weapon loadout restored on revival")
	check(player.props == ["1"] and player.prop_fx != null and player.skills.slots[0].type == "3", "soldier accessories and common skill restored")
	check(not is_instance_valid(unit) or unit.dead, "old hero remote unit cannot survive changing sets")
	check(get_nodes_in_group("actors").size() == 2 and player.get_children().filter(func(c): return c is CollisionShape3D).size() == 1, "repeated changes do not duplicate actors or colliders")
	bullet.snap()
	check(bullet.shooter == player and bullet.snap_damage == launch_damage, "pre-switch projectile retains a valid owner and launch damage")
	check(player.kills == 7 and player.deaths == 3 and prof.gold == gold and prof.crystal == crystal, "repeated switching preserves stats and costs no currency")
	# Locked or empty sets do not become selected or spawn a fallback hero.
	die(); prof.hero_sets[1].prof = ""; hud._hero_ui_state.clear(); hud._process(0.0)
	choose(2)
	check(prof.battle_set == 0 and not m.select_battle_set(2), "empty hero set rejected")
	prof.level = 1; hud._hero_ui_state.clear(); hud._process(0.0)
	choose(1)
	check(prof.battle_set == 0 and not m.select_battle_set(1), "level-locked hero set rejected")
	check(not m.select_battle_set(-1) and not m.select_battle_set(3), "invalid selection indices rejected")
	m.over = true
	check(not m.select_battle_set(0), "match end rejects selections")
	current_scene.queue_free(); await settle()
	# Both other offline match modes use the same countdown/spawn path.
	for fixture in [["Map010_Net_ModeKOH","King of the Hill"],["Map_Train","Shooting Range"]]:
		prof.level = 31; prof.battle_set = 0
		game.settings.map = fixture[0]; game.settings.mode = fixture[1]
		game.settings.avatar = prof.battle_avatar(); game.settings.loadout = prof.battle_loadout()
		game.settings.weapon = game.settings.loadout[0]
		change_scene_to_file("res://game/match.tscn"); await scene_changed
		for i in 6: await physics_frame
		m = current_scene; hud = m.hud; player = m.player
		m.set_process(false); hud.set_process(false)
		for a in get_nodes_in_group("actors"):
			a.set_physics_process(false); a.get_node("Controller").set_physics_process(false)
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
		die(); choose(1); await respawn()
		check(player.alive and player.hero != null and player.hero.prof == "10" and not hud.hero_view.visible, fixture[1] + " countdown selection applies on revival")
		check(m.training != null if fixture[1] == "Shooting Range" else m.koh != null, fixture[1] + " mode controller remains valid")
		current_scene.queue_free(); await settle()
	for key in saved: prof.set(key,saved[key])
	if had_save:
		var file := FileAccess.open(prof.PATH,FileAccess.WRITE); file.store_buffer(bytes); file.close()
	else: DirAccess.remove_absolute(ProjectSettings.globalize_path(prof.PATH))
	game.settings = settings; Input.mouse_mode = mouse
	root.set_layout_direction(layout); TranslationServer.set_locale(locale)
	print("RESPAWN HERO SELECTION: %s (%d failures)" % ["PASS" if not failures else "FAIL",failures])
	quit(1 if failures else 0)
