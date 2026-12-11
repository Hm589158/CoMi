extends Node3D
## Offline Team Deathmatch: original map + baked navmesh + player + bots.

const BOT_NAMES := ["Viper", "Ghost", "Rook", "Nova", "Blaze", "Talon", "Echo", "Raven", "Bolt", "Onyx",
	"Kilo", "Frost", "Havoc", "Jinx", "Atlas", "Drift"]
const RESPAWN_PLAYER := 5.0
const RESPAWN_BOT := 4.0
const TEAM_NAMES := ["RED", "BLUE"]
const ZOMBIES_MODE := "Zombies"

var map_root: Node3D
var kill_y := -1e9
var spawns := [[], []]
var score := [0, 0]
var time_left := 300.0
var kill_limit := 30
var player: Actor
var hud
var over := false
var _active_battle_set := 0
var _respawn := {}   # actor -> seconds
var music: AudioStreamPlayer
var training: TrainRange = null     # Shooting Range mode controller
var is_training := false
var koh: KOHMode = null             # King of the Hill controller
var is_koh := false
var bomb: BombMode = null           # Drop the Bomb controller
var is_bomb := false
var zombies = null                  # G25 Zombies controller (the comi_zombies Workshop mod, when installed)
var is_zombies := false
var mod_mode = null                 # Modding: a mod's rules mode (GameModes.is_rules_mode): deathmatch flow + its controller
var mode_entry := {}                 # Modding: the mod mode's registry entry (bots, time_limit, kill_limit, respawn, ...)
var timeless := false                # Modding: no time limit (the clock counts up; a mode or api.world.end_match ends it)
var map_controller = null            # Modding: the map's own script ("script" in its maps entry)
var tasks: TaskTracker = null       # G11 mode / loop tasks (not in the Shooting Range)
var daily_gold := 0                 # daily mission paid at the end of this match
var _level_before := 0              # Hola_EndUI: level-ups = final level vs the level before the battle
var net_match := false              # N1: a LAN match (game/net/), Team Deathmatch or Duel
var catching_up := false             # N6: a player coming back applies the match as it stands (no kill feed)
var _recon_popup = null              # N6: "RECONNECTING..." while the connection is lost
var reconnect_wait := false          # N6: this match is frozen while Net knocks again (no clock, no respawns)
var net = null                      # its NetSync
var menu_open := false              # a LAN match never pauses: the pause menu just opens over it

func _exit_tree() -> void:
	UnityFX.clear_pool()   # G18: parked effects belong to this match

func _ready() -> void:
	var s: Dictionary = Game.settings
	net_match = Net.in_match and not Net.start_data.is_empty()
	if net_match:
		s.map = Net.start_data.map; s.mode = Net.start_data.mode
	# training only on its own map: a stale saved "mode" must never turn a normal match into a range
	is_training = s.get("mode", "") == "Shooting Range" and s.map == "Map_Train"
	if s.map == "Map_Train" and not is_training: s.mode = "Shooting Range"; is_training = true
	# King of the Hill runs on the *_ModeKOH scenes only (and those scenes are always KOH)
	is_koh = not is_training and String(s.map).ends_with("_ModeKOH")
	if is_koh: s.mode = "King of the Hill"
	elif s.get("mode", "") == "King of the Hill": s.mode = "Team Deathmatch"
	# Drop the Bomb likewise runs on the *_ModeBOMB scenes only
	is_bomb = not is_training and String(s.map).ends_with("_ModeBOMB")
	if is_bomb: s.mode = "Drop the Bomb"
	elif s.get("mode", "") == "Drop the Bomb": s.mode = "Team Deathmatch"
	# G25 Zombies: when the comi_zombies mod is installed, on a map with a zombies layout
	is_zombies = s.get("mode", "") == ZOMBIES_MODE and GameModes.available(ZOMBIES_MODE) and not (is_training or is_koh or is_bomb) \
		and ResourceLoader.exists(GameModes.path(ZOMBIES_MODE, "layout", s.map))
	if s.get("mode", "") == ZOMBIES_MODE and not is_zombies: s.mode = "Team Deathmatch"
	time_left = float(s.time_limit)
	kill_limit = int(s.kill_limit)
	if GameModes.is_rules_mode(str(s.get("mode", ""))) and not net_match:
		mode_entry = GameModes.entry(str(s.mode))
		if mode_entry.has("time_limit"):
			time_left = float(mode_entry.time_limit)
			timeless = time_left <= 0.0
		if mode_entry.has("kill_limit"): kill_limit = int(mode_entry.kill_limit) if int(mode_entry.kill_limit) > 0 else 1 << 30
	Factions.refresh_simple()
	if not _load_map(s.map):
		over = true
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
		NPopup.open(self, "MAP LOAD ERROR", "The map could not be loaded. Check the diagnostic log and rebuild with its runtime dependencies included.", quit_match)
		return
	hud = preload("res://game/ui/hud.gd").new()
	hud.match_node = self
	add_child(hud)
	_level_before = Profile.level
	if not is_training and not is_zombies and Mods.services.enabled("comi.tasks"):
		tasks = TaskTracker.new()
		tasks.name = "TaskTracker"
		add_child(tasks)
		tasks.setup(self)
		tasks.task_completed.connect(hud.show_task)
	_spawn_teams()
	if is_training:
		training = TrainRange.new()
		training.name = "TrainRange"
		add_child(training)
		training.setup(self, Game.DIFFICULTY[clampi(int(s.difficulty), 0, 2)])
		time_left = training.time_left()
	elif is_koh:
		koh = KOHMode.new()
		koh.name = "KOHMode"
		add_child(koh)
		if not koh.setup(self, s.map):
			koh.queue_free(); koh = null; is_koh = false
		else:
			time_left = koh.time_limit()
			kill_limit = KOHMode.TOTAL
			hud.setup_koh(koh)
			if net: net.ext = koh   # N3: the hill rides on the LAN snapshots
	elif is_zombies:
		zombies = load(GameModes.path(ZOMBIES_MODE, "controller")).new()
		zombies.name = "ZombieMode"
		add_child(zombies)
		if not zombies.setup(self, s.map):
			push_error("Zombies could not start on " + s.map)
		hud.setup_zombies(zombies)
		time_left = 0.0   # counts the time survived
	elif is_bomb:
		bomb = BombMode.new()
		bomb.name = "BombMode"
		add_child(bomb)
		if not bomb.setup(self, s.map):
			bomb.queue_free(); bomb = null; is_bomb = false
		else:
			time_left = bomb.time_limit()
			kill_limit = BombMode.VICTORY_SCORE
			hud.setup_bomb(bomb)
			if net: net.ext = bomb   # N3: the bomb rides on the LAN snapshots
	elif GameModes.is_rules_mode(str(s.get("mode", ""))) and not net:
		# a mod's mode: the deathmatch match runs as usual; the controller (a Node) changes its rules
		# through the hooks, events and api, and may call setup(match) -> bool to refuse the map
		mod_mode = load(GameModes.path(str(s.mode), "controller")).new()
		if mod_mode is Node:
			mod_mode.name = "ModMode"
			add_child(mod_mode)
		if mod_mode.has_method("setup") and mod_mode.setup(self) == false:
			push_warning("mod mode %s refused map %s" % [s.mode, s.map])
	music = AudioStreamPlayer.new()
	music.bus = "Music"
	music.stream = Sfx.stream("Mus_interior" if is_zombies else "Mus_industrial")
	music.volume_db = -14.0
	add_child(music)
	if music.stream:
		if music.stream is AudioStreamWAV: music.stream.loop_mode = AudioStreamWAV.LOOP_FORWARD
		if can_process() and Mods.services.enabled("comi.match_music"): music.play()   # built under Loading_NGUI (disabled): start_music() plays it at reveal
	if not Game.is_touch(): Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	for m in Game.get_meta_list():
		if str(m).begins_with("preloaded_"): Game.remove_meta(m)   # loading screen kept these cached
	var map_script := str(GameRegistries.maps.get(str(s.map), {}).get("script", ""))
	if map_script != "" and ResourceLoader.exists(map_script):   # modding: the map's own controller
		map_controller = load(map_script).new()
		if map_controller is Node:
			map_controller.name = "MapScript"
			add_child(map_controller)
		if map_controller.has_method("setup"): map_controller.setup(self)
	if Mods.events.has_listeners("match.started"):
		Mods.events.emit("match.started", {"mode": str(s.get("mode", "")), "map": str(s.map), "match": self})

