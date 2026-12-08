extends SceneTree
## G25 Zombies Z7: the weapon bench. Every weapon a run can hold (the start kit, the wall guns, the
## Mystery Box) fires for SECONDS at a zombie standing still in the pool hall (7 m for guns, 4.5 m
## for shotguns, arm's length for blades), body shots, reloading and recharging as in a run (the
## reserve kept full). It prints the damage a second the zombie takes, raw (the weapon's own
## numbers) and in Zombies (ZombieArsenal.zombie_mul), against the table's target (ZDPS). Used to
## build the table (README_AR Z7); zombies_z7_test runs a few of them.
##   godot --headless --path . --fixed-fps 60 --script tools/zombies_weapon_bench.gd -- [ids=weapon_001,weapon_005] [seconds=12]
var m
var zm
var p
var ARS

func put_dummy(at: Vector3, face: Vector3):
	var zo = zm._pool.pop_back()
	zo.apply_kind("walker", 1, 1e9, 0.0, 0.0)
	var to: Vector3 = face - at
	zo.spawn_at(Transform3D(Basis(Vector3.UP, atan2(-to.x, -to.z)), at))
	zo.rising = 0.0
	zo.trigger = false
	zo.max_hp = 1e9; zo.hp = 1e9
	return zo

## Damage a second `id` deals to a zombie in a run (with the Zombies table), over `secs`.
func bench(id: String, secs: float) -> float:
	var w = ARS.give(p, id)
	if w == null: return -1.0
	p._select(p.weapons.find(w)); p._switch_t = 0.0
	w.visible = true
	ARS.refill(w)
	var knife: bool = w.type == w.KNIFE
	var shotgun: bool = w.type == w.SHOTGUN and not w.energy and not w.protoss and id not in w.SINGLE_SHOT and id != "weapon_017"
	var dist := 1.5 if knife else (4.5 if shotgun else 7.0)
	var fwd := Vector3(0, 0, -1)
	var at: Vector3 = p.global_position + fwd * dist
	var dz = put_dummy(at, p.global_position)
	p.aim_yaw = 0.0
	var t := 0.0
	var start_hp: float = dz.hp
	var dt := 1.0 / 60.0
	while t < secs:
		await physics_frame
		t += dt
		if w.reserve_max > 0: w.reserve = w.reserve_max
		dz.global_position = at; dz.velocity = Vector3.ZERO
		dz.hp = maxf(dz.hp, 1e6)
		p.aim_from = p.eye()
		p.aim_to = dz.global_position + Vector3.UP * 1.0
		var trig := true
		if not w.is_auto() or w.gather_time > 0.0:   # tapped (a charged shot is a choice, not the rate)
			trig = int(t / dt) % 2 == 0
		p.trigger = trig
	p.trigger = false
	var dealt: float = start_hp - dz.hp
	for i in 30: await physics_frame   # bolts in the air land
	dealt = start_hp - dz.hp
	dz.blown = true
	dz.take_damage(dz.hp + 1.0, null, false, "test")
	await create_timer(0.1).timeout
	zm.recycle(dz)
	return dealt / secs

func _init() -> void:
	await process_frame
	var secs := 12.0
	var ids: Array = []
	for a in OS.get_cmdline_user_args():
		if a.begins_with("seconds="): secs = float(a.get_slice("=", 1))
		elif a.begins_with("ids="): ids = Array(a.get_slice("=", 1).split(","))
	var user_state = load("res://tools/test_state.gd").new(self)
	user_state.reset_fixture()
	var game = root.get_node("Game")
	var prof = root.get_node("Profile")
	ARS = load("res://mods/comi_zombies/zombie_arsenal.gd")
	load("res://game/core/edition.gd").force(1)
	game.settings.zombie_squad = 1
	game.settings.map = "Map011_Net"; game.settings.mode = "Zombies"
	game.settings.loadout = prof.battle_loadout(); game.settings.weapon = prof.battle_loadout()[0]; game.settings.secondary = ""
	game.settings.avatar = prof.battle_avatar()
	change_scene_to_file("res://game/match.tscn")
	await scene_changed
	for i in 20: await physics_frame
	m = current_scene
	zm = m.zombies
	p = m.player
	p.invuln = 1e9
	p.get_node("Controller").process_mode = Node.PROCESS_MODE_DISABLED
	zm.state = zm.BREAK; zm.state_t = 1e9
	if ids.is_empty(): ids = ARS.ZDPS.keys()
	print("%-11s %-20s %8s %8s %8s %6s" % ["id", "weapon", "raw/s", "zombie/s", "target", "x"])
	for id in ids:
		var dps: float = await bench(id, secs)
		var mul: float = ARS.zombie_mul(id)
		print("%-11s %-20s %8.0f %8.0f %8.0f %6.2f" % [id, ARS.name_of(id).left(20), dps / mul, dps, float(ARS.ZDPS.get(id, 0.0)), mul])
	load("res://game/core/edition.gd").force(-1)
	user_state.restore()
	quit(0)
