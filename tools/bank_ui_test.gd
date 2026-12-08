extends SceneTree
## G14a BANK: tap the shop's BANK button, exchange 30 crystals for 9000 gold, MORE for the big pack.
## Real taps at window coordinates; --touch injects ScreenTouch through Godot mouse emulation. Vulkan / Arabic / 2576x1189 with a screenshot directory:
## xvfb-run -a -s '-screen 0 2576x1189x24' godot --path . --rendering-driver vulkan --resolution 2576x1189 --script tools/bank_ui_test.gd -- ar log/QA_G14/
var failures := 0

func check(ok: bool, message: String) -> void:
	print(("PASS " if ok else "FAIL ") + message)
	if not ok: failures += 1

func _tap(node: Control) -> void:
	var at: Vector2 = root.get_final_transform() * node.get_global_rect().get_center()
	for pressed in [true, false]:
		var ev
		if OS.get_cmdline_user_args().has("--touch"):
			ev = InputEventScreenTouch.new(); ev.index = 0
		else:
			ev = InputEventMouseButton.new(); ev.button_index = MOUSE_BUTTON_LEFT
		ev.pressed = pressed; ev.position = at
		# parse_input_event performs Android's touch -> mouse emulation; push_input bypasses it.
		if ev is InputEventScreenTouch: Input.parse_input_event(ev)
		else: root.push_input(ev)
		await process_frame
	for i in 3: await process_frame

func _popup():
	for c in current_scene.get_children():
		if c.get_class() == "Control" and c.has_method("_on_btn"): return c
	return null

func _init() -> void:
	await process_frame
	if OS.get_cmdline_user_args().has("ar"):
		TranslationServer.set_locale("ar")
		root.set_layout_direction(Window.LAYOUT_DIRECTION_RTL)
	var prof = root.get_node("Profile")
	var user_state = load("res://tools/test_state.gd").new(self)
	user_state.reset_fixture()
	prof.crystal = 340; prof.gold = 1000
	root.get_node("Game").goto("shop")
	for i in 30: await process_frame
	var shop = current_scene
	var bank: Control = shop.view.widgets[shop.view.find_path("Button_Top_Bank/Normal")]
	await _tap(bank)
	var pop = _popup()
	check(pop != null, "tapping BANK opens the exchange")
	if pop:
		check(String(pop.widgets[pop.find_path("Label_Desc")].text).contains("9000"), "it offers 9000 gold for 30 crystals")
		await _shot("bank_small.png")
		await _tap(pop.widgets[pop.find_path("Button_Yes/Background")] if pop.widgets.has(pop.find_path("Button_Yes/Background")) else pop.nodes[pop.find_path("Button_Yes")])
		check(prof.crystal == 310 and prof.gold == 10000, "EXCHANGE: 30 crystals -> 9000 gold (%d crystals, %d gold)" % [prof.crystal, prof.gold])
	await _tap(bank)
	pop = _popup()
	if pop:
		await _tap(pop.nodes[pop.find_path("Button_No")])   # MORE
		pop = _popup()
		check(pop != null and String(pop.widgets[pop.find_path("Label_Desc")].text).contains("150000"), "MORE offers 150000 gold for 300 crystals")
		await _shot("bank_big.png")
		if pop: await _tap(pop.nodes[pop.find_path("Button_Yes")])
		check(prof.crystal == 10 and prof.gold == 160000, "EXCHANGE: 300 crystals -> 150000 gold (%d crystals, %d gold)" % [prof.crystal, prof.gold])
	# G14c: the third pack buys obsidian (MORE, MORE)
	prof.crystal = 100; prof.obsidian = 0
	await _tap(bank)
	pop = _popup()
	for i in 2:
		if pop:
			await _tap(pop.nodes[pop.find_path("Button_No")])   # MORE
			pop = _popup()
	check(pop != null and String(pop.widgets[pop.find_path("Label_Desc")].text).contains("obsidian"), "the last pack offers obsidian")
	if pop: await _tap(pop.nodes[pop.find_path("Button_Yes")])
	check(prof.crystal == 0 and prof.obsidian == 5, "EXCHANGE: 100 crystals -> 5 obsidian (%d crystals, %d obsidian)" % [prof.crystal, prof.obsidian])
	# a hero sold for obsidian shows the HYS icon and 500
	prof.level = 10
	shop.tab = 1
	shop._show("profession")
	for i in 10: await process_frame
	shop._select_prof("4")
	for i in 6: await process_frame
	await _shot("shop_hero_obsidian.png")
	# G14b prices in the weapon shop: a level-gated gold gun and the starter's gold upgrade
	prof.level = 8
	shop._show("weapon")
	for i in 10: await process_frame
	shop._select("weapon_001")
	for i in 6: await process_frame
	await _shot("shop_weapon_upgrade.png")
	shop._select("weapon_004")
	for i in 6: await process_frame
	await _shot("shop_weapon_locked.png")
	user_state.restore()
	print("BANK UI TEST: %s (%d failures)" % ["PASS" if failures == 0 else "FAIL", failures])
	quit(1 if failures else 0)

func _shot(name: String) -> void:
	var args := OS.get_cmdline_user_args()
	if DisplayServer.get_name() == "headless" or args.is_empty() or not args[-1].ends_with("/"): return
	DirAccess.make_dir_recursive_absolute(args[-1])
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png(args[-1].path_join(name))