func start_music() -> void:
	if music and music.stream and not music.playing and Mods.services.enabled("comi.match_music"): music.play()

## Loading_NGUI keeps its art up while this runs (the match is in the tree but disabled): the camera
## sweeps the arena so every surface's pipeline and texture is ready before the first visible frame
## (GameLoad + GameResourcePreloading in the original). Ends when no new pipeline compiled for a while.
const WARM_MAX := 6.0
func warm_up() -> void:
	for i in 3: await _drawn()
	var pc = player.get_node_or_null("Controller") if player else null
	var cam: Camera3D = pc.cam if pc else null
	if cam and cam.is_inside_tree():
		cam.current = true
		var eye: Vector3 = player.eye() + Vector3.UP * 0.8
		for h in 8:                              # a full turn from the spawn, two pitches
			for p in [-0.25, 0.1]:
				cam.global_transform = Transform3D(Basis.from_euler(Vector3(p, h * TAU / 8.0, 0.0)), eye)
				await _drawn()
	var t0 := Time.get_ticks_msec()
	var last := -1
	var calm := 0
	while calm < 8 and Time.get_ticks_msec() - t0 < WARM_MAX * 1000.0:
		var n := RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_PIPELINE_COMPILATIONS_DRAW) \
			+ RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_PIPELINE_COMPILATIONS_SPECIALIZATION)
		calm = calm + 1 if n == last else 0
		last = n
		await _drawn()

## One rendered frame (frame_post_draw); headless runs have no renderer, a process frame stands in.
func _drawn() -> void:
	if DisplayServer.get_name() == "headless": await get_tree().process_frame
	else: await RenderingServer.frame_post_draw

