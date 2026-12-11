extends SceneTree
## Modding platform (API 1.1): the game's systems as extension points, with real mods in a real
## match. Three mods are written to a temporary folder and the Mods autoload is rebooted on it:
##   wave_lib (script, a library): provides the service "wave_lib.waves", declares its own hook
##            (wave_lib.wave_size), event (wave_lib.wave_started) and registry (wave_lib.spawn_tables)
##   arena_plus (script, needs the service): factions, status effects, an ability, a bot brain
##            (replacing the game's through the service comi.bot_brain), a weapon behavior, an
##            entity, a currency, a track, an achievement, a screen and a menu button; switches
##            the kill feed off; hooks actor.death, status.apply, economy.gain, match.kill_score,
##            actor.respawn_time, ui.screen, weapon.fire, ai.target
##   sneaky (data): names arena_plus's script in a brain: refused (code nobody trusted)
## Then everything is exercised in a Team Deathmatch, and shutting the mods down puts every table,
## system and service back.
## (Tool scripts must not name the Actor type: it compiles before the autoloads exist.)
##   godot --headless --path . --script tools/modding_platform_test.gd

const TestState = preload("res://tools/test_state.gd")
const DIR := "user://modding_platform_test"
var failures := 0

func check(ok: bool, what: String) -> void:
	print(("PASS " if ok else "FAIL ") + what)
	if not ok: failures += 1

const WAVE_LIB := """extends RefCounted
class Waves:
	var ctx
	var started := 0
	func size_of(n: int) -> int:
		return int(ctx.hooks.modify("wave_lib.wave_size", 3 + n, {"wave": n}))
	func start(n: int) -> void:
		started += 1
		ctx.emit("wave_lib.wave_started", {"wave": n})
	func tables() -> Array:
		return ctx.registry("wave_lib.spawn_tables").ids()
func _mod_init(c) -> void:
	c.declare_hook("wave_size", false, "Units in a wave", {"wave": "int"}, "int")
	c.declare_event("wave_started", "A wave began", {"wave": "int"})
	c.create_registry("spawn_tables", {"required": ["units"]})
	var w := Waves.new()
	w.ctx = c
	c.provide("wave_lib.waves", w)
"""

const ARENA := """extends RefCounted
var ctx
var api
var waves
var seen := {}
var saved_once := false
var cancel_fire := false
var target_asks := 0
func _mod_init(c) -> void:
	ctx = c
	api = c.api
	waves = c.service("wave_lib.waves", "^1")
	c.modify("wave_lib.wave_size", func(v, a): return v + 10)
	c.on("wave_lib.wave_started", func(p): seen["wave"] = p.wave)
	c.register("wave_lib.spawn_tables", "pack", {"units": ["grunt", "grunt"]})
	c.disable("comi.kill_feed", "Arena Plus has its own")
	c.replace_service("comi.bot_brain", "arena_plus:guard")
	c.before("actor.death", func(a):
		if a.actor.get_meta("last_stand", false) and not saved_once:
			saved_once = true
			a.hp = 50.0
			a.cancel = true)
	c.before("status.apply", func(a): if a.id == "burn" and a.actor.is_player: a.cancel = true)
	c.modify("economy.gain", func(v, a): return v * 2 if a.currency == "arena_plus:souls" else v)
	c.modify("match.kill_score", func(v, a): return 3 if a.killer.is_player else v)
	c.modify("actor.respawn_time", func(v, a): return 1.0 if not a.is_player else v)
	c.modify("ui.screen", func(v, a): return "arena_plus:hub" if v == "options" else v)
	c.before("weapon.fire", func(a): if cancel_fire: a.cancel = true)
	c.modify("ai.target", func(v, a):
		target_asks += 1
		return v)
	for e in ["status.applied", "status.removed", "ability.used", "ability.granted", "ability.revoked",
			"economy.changed", "progression.level_up", "achievement.unlocked"]:
		c.on(e, func(p): seen[e] = seen.get(e, 0) + 1)
"""

const GUARD := """extends BotBrain
var picks := 0
func choose_target(best: Actor) -> Actor:
	picks += 1
	return best
"""

const BLINK := """extends RefCounted
func activate(actor, inst) -> bool:
	actor.global_position += Vector3(0, 0, -3)
	return true
"""

