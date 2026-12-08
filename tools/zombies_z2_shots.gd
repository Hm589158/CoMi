extends SceneTree
## G25 Zombies Z2 screenshots (Vulkan, phone resolution), in the Extended edition:
##   xvfb-run -a -s '-screen 0 2576x1189x24' godot --path . --rendering-driver vulkan --resolution 2576x1189 \
##     --script tools/zombies_z2_shots.gd -- ar log/QA_xx/
## 1 wall buy  2 perk machine  3 Mystery Box rolling  4 box offer  5 Power Forge  6 upgraded gun (camo)
## 7 power-up drops  8 HUD: perks + running power-ups  9 the box moving (skull)
var game
var prof
var out := "log/QA_zombies_z2/"
var m
var zm
var p
var pc

func shot(name: String) -> void:
	for i in 3: await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png(out + name + ".png")
	print("SHOT ", out + name + ".png")

func wait(s: float) -> void:
	await create_timer(s).timeout

## Puts the player `back` metres in front of a station, looking at it.
func face_station(st_node: Node3D, back: float, side := 0.0) -> void:
	var f: Vector3 = st_node.global_basis.z
	var r: Vector3 = st_node.global_basis.x
	var pos: Vector3 = st_node.global_position + f * back + r * side
	p.global_position = pos + Vector3.UP * 0.2
	p.velocity = Vector3.ZERO
	var to: Vector3 = st_node.global_position - pos
	pc.yaw = atan2(-to.x, -to.z) + 0.38   # turned a little left: the station shows right of the player
	p.aim_yaw = pc.yaw
	p.reset_physics_interpolation()

func clear_zombies() -> void:
	for z in zm.zombies:
		if z.alive: z.take_damage(99999.0, null, false, "test")
	zm.to_spawn = 0

func station(kind: String, id := "") -> Node3D:
	for s in zm.stations.stations:
		if s.kind == kind and (id == "" or s.id == id): return s.node
	return null

func _init() -> void:
	await process_frame
	seed(2511)   # the same box rolls every run
	for a in OS.get_cmdline_user_args():
		if a.ends_with("/"): out = a
	DirAccess.make_dir_recursive_absolute(out)
	var user_state = load("res://tools/test_state.gd").new(self)
	user_state.reset_fixture()
	if OS.get_cmdline_user_args().has("ar"):
		TranslationServer.set_locale("ar")
		root.set_layout_direction(Window.LAYOUT_DIRECTION_RTL)
	game = root.get_node("Game")
	prof = root.get_node("Profile")
	load("res://game/core/edition.gd").force(1)
	prof.level = 12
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
	zm.state_t = 9999.0   # no round yet: an empty map for the station shots
	zm.add_points(40000, false)
	await wait(1.0)
	for d in zm.doors(): zm.open_door(d)
	# ---- wall buy (TARGET RIFLE in the west plaza)
	face_station(station("wall", "weapon_006"), 1.6, -0.8)
	await wait(1.2)
	await shot("1_wall_buy")
	zm.try_buy()
	await wait(0.6)
	# ---- perk machine
	face_station(station("perk", "fleet"), 1.6, -0.7)
	await wait(1.0)
	await shot("2_perk")
	zm.try_buy()
	for id in ["titan", "reload", "overclock"]:
		face_station(station("perk", id), 1.6)
		await wait(0.3)
		zm.try_buy()
		await wait(1.4)
	# ---- Mystery Box
	var bx: Node3D = zm.box._box
	face_station(bx, 1.7, -0.8)
	await wait(0.6)
	zm.try_buy()
	await wait(2.0)
	await shot("3_box_rolling")
	await wait(2.6)
	await shot("4_box_offer")
	zm.try_buy()
	await wait(0.8)
	# ---- Power Forge
	if p.weapon.type == 0:   # the box gave a knife: take the last gun to the forge
		var gs: Array = p.weapons.filter(func(w): return w.type != 0)
		p._select(p.weapons.find(gs[-1]))
	var fg: Node3D = station("forge")
	face_station(fg, 2.3, -1.0)
	await wait(1.0)
	zm.try_buy()
	await wait(0.5)
	await shot("5_forge")
	await wait(3.2)
	# step out of the forge, back to it, so the camera shows the upgraded gun in hand
	var ff: Vector3 = fg.global_basis.z
	p.global_position = fg.global_position + ff * 6.0 + Vector3.UP * 0.2
	pc.yaw = atan2(-ff.x, -ff.z) + 0.25
	p.aim_yaw = pc.yaw
	p.reset_physics_interpolation()
	await wait(0.8)
	await shot("6_upgraded")
	# ---- power-ups and the HUD
	face_station(station("perk", "second_wind"), 6.0)
	await wait(0.4)
	var ahead: Vector3 = p.global_position - p.global_basis.z * 3.5
	zm.powerups.spawn("max_ammo", ahead + p.global_basis.x * -2.0)
	zm.powerups.spawn("double", ahead + p.global_basis.x * -0.7)
	zm.powerups.spawn("insta", ahead + p.global_basis.x * 0.7)
	zm.powerups.spawn("nuke", ahead + p.global_basis.x * 2.0)
	zm.powerups.timers["double"] = 24.0
	zm.powerups.timers["insta"] = 13.0
	await wait(1.0)
	await shot("7_powerups")
	zm.state_t = 0.1
	await wait(4.0)
	await shot("8_hud")
	print("weapons8 ", p.weapons.map(func(w): return w.id), " cur ", p.weapon.id if p.weapon else "")
	clear_zombies()
	# ---- the box moves
	bx = zm.box._box
	face_station(bx, 1.7, -0.8)
	zm.box.uses = 9
	zm.box._force_skull = true
	await wait(0.4)
	zm.try_buy()
	await wait(4.0)
	face_station(bx, 3.6, -1.0)
	pc.pitch = 0.22   # look up a little: the rising box shows under the banner
	await wait(0.6)
	print("box state ", zm.box.state, " shown ", zm.box._shown, " skull vis ", zm.box._skull.is_visible_in_tree(), " skull pos ", zm.box._skull.global_position, " box ", bx.global_position)
	print("weapons ", p.weapons.map(func(w): return w.id), " cur ", p.weapon.id if p.weapon else "")
	await shot("9_box_moving")
	load("res://game/core/edition.gd").force(-1)
	user_state.restore()
	quit()