func _load_map(map_id: String) -> bool:
	var scene := load(GameRegistries.map_scene(map_id)) as PackedScene
	if scene == null:
		push_error("Map resource failed to load: " + map_id)
		return false
	map_root = scene.instantiate() as Node3D
	if map_root == null:
		push_error("Map scene is invalid: " + map_id)
		return false
	add_child(map_root)
	# Unity-only helpers that make no sense offline
	for n in ["NetworkGameObjectRoot", "GameApp", "Main Camera"]:
		var x := map_root.get_node_or_null(n)
		if x: x.queue_free()
	_fix_lighting()
	# modding: a mod map may borrow an original map's per-map data ("base_map") and name its navmesh
	var data_id := GameRegistries.map_data_id(map_id)
	_apply_invisible_walls(data_id)
	MapFeatures.apply_static(map_root, data_id)   # G15: decor colliders, inactive helper meshes
	LegacyAnim.map_uv(map_root, data_id)   # G18: iUVAnim (Map013 light beams, Map014 shields and sky)
	var feats := MapFeatures.new()
	add_child(feats)
	feats.setup(map_root, data_id)
	var nav := NavigationRegion3D.new()
	# G25 Z5: Zombies bakes the layout's whole area (the deathmatch mesh stops ~25 m past the team
	# spawns, short of the far pods and the Power Forge room: no zombie could walk in there)
	var znav := GameModes.path(ZOMBIES_MODE, "nav", data_id)
	var mnav := GameRegistries.map_nav(map_id)
	nav.navigation_mesh = load(znav) if is_zombies and ResourceLoader.exists(znav) else (load(mnav) if ResourceLoader.exists(mnav) else null)
	add_child(nav)
	var ymin := INF
	if is_training:
		# Map_Train has a single PlayerRespawnPoint and no teams
		var pt := map_root.find_child("PlayerRespawnPoint", true, false) as Node3D
		if pt == null:
			push_error("Map_Train has no PlayerRespawnPoint")
			return false
		spawns = [[pt], [pt]]
		kill_y = pt.global_position.y - 25.0
		return true
	for team in 2:
		var grp := "PlayerRespawnPoint_Team_" + ("Red" if team == 0 else "Blue")
		for g in map_root.find_children(grp, "", true, false):
			for c in g.get_children():
				spawns[team].append(c)
				ymin = minf(ymin, c.global_position.y)
	if spawns[0].is_empty() or spawns[1].is_empty():
		spawns = [[], []]
		var all := map_root.find_children("PlayerRespawnPoint?*", "Node3D", true, false).filter(func(n): return n.get_child_count() == 0)
		for i in all.size(): spawns[i % 2].append(all[i])
		for c in all: ymin = minf(ymin, c.global_position.y)
	if spawns[0].is_empty() or spawns[1].is_empty():
		push_error("Map has no usable team spawn points: " + map_id)
		return false
	if is_zombies: spawns[1] = spawns[0].duplicate()   # one side only; ZombieMode moves the player to the layout's player_start
	kill_y = ymin - 25.0
	return true

## Unity TransparentWall / InvisibleObstacle colliders block movement but not bullets or sight.
## Unidot puts every collider on layer 1, so move these to layer 3 (value 4): actors collide with it,
## weapon rays (mask 1|2), the camera and bot line-of-sight (mask 1) pass through.
const INVISIBLE_LAYER := 4
func _apply_invisible_walls(map_id: String) -> void:
	var db = JSON.parse_string(FileAccess.get_file_as_string("res://game/data/invisible_colliders.json"))
	if not (db is Dictionary) or not db.has(map_id): return
	for path in db[map_id]:
		var n := map_root.get_node_or_null(NodePath(path))
		if n == null: continue
		var bodies: Array = [n] if n is StaticBody3D else []
		bodies.append_array(n.find_children("*", "StaticBody3D", true, false))
		for b in bodies: b.collision_layer = INVISIBLE_LAYER

func _fix_lighting() -> void:
	# Original maps were lightmapped (not converted); approximate with ambient + sun.
	var we: WorldEnvironment = map_root.get_node_or_null("WorldEnvironment")
	if we == null:
		we = WorldEnvironment.new(); map_root.add_child(we)
	var env: Environment = we.environment if we.environment else Environment.new()
	env = env.duplicate()
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.72, 0.72, 0.78)
	env.ambient_light_energy = 0.9
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	env.tonemap_exposure = 0.9
	env.tonemap_white = 2.5
	if env.background_mode == Environment.BG_CLEAR_COLOR:
		env.background_mode = Environment.BG_COLOR
		env.background_color = Color(0.2, 0.25, 0.35)
	we.environment = env
	var sun: DirectionalLight3D = map_root.get_node_or_null("DirectionalLight3D")
	if sun == null:
		sun = DirectionalLight3D.new(); map_root.add_child(sun)
	sun.visible = true
	sun.rotation_degrees = Vector3(-55, 35, 0)
	sun.light_energy = 0.55
	sun.shadow_enabled = false  # maps/characters are unlit (Triniti shaders); blob shadows instead

func _make_actor(team: int, name: String, avatar: String, weapon: String, is_player: bool, secondary := "", brain: Script = null) -> Actor:
	var a := Actor.new()
	a.is_player = is_player
	if is_player and not Game.settings.get("loadout", []).is_empty():
		a.loadout_ids = Game.settings.loadout.duplicate()
	if is_player: a.props = Profile.battle_props()
	else: a.bot_upgrades = BotTier.upgrades(Profile.level)
	a.name = name
	add_child(a)
	a.setup(team, name, avatar, weapon, self, secondary)
	a.setup_skills(Profile.skill_loadout() if is_player else _bot_skills())
	# bots: talents of the player's level (BotTier, G12b; never the dodge talent)
	a.setup_talents(Profile.talent_loadout() if is_player else (BotTier.talents(Profile.level) if not is_training else {}))
	if is_player and DB.AVATARS.get(avatar, {}).has("Profession"):   # hero skills by armour level
		a.setup_hero(str(DB.AVATARS[avatar].Profession), maxi(0, Profile.prof_item_level(avatar)))
	a.died.connect(_on_died)
	hud.watch(a)
	if tasks: tasks.watch(a)
	if is_player:
		var pc := PlayerController.new()
		pc.name = "Controller"
		pc.hud = hud
		a.add_child(pc)
	else:
		var bc: Node = brain.new() if brain else Brains.make_default()
		bc.name = "Controller"
		a.add_child(bc)
	_place(a)
	return a

