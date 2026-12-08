extends SceneTree
## G16 Seraph wings (prop "5"): the wing mesh glows, a light aura and rising sparks run on it, in the
## shop preview and in a match.
##   godot --headless --path . --script tools/wing_test.gd
##   (Vulkan: ... --script tools/wing_test.gd -- ar log/QA_G16/ for screenshots)
var fails := 0
var out_dir := ""

func expect(c: bool, w: String) -> void:
	print(("PASS " if c else "FAIL ") + w)
	if not c: fails += 1

func shot(name: String) -> void:
	if out_dir == "" or DisplayServer.get_name() == "headless": return
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png(out_dir + name)
	print("shot ", name)

func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	if args.size() > 1: out_dir = args[1]
	await process_frame
	var game = root.get_node("Game")
	var prof = root.get_node("Profile")
	var user_state = load("res://tools/test_state.gd").new(self)
	user_state.reset_fixture()
	if args.has("ar"):
		TranslationServer.set_locale("ar")
		root.set_layout_direction(Window.LAYOUT_DIRECTION_RTL)
	prof.reset()
	prof.props["5"] = 1
	prof.equip_prop("5", 0)

	# ---------------------------------------------------------------- shop preview
	change_scene_to_file("res://game/ui/screens/shop.tscn")
	for i in 30: await process_frame
	var rig = current_scene._preview_rig
	var wing: Node3D = rig.props.get("5")
	expect(wing != null, "the shop preview wears the Seraph wings")
	if wing:
		var glow := wing.find_child("SeraphGlow", true, false)
		expect(glow != null, "the wings carry the Seraph glow layer")
		var sparks := wing.find_children("SeraphSparks*", "CPUParticles3D", true, false)
		expect(sparks.size() >= 2 and sparks.all(func(s): return s.emitting), "golden sparks and glints rise from the wings (%d emitters)" % sparks.size())
		await shot("seraph_shop_front.png")
		for a in [["side", PI * 0.5], ["back", PI], ["back34", PI * 0.78]]:
			rig.rotation.y = a[1]
			for i in 40: await process_frame
			await shot("seraph_shop_%s.png" % a[0])
		rig.rotation.y = 0.0

	# ---------------------------------------------------------------- in a match
	game.settings.map = "Map012_Net"; game.settings.mode = "Team Deathmatch"; game.settings.bots_per_team = 1; game.settings.kill_limit = 999
	game.settings.loadout = ["weapon_001"]; game.settings.weapon = "weapon_001"; game.settings.avatar = "epuip_002"
	change_scene_to_file("res://game/match.tscn")
	await scene_changed
	for i in 20: await physics_frame
	var p = current_scene.player
	expect(p.rig.props.has("5") and p.rig.props["5"].find_child("SeraphGlow", true, false) != null, "the player wears the glowing wings in a match")
	if out_dir != "":
		p.get_node("Controller").set_physics_process(false)
		p.rig.rotation.y = PI * 0.8
		for i in 40: await process_frame
		await shot("seraph_match.png")

	user_state.restore()
	print("WING TEST: ", "PASS" if fails == 0 else "FAIL (%d failures)" % fails)
	quit(1 if fails else 0)
