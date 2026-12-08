extends SceneTree
## Real fire-button events -> PlayerController -> Weapon.tick, headless or Vulkan RTL.
var failures := 0
var hud
var player
var controller

func check(ok: bool, message: String) -> void:
	print(("PASS " if ok else "FAIL ") + message)
	if not ok: failures += 1

func touch(index: int, held: bool, pos: Vector2) -> void:
	var event := InputEventScreenTouch.new()
	event.index = index; event.pressed = held
	event.position = root.get_final_transform() * pos
	root.push_input(event)

func tick() -> bool:
	controller._physics_process(1.0 / 60.0)
	var fired: bool = player.weapon.tick(1.0 / 60.0, player.trigger)
	hud._process(1.0 / 60.0)
	return fired

func equip(id: String) -> void:
	hud.reset_input()
	player.loadout_ids = [id]
	player.equip(id)
	player._switch_t = 0.0
	controller.cam.fov = controller.FOV

func shot(name: String) -> void:
	var args := OS.get_cmdline_user_args()
	if args.is_empty() or DisplayServer.get_name() == "headless": return
	for i in 3: await process_frame
	await RenderingServer.frame_post_draw
	check(root.get_texture().get_image().save_png(args[0].path_join(name + ".png")) == OK, "saved " + name)

func _init() -> void:
	await process_frame
	var game = root.get_node("Game")
	var settings_before: Dictionary = game.settings.duplicate(true)
	var mouse_before := Input.mouse_mode
	var layout_before := root.get_layout_direction()
	var locale_before := TranslationServer.get_locale()
	TranslationServer.set_locale("ar")
	root.set_layout_direction(Window.LAYOUT_DIRECTION_RTL)
	game.settings.map = "Map010_Net"; game.settings.mode = "Team Deathmatch"
	game.settings.avatar = "epuip_002"; game.settings.bots_per_team = 1
	game.settings.weapon = "weapon_004"; game.settings.loadout = ["weapon_004"]
	game.settings.kill_limit = 999; game.settings.time_limit = 300
	change_scene_to_file("res://game/match.tscn")
	await scene_changed
	for i in 8: await physics_frame
	current_scene.set_process(false)
	for actor in get_nodes_in_group("actors"):
		actor.set_physics_process(false)
		actor.get_node("Controller").set_physics_process(false)
	hud = current_scene.hud; player = current_scene.player
	controller = player.get_node("Controller")
	hud._touch = true; hud.set_process(false)
	for key in ["btn_fire", "btn_jump", "joy_root"]: hud.view.show_node(hud.p[key], true)
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	await process_frame
	var fire_pos: Vector2 = hud._btn_rect("btn_fire").get_center()
	var jump: Rect2 = hud._btn_rect("btn_jump")
	var size: float = jump.size.x * 1.1
	var old_zoom := jump.position - Vector2(size * 0.75, -size * 0.3)
	check(hud._role_at(old_zoom) == "look", "removed zoom button area is available for aiming")
	equip("weapon_004")
	var ammo: int = player.weapon.ammo
	touch(1, true, fire_pos)
	check(hud.fire_held, "real screen touch reaches the fire button")
	check(not tick() and player.zoomed and hud.sniper_view.visible, "semi-auto hold opens scope without firing")
	for i in 45: tick()
	check(player.weapon.ammo == ammo and controller.cam.fov < 23.0, "held sniper reaches zoom FOV and preserves ammo")
	await shot("sniper_held_2576_ar")
	var drag := InputEventScreenDrag.new()
	drag.index = 1; drag.position = root.get_final_transform() * fire_pos
	drag.relative = Vector2(20, 10)
	var yaw_before: float = controller.yaw
	root.push_input(drag); tick()
	check(controller.yaw != yaw_before and hud.fire_held, "dragging held fire still aims through the scope")
	touch(1, false, Vector2.ZERO)
	check(tick() and player.weapon.ammo == ammo - 1 and player.zoomed, "release outside button fires one scoped shot")
	check(not tick() and not player.zoomed and not hud.sniper_view.visible, "scope closes after release without a second shot")
	for i in 45: tick()
	await shot("sniper_released_2576_ar")
	equip("weapon_006")
	touch(2, true, fire_pos)
	check(not tick() and player.zoomed, "continuous sniper scopes before first shot")
	var shots := 0
	for i in 110:
		if tick(): shots += 1
	check(shots >= 2, "continuous sniper repeats fire after zoom completes")
	touch(2, false, Vector2.ZERO)
	check(not tick() and not tick() and not player.zoomed, "continuous sniper stops on release")
	equip("weapon_073")
	ammo = player.weapon.ammo
	touch(3, true, fire_pos); tick()
	for i in 30: tick()
	check(player.zoomed and player.weapon.charging and player.weapon.ammo == ammo and player.weapon.gather_percent() > 0.0, "hero sniper hold zooms and charges without firing")
	touch(3, false, fire_pos)
	check(tick() and player.weapon.ammo == ammo - 1, "hero sniper retains charged release shot")
	equip("weapon_004")
	ammo = player.weapon.ammo
	touch(4, true, fire_pos); tick()
	current_scene.on_app_paused()
	check(paused and not player.zoomed and not hud.fire_held, "focus loss immediately cancels scoped gesture")
	current_scene.toggle_pause()
	check(not tick() and player.weapon.ammo == ammo and not player.zoomed, "resume cannot shoot from canceled release")
	touch(4, false, fire_pos); tick()
	touch(5, true, fire_pos); tick()
	player.weapon.ammo -= 1; player.weapon.start_reload(); tick()
	check(not player.zoomed, "reload cancels scope")
	touch(5, false, fire_pos)
	check(not tick(), "release during reload cannot fire")
	touch(8, true, fire_pos); tick()
	player.weapon.ammo -= 1; player.weapon.start_reload(); tick()
	player.weapon.reloading = false; player.weapon.ammo = player.weapon.mag
	check(not tick() and not player.zoomed, "a hold kept through the whole reload stays canceled")
	touch(8, false, fire_pos)
	check(not tick() and player.weapon.ammo == player.weapon.mag, "releasing that hold after the reload cannot fire")
	touch(9, true, fire_pos); tick()
	check(player.zoomed, "a new press after the canceled hold scopes again")
	touch(9, false, fire_pos); tick(); tick()
	equip("weapon_004")
	touch(6, true, fire_pos); tick()
	player.alive = false; tick()
	check(not player.zoomed and not player.trigger, "death cancels sniper scope and trigger")
	player.alive = true
	touch(6, false, fire_pos)
	check(not tick(), "death cannot leave a queued release shot")
	equip("weapon_004")
	player.loadout_ids = ["weapon_004", "weapon_006"]
	player.equip("weapon_004")
	touch(7, true, fire_pos); tick()
	player.switch_weapon(); tick()
	touch(7, false, fire_pos)
	check(not tick() and not player.zoomed and player.weapon_id == "weapon_006", "switching between snipers discards the old release gesture")
	if DisplayServer.get_name() != "headless":
		equip("weapon_004")
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
		Input.action_press("fire"); tick()
		check(player.zoomed, "desktop fire hold also opens the sniper scope")
		Input.action_release("fire")
		check(tick(), "desktop fire release shoots the semi-auto sniper")
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	equip("weapon_001")
	touch(8, true, fire_pos)
	check(tick() and not player.zoomed, "ordinary weapon still fires on press without zoom")
	touch(8, false, fire_pos); tick()
	current_scene.queue_free()
	await process_frame
	game.settings = settings_before
	Input.mouse_mode = mouse_before
	root.set_layout_direction(layout_before)
	TranslationServer.set_locale(locale_before)
	print("SNIPER HOLD INPUT: %s (%d failures)" % ["PASS" if failures == 0 else "FAIL", failures])
	quit(1 if failures else 0)