## G25 Zombies (Z4): a squad bot on the player's side, with the zombie-fighting brain (ZombieMode
## places it and gives it the start kit). Loaded by path: the Classic build never references it.
func make_zombie_bot(bot_name: String) -> Actor:
	var avatars := BotTier.avatars(Profile.level)
	return _make_actor(player.team, bot_name, avatars[randi() % avatars.size()], "weapon_002", false, "",
		load(GameModes.path(ZOMBIES_MODE, "bot_brain")))

## Offline bots carry one random common skill; its level follows the player's (BotTier, 0..6) — assumption.
const BOT_SKILL_TYPES := ["3", "4", "5", "6", "8"]
func _bot_skills() -> Array:
	if is_training or is_zombies: return []
	return [[BOT_SKILL_TYPES[randi() % BOT_SKILL_TYPES.size()], BotTier.upgrades(Profile.level)]]

func _spawn_teams() -> void:
	var s: Dictionary = Game.settings
	var n := clampi(int(s.bots_per_team), 1, 6)
	var names := BOT_NAMES.duplicate(); names.shuffle()
	# bots use the soldier items, not the heroes' own: those a player of the same level could own (G12)
	var weapons := BotTier.weapons(Profile.level)
	var avatars := BotTier.avatars(Profile.level)
	_active_battle_set = Profile.battle_set
	if net_match:
		_spawn_net(); return
	player = _make_actor(1, s.player_name, s.avatar, s.weapon, true, s.secondary)
	hud.player = player
	if is_training or is_zombies: return   # Shooting Range: targets from TrainRange; Zombies: ZombieMode
	# modding: a mod mode without bots ("bots": false), or a mod that switched the deathmatch bots off
	if mode_entry.get("bots", true) == false or not Mods.services.enabled("comi.bots"): return
	# RoomUI: the bots seated in the room are the ones that play (Game meta "roster")
	var roster: Array = Game.get_meta("roster", [])
	if Game.has_meta("roster"): Game.remove_meta("roster")
	if roster.size() == (2 * n - 1):
		for r in roster: _make_bot(r.team, r.name, r.avatar, r.weapon, r.secondary)
		return
	var k := 0
	for team in 2:
		var count := n - 1 if team == 1 else n
		for i in count:
			var w: String = weapons[randi() % weapons.size()]
			_make_bot(team, names[k % names.size()], avatars[randi() % avatars.size()],
				w, "weapon_002" if DB.WEAPONS[w].Type > 1 else "")
			k += 1

## An offline bot; mods may change or cancel it (hook "match.bot_spawn").
func _make_bot(team: int, bot_name: String, avatar: String, weapon: String, secondary: String) -> Actor:
	if Mods.hooks.active("match.bot_spawn"):
		var args := {"team": team, "name": bot_name, "avatar": avatar, "weapon": weapon, "secondary": secondary,
			"mode": str(Game.settings.get("mode", ""))}
		if not Mods.hooks.run_before("match.bot_spawn", args): return null
		team = clampi(int(args.team), 0, 1); bot_name = str(args.name)
		avatar = str(args.avatar) if DB.AVATARS.has(str(args.avatar)) else avatar
		weapon = str(args.weapon) if DB.WEAPONS.has(str(args.weapon)) else weapon
		secondary = str(args.secondary) if str(args.secondary) == "" or DB.WEAPONS.has(str(args.secondary)) else secondary
	return _make_actor(team, bot_name, avatar, weapon, false, secondary)

## N1: the LAN roster (Net.start_data, the same order on every machine): this machine's fighter
## has the PlayerController; on the host the bots think and the other players' fighters follow their
## input; on a player's machine every other fighter follows the host's snapshots (NetController).
func _spawn_net() -> void:
	var roster: Array = Net.start_data.roster
	var mine := Net.my_id()
	var list := []
	for i in roster.size(): list.append(_make_net_actor(roster[i], i, mine))
	hud.player = player
	net = load("res://game/net/net_sync.gd").new()
	net.name = "NetSync"
	add_child(net)
	net.setup(self, list)
	net.me = player
	for a in list:
		if int(a.get_meta("net_peer", 0)) != 0: net.by_peer[int(a.get_meta("net_peer"))] = a
	if Net.is_host():   # N5: a player who left while the match was being built: a bot from the start
		for id in net.by_peer.keys():
			if int(id) != 1 and not Net.players.has(int(id)): net.peer_left(int(id), net.by_peer[id].display_name)

func _make_net_actor(e: Dictionary, i: int, mine: int) -> Actor:
	var peer := int(e.get("peer", 0))
	var lo: Array = e.loadout
	var a := Actor.new()
	a.is_player = peer == mine
	a.loadout_ids = lo.duplicate()
	a.props = (e.get("props", []) as Array).duplicate()
	if peer == 0: a.bot_upgrades = BotTier.upgrades(int(e.level))
	elif not a.is_player: a.net_ups = (e.get("ups", {}) as Dictionary).duplicate()
	a.tag_level = int(e.level)
	a.set_meta("net_peer", peer)
	a.set_meta("z_champ", bool(e.get("champ", false)))   # Z9 Zombies: an OVERLORD slayer
	a.name = "Net%d" % i
	add_child(a)
	a.setup(int(e.team), str(e.name), str(e.avatar), str(lo[0]), self, str(lo[1]) if lo.size() > 1 else "")
	a.setup_skills(e.get("skills", []))   # N3: the roster carries each fighter's skills
	a.setup_talents(e.get("talents", {}) if peer != 0 else BotTier.talents(int(e.level)))
	if DB.AVATARS.get(str(e.avatar), {}).has("Profession"):   # N4: a player's hero set, by its armour level
		a.setup_hero(str(DB.AVATARS[str(e.avatar)].Profession), clampi(int(e.get("hero_lv", 0)), 0, 6))
	a.died.connect(_on_died)
	hud.watch(a)
	if tasks: tasks.watch(a)
	var c: Node
	if a.is_player:
		player = a
		c = PlayerController.new()
		c.hud = hud
	elif peer == 0 and Net.is_host():   # N2: a Zombies squad bot fights zombies
		c = load(GameModes.path(ZOMBIES_MODE, "bot_brain")).new() if is_zombies else BotController.new()
	else:
		c = load("res://game/net/net_controller.gd").new()
		c.host_side = Net.is_host()
	c.name = "Controller"
	a.add_child(c)
	_place(a)
	return a