const TRIPLE := """extends RefCounted
var shots := 0
var bullets := 0
func fire(w, origin: Vector3, dir: Vector3) -> bool:
	shots += 1
	for i in 3:
		w.shoot(dir.rotated(Vector3.UP, (i - 1) * 0.05))
		bullets += 1
	return true
"""

const HUB := """extends Control
func _ready() -> void:
	var l := Label.new()
	l.name = "Title"
	l.text = "ARENA HUB"
	add_child(l)
"""

const CRATE := """extends Node3D
var tag := ""
func setup(m, params: Dictionary) -> void:
	tag = str(params.get("tag", ""))
"""

const TAG := """extends ModComponent
var attached_to := ""
func _attached() -> void:
	attached_to = host.name
"""

func _init() -> void:
	await process_frame
	var state := TestState.new(self)
	state.reset_fixture()
	var mods = root.get_node("Mods")
	var game = root.get_node("Game")
	var profile = root.get_node("Profile")
	var mgr: ModManager = mods.manager
	var api = mods.api
	var user_dir0 := mgr.user_dir
	var data_dir0 := mgr.data_dir
	_rm(DIR)
	var factions0 := Factions.table.duplicate(true)
	var status0 := StatusEffects.table.keys()
	_write_mods()
	await _reboot(mgr, DIR + "/mods", DIR + "/data")
	for id in ["wave_lib", "arena_plus"]:
		check(mgr.registry.get_entry(id).state_name() == "needs trust", "%s waits for trust" % id)
		mgr.set_trusted(id, true)
	await _reboot(mgr, DIR + "/mods", DIR + "/data")
	check(mgr.registry.get_entry("arena_plus").state_name() == "ready", "arena_plus ready (%s)" % "\n".join(mgr.registry.get_entry("arena_plus").errors))
	check(mgr.load_order.find("wave_lib") >= 0 and mgr.load_order.find("wave_lib") < mgr.load_order.find("arena_plus"), "the service's provider loads first %s" % str(mgr.load_order))
	var sneaky = mgr.registry.get_entry("sneaky")
	check(sneaky.state_name() != "ready" and sneaky.state_name() != "loaded" and not Brains.table.has("sneaky:stolen")
		and "\n".join(sneaky.errors).contains("runs code"), "a data mod naming another mod's script is refused (%s: %s)" % [sneaky.state_name(), "\n".join(sneaky.errors)])
	var inst = mgr.registry.get_entry("arena_plus").instance
	var ctx: ModContext = mgr.context_of("arena_plus")
	# ---- services between mods, a mod's own hook / event / registry
	check(inst.waves != null and inst.waves.size_of(2) == 15, "service wave_lib.waves, its hook wave_lib.wave_size modified by another mod")
	inst.waves.start(4)
	check(inst.seen.get("wave") == 4, "a mod's own event reaches another mod")
	check(inst.waves.tables() == ["arena_plus:pack"], "a mod registers in another mod's registry")
	check(api.systems.provider("wave_lib.waves") == "wave_lib" and api.systems.version("wave_lib.waves") == "1.2.0", "api.systems lists mod services")
	check(not api.systems.enabled("comi.kill_feed") and api.systems.disabled_by("comi.kill_feed") == ["arena_plus"], "a mod switches a game system off")
	check(api.systems.provider("comi.bot_brain") == "arena_plus" and Brains.script_of("").resource_path.ends_with("brains/guard.gd"), "a mod replaces the game's bot brain service")
	# ---- registries of the platform
	check(Factions.table.has("arena_plus:shadow") and StatusEffects.table.has("arena_plus:poison") and AbilitySet.table.has("arena_plus:blink")
		and Brains.table.has("arena_plus:guard") and WeaponBehaviors.table.has("arena_plus:triple") and Entities.table.has("arena_plus:crate")
		and Economy.table.has("arena_plus:souls") and Progression.tracks.has("arena_plus:rank") and Progression.achievements.has("arena_plus:first_blood")
		and Screens.table.has("arena_plus:hub") and Screens.menu_entries.has("arena_plus:hub_button"), "a data file fills every platform registry")
	check(str(AbilitySet.table["arena_plus:blink"].script).begins_with(DIR + "/mods/arena_plus/"), "\"./\" paths point into the mod's folder")
	# ---- menus: a mod button on the main menu, a mod screen, the ui.screen hook
	game.goto("lobby")
	await scene_changed
	for i in 3: await process_frame
	var lobby = current_scene
	check(lobby.mod_entry_buttons.size() == 1 and lobby.mod_entry_buttons[0].text == "ARENA", "the main menu shows the mod's button")
	lobby.mod_entry_buttons[0].pressed.emit()
	await scene_changed
	await process_frame
	check(api.game.current_screen() == "arena_plus:hub" and current_scene.get_node_or_null("Title") != null, "a mod screen (script) opens by id")
	game.goto("options")
	await scene_changed
	await process_frame
	check(api.game.current_screen() == "arena_plus:hub", "hook ui.screen sends options to the mod screen")
	# ---- economy and progression
	var gold0: int = profile.gold
	check(api.economy.add("arena_plus:souls", 10) == 20 and api.economy.balance("arena_plus:souls") == 20, "a mod currency; hook economy.gain doubles it")
	check(api.economy.spend("arena_plus:souls", 5) and not api.economy.spend("arena_plus:souls", 500) and api.economy.balance("arena_plus:souls") == 15, "spend")
	api.economy.add("gold", 7)
	check(profile.gold == gold0 + 7, "the game's gold through api.economy")
	check(api.progression.add_exp("arena_plus:rank", 15) == 1 and api.progression.level("arena_plus:rank") == 2 and inst.seen.get("progression.level_up", 0) == 1, "a mod track levels up")
	api.progression.count("arena_plus:wins")
	check(api.progression.unlocked("arena_plus:first_blood") and api.economy.balance("arena_plus:souls") == 25 and inst.seen.get("achievement.unlocked", 0) == 1, "a counter unlocks an achievement and pays its reward (through the hook)")
	check(profile.mod_wallet.get("arena_plus:souls") == 25 and profile.mod_achievements.has("arena_plus:first_blood"), "kept in the profile")
	api.save.set_profile_data(ctx, {"best_wave": 9})
	check(profile.mod_data.get("arena_plus", {}).get("best_wave") == 9 and api.save.profile_data(ctx).best_wave == 9, "api.save.profile_data")
	# ---- a match
	game.settings.map = "Map010_Net"
	game.settings.mode = "Team Deathmatch"
	game.settings.bots_per_team = 2
	game.settings.kill_limit = 100
	change_scene_to_file("res://game/match.tscn")
	await scene_changed
	for i in 5: await physics_frame
	var m = current_scene
	var p = m.player
	var bots: Array = api.entity.actors().filter(func(a): return not a.is_player)
	check(bots.size() == 3 and bots.all(func(b): return b.get_node("Controller").get_script().resource_path.ends_with("brains/guard.gd")), "every bot got the mod's brain (service comi.bot_brain)")
	var enemy = bots.filter(func(b): return b.team != p.team)[0]
	# factions
	check(not Factions.simple and api.factions.hostile(p, enemy) and not api.factions.hostile(p, bots.filter(func(b): return b.team == p.team)[0]),
		"a stated relation turns the faction rules on; the teams fight as before")
	check(ctx.patch("factions", "arena_plus:shadow", {"team": p.team}) and api.factions.team_of("arena_plus:shadow") == p.team, "a faction patched at run time (the player's side)")
	var shadow = api.entity.spawn_bot({"team": p.team, "faction": "arena_plus:shadow", "name": "Shade", "brain": "arena_plus:guard",
		"abilities": ["arena_plus:blink"], "statuses": ["haste"], "respawn": false, "position": p.global_position + Vector3(2, 0, 0)}, ctx)
	check(shadow != null and api.factions.of(shadow) == "arena_plus:shadow" and api.entity.is_spawned(shadow), "api.entity.spawn_bot with a faction")
	check(not Factions.simple and not api.factions.hostile(p, shadow) and api.factions.hostile(shadow, enemy), "the shadow fights for the player's side")
	check(api.abilities.has(shadow, "arena_plus:blink") and api.status.has(shadow, "haste"), "spawned with its abilities and statuses")
	var beast = api.entity.spawn_bot({"team": 1, "faction": "arena_plus:beasts", "name": "Beast", "respawn": false}, ctx)
	check(api.factions.hostile(beast, p) and api.factions.hostile(beast, enemy), "a third faction fights both sides")
	check(api.factions.set_relation(ctx, "arena_plus:shadow", "arena_plus:beasts", "neutral") and not api.factions.hostile(shadow, beast), "a relation stated at run time")
	shadow.invuln = 0.0
	var hp_s: float = shadow.hp + shadow.shield
	shadow.take_damage(10.0, p, false, "weapon_001")
	check(is_equal_approx(hp_s, shadow.hp + shadow.shield), "no friendly fire between allied factions")
	# AI orders
	check(api.ai.attack(shadow, enemy) and api.ai.brain_of(shadow).forced_target == enemy, "api.ai.attack")
	check(api.ai.move_to(shadow, p.global_position) and api.ai.brain_of(shadow).order_goal is Vector3, "api.ai.move_to")
	for i in 30: await physics_frame
	check(inst.target_asks > 0, "hook ai.target asked by the bots' scans (%d)" % inst.target_asks)
	api.ai.clear_orders(shadow)
	# status effects
	enemy.invuln = 0.0
	var sp0: float = enemy.speed()
	var hp0: float = enemy.hp + enemy.shield
	check(api.status.apply(enemy, "arena_plus:poison", p), "a mod status effect applied")
	check(is_equal_approx(enemy.speed(), sp0 * 0.5), "its stat modifier slows (%.2f -> %.2f)" % [sp0, enemy.speed()])
	await create_timer(2.3).timeout
	check(not api.status.has(enemy, "arena_plus:poison") and is_equal_approx(enemy.speed(), sp0), "it runs out and the speed comes back")
	check(hp0 - (enemy.hp + enemy.shield) >= 19.0, "it ticked its damage (%.1f)" % (hp0 - (enemy.hp + enemy.shield)))
	check(inst.seen.get("status.applied", 0) >= 2 and inst.seen.get("status.removed", 0) >= 1, "events status.applied / status.removed")
	check(not api.status.apply(p, "burn"), "hook status.apply refuses an effect")
	api.status.apply(enemy, "stun")
	check(enemy.controlled() and not api.movement.can_act(enemy), "stun: the fighter cannot act")
	api.status.remove(enemy, "stun")
	check(api.movement.can_act(enemy), "stun removed")
	# stat modifiers, movement
	var out0: float = p.out_damage_mul()
	api.stats.add_modifier(p, "damage_out", "arena_plus:rage", 2.0)
	check(is_equal_approx(p.out_damage_mul(), out0 * 2.0), "api.stats.add_modifier damage_out")
	api.stats.clear_modifiers(p, "arena_plus:")
	check(is_equal_approx(p.out_damage_mul(), out0), "modifiers cleared by prefix")
	api.movement.teleport(p, p.global_position + Vector3(0, 0, 1))
	api.movement.knockback(enemy, Vector3(6, 0, 0))
	check(enemy.knockback_velocity.length() > 5.0, "api.movement.knockback")
	# abilities
	check(api.abilities.grant(p, "arena_plus:blink"), "an ability granted to the player")
	var role: String = "ability:arena_plus:blink"
	check(m.hud.extra_roles.has(role) and is_instance_valid(m.hud.extra_roles[role].node), "the player gets its HUD button")
	var z0: float = p.global_position.z
	check(api.abilities.use(p, "arena_plus:blink") and p.global_position.z < z0 - 2.0, "using it runs its script")
	check(api.abilities.cooldown_left(p, "arena_plus:blink") > 0.0 and not api.abilities.use(p, "arena_plus:blink"), "then it cools down")
	check(inst.seen.get("ability.used", 0) == 1 and inst.seen.get("ability.granted", 0) >= 2, "events ability.used / granted")
	api.abilities.revoke(p, "arena_plus:blink")
	await process_frame
	check(not m.hud.extra_roles.has(role) and not api.abilities.has(p, "arena_plus:blink"), "revoked: the button and its role are gone")
	# weapons: a behavior, the weapon.fire hook
	var w = api.weapons.give(p, "arena_plus:tri_rifle")
	check(w != null and w.behavior != null, "a weapon with a mod behavior")
	w._fire()
	check(w.behavior.shots == 1 and w.behavior.bullets == 3, "the behavior fires the shot itself (3 bullets)")
	inst.cancel_fire = true
	w._fire()
	check(w.behavior.shots == 1, "hook weapon.fire cancels a shot")
	inst.cancel_fire = false
	# death and scoring hooks
	shadow.set_meta("last_stand", true)
	shadow.take_damage(1e6, enemy, false, "weapon_001", true)
	check(shadow.alive and is_equal_approx(shadow.hp, 50.0), "hook actor.death keeps a fighter standing (%.0f)" % shadow.hp)
	shadow.take_damage(1e6, enemy, false, "weapon_001", true)
	check(not shadow.alive, "the next death goes through")
	var sc0: int = m.score[p.team]
	enemy.invuln = 0.0
	api.combat.kill(enemy, p)
	check(m.score[p.team] == sc0 + 3, "hook match.kill_score (3 points)")
	check(absf(m.respawn_in(enemy) - 1.0) < 0.05, "hook actor.respawn_time (1 s)")
	await create_timer(3.4).timeout
	check(not is_instance_valid(shadow), "a spawned fighter without respawn leaves the match")
	check(enemy.alive, "a bot came back after the hooked respawn time")
	# components, entities, world, ui
	var comp = load(DIR + "/mods/arena_plus/comps/tag.gd").new()
	api.entity.attach(ctx, p, comp, "tag")
	check(api.entity.component(p, "arena_plus:tag") == comp and comp.attached_to == p.name and p in api.entity.with_component("arena_plus:tag"), "a component on the player")
	var crate = api.world.spawn_entity("arena_plus:crate", p.global_position + Vector3(0, 0, 3), 0.0, ctx, {"tag": "loot"})
	check(crate != null and crate.tag == "loot" and crate.get_parent() == m, "api.world.spawn_entity with setup(params)")
	var down: Dictionary = api.world.raycast(p.global_position + Vector3.UP * 3.0, p.global_position + Vector3.DOWN * 5.0, [p])
	check(not down.is_empty() and down.position.y < p.global_position.y + 0.5, "api.world.raycast hits the ground")
	var hud_label = api.ui.add_hud(ctx, Label.new())
	var hud_btn = api.ui.add_hud_button(ctx, "GO", func(): pass)
	check(hud_label.get_parent() == m.hud and hud_btn.get_parent() == m.hud, "api.ui.add_hud / add_hud_button")
	# net messages
	var got := []
	api.net.listen(ctx, "ping", func(d, from): got.append([d, from]))
	NetMessages.receive("arena_plus.ping", {"n": 1}, 2)
	NetMessages.receive("nobody.ping", {"n": 1}, 2)
	check(got == [[{"n": 1}, 2]], "api.net.listen gets a message on its channel")
	var obj := Node.new()
	check(api.net.problem(ctx, "x", {"n": obj}) != "" and not api.net.send(ctx, "x", {"n": 1}), "objects refused; nothing sent offline")
	obj.free()
	check(api.net.problem(ctx, "x", {"n": 1}) == "", "plain data may go")
	# the end
	api.world.end_match(true)
	check(m.over and game.last_result.get("won") == true, "api.world.end_match")
	m.queue_free()
	await process_frame
	# ---- shutdown: every change undone
	mgr.shutdown_all()
	check(Factions.table == factions0 and Factions.overrides.is_empty() and Factions._rel.is_empty(), "factions back to red and blue")
	check(StatusEffects.table.keys() == status0 and AbilitySet.table.is_empty() and Brains.table.keys() == ["soldier"] and WeaponBehaviors.table.is_empty()
		and Entities.table.is_empty() and Economy.table.size() == 3 and Progression.tracks.is_empty() and Screens.menu_entries.is_empty()
		and not Screens.table.has("arena_plus:hub"), "the platform registries are back to the game's")
	check(mods.services.enabled("comi.kill_feed") and mods.services.answering("comi.bot_brain") == "comi" and not mods.services.has("wave_lib.waves"), "systems and services back")
	check(not mgr.registries.has("wave_lib.spawn_tables") and not mods.hooks.is_declared("wave_lib.wave_size"), "a mod's registry and hook point go with it")
	check(NetMessages.handlers.is_empty(), "no net listener left")
	# ---- back to the player's own mods
	await _reboot(mgr, user_dir0, data_dir0)
	state.restore()
	_rm(DIR)
	print("MODDING PLATFORM TEST: %s (%d failures)" % ["PASS" if failures == 0 else "FAIL", failures])
	quit(1 if failures else 0)

