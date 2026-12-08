extends SceneTree
## G25 Zombies Z7 screenshots (Vulkan, phone resolution), Extended edition, Map011:
##   xvfb-run -a -s '-screen 0 2576x1189x24' godot --path . --rendering-driver vulkan --resolution 2576x1189 \
##     --script tools/zombies_z7_shots.gd -- ar log/QA_xx/
## 1 the box has moved: where to (the announcement) and its cyan marker   2 the marker as an arrow
## at the screen's edge when the box is behind   3 Second Wind at its machine: REVIVE FASTER
var out := "log/QA_zombies_z7/"
var m
var zm
var p
var pc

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
	game.settings.zombie_squad = 3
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
	await wait(1.0)
	zm.state = zm.BREAK; zm.state_t = 99999.0
	for d in zm.doors(): zm.open_door(d)
	var bots: Array = zm.squad.bots()
	for b in bots: b.get_node("Controller")._shop_cool = 1e9
	# ---- 1 the box moves: the announcement and the marker
	var bx = zm.box
	bx.uses = 9
	bx._force_skull = true
	bx.state = bx.ROLLING; bx.t = 0.0
	bx._land()
	bx.t = 0.01
	while bx.state == bx.MOVING: await process_frame
	bx.t = 0.01
	while bx.state == bx.HIDDEN: await process_frame
	var face: Vector3 = bx._box.global_basis.z
	p.global_position = bx.pos() + face * 9.0 + Vector3.UP * 0.1
	look_at_pt(bx.pos() + Vector3.UP * 1.0, -0.08)
	await wait(0.4)
	await shot("1_box_moved_announce_marker")
	# ---- 2 behind the player: an arrow at the edge
	look_at_pt(p.global_position * 2.0 - bx.pos(), -0.08)
	await wait(0.4)
	await shot("2_box_marker_offscreen")
	# ---- 3 Second Wind at its machine
	for s in zm.stations.stations:
		if s.kind == "perk" and s.id == "second_wind":
			p.global_position = s.pos + s.face * 1.6 + Vector3.UP * 0.1
			look_at_pt(s.pos + Vector3.UP * 1.3, -0.05)
	await wait(0.4)
	zm._update_prompt()
	await wait(0.3)
	await shot("3_second_wind_revive_faster")
	load("res://game/core/edition.gd").force(-1)
	user_state.restore()
	quit(0)