## A human's fighter (this machine's or another LAN player's).
func is_human(a: Actor) -> bool:
	return a == player or int(a.get_meta("net_peer", 0)) != 0

## GameScene.ChangeEquipSet queues the set; CheckChangeEquipSet applies it at revival.
func select_battle_set(index: int) -> bool:
	if net_match: return false   # N4: over the network the set chosen in the room plays the whole match
	if over or player.alive or index < 0 or index > 2: return false
	# Halo_RevivePopPanel locks selection during the last second of the countdown.
	if not player.alive and respawn_in(player) <= 1.0: return false
	return Profile.set_battle_set(index)

func _apply_player_set() -> void:
	var ids := Profile.battle_loadout()
	player.change_equipment(Profile.battle_avatar(), ids, Profile.battle_props())
	player.setup_skills(Profile.skill_loadout())
	player.setup_talents(Profile.talent_loadout())
	if Profile.battle_profession() != "":
		player.setup_hero(Profile.battle_profession(), maxi(0, Profile.prof_item_level(player.avatar_id)))
	Game.settings.avatar = player.avatar_id
	Game.settings.loadout = ids.duplicate()
	Game.settings.weapon = ids[0]
	Game.settings.secondary = player.secondary_id
	_active_battle_set = Profile.battle_set
	hud.reset_input()

func _place(a: Actor) -> bool:
	var pts: Array = spawns[a.team]
	if pts.is_empty():
		push_error("Cannot spawn actor: empty team spawn list")
		return false
	var best: Node3D = pts[randi() % pts.size()]
	var best_score := -INF
	for p in pts:
		var nearest := INF
		for o in get_tree().get_nodes_in_group("actors"):
			if o != a and o.alive and Factions.hostile(o, a):
				nearest = minf(nearest, o.global_position.distance_to(p.global_position))
		var sc := nearest + randf() * 8.0
		if sc > best_score: best_score = sc; best = p
	if a == player and not a.alive and _active_battle_set != Profile.battle_set:
		_apply_player_set()
	var xf: Transform3D = best.global_transform
	var off := Vector3(randf_range(-1.5, 1.5), 0, randf_range(-1.5, 1.5))
	if not spawn_ok(xf.origin + off): off = Vector3.ZERO   # G15: never offset off a ledge or into a wall
	a.spawn_at(Transform3D(Basis(Vector3.UP, xf.basis.get_euler().y), xf.origin + off))
	if a.is_player:
		var pc = a.get_node_or_null("Controller")
		if pc: pc.on_respawn()
	if net: net.on_spawn(a)
	return true

## Floor within 3 m below and room for the actor capsule (r 0.38, h 1.45) at a spawn position.
func spawn_ok(pos: Vector3) -> bool:
	var space := get_world_3d().direct_space_state
	var q := PhysicsRayQueryParameters3D.create(pos + Vector3.UP * 0.5, pos + Vector3.DOWN * 3.0, 1)
	if space.intersect_ray(q).is_empty(): return false
	var cap := CapsuleShape3D.new(); cap.radius = 0.38; cap.height = 1.45
	var sq := PhysicsShapeQueryParameters3D.new()
	sq.shape = cap; sq.collision_mask = 1
	sq.transform = Transform3D(Basis.IDENTITY, pos + Vector3.UP * 0.95)
	return space.intersect_shape(sq, 1).is_empty()