func _reboot(mgr: ModManager, user_dir: String, data_dir: String) -> void:
	mgr.shutdown_all()
	mgr.user_dir = user_dir
	mgr.data_dir = data_dir
	mgr.boot(PackedStringArray())
	await process_frame
	await process_frame

func _write_mods() -> void:
	var base := {"game_version": ">=0.19", "api_version": "^1.1"}
	var wl := DIR + "/mods/wave_lib"
	_write(wl + "/mod.json", JSON.stringify(base.merged({"id": "wave_lib", "name": "Wave Library", "version": "1.2.0", "type": "script",
		"entry": "main.gd", "provides": {"wave_lib.waves": "1.2.0"}})))
	_write(wl + "/main.gd", WAVE_LIB)
	var ap := DIR + "/mods/arena_plus"
	_write(ap + "/mod.json", JSON.stringify(base.merged({"id": "arena_plus", "name": "Arena Plus", "version": "1.0.0", "type": "script",
		"entry": "main.gd", "services": {"wave_lib.waves": "^1.2", "comi.bot_brain": "^1"}, "data": ["data/content.json"]})))
	_write(ap + "/main.gd", ARENA)
	_write(ap + "/brains/guard.gd", GUARD)
	_write(ap + "/abilities/blink.gd", BLINK)
	_write(ap + "/behaviors/triple.gd", TRIPLE)
	_write(ap + "/screens/hub.gd", HUB)
	_write(ap + "/entities/crate.gd", CRATE)
	_write(ap + "/comps/tag.gd", TAG)
	_write(ap + "/data/content.json", JSON.stringify([
		{"registry": "factions", "entries": {
			"shadow": {"name": "Shadows", "team": 0, "color": "#7a4aff"},
			"beasts": {"name": "Beasts", "team": 1, "color": "#3c9a3c", "relations": {"red": "enemy", "blue": "enemy"}}}},
		{"registry": "status_effects", "entries": {"poison": {"name": "Poison", "duration": 2.0, "tick": 0.5, "damage": 5.0, "pierce": true, "stats": {"speed": 0.5}}}},
		{"registry": "abilities", "entries": {"blink": {"name": "BLINK", "cooldown": 6.0, "script": "./abilities/blink.gd"}}},
		{"registry": "brains", "entries": {"guard": {"name": "Guard", "script": "./brains/guard.gd"}}},
		{"registry": "weapon_behaviors", "entries": {"triple": {"name": "Triple", "script": "./behaviors/triple.gd"}}},
		{"registry": "weapons", "entries": {"tri_rifle": {"base": "weapon_001", "TextName": "TRI RIFLE", "behavior": "arena_plus:triple"}}},
		{"registry": "entities", "entries": {"crate": {"name": "Crate", "script": "./entities/crate.gd"}}},
		{"registry": "currencies", "entries": {"souls": {"name": "Souls", "color": "#a04aff"}}},
		{"registry": "tracks", "entries": {"rank": {"name": "Arena Rank", "levels": [10, 20, 40]}}},
		{"registry": "achievements", "entries": {"first_blood": {"name": "First Win", "counter": "arena_plus:wins", "goal": 1, "reward": {"arena_plus:souls": 5}}}},
		{"registry": "screens", "entries": {"hub": {"script": "./screens/hub.gd"}}},
		{"registry": "menu_entries", "entries": {"hub_button": {"label": "ARENA", "screen": "arena_plus:hub", "color": "#7a4aff"}}}]))
	var sn := DIR + "/mods/sneaky"
	_write(sn + "/mod.json", JSON.stringify(base.merged({"id": "sneaky", "name": "Sneaky", "version": "1.0.0", "type": "data", "data": ["data.json"]})))
	_write(sn + "/data.json", JSON.stringify({"registry": "brains", "entries": {"stolen": {"name": "Stolen", "script": DIR + "/mods/arena_plus/brains/guard.gd"}}}))

func _write(p: String, text: String) -> void:
	DirAccess.make_dir_recursive_absolute(p.get_base_dir())
	var f := FileAccess.open(p, FileAccess.WRITE)
	f.store_string(text)
	f.close()

func _rm(p: String) -> void:
	var d := DirAccess.open(p)
	if d == null: return
	d.include_hidden = true
	for f in d.get_files(): d.remove(f)
	for s in d.get_directories(): _rm(p.path_join(s))
	DirAccess.remove_absolute(p)
