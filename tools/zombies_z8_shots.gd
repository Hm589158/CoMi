extends SceneTree
## G25 Zombies Z8 screenshots (Vulkan, phone resolution), Extended edition, Map011, solo:
##   xvfb-run -a -s '-screen 0 2576x1189x24' godot --path . --rendering-driver vulkan --resolution 2576x1189 \
##     --script tools/zombies_z8_shots.gd -- ar log/QA_xx/
## 1-2 the rebuilt Power Forge, front and three-quarter   3 a gun going Ascended in it   4 an Ascended
## gun in hand (its finish, embers, the HUD naming its gift)   5 the gifts on zombies: frost, fire,
## a chain spark   6 the box moved with every door shut: still in the pool hall
var out := "log/QA_zombies_z8/"
var m
var zm
var p
var pc
var ARS

func shot(name: String) -> void:
	for i in 3: await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png(out + name + ".png")
	print("SHOT ", out + name + ".png")

func wait(t: float) -> void:
	await create_timer(t).timeout

func look_at_pt(at: Vector3, pitch := -0.12) -> void:
	var d: Vector3 = at - p.global_position
	pc.yaw = atan2(-d.x, -d.z)
	pc.pitch = pitch

func stand(at: Vector3, look: Vector3, pitch := -0.1) -> void:
	p.global_position = at + Vector3.UP * 0.1
	p.velocity = Vector3.ZERO
	look_at_pt(look, pitch)

func put(kind: String, pos: Vector3, face: Vector3):
	var zo = zm._pool.pop_back()
	zo.apply_kind(kind, zm.round_no, 1e6, 1.0, 0.0)
	var to: Vector3 = face - pos
	zo.spawn_at(Transform3D(Basis(Vector3.UP, atan2(-to.x, -to.z)), pos))
	zo.rising = 0.0
	zo.max_hp = 1e6; zo.hp = 1e6
	zo.trigger = false
	return zo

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
	ARS = zm.ARS
	p = m.player
	pc = p.get_node("Controller")
	p.invuln = 9999.0
	zm.points = 100000
	await wait(1.0)
	zm.state = zm.BREAK; zm.state_t = 99999.0
	zm.round_no = 15
	# ---- 6 first, doors all shut: the box moves and stays in the pool hall
	var bx = zm.box
	bx.uses = 9
	bx._force_skull = true
	bx.state = bx.ROLLING; bx.t = 0.0
	bx._land()
	bx.t = 0.01
	while bx.state == bx.MOVING: await process_frame
	bx.t = 0.01
	while bx.state == bx.HIDDEN: await process_frame
	var bface: Vector3 = bx._box.global_basis.z
	p.visible = false   # the third-person body stood in front of what the shot is about
	stand(bx.pos() + bface * 5.0 + bface.cross(Vector3.UP) * 1.5, bx.pos() + Vector3.UP * 0.6, -0.22)
	await wait(0.5)
	await shot("6_box_moved_doors_shut")
	for d in zm.doors(): zm.open_door(d)
	# ---- 1-2 the Power Forge
	var fg: Dictionary = {}
	for s in zm.stations.stations:
		if s.kind == "forge": fg = s
	var face: Vector3 = fg.face
	var side: Vector3 = face.cross(Vector3.UP)
	stand(fg.pos + face * 4.8 + side * 0.4, fg.pos + Vector3.UP * 1.9, 0.02)
	await wait(4.5)   # the box's announcement fades
	await shot("1_forge_front")
	stand(fg.pos + face * 3.6 + side * 3.4, fg.pos + Vector3.UP * 2.0, 0.06)
	await wait(0.4)
	await shot("2_forge_three_quarter")
	p.visible = true
	# ---- 3 a gun going in for its third tier
	var g = ARS.give(p, "weapon_008")
	p._select(p.weapons.find(g)); p._switch_t = 0.0
	ARS.pap(g); ARS.pap(g)
	stand(fg.pos + face * 3.0, fg.pos + Vector3.UP * 1.4, -0.05)
	await wait(0.3)
	zm._update_prompt()
	await wait(0.2)
	await shot("3a_forge_prompt_ascend")
	zm.stations._forge_start(g, p)
	await wait(1.6)
	await shot("3b_forge_ascending")
	await wait(zm.stations.FORGE_TIME)
	await wait(0.15)
	await shot("3c_forge_ascended_burst")
	# ---- 4 in hand
	stand(fg.pos + face * 7.0, fg.pos + face * 20.0 + Vector3.UP * 1.2, -0.15)
	await wait(0.8)
	zm.notify_weapon(g.id, true)
	await wait(0.3)
	await shot("4_ascended_in_hand")
	# ---- 5 the gifts on zombies, in the pool hall
	var here := Vector3(0.0, zm.layout.base_y - 1.95, 4.0)
	stand(here + Vector3(1.5, 0, 6.0), here + Vector3(1.5, 1.0, 0), -0.1)
	await wait(3.6)   # the Ascended banner fades
	var zf = put("walker", here + Vector3(-3.0, 0, 0), p.global_position)
	var zb = put("brute", here + Vector3(0.0, 0, -1.0), p.global_position)
	var za = put("walker", here + Vector3(3.0, 0, 0), p.global_position)
	var zc = put("walker", here + Vector3(5.0, 0, -2.5), p.global_position)
	var zd = put("walker", here + Vector3(6.0, 0, 1.0), p.global_position)
	for z in [zf, zb, za, zc, zd]: z.set_physics_process(false)
	zf.chill(30.0, 0.45)
	zb.ignite(1.0, 30.0, null)
	await wait(0.6)
	zm._spark(za, p, 1.0)
	await wait(0.03)
	await shot("5_gifts_frost_fire_spark")
	load("res://game/core/edition.gd").force(-1)
	user_state.restore()
	quit(0)