func _on_died(victim: Actor, killer, wid: String, headshot: bool) -> void:
	if over: return
	if net_match and Net.is_client():   # the host keeps the score; this machine shows it
		if not is_zombies: _net_died(victim, killer, wid, headshot)
		return
	if net: net.on_died(victim, killer, wid, headshot)
	if is_zombies: return   # Zombies: ZombieMode ends the run when the player goes down
	if mod_mode and mod_mode.has_method("on_died") and mod_mode.on_died(victim, killer, wid, headshot) == true:
		return   # modding: the mode handled this death (its own score and respawns)
	var counts: bool = not (victim.has_meta("no_score") or (killer != null and is_instance_valid(killer) and killer.has_meta("no_score")))
	if killer != null and is_instance_valid(killer) and killer != victim and not counts:
		killer.kills += 1
		killer.on_kill(victim)
	elif killer != null and is_instance_valid(killer) and killer != victim:
		killer.kills += 1
		killer.streak = killer.streak + 1 if killer.combo_left > 0.0 or killer.streak == 0 else 1
		killer.combo_left = killer.kill_break_time()
		killer.on_kill(victim)
		if not objective(): score[killer.team] += _kill_points(killer, victim)   # KOH / BOMB: only the objective scores
		if killer == player:
			var vox := {2: "Vox_DoubleKill", 3: "Vox_TripleKill", 4: "Vox_QuadraKill", 5: "Vox_MegaKill"}
			if vox.has(mini(player.streak, 5)) and Mods.services.enabled("comi.killstreak_voice"): Sfx.play2d(self, vox[mini(player.streak, 5)], -2.0)
	elif not objective() and counts:
		score[1 - victim.team] += 1  # suicide / fall gives the point away
	if tasks: tasks.on_died(victim, killer, wid, headshot)
	if Mods.services.enabled("comi.kill_feed"): hud.kill_feed(killer, victim, wid, headshot)
	var stays_down: bool = not is_human(victim) and (victim.has_meta("no_respawn") or mode_entry.get("respawn", true) == false
		or not Mods.services.enabled("comi.respawn"))
	if stays_down:
		get_tree().create_timer(3.0).timeout.connect(func(): if is_instance_valid(victim) and not victim.alive: remove_actor(victim))
	else:
		_respawn[victim] = respawn_time(victim)
	if bomb: bomb.on_actor_died(victim)
	if not objective() and (score[0] >= kill_limit or score[1] >= kill_limit): _end()

## A LAN player's machine: the kill feed, the streak call-outs, tasks and the respawn countdown.
func _net_died(victim: Actor, killer, wid: String, headshot: bool) -> void:
	if catching_up: return   # N6: dead before he came back (NetSync._dead_now sets the countdown)
	if killer != null and is_instance_valid(killer) and killer != victim and killer.hero:
		killer.hero.on_kill()   # N4: the kills that reset hero cooldowns reset them here too
	if killer != null and is_instance_valid(killer) and killer != victim and killer == player:
		player.streak = player.streak + 1 if player.combo_left > 0.0 or player.streak == 0 else 1
		player.combo_left = player.kill_break_time()
		player.on_kill(victim)
		var vox := {2: "Vox_DoubleKill", 3: "Vox_TripleKill", 4: "Vox_QuadraKill", 5: "Vox_MegaKill"}
		if vox.has(mini(player.streak, 5)) and Mods.services.enabled("comi.killstreak_voice"): Sfx.play2d(self, vox[mini(player.streak, 5)], -2.0)
	if tasks: tasks.on_died(victim, killer, wid, headshot)
	if Mods.services.enabled("comi.kill_feed"): hud.kill_feed(killer, victim, wid, headshot)
	_respawn[victim] = respawn_time(victim)

## Points a kill is worth (1; hook match.kill_score).
func _kill_points(killer: Actor, victim: Actor) -> int:
	if not Mods.hooks.active("match.kill_score"): return 1
	return maxi(0, int(Mods.hooks.modify("match.kill_score", 1, {"killer": killer, "victim": victim, "mode": str(Game.settings.get("mode", ""))})))

## Seconds before a fallen fighter comes back (hook actor.respawn_time).
func respawn_time(a: Actor) -> float:
	var t := RESPAWN_PLAYER if is_human(a) else RESPAWN_BOT
	if Mods.hooks.active("actor.respawn_time"): t = float(Mods.hooks.modify("actor.respawn_time", t, {"actor": a, "is_player": a == player}))
	return maxf(0.0, t)

# ---------------------------------------------------------------- modding: fighters added by mods
## Adds a fighter to the match (api.entity.spawn_bot). `spec`:
##   team 0/1 (its side: spawn points, score), faction ("" = its team's), name, avatar, weapon,
##   secondary, brain (a "brains" registry id or a script path; default the game's bot brain),
##   position (Vector3; else a spawn point of its side), respawn (false: it leaves the match when it
##   dies), score (false: its kills and death score nothing), roster (true: listed on the end screen),
##   level (its armour / weapon upgrade level 0..6), abilities (ids to grant), statuses (ids to apply).
## Offline matches only (a LAN match keeps the same roster on every machine): null in LAN rooms.
func spawn_actor(spec: Dictionary) -> Actor:
	if over or net_match or map_root == null: return null
	var team := clampi(int(spec.get("team", 0)), 0, 1)
	var nm := str(spec.get("name", "Bot"))
	var av := str(spec.get("avatar", "epuip_002"))
	if not DB.AVATARS.has(av): av = "epuip_002"
	var wp := str(spec.get("weapon", "weapon_001"))
	if not DB.WEAPONS.has(wp): wp = "weapon_001"
	var sec := str(spec.get("secondary", ""))
	if sec != "" and not DB.WEAPONS.has(sec): sec = ""
	var brain_script: Script = Brains.script_of(str(spec.get("brain", "")))
	var a := _make_actor(team, nm, av, wp, false, sec, brain_script)
	if spec.has("level"): a.bot_upgrades = clampi(int(spec.level), 0, 6)
	if str(spec.get("faction", "")) != "": Factions.set_faction(a, str(spec.faction))
	a.set_meta("mod_spawn", true)
	if spec.get("respawn", true) == false: a.set_meta("no_respawn", true)
	if spec.get("score", true) == false: a.set_meta("no_score", true)
	if spec.get("roster", false) != true: a.set_meta("roster_hidden", true)
	if spec.get("position") is Vector3:
		a.spawn_at(Transform3D(Basis(Vector3.UP, float(spec.get("yaw", 0.0))), spec.position))
	for ab in spec.get("abilities", []): AbilitySet.grant(a, str(ab))
	for st in spec.get("statuses", []): StatusEffects.apply(a, str(st))
	return a

