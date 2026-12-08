extends SceneTree
## G25 Zombies Z5 screenshots (Vulkan, phone resolution), Extended edition, Map011:
##   xvfb-run -a -s '-screen 0 2576x1189x24' godot --path . --rendering-driver vulkan --resolution 2576x1189 \
##     --script tools/zombies_z5_shots.gd -- ar log/QA_xx/
## 1 zombies in the Power Forge room   2 the tier-2 offer at the Forge   3 tier 1 gun: violet camo, violet shots
## 4 tier 2 gun: crimson camo, crimson shots   5 a tier-2 knife   6 an energy gun's charge reserve on the HUD
## 7 the energy gun drained: EMPTY
var out := "log/QA_zombies_z5/"
var m
var zm
var p
var pc

func shot(name: String, firing = null) -> void:
	for i in 3:
		if firing: await burst(firing, 1)   # keep shots in the air for the picture
		await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png(out + name + ".png")
	print("SHOT ", out + name + ".png")

func wait(t: float) -> void:
	await create_timer(t).timeout

func look_at_pt(at: Vector3, pitch := -0.12) -> void:
	var d: Vector3 = at - p.global_position
	pc.yaw = atan2(-d.x, -d.z)
	pc.pitch = pitch

func hold(w) -> void:
	p._select(p.weapons.find(w))
	p._switch_t = 0.0
	w.visible = true

func burst(w, n: int) -> void:
	for i in n:
		w._cool = 0.0
		w.ammo = maxi(w.ammo, 1)
		w.tick(0.016, true)
		w.tick(0.016, false)
		await process_frame

func _init() -> void:
	await process_frame
	for a in OS.get_cmdline_user_args():
		if a.ends_with("/"): out = a
	DirAccess.make_dir_recursive_absolute(out)
	var user_state = load("res://tools/test_state.gd").new(self)
	user_state.reset_fixture()
	if OS.get_cmdline_user_args().has("ar"):
		TranslationServer.set_locale("ar")
		root.set_layout_direction(Window.LAYOUT_DIRECTION_RTL)
	var game = root.get_node("Game")
	var prof = root.get_node("Profile")
	var ARS = load("res://mods/comi_zombies/zombie_arsenal.gd")
	load("res://game/core/edition.gd").force(1)
	prof.level = 12
	game.settings.zombie_squad = 1
	game.settings.map = "Map011_Net"; game.settings.mode = "Zombies"
	game.settings.loadout = prof.battle_loadout(); game.settings.weapon = prof.battle_loadout()[0]; game.settings.secondary = ""
	game.settings.avatar = prof.battle_avatar()
	change_scene_to_file("res://game/match.tscn")
	await scene_changed
	m = current_scene
	zm = m.zombies
	p = m.player
	pc = p.get_node("Controller")
	p.invuln = 9999.0
	zm.points = 100000
	zm.state_t = 9999.0
	for d in zm.doors(): zm.open_door(d)
	await wait(1.0)
	var fg: Dictionary = {}
	for s in zm.stations.stations:
		if s.kind == "forge": fg = s
	var fnode: Node3D = fg.node
	var spot: Vector3 = fnode.global_position + fnode.global_basis.z * 2.6 + Vector3.UP * 0.1
	# ---- 1 zombies come into the Forge room
	p.global_position = spot
	zm.round_no = 5
	zm.state = zm.ACTIVE; zm.to_spawn = 8; zm._spawn_t = 0.0
	var t := 0.0
	var near = null
	while t < 25.0:
		await wait(0.5); t += 0.5
		p.global_position = spot
		near = null
		for z in zm.zombies:
			if z.alive and z.rising <= 0.0 and z.global_position.distance_to(spot) < 9.0: near = z
		if near: break
	if near: look_at_pt(near.global_position)
	await wait(0.6)
	await shot("1_zombies_in_forge_room")
	for z in zm.zombies:
		if z.alive:
			z.blown = true
			z.take_damage(z.hp + 1.0, null, false, "test")
	zm.state = zm.BREAK; zm.state_t = 99999.0
	await wait(0.3)
	for z in zm.zombies:
		if not z.alive: zm.recycle(z)
	# ---- 2 the tier-2 offer at the Forge
	var gun = ARS.give(p, "weapon_001")
	ARS.pap(gun)
	hold(gun)
	p.global_position = spot
	look_at_pt(fnode.global_position + Vector3.UP * 1.6, -0.05)
	await wait(0.5)
	zm._update_prompt()
	await wait(0.3)
	await shot("2_forge_second_tier_offer")
	# ---- 3 tier 1: violet camo and shots, at a wall
	p.global_position = spot + fnode.global_basis.z * 4.0
	var far: Vector3 = p.global_position + fnode.global_basis.z * 5.0 + fnode.global_basis.x * 9.0   # the side wall: hits in view
	look_at_pt(far, -0.02)
	await wait(0.4)
	await burst(gun, 4)
	await shot("3_tier1_violet_shots", gun)
	# ---- 4 tier 2: crimson
	p.global_position = spot
	await wait(0.2)
	zm._update_prompt()
	zm.try_buy()
	await wait(3.4)
	hold(gun)
	p.global_position = spot + fnode.global_basis.z * 4.0
	look_at_pt(far, -0.02)
	await wait(0.3)
	await burst(gun, 4)
	await shot("4_tier2_crimson_shots", gun)
	# ---- 5 a tier-2 knife
	var knife = null
	for w in p.weapons:
		if w.type == w.KNIFE: knife = w
	ARS.pap(knife); ARS.pap(knife)
	hold(knife)
	await wait(0.6)
	await shot("5_tier2_knife")
	# ---- 6 an energy gun's charge reserve
	var en = ARS.give(p, "weapon_055")
	hold(en)
	await wait(0.4)
	await burst(en, 6)
	await shot("6_energy_reserve_hud")
	# ---- 7 drained
	en.ammo = 0; en.reserve = 0
	await wait(0.5)
	await shot("7_energy_empty")
	load("res://game/core/edition.gd").force(-1)
	user_state.restore()
	quit(0)
