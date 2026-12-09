extends SceneTree
## N1 LAN screenshots (Vulkan, phone resolution):
##   xvfb-run -a -s '-screen 0 2576x1189x24' godot --path . --rendering-driver vulkan --resolution 2576x1189 \
##     --script tools/net_shots.gd -- ar log/QA_xx/
## 1 the rooms found on the Wi-Fi   2 JOIN BY IP   3 a full room seen by the host (two brothers
## joined)   4 the match: another player's fighter with his name and level. Players other than the
## host are faked in Net.players (no second process); the match starts after the load wait.
## With `zombies` (N2): 5 the Zombies room (one squad; needs the Zombies mod in mods/) and 6 the Zombies run with a
## teammate, instead of 3 and 4. With `koh` or `bomb` (N3): 7/9 that room, 8/10 its match. With
## `heroes` (N4): 11 the room with hero sets (the host's SET button), 12 the match: the host's
## Sarutobi with his hero skills, a teammate's Mecha smith beside his spider. With `rejoin` (N6):
## 14 the room list offering REJOIN (his fighter waits for him in a running match), 15 the match
## frozen behind CONNECTION LOST. RECONNECTING...
var out := "log/QA_net/"
var net

func shot(name: String) -> void:
	for i in 3: await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png(out + name + ".png")
	print("SHOT ", out + name + ".png")

func wait(t: float) -> void:
	await create_timer(t).timeout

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
	var zombies := OS.get_cmdline_user_args().has("zombies")
	var obj := "King of the Hill" if OS.get_cmdline_user_args().has("koh") else ("Drop the Bomb" if OS.get_cmdline_user_args().has("bomb") else "")
	var tag := "7_lan_koh" if obj == "King of the Hill" else "9_lan_bomb"
	var heroes := OS.get_cmdline_user_args().has("heroes")
	var rejoin := OS.get_cmdline_user_args().has("rejoin")
	if zombies: load("res://game/core/edition.gd").force(1)
	net = root.get_node("Net")
	var prof = root.get_node("Profile")
	prof.player_name = "Hamani"
	prof.level = 14
	if heroes:   # N4: the host fights as his Sarutobi (hero set 1, level 6)
		prof.professions["4"] = {"a": 6, "w": 6}
		prof.hero_sets[0] = {"prof": "4", "skill": ""}
		prof.battle_set = 1
	change_scene_to_file("res://game/ui/screens/lan.tscn")
	await wait(0.6)
	# ---- 1 the rooms on the network (as heard by the beacon)
	var now := Time.get_ticks_msec() / 1000.0 + 600.0
	var v: int = net.PROTOCOL
	net.rooms = {"192.168.1.23": {"name": "Yacine", "mode": "Team Deathmatch", "map": "Spaceport", "count": 2, "cap": 4, "busy": false, "seen": now, "v": v},
		"192.168.1.31": {"name": "Amine", "mode": "Duel", "map": "Sector 13", "count": 1, "cap": 2, "busy": false, "seen": now, "v": v},
		"192.168.1.40": {"name": "Karim", "mode": "Team Deathmatch", "map": "Communications", "count": 3, "cap": 4, "busy": true, "seen": now, "v": v,
			"back": ["Hamani"] if rejoin else []}}
	net.rooms_changed.emit()
	await wait(0.4)
	await shot("14_lan_rejoin_list" if rejoin else "1_lan_rooms_found")
	# ---- 2 join by address
	current_scene._on_join_ip()
	current_scene._ip_edit.text = "192.168.1.23"
	await wait(0.3)
	await shot("2_join_by_ip")
	current_scene._ip_box.visible = false
	# ---- 3 the host's room with two brothers (faked)
	net.stop_search()
	net.rooms = {}
	current_scene._on_host()
	net.players[2] = {"name": "Yacine", "avatar": "epuip_004", "loadout": ["weapon_001"], "ups": {}, "props": [], "talents": {},
		"level": 11, "proto": net.PROTOCOL, "team": 1, "in_room": true, "ext": zombies}
	net.players[3] = {"name": "Amine", "avatar": "epuip_003", "loadout": ["weapon_003"], "ups": {}, "props": [], "talents": {},
		"level": 9, "proto": net.PROTOCOL, "team": 0, "in_room": true, "ext": zombies}
	if heroes:   # Yacine brings his Mecha smith
		net.players[2].hero = {"avatar": "prof_7", "loadout": ["weapon_071"], "props": [], "skills": [], "lv": 6}
		net.players[2].ups = {"prof_7": 6, "weapon_071": 6}
		current_scene._refresh()
	if zombies:
		net.set_room("mode", "Zombies")
		net.set_room("bots", true)
		current_scene._refresh()
	elif obj != "":
		net.set_room("mode", obj)
		net.set_room("bots", true)
	else:
		net.set_room("map", 1)
	await wait(0.4)
	await shot("5_lan_zombies_room" if zombies else (tag + "_room" if obj != "" else ("11_lan_heroes_room" if heroes else "3_lan_room_host")))
	# ---- 4 the match (the fake players never load: the host starts after the load wait)
	net.start()
	print("started")
	var t0 := Time.get_ticks_msec()
	while not (current_scene != null and current_scene.get("net_match") == true and current_scene.can_process()) and Time.get_ticks_msec() - t0 < 300000:
		await process_frame
	print("in match ", current_scene)
	var m = current_scene
	var mate = m.net.by_peer.get(2)
	var p = m.player
	if mate and zombies:
		var zm = m.zombies
		while zm.alive_count() == 0 and Time.get_ticks_msec() - t0 < 300000: await process_frame
		await wait(4.0)
		for a in [p, mate]: a.invuln = 999.0
		var f: Vector3 = -p.global_basis.z; f.y = 0
		mate.get_node("Controller").reset(p.global_position + f.normalized() * 3.0 + p.global_basis.x * 1.5)
		mate.global_position = p.global_position + f.normalized() * 3.0 + p.global_basis.x * 1.5
	elif mate:
		for a in get_nodes_in_group("actors"):
			if a.team == 0: a.get_node("Controller").set_physics_process(false)
		var f: Vector3 = -p.global_basis.z; f.y = 0
		mate.get_node("Controller").reset(p.global_position + f.normalized() * 4.0 + p.global_basis.x * 1.2)
		mate.global_position = p.global_position + f.normalized() * 4.0 + p.global_basis.x * 1.2
		mate.aim_yaw = p.aim_yaw + PI
		if heroes and mate.hero:   # his Spider Landmine (the host uses it for him, as his button would ask)
			await wait(0.5)
			mate.hero.use(0)
	await wait(1.0)
	if obj != "": await wait(3.0)
	if rejoin:   # N6: the connection dropped: the match stands still behind the popup
		m.net_reconnecting()
		await wait(0.4)
		await shot("15_lan_reconnecting")
		net.leave()
		user_state.restore()
		quit(0)
		return
	await shot("6_lan_zombies_run" if zombies else (("8_lan_koh_match" if obj == "King of the Hill" else "10_lan_bomb_match") if obj != "" else ("12_lan_heroes_match" if heroes else "4_lan_match_teammate")))
	net.leave()
	if zombies: load("res://game/core/edition.gd").force(-1)
	user_state.restore()
	quit(0)