## Takes a fighter out of the match for good (a summon that expired, a dead wave creep).
func remove_actor(a: Actor) -> void:
	if not is_instance_valid(a) or a == player: return
	_respawn.erase(a)
	a.remove_from_group("actors")
	a.queue_free()

## Ends the match now (api.world.end_match): `won` for the player's side; the usual rewards (hook
## match.rewards) and end screen follow.
func end_by_mod(won: bool) -> void:
	if over: return
	var t: int = player.team if is_instance_valid(player) else 1
	score[t] = maxi(score[t], score[1 - t]) + (1 if won else 0)
	if not won: score[1 - t] = score[t] + 1
	_end()

## King of the Hill and Drop the Bomb score their objective, not kills.
func objective() -> bool:
	return is_koh or is_bomb

func respawn_in(a: Actor) -> float:
	return _respawn.get(a, 0.0)

func _process(delta: float) -> void:
	if over or reconnect_wait: return
	if is_training:
		if training: time_left = training.time_left()
		for a in _respawn.keys():
			_respawn[a] -= delta
			if _respawn[a] <= 0.0 and (not is_instance_valid(a) or _place(a)): _respawn.erase(a)
		if Input.is_action_just_pressed("pause"): toggle_pause()
		return
	if is_zombies:
		time_left += delta
		if Input.is_action_just_pressed("pause"): toggle_pause()
		return
	if net_match and Net.is_client():   # the host's snapshots set the clock and the score
		time_left = maxf(0.0, time_left - delta)
		for a in _respawn.keys(): _respawn[a] = maxf(0.0, _respawn[a] - delta)
		if Input.is_action_just_pressed("pause"): toggle_pause()
		return
	if timeless: time_left += delta
	else: time_left -= delta
	if koh: score = koh.points.duplicate()
	if bomb: score = bomb.points.duplicate()
	if not timeless and time_left <= 0.0:
		time_left = 0.0
		_end(); return
	for a in _respawn.keys():
		_respawn[a] -= delta
		if _respawn[a] <= 0.0:
			if not is_instance_valid(a) or _place(a): _respawn.erase(a)
			else: _respawn[a] = 1.0
	if Input.is_action_just_pressed("pause"): toggle_pause()

func on_back() -> void:
	toggle_pause()

func on_app_paused() -> void:
	if net_match:
		if not over and not menu_open: toggle_pause()
		return
	if not over and not get_tree().paused: toggle_pause()

## The pause menu is open (the tree is paused, or a LAN match runs on under the menu).
func halted() -> bool:
	return get_tree().paused or menu_open

func toggle_pause() -> void:
	if over or reconnect_wait: return
	if net_match:   # the others play on: the menu opens, the world does not stop
		menu_open = not menu_open
		if player and not menu_open: player.trigger = false
		hud.show_pause(menu_open)
		if not Game.is_touch():
			Input.mouse_mode = Input.MOUSE_MODE_VISIBLE if menu_open else Input.MOUSE_MODE_CAPTURED
		return
	get_tree().paused = not get_tree().paused
	hud.show_pause(get_tree().paused)
	if not Game.is_touch():
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE if get_tree().paused else Input.MOUSE_MODE_CAPTURED

## The pause menu's QUIT (and a map that failed to load): a LAN player also leaves the room.
func quit_match() -> void:
	if net_match: Net.leave()
	Game.goto_menu()

## N6: the connection dropped; Net knocks again meanwhile. The world stops here until the host gives
## his fighter back (a new match scene) or Net gives up (net_lost).
func net_reconnecting() -> void:
	if over: return
	reconnect_wait = true
	menu_open = false
	hud.show_pause(false)
	hud.set_net_indicator(true, Color.RED)   # (the match stands still: nothing else refreshes it)
	for a in get_tree().get_nodes_in_group("actors"):
		a.trigger = false
		a.set_physics_process(false)
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	_recon_popup = NPopup.open(self, "LAN GAME", "CONNECTION LOST. RECONNECTING...", func():
		Net.cancel_reconnect()
		Game.goto_menu(), Callable(), "CANCEL")

## N1: the host left (or the connection dropped) during the match.
func net_lost(reason: String) -> void:
	if is_instance_valid(_recon_popup): _recon_popup.queue_free()
	_recon_popup = null
	if over: return
	over = true
	menu_open = false
	for a in get_tree().get_nodes_in_group("actors"):
		a.trigger = false
		a.set_physics_process(false)
	if music: music.stop()
	hud.show_pause(false)
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	NPopup.open(self, "LAN GAME", reason, Game.goto_menu)

func _end() -> void:
	over = true
	menu_open = false
	if net and Net.is_host(): net.on_end()
	if not (net_match and Net.is_client()):   # a LAN player ends with the host's score ("end" event)
		if koh: score = koh.points.duplicate()
		if bomb: score = bomb.points.duplicate()
	for a in get_tree().get_nodes_in_group("actors"):
		a.trigger = false
		a.set_physics_process(false)
		var c = a.get_node_or_null("Controller")
		if c: c.set_physics_process(false)
	var won: bool = score[player.team] > score[1 - player.team]
	var mode: String = Game.settings.get("mode", "Team Deathmatch")
	var rewards := Profile.apply_match(player.kills, player.deaths, won, mode, score[player.team])
	# G12: this match feeds the player's form, which tunes the next match's enemy bots
	var form_before: float = Profile.bot_form
	if not net_match and Mods.services.enabled("comi.bot_form"):   # LAN bots follow the room's level, not this player's form
		Profile.bot_form = BotTier.next_form(form_before, player.kills, player.deaths, won, score[0] == score[1])
	Profile.save_data()
	daily_gold = Profile.daily_finish_reward() if Mods.services.enabled("comi.daily_missions") else 0
	rewards.levels = Profile.level - _level_before   # includes level-ups paid by task rewards
	rewards.level_up = Profile.pay_level_ups(rewards.levels)
	rewards.obsidian = Profile.pay_challenge() if won else 0   # G14c Daily Challenge
	var rows := []
	var win_team := 0 if score[0] > score[1] else (1 if score[1] > score[0] else -1)
	for a in roster():
		var me: bool = a == player
		rows.append({"name": a.display_name, "team": a.team, "kills": a.kills, "deaths": a.deaths, "me": me,
			"avatar": a.avatar_id, "win": a.team == win_team,
			"cash": rewards.gold if me else Profile.match_reward(mode, a.kills, a.team == win_team, score[a.team]).gold,
			"exp": rewards.exp if me else Profile.match_reward(mode, a.kills, a.team == win_team, score[a.team]).exp})
	Game.last_result = {"won": won, "score": score.duplicate(), "rows": rows, "rewards": rewards,
		"mode": Game.settings.get("mode", ""), "map": Game.settings.map,
		"tasks_done": tasks.completed.duplicate() if tasks else [], "daily_gold": daily_gold,
		"bot_level": Profile.level, "bot_form": Profile.bot_form, "bot_form_before": form_before, "lan": net_match}
	if net_match: Net.match_over()
	if mod_mode and mod_mode.has_method("result"):   # modding: the mode adds its own results (end screen, listeners)
		var extra = mod_mode.result()
		if extra is Dictionary: Game.last_result.merge(extra, true)
	if Mods.events.has_listeners("match.ended"):
		Mods.events.emit("match.ended", {"mode": mode, "map": str(Game.settings.map), "result": Game.last_result})
	music.stop()
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	hud.show_notice("VICTORY" if won else "DEFEAT")
	get_tree().create_timer(3.0).timeout.connect(func(): Game.goto("end"))

## G25 Zombies: the player went down (ZombieMode). Rewards by the rounds survived (Profile.apply_zombies).
func zombies_over() -> void:
	if over: return
	over = true
	var res: Dictionary = zombies.result()
	res["time"] = int(time_left)
	for a in get_tree().get_nodes_in_group("actors"):
		a.trigger = false
		var c = a.get_node_or_null("Controller")
		if c: c.set_physics_process(false)
	if net_match: Net.match_over()
	var rewards := Profile.apply_zombies(res.survived, res.kills, res.round)
	daily_gold = Profile.daily_finish_reward()
	rewards.levels = Profile.level - _level_before
	rewards.level_up = Profile.pay_level_ups(rewards.levels)
	var rows := [{"name": player.display_name, "team": 1, "kills": res.kills, "deaths": 1, "me": true,
		"avatar": player.avatar_id, "win": false, "cash": rewards.gold, "exp": rewards.exp}]
	Game.last_result = {"won": false, "score": [0, res.round], "rows": rows, "rewards": rewards,
		"mode": ZOMBIES_MODE, "map": Game.settings.map, "zombies": res, "best": rewards.get("best", false),
		"tasks_done": [], "daily_gold": daily_gold, "lan": net_match}
	music.stop()
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	zombies.hud_node.show_game_over(res)
	get_tree().create_timer(4.0).timeout.connect(func(): Game.goto("end"))

## KOH: a team reached 300 points (KOHMode -> GameSetup.ReqBattleEnd).
func koh_finished() -> void:
	if over: return
	score = koh.points.duplicate()
	_end()

## BOMB: a team scored its third bomb (GameSetup: BombScore >= 3 -> ReqBattleEnd).
func bomb_finished() -> void:
	if over: return
	score = bomb.points.duplicate()
	_end()

## Shooting Range finished (or abandoned): original local-mode EndUI rewards.
func end_training(finished: bool) -> void:
	if over: return
	over = true
	player.trigger = false
	player.set_physics_process(false)
	var diff: String = training.difficulty if training else "Normal"
	var sc := int(ceil(training.total)) if training else 0
	var rewards := Profile.apply_train(sc, finished, diff)
	# Local mode counts no tasks, but a finished run is a finished battle for the daily mission
	daily_gold = Profile.daily_finish_reward() if finished else 0
	rewards.levels = Profile.level - _level_before
	rewards.level_up = Profile.pay_level_ups(rewards.levels)
	var rows := [{"name": player.display_name, "team": 1, "kills": sc, "deaths": 0, "me": true,
		"avatar": player.avatar_id, "win": finished, "cash": rewards.gold, "exp": rewards.exp}]
	Game.last_result = {"won": finished, "score": [0, sc], "rows": rows, "rewards": rewards,
		"mode": "Shooting Range", "map": Game.settings.map, "difficulty": diff,
		"hits": training.hits if training else 0, "best": rewards.get("best", false), "rewarded": rewards.get("rewarded", true),
		"tasks_done": [], "daily_gold": daily_gold}
	music.stop()
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	hud.show_notice("COMPLETE  %d" % sc)
	get_tree().create_timer(3.0).timeout.connect(func(): Game.goto("end"))

func roster() -> Array:
	if is_zombies: return [player]
	var l := get_tree().get_nodes_in_group("actors").filter(func(x): return not x.has_meta("roster_hidden"))
	l.sort_custom(func(x, y): return x.kills > y.kills or (x.kills == y.kills and x.deaths < y.deaths))
	return l
