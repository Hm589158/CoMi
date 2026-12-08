extends Node
## G25 Zombies Survival (Extended edition only), inspired by Black Ops Zombies and built on CoMI's
## own fighters, weapons, maps and HUD. Endless rounds of zombies that grow in number, health and
## speed; points for every hit and kill, spent on opening the map (force-field barriers), wall
## weapons and ammo, the Mystery Box, perks and the Power Forge (weapon upgrade); kills may drop
## power-ups. The run ends when the player goes down (unless Second Wind gets him back up).
## Z4: or with a squad of bots (ZombieSquad, ZombieBot): everyone has his own points, a fighter
## who goes down can be revived, and the run ends when nobody is left standing; the rounds grow
## with the squad.
## Z3: sprinters, exploders and brutes join the walkers as the rounds go on, and every fifth round
## a boss (ZombieKinds).
##
## The match scene (match.gd) loads this script only in the Extended edition (Edition.extended()),
## so the Classic build never references anything under res://mods/comi_zombies/.
## N2 LAN co-op: the host runs all of it (the squad is the room's players, plus bots); it sends the
## round, the points, the squad and every zombie on the snapshots (net_snapshot) and what happens as
## events (a zombie rising, a door, a purchase, the box, a power-up...). A player's machine mirrors
## it (net_view): its zombies only show what the host says, its buys are requests (net_request).

signal points_changed(total: int, delta: int)
signal round_started(r: int)
signal round_ended(r: int)
signal perks_changed(perks: Array)
signal powerup_taken(kind: String, title: String)
signal weapon_bought(id: String, upgraded: bool)
signal announce(title: String, sub: String)

const ZOMBIE := preload("res://mods/comi_zombies/zombie.gd")
const HUD := preload("res://mods/comi_zombies/zombie_hud.gd")
const BARRIER_SHADER := preload("res://mods/comi_zombies/barrier.gdshader")
const ARS := preload("res://mods/comi_zombies/zombie_arsenal.gd")
const STATIONS := preload("res://mods/comi_zombies/zombie_stations.gd")
const BOX := preload("res://mods/comi_zombies/mystery_box.gd")
const POWERUPS := preload("res://mods/comi_zombies/zombie_powerups.gd")
const HOLE := preload("res://mods/comi_zombies/spawn_hole.gd")
const KINDS := preload("res://mods/comi_zombies/zombie_kinds.gd")
const SQUAD := preload("res://mods/comi_zombies/zombie_squad.gd")
const OVERLORD := preload("res://mods/comi_zombies/overlord.gd")
const LAYOUT := "res://mods/comi_zombies/maps/%s.json"
const MODELS := ["Role02", "Role04", "Role07", "Role18"]

# ---------------------------------------------------------------- tuning (README_AR G25: assumptions)
const START_POINTS := 500
const HIT_POINTS := 10
const KILL_POINTS := 60
const HEAD_POINTS := 100
const KNIFE_POINTS := 130
const MAX_ALIVE := 20          # zombies on the map at once (Android budget)
const MAX_ALIVE_LOW := 14      # on the Low graphics setting (weak phones)
const INTRO_TIME := 3.0        # before round 1
const BREAK_TIME := 9.0        # between rounds
const SPAWN_MIN := 10.0        # spawn distance from the player (the walk there)
const SPAWN_MAX := 45.0
const SPAWN_BEST := 22.0
const SEPARATION := 0.9        # zombies push apart inside this distance
const LAST_FEW := 3            # Z3e: the last zombies of a round (none left to rise)...
const LAST_HURRY := 2          # ...this many or fewer: the walkers among them run (Black Ops)
const LAST_MARK := 10.0        # ...after this long the HUD marks where they are
const MAX_CLAW := 95.0         # Z6: a claw's damage stops growing here (round 8)
const BUY_RANGE := 3.2
const REGEN_DELAY := 4.0       # health comes back after this long without a hit
const REGEN_RATE := 0.25       # of max health a second
const COUNT_PER_MATE := 0.6    # Z4: per teammate, the zombies of a round x(1 + this)...
const HP_PER_MATE := 0.12      # ...their health x(1 + this)
const PACE_PER_MATE := 0.3     # ...they rise this much faster
const ALIVE_PER_MATE := 4      # ...and this many more on the map at once (half on Low)
const BOSS_SOLO := 0.6         # Z3c: the BEHEMOTH's health x this alone (the playtest: one player
const BOSS_PER_MATE := 0.25    # ...went down to it at round 5; four shrugged it off), + this a mate
const OVERLORD_DELAY := 6.0    # Z9: into round 20, THE OVERLORD rises
const OVERLORD_HORDE := 0.5    # ...its round brings this share of the dead with it
const OVERLORD_BONUS := 2500   # ...and its fall pays everyone this (its slayer also its kill bonus)
const CHAMP_POINTS := 30000    # Z9: an OVERLORD slayer starts every run with this and every perk

enum {INTRO, ACTIVE, BREAK, OVER}

var m                          # the match (match.gd)
var player                     # Actor
var hud_node                   # ZombieHUD
var layout := {}
var state := INTRO
var state_t := INTRO_TIME
var round_no := 0
var points := START_POINTS
var earned := 0
var kills := 0
var headshots := 0
var knife_kills := 0
var to_spawn := 0
var zombies: Array = []        # every zombie node (active and pooled)
var _pool: Array = []          # dead, parked and ready to rise again
var _spawn_t := 0.0
var _cands := {}               # zone id -> [Vector3] floor points zombies may rise from
var _open_zones := {}          # zone id -> true
var _doors: Array = []         # {id, name, cost, open, barriers: [{body, a, b, pa, pb, pos, width, floor}]}
var _hops := {}                # "from>to" -> barrier dict (first passage), cleared when a door opens
var prompt := {}               # what the player can buy here: {text, cost, ok, buy: Callable}
var _voices := 0.0             # groan budget (sounds per second)
var _sep_i := 0
var _holes: Array = []         # SpawnHole nodes (pooled)
var max_alive := MAX_ALIVE    # MAX_ALIVE, or MAX_ALIVE_LOW on the Low graphics setting
var _warm_held: Array = []     # Z3c: the run's weapon scenes, held so they stay loaded (ZombieArsenal.warm)
var warm_ms := 0.0             # ...and how long loading them took (tests)
var relocations := 0           # zombies moved because they were stuck or left behind (QA counter)
var blasts := 0                # exploders gone off (QA counter)
var boss_kills := 0
var _bosses_left := 0          # bosses still to rise this round
var _boss_at := 0              # they rise once to_spawn is down to this
var overlord                   # Z9: THE OVERLORD (parked until round 20)
var overlord_slain := false
var _overlord_t := -1.0        # seconds until it rises (< 0: not this round)
var _spawn_fail := 0
var _last_t := 0.0             # how long the round's last few have been on the map
var stations                   # ZombieStations: wall buys, perks, Power Forge
var box                        # MysteryBox
var powerups                   # ZombiePowerUps
var squad                      # ZombieSquad: the player and his bots (Z4)
var net_host := false          # N2: a LAN match run here, for the others too
var net_view := false          # N2: a LAN match run by the host; this machine shows it
var net_result := {}           # N2 (a player's machine): this player's run, as the host counted it

## How many zombies a squad of `members` keeps on the map at once (the pool).
static func pool_size(members: int, low: bool) -> int:
	var mates_n := maxi(0, members - 1)
	return (MAX_ALIVE_LOW + mates_n * ALIVE_PER_MATE / 2) if low else (MAX_ALIVE + mates_n * ALIVE_PER_MATE)

func setup(match_node, map_id: String) -> bool:
	m = match_node
	player = m.player
	var net_on: bool = m.get("net_match") == true and m.net != null
	net_host = net_on and Net.is_host()
	net_view = net_on and Net.is_client()
	var txt := FileAccess.get_file_as_string(LAYOUT % map_id)
	var data = JSON.parse_string(txt) if txt != "" else null
	if not data is Dictionary:
		push_error("Zombies: no layout for " + map_id)
		return false
	layout = data
	_open_zones[String(layout.start)] = true
	for d in layout.doors: _build_door(d)
	if not InputMap.has_action("interact"):
		InputMap.add_action("interact")
		for k in [KEY_C, KEY_ENTER]:
			var ev := InputEventKey.new(); ev.physical_keycode = k
			InputMap.action_add_event("interact", ev)
		var jb := InputEventJoypadButton.new(); jb.button_index = JOY_BUTTON_DPAD_UP
		InputMap.action_add_event("interact", jb)
	squad = SQUAD.new()
	squad.name = "ZombieSquad"
	add_child(squad)
	squad.setup(self)
	if net_on:   # N2: the room's roster, in the same order on every machine (Z9: "z_champ" from it)
		for a in m.net.actors: squad.add(a, CHAMP_POINTS if champion(a) else START_POINTS)
		max_alive = int(Net.start_data.get("zmax", pool_size(squad.size(), false)))
	else:
		player.set_meta("z_champ", Profile.zombie_overlord)
		squad.add(player, CHAMP_POINTS if champion(player) else START_POINTS)
		var n := clampi(int(Game.settings.get("zombie_squad", 1)), 1, 4)
		for i in n - 1:
			var b = m.make_zombie_bot(SQUAD.bot_name(i))
			if b: squad.add(b, START_POINTS)
		max_alive = pool_size(squad.size(), Perf.mode == "low")
	if champion(player): points = CHAMP_POINTS
	for i in max_alive: _pool.append(_make_zombie(MODELS[i % MODELS.size()]))
	overlord = _make_zombie("Role20", OVERLORD)   # Z9: the last of `zombies`, never in the pool
	if net_on: m.net.add_zombies(zombies, self)
	for a in squad.members:
		ARS.start_kit(a)
		a.died.connect(_on_member_died)
	stations = STATIONS.new()
	stations.name = "ZombieStations"
	m.add_child(stations)
	# Z3c: every gun the run can give, loaded now under the loading screen (not on the first take)
	var walls := []
	for wb in layout.get("wall_buys", []): walls.append(str(wb.get("weapon", "")))
	var t0 := Time.get_ticks_usec()
	_warm_held = ARS.warm(ARS.run_ids(walls))
	UnityFX.warm("propseffect/Prop_Frankenstein_Head_BOOM")   # the exploder's blast (a 216 ms first-blast hitch)
	warm_ms = (Time.get_ticks_usec() - t0) / 1000.0
	powerups = POWERUPS.new()
	powerups.name = "ZombiePowerUps"
	m.add_child(powerups)
	powerups.setup(self)
	hud_node = HUD.new()
	hud_node.name = "ZombieHUD"
	hud_node.zm = self
	_live = _go_live()
	var st: Array = layout.get("player_start", [])
	if not _live and st.size() >= 3:   # roughly there for the loading screen's warm-up view
		player.global_transform = Transform3D(Basis(Vector3.UP, deg_to_rad(float(st[2]))),
			Vector3(float(st[0]), float(layout.get("base_y", 0.0)), float(st[1])))
	return true

## The player to the starting zone, the stations and the box onto the floor: all of it needs the
## map's collision. The loading screen (loading.gd) builds the match disabled under its art, and a
## disabled CollisionObject3D is out of the physics space, so every ray missed: the player stayed
## at the deathmatch spawn in a closed corridor, where no zombie could rise or reach him, and the
## stations floated at base height. Then it waits for the match to run (the first frame).
var _live := false
func _go_live() -> bool:
	if not _start_player(): return false
	if not net_view:
		for b in squad.members:
			if b != player: place_near(b, player.global_position)
		for a in squad.members: net_spawned(a)
	stations.setup(self, layout)
	for a in squad.members:   # Z9: an OVERLORD slayer starts with every perk (every machine does it)
		if champion(a): stations.grant_all(a)
	if not layout.get("box", []).is_empty():
		box = BOX.new()
		box.name = "MysteryBox"
		m.add_child(box)
		box.setup(self, layout, stations)
	return true

## The run starts in the starting zone (layout player_start [x, z, yaw]), not at a team base.
## False: no floor there yet (the map's collision is not in the physics space).
func _start_player() -> bool:
	var st: Array = layout.get("player_start", [])
	if st.size() < 3: return true
	var base: float = layout.get("base_y", 0.0)
	var from := Vector3(float(st[0]), base + 6.0, float(st[1]))
	var hit: Dictionary = m.get_world_3d().direct_space_state.intersect_ray(PhysicsRayQueryParameters3D.create(from, from + Vector3.DOWN * 14.0, 1))
	if hit.is_empty(): return false
	if net_view: return true   # N2: the host places everyone (NetSync spawn)
	var yaw := deg_to_rad(float(st[2]))
	player.spawn_at(Transform3D(Basis(Vector3.UP, yaw), hit.position))
	var pc = player.get_node_or_null("Controller")
	if pc: pc.on_respawn()
	return true

## `a` on the floor next to `at` (a free spot around it, else right there), facing the same way as
## the player.
func place_near(a, at: Vector3) -> void:
	var pos := at
	var k: int = squad.members.find(a) if squad else 0
	for i in 8:
		var ang := TAU * float(i + k * 3) / 8.0
		var c := at + Vector3(sin(ang), 0.0, cos(ang)) * 1.7
		var hit := _floor_hit(c + Vector3.UP * 0.5)
		if hit.is_empty() or hit.normal.y < 0.85: continue
		if not m.spawn_ok(hit.position): continue
		var q := PhysicsRayQueryParameters3D.create(at + Vector3.UP * 1.0, hit.position + Vector3.UP * 1.0, 1 | 4)
		if not m.get_world_3d().direct_space_state.intersect_ray(q).is_empty(): continue
		pos = hit.position
		break
	a.spawn_at(Transform3D(Basis(Vector3.UP, player.aim_yaw), pos))

# ---------------------------------------------------------------- squad (Z4)
## Bled out, the player watches a teammate who is still up until the next round brings him back.
func _update_watch() -> void:
	var pc = player.get_node_or_null("Controller")
	if pc == null: return
	if not squad.is_out(player):
		pc.watch = null
		return
	if pc.watch != null and is_instance_valid(pc.watch) and pc.watch.alive: return
	var up: Array = squad.up()
	pc.watch = up[0] if not up.is_empty() else null

func mates() -> int:
	return squad.size() - 1 if squad else 0

## Z9: `a` has slain THE OVERLORD (in an earlier run: Profile.zombie_overlord, carried over LAN in
## the roster): he starts with CHAMP_POINTS and every perk, and keeps his perks when he goes down
## or Second Wind gets him up (all but Second Wind).
func champion(a) -> bool:
	return a != null and bool(a.get_meta("z_champ", false))

## Zombies of round r with this squad.
func crew_count(r: int) -> int:
	return int(round(round_count(r) * (1.0 + COUNT_PER_MATE * mates())))

func crew_hp(r: int) -> float:
	return round_hp(r) * (1.0 + HP_PER_MATE * mates())

## Z3c: the boss's health share for this squad: 0.6 alone, 0.85 / 1.1 / 1.35 with 1-3 mates.
func boss_scale() -> float:
	return BOSS_SOLO + BOSS_PER_MATE * mates()

func is_member(a) -> bool:
	return squad != null and squad.is_member(a)

## Who the zombies hunt: the members standing.
func targets() -> Array:
	return squad.up() if squad else [player]

## Points of `a` (the player's are `points`, the HUD's number).
func purse(a) -> int:
	if a == player or squad == null or not squad.info.has(a): return points
	return int(squad.info[a].points)

# ---------------------------------------------------------------- round curve
## Zombies in round r: 6 at round 1, 17 at 5, 36 at 10, 88 at 20.
static func round_count(r: int) -> int:
	return int(4.0 + 2.2 * r + 0.1 * r * r)

## Health: +100 a round up to round 9 (150 -> 950), then x1.1 a round, like Black Ops.
static func round_hp(r: int) -> float:
	return KINDS.walker_hp(r)

## Share of runners: none in the first two rounds, most from round 9.
static func runner_share(r: int) -> float:
	if r < 3: return 0.0
	if r < 4: return 0.25
	if r < 6: return 0.45
	if r < 9: return 0.7
	return 0.9

## A claw: +5 a round up to 95 at round 8, then flat: four hits down a fighter (200 health) in the
## first rounds, three from round 4 on, five with Titan Brew; the later rounds get harder by numbers, health and pace, as in
## Black Ops (Z6: it climbed to 150, and at 100 from round 9 two hits went down).
static func round_damage(r: int) -> float:
	return minf(60.0 + 5.0 * (r - 1), MAX_CLAW)

static func spawn_interval(r: int) -> float:
	return maxf(0.5, 2.0 * pow(0.95, r - 1))

# ---------------------------------------------------------------- loop
func _process(delta: float) -> void:
	if state == OVER or m.over: return
	if not _live:
		_live = _go_live()
		if not _live: return
	_voices = maxf(0.0, _voices - delta * 1.5)
	if net_view:   # N2: the host runs the round; this machine shows it and asks to buy
		_update_watch()
		_update_prompt()
		if Input.is_action_just_pressed("interact"): try_buy()
		return
	if _cands.is_empty(): _sample_spawns()
	if state != INTRO: squad.tick(delta)
	_update_watch()
	match state:
		INTRO, BREAK:
			state_t -= delta
			if state_t <= 0.0: _next_round()
		ACTIVE:
			if to_spawn > 0 and alive_count() < max_alive and not _cands.is_empty():
				_spawn_t -= delta
				if _spawn_t <= 0.0 and _spawn_one():
					_spawn_t = spawn_interval(round_no) / (1.0 + PACE_PER_MATE * mates()) * randf_range(0.7, 1.3)
			if _overlord_t >= 0.0:
				_overlord_t -= delta
				if _overlord_t < 0.0 and not rise_overlord(): _overlord_t = 0.5   # (no spot yet: again soon)
			_last_few(delta)
			if to_spawn == 0 and alive_count() == 0 and _overlord_t < 0.0:
				state = BREAK; state_t = BREAK_TIME
				round_ended.emit(round_no)
				Sfx.play2d(self, "UI_bonus_get", -2.0)
	_regen(delta)
	_update_prompt()
	if Input.is_action_just_pressed("interact"): try_buy()

## Health comes back on its own after a few seconds out of harm's way (the shield as in every mode).
func _regen(delta: float) -> void:
	for a in targets():
		if a._since_hit > REGEN_DELAY and a.hp < a.max_hp:
			a.hp = minf(a.max_hp, a.hp + a.max_hp * REGEN_RATE * delta)

func _physics_process(_delta: float) -> void:
	if state == OVER or not _live or net_view: return
	_separate()

func _next_round() -> void:
	round_no += 1
	to_spawn = crew_count(round_no)
	squad.return_out()
	_bosses_left = KINDS.boss_count(round_no)
	_overlord_t = -1.0
	if round_no == KINDS.OVERLORD_ROUND and not overlord_slain and overlord:   # Z9: its round
		_bosses_left = 0
		_overlord_t = OVERLORD_DELAY
		to_spawn = int(to_spawn * OVERLORD_HORDE)
	_boss_at = int(to_spawn * (1.0 - KINDS.BOSS_AFTER))
	_spawn_t = 1.0
	state = ACTIVE
	if powerups: powerups.new_round()
	round_started.emit(round_no)
	Sfx.play2d(self, "UI_unlock", -2.0)

## The round's last few (nothing left to rise): the walkers among the last two run, and after
## LAST_MARK seconds the HUD shows where they are, so the end of a round is not a hunt.
func _last_few(delta: float) -> void:
	var n := alive_count()
	if to_spawn > 0 or n == 0 or n > LAST_FEW:
		_last_t = 0.0
		return
	_last_t += delta
	if n <= LAST_HURRY and round_no >= 2:
		for z in zombies:
			if z.alive: z.hurry(round_no)

## The zombies the HUD marks (the last few, once they have been around for LAST_MARK seconds).
func marked() -> Array:
	if _last_t < LAST_MARK or state != ACTIVE: return []
	return zombies.filter(func(z): return z.alive and z.rising <= 0.0)

func boss_round() -> bool:
	return KINDS.is_boss_round(round_no)

## The boss on the map (alive, risen or rising), or null: the HUD shows its health (Z9: THE
## OVERLORD before a BEHEMOTH).
func boss():
	if overlord and overlord.alive: return overlord
	for z in zombies:
		if z.alive and z.kind == "boss": return z
	return null

## Zombies on the map by kind.
func kind_counts() -> Dictionary:
	var out := {}
	for z in zombies:
		if z.alive: out[z.kind] = int(out.get(z.kind, 0)) + 1
	return out

func active() -> bool:
	return state == ACTIVE

func alive_count() -> int:
	var n := 0
	for z in zombies:
		if z.alive: n += 1
	return n

## Zombies still to come this round, risen or not.
func remaining() -> int:
	return to_spawn + alive_count()

# ---------------------------------------------------------------- zombies
func _make_zombie(model: String, script = ZOMBIE):
	var z = script.new()
	z.model = model
	z.mode = self
	z.name = "Zombie%d" % zombies.size()
	m.add_child(z)
	z.setup(0, "Zombie", "", "", m)
	z.alive = false
	z.set_hitboxes(false)
	_park(z)
	z.damaged.connect(_on_zombie_damaged.bind(z))
	z.died.connect(_on_zombie_died)
	m.hud.watch(z)
	zombies.append(z)
	return z

func _park(z) -> void:
	z.visible = false
	z.process_mode = Node.PROCESS_MODE_DISABLED
	z.global_position = Vector3(0, layout.get("base_y", 0.0) - 5000.0, 0)

## A corpse has lain long enough: back to the pool.
func recycle(z) -> void:
	if z == overlord:
		park_overlord(z)
		return
	if z.alive or z in _pool: return
	_park(z)
	_pool.append(z)

func _spawn_one(force_kind := "", counted := true, anchor = null) -> bool:
	if _pool.is_empty(): return false
	var r := round_no
	var kind := force_kind
	if kind == "":
		kind = "boss" if _bosses_left > 0 and to_spawn <= _boss_at + _bosses_left - 1 else KINDS.pick(r, kind_counts())
	var size: float = KINDS.KINDS[kind].size
	# the big ones need a wider spot; after a few misses any clear spot does
	var pos = _pick_spawn(size if _spawn_fail < 6 else 1.0, anchor if anchor != null else _spawn_anchor())
	if pos == null:
		_spawn_fail += 1
		return false
	_spawn_fail = 0
	pos = _on_floor(pos)
	var z = _pool.pop_back()
	z.apply_kind(kind, r, crew_hp(r), round_damage(r), runner_share(r))
	var to: Vector3 = player.global_position - pos
	z.spawn_at(Transform3D(Basis(Vector3.UP, atan2(-to.x, -to.z)), pos))
	send("zs", [z.net_index, kind, z.max_hp, z.hp, pos, z.aim_yaw, 0])
	open_hole(pos, size)
	if counted: to_spawn = maxi(0, to_spawn - 1)
	if kind == "boss":
		_bosses_left = maxi(0, _bosses_left - 1)
		announce.emit(KINDS.BOSS_NAME, "HAS RISEN")
		roar(z)
	return true

# ---------------------------------------------------------------- Z9 THE OVERLORD
## It rises out of a pit near a member standing (the host). False: no spot for it yet.
func rise_overlord() -> bool:
	if overlord == null or overlord.alive: return true
	var pos = _pick_spawn(1.6, _spawn_anchor())
	if pos == null: pos = _pick_spawn(1.0, player)
	if pos == null: return false
	pos = _on_floor(pos)
	var r := round_no
	overlord.process_mode = Node.PROCESS_MODE_INHERIT
	overlord.apply_kind("overlord", r, crew_hp(r), round_damage(r), 0.0)
	var to: Vector3 = player.global_position - pos
	overlord.spawn_at(Transform3D(Basis(Vector3.UP, atan2(-to.x, -to.z)), pos))
	send("zs", [overlord.net_index, "overlord", overlord.max_hp, overlord.hp, pos, overlord.aim_yaw, 0])
	open_hole(pos, 2.4)
	_overlord_risen(overlord)
	return true

func _overlord_risen(z) -> void:
	announce.emit(KINDS.OVERLORD_NAME, "HAS AWAKENED")
	roar(z)
	if z.has_method("rise_fx"): z.rise_fx()   # Z10: its pillar of light, the quake
	if hud_node: hud_node.flash(Color(1.0, 0.15, 0.05), 0.8)

## It fell (both sides): the round goes on to its end and the run on past it. The host pays: a Max
## Ammo where it fell, OVERLORD_BONUS to everyone, and crowns the squad (crown_champions, "ovwin").
func _overlord_died(z, _killer, mul: int) -> void:
	overlord_slain = true
	announce.emit(KINDS.OVERLORD_NAME + " IS SLAIN", "+%d  -  NEXT RUN: %d POINTS AND EVERY PERK" % [OVERLORD_BONUS * mul, CHAMP_POINTS])
	if hud_node: hud_node.flash(Color(1.0, 0.85, 0.5), 1.2)
	if net_view: return
	boss_kills += 1
	if powerups: powerups.spawn("max_ammo", Vector3(z.global_position.x, z._floor_y, z.global_position.z))
	for a in squad.members: add_points(OVERLORD_BONUS, true, a)
	send("ovwin", [])
	crown_champions()

## Everyone in the squad who is a person is THE OVERLORD's slayer from the next run on: this machine
## saves it for its own player (each player's machine does the same on "ovwin").
func crown_champions() -> void:
	overlord_slain = true
	if Profile.zombie_overlord: return
	Profile.zombie_overlord = true
	Profile.save_data()

## Its corpse has lain long enough: out of sight until the run ends (it rises once a run).
func park_overlord(z) -> void:
	if z.alive: return
	z._clear_fx()
	_park(z)

## It calls `n` of the dead (sprinters, a brute in phase 3) out of the floor near its prey; they do
## not count against the round.
func overlord_summon(z, n: int) -> void:
	var at = z.target if z.target != null and is_instance_valid(z.target) else player
	for i in n:
		var k := "brute" if i == 0 and z.phase >= 3 else "sprinter"
		if alive_count() >= max_alive or not _spawn_one(k, false, at): break

## The hole a zombie climbs out of at `pos` (a free pooled one, else the oldest).
func open_hole(pos: Vector3, size := 1.0) -> void:
	send("hole", [pos, size])
	var h = null
	var oldest = null
	for o in _holes:
		if o.free_for_reuse(): h = o; break
		if oldest == null or o.t > oldest.t: oldest = o
	if h == null:
		if _holes.size() < max_alive:
			h = HOLE.new()
			h.name = "SpawnHole%d" % _holes.size()
			m.add_child(h)
			_holes.append(h)
		else:
			h = oldest
	var n := Vector3.UP
	var hit := _floor_hit(pos)
	if not hit.is_empty():
		pos = hit.position
		n = hit.normal
	h.show_at(pos, n, size)

func _floor_hit(pos: Vector3) -> Dictionary:
	return m.get_world_3d().direct_space_state.intersect_ray(
		PhysicsRayQueryParameters3D.create(pos + Vector3.UP * 0.6, pos + Vector3.DOWN * 1.5, 1))

## The floor right under a navmesh point (the navmesh floats ~0.2 m above it: a zombie rising there
## stood over its hole and dropped onto it as it climbed).
func _on_floor(pos: Vector3) -> Vector3:
	var hit := _floor_hit(pos)
	return hit.position if not hit.is_empty() else pos

## A spot 10..45 m from the player, preferably out of his sight, with room for a zombie `size` times
## as big. Like the Black Ops windows (G25 Z3d): only in his zone and the open zones next to it, and
## by the walk there, not the straight line (a spot behind a wall could be 100 m around; the zombie
## took up to a minute to arrive). Falls back to any open zone when those have no spot.
func _pick_spawn(size := 1.0, anchor = null):
	if anchor == null or not is_instance_valid(anchor): anchor = player
	var pp: Vector3 = anchor.global_position
	var pz := zone_at(pp)
	var near := _near_zones(pz)
	var pool: Array = []
	for zid in near:
		pool.append_array(_cands.get(zid, []))
	# a second pass takes a longer walk before a spot anywhere open
	for far in [SPAWN_MAX, SPAWN_MAX * 1.6]:
		if pool.is_empty(): break
		var best = null
		var best_s := -INF
		for i in 16:
			var c: Vector3 = pool[randi() % pool.size()]
			if c.distance_to(pp) < SPAWN_MIN or _crowded(c) or _member_near(c, SPAWN_MIN * 0.7): continue
			var w := walk_len(c, zone_at(c), pp, pz)
			if w < SPAWN_MIN or w > far: continue
			var s := -absf(w - SPAWN_BEST) + randf() * 6.0
			if not in_sight(c): s += 10.0
			if s > best_s and spawn_clear(c, size): best_s = s; best = c
		if best != null: return best
	var open: Array = []
	for zid in _open_zones:
		open.append_array(_cands.get(zid, []))
	if open.is_empty(): return null
	for i in 20:
		var c: Vector3 = open[randi() % open.size()]
		if c.distance_to(pp) >= 8.0 and not _crowded(c) and not _member_near(c, 8.0) and spawn_clear(c, size): return c
	return null

## Whose surroundings the next zombie rises in (Z4): a member standing, the player twice as often.
func _spawn_anchor():
	var pool := targets()
	if pool.is_empty(): return player
	if player in pool: pool.append(player)
	return pool[randi() % pool.size()]

## A member standing within `r` of `c`.
func _member_near(c: Vector3, r: float) -> bool:
	for a in targets():
		if a.global_position.distance_squared_to(c) < r * r: return true
	return false

## The player's zone and the open zones one open door away from it (every open zone when he is
## outside them all).
func _near_zones(pz: String) -> Array:
	if pz == "" or not _open_zones.has(pz): return _open_zones.keys()
	var out := [pz]
	for d in _doors:
		if not d.open: continue
		for b in d.barriers:
			if b.a == pz and not b.b in out: out.append(b.b)
			elif b.b == pz and not b.a in out: out.append(b.a)
	return out

## How far a zombie walks from `from` (in zone `fz`) to `to` (in zone `tz`): the navmesh path, through
## the open passage between the two zones when they differ (the baked navmesh also runs through the
## closed barriers, so a path straight across would be too short). INF: no open passage between them.
func walk_len(from: Vector3, fz: String, to: Vector3, tz: String) -> float:
	if fz == tz or fz == "" or tz == "": return _path_len(from, to)
	var best := INF
	for d in _doors:
		if not d.open: continue
		for b in d.barriers:
			var via_f: Vector3
			var via_t: Vector3
			if b.a == fz and b.b == tz: via_f = b.pa; via_t = b.pb
			elif b.b == fz and b.a == tz: via_f = b.pb; via_t = b.pa
			else: continue
			best = minf(best, _path_len(from, via_f) + via_f.distance_to(via_t) + _path_len(via_t, to))
	return best

func _path_len(a: Vector3, b: Vector3) -> float:
	var path := NavigationServer3D.map_get_path(m.get_world_3d().navigation_map, a, b, true)
	if path.size() < 2: return a.distance_to(b)
	var l := 0.0
	for i in range(1, path.size()): l += path[i].distance_to(path[i - 1])
	return l

## Another zombie is climbing out right there (or standing on the spot).
func _crowded(c: Vector3) -> bool:
	for z in zombies:
		if z.alive and z.global_position.distance_squared_to(c) < 2.25: return true
	return false

## Room for a zombie to rise at `pos` (G25 Z3: they rose inside walls and crates on Map012): level
## floor right under it, a wider capsule than an actor's clear of the world, the invisible walls,
## the barriers and the stations (layers 1, 4 and 8), head room above, not at a closed barrier and
## not on a see-through floor (layout no_rise).
const SPAWN_RADIUS := 0.6
var _caps := {}                # size -> CapsuleShape3D for spawn_clear
func spawn_clear(pos: Vector3, size := 1.0) -> bool:
	var space: PhysicsDirectSpaceState3D = m.get_world_3d().direct_space_state
	var fl: Dictionary = space.intersect_ray(PhysicsRayQueryParameters3D.create(pos + Vector3.UP * 0.5, pos + Vector3.DOWN * 0.6, 1 | 4))
	if fl.is_empty() or fl.normal.y < 0.85: return false
	if space.intersect_ray(PhysicsRayQueryParameters3D.create(pos + Vector3.UP * 0.3, pos + Vector3.UP * 2.4 * size, 1 | 4)).size() > 0:
		return false
	if not _caps.has(size):
		var c := CapsuleShape3D.new(); c.radius = SPAWN_RADIUS * size; c.height = maxf(1.7 * size, c.radius * 2.0)
		_caps[size] = c
	var cap: CapsuleShape3D = _caps[size]
	var sq := PhysicsShapeQueryParameters3D.new()
	sq.shape = cap
	sq.collision_mask = 1 | 4 | 8
	sq.transform = Transform3D(Basis.IDENTITY, pos + Vector3.UP * (cap.height * 0.5 + 0.25))   # clear of ramps and floor lips
	if not space.intersect_shape(sq, 1).is_empty(): return false
	for d in _doors:
		if d.open: continue
		for b in d.barriers:
			if Vector2(pos.x - b.pos.x, pos.z - b.pos.z).length() < b.width * 0.5 + 2.0: return false
	for c in layout.get("no_rise", []):   # see-through floors (Map011's pool glass)
		if Vector2(pos.x - float(c[0]), pos.z - float(c[1])).length() < float(c[2]): return false
	return true

## The player could see a zombie standing at `pos` (nothing solid between his eyes and its chest).
func in_sight(pos: Vector3) -> bool:
	var q := PhysicsRayQueryParameters3D.create(player.eye(), pos + Vector3.UP * 1.2, 1)
	return m.get_world_3d().direct_space_state.intersect_ray(q).is_empty()

## Floor points zombies can rise from, by zone (navmesh, area-weighted; clear of walls).
func _sample_spawns() -> void:
	var map: RID = m.get_world_3d().navigation_map
	if NavigationServer3D.map_get_iteration_id(map) == 0: return
	var anchors := _zone_anchors()
	for i in 900:   # one-off, during the intro
		var p := NavigationServer3D.map_get_random_point(map, 1, true)
		var zid := zone_at(p)
		if zid == "" or not spawn_clear(p) or not _reachable(map, p, anchors.get(zid)): continue
		if not _cands.has(zid): _cands[zid] = []
		_cands[zid].append(p)

## A point in each zone every zombie there must be able to walk to: its barrier waypoints (the
## player's start in the starting zone).
func _zone_anchors() -> Dictionary:
	var out := {}
	for d in _doors:
		for b in d.barriers:
			if not out.has(b.a): out[b.a] = b.pa
			if not out.has(b.b): out[b.b] = b.pb
	var st: Array = layout.get("player_start", [])
	if st.size() >= 2: out[String(layout.start)] = Vector3(float(st[0]), player.global_position.y, float(st[1]))
	return out

## On the walkable network of its zone (not on top of a crate, not on a cut-off ledge).
func _reachable(map: RID, p: Vector3, anchor) -> bool:
	if anchor == null: return true
	var path := NavigationServer3D.map_get_path(map, p, anchor, true)
	if path.size() < 1: return false
	var end := path[path.size() - 1]
	return Vector2(end.x - anchor.x, end.z - anchor.z).length() < 1.5 and absf(end.y - anchor.y) < 1.5

## Stuck or fallen: rise again somewhere else (out of sight), keeping its health.
func relocate(z) -> void:
	var pos = _pick_spawn(z.size, z.target)
	if pos == null: pos = _pick_spawn(1.0, z.target)
	if pos == null: return
	relocations += 1
	pos = _on_floor(pos)
	var hp: float = z.hp
	var to: Vector3 = player.global_position - pos
	z.spawn_at(Transform3D(Basis(Vector3.UP, atan2(-to.x, -to.z)), pos))
	z.hp = hp
	send("zs", [z.net_index, z.kind, z.max_hp, z.hp, pos, z.aim_yaw, 1])
	open_hole(pos, z.size)

## Z3e: a puff of green goo where a zombie's head popped (a headshot kill): cartoon slime, no gore.
static var _goo_mesh: SphereMesh
func goo(pos: Vector3, size := 1.0) -> void:
	if _goo_mesh == null:
		_goo_mesh = SphereMesh.new()
		_goo_mesh.radius = 0.5; _goo_mesh.height = 1.0; _goo_mesh.radial_segments = 6; _goo_mesh.rings = 3
		var mat := StandardMaterial3D.new()
		mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		mat.vertex_color_use_as_albedo = true
		_goo_mesh.material = mat
	var p := CPUParticles3D.new()
	p.mesh = _goo_mesh
	p.amount = 14
	p.lifetime = 0.7
	p.one_shot = true
	p.explosiveness = 0.95
	p.emission_shape = CPUParticles3D.EMISSION_SHAPE_SPHERE
	p.emission_sphere_radius = 0.12 * size
	p.direction = Vector3.UP
	p.spread = 70.0
	p.initial_velocity_min = 2.0 * size
	p.initial_velocity_max = 4.5 * size
	p.gravity = Vector3(0, -14.0, 0)
	p.scale_amount_min = 0.08 * size
	p.scale_amount_max = 0.2 * size
	var ramp := Gradient.new()
	ramp.set_color(0, Color(0.55, 1.0, 0.25))
	ramp.set_color(1, Color(0.15, 0.45, 0.05))
	p.color_ramp = ramp
	p.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	m.add_child(p)
	p.global_position = pos
	p.emitting = true
	p.finished.connect(p.queue_free)
	Sfx.play3d(m, "imp_bullet_body", pos, 0.0, 25.0)

## Pushes overlapping zombies apart (actors do not collide with each other), half of them a frame.
func _separate() -> void:
	_sep_i += 1
	var act: Array = []
	for z in zombies:
		if z.alive and z != overlord: act.append(z)   # (Z9: it flies over the crowd)
	# Z3c: each one's place and size read once a frame (global_position is a transform walk; the
	# inner loop read it ~500 times a frame with a full pool)
	var n := act.size()
	var pos := PackedVector3Array(); pos.resize(n)
	var sz := PackedFloat32Array(); sz.resize(n)
	for i in n:
		pos[i] = act[i].global_position
		sz[i] = act[i].size
	for i in n:
		if (i + _sep_i) % 2 == 0: continue
		var push := Vector3.ZERO
		var pa: Vector3 = pos[i]
		var sa: float = sz[i]
		for j in n:
			if j == i: continue
			var pb: Vector3 = pos[j]
			var dx := pa.x - pb.x
			var dz := pa.z - pb.z
			var sep: float = SEPARATION * (sa + sz[j]) * 0.5   # the big ones keep more room
			if absf(dx) >= sep or absf(dz) >= sep: continue
			var l := sqrt(dx * dx + dz * dz)
			if l < sep and absf(pa.y - pb.y) < 1.5:
				# the smaller one gives way to the bigger
				var w: float = clampf(sz[j] / sa, 0.3, 2.0)
				push += (Vector3(dx, 0.0, dz) / l if l > 0.01 else Vector3(randf() - 0.5, 0, randf() - 0.5)) * (sep - l) * 4.0 * w
		act[i].push = push.limit_length(2.5)

## Groans: a pitched-down fighter voice, at most a few a second over the whole horde.
func voice(z, death: bool) -> void:
	if _voices > 3.0 or not z.is_inside_tree(): return
	if not death and z.global_position.distance_to(player.global_position) > 30.0: return
	_voices += 1.0
	var pitch := randf_range(0.5, 0.62) if death else randf_range(0.42, 0.58)
	pitch /= sqrt(z.size)   # the big ones groan deeper
	_voice3d("Vox_death" if death else "Vox_hurt", z.global_position + Vector3.UP * 1.5, pitch, -4.0 if death else -9.0, 35.0)

func _voice3d(family: String, pos: Vector3, pitch: float, vol: float, dist: float) -> void:
	var s := Sfx.stream(family)
	if s == null: return
	var p := AudioStreamPlayer3D.new()
	p.stream = s
	p.pitch_scale = pitch
	p.volume_db = vol
	p.max_distance = dist
	p.unit_size = 5.0
	p.bus = "SFX" if AudioServer.get_bus_index("SFX") != -1 else "Master"
	m.add_child(p)
	p.global_position = pos
	p.finished.connect(p.queue_free)
	p.play()

## Damage a member deals to zombie `z` with weapon `wid`: the Zombies weapon table (Z7:
## ZombieArsenal.zombie_mul), then Insta-Kill (any hit kills); the Power Forge works through the
## weapon's own damage.
func damage_to_zombie(z, amount: float, wid := "") -> float:
	amount *= ARS.zombie_mul(wid)
	if powerups and powerups.active("insta") and not z.is_big(): return maxf(amount, z.hp + 1.0)
	return amount

## Z8: what an Ascended weapon (the Forge's third tier) adds to a hit of `a` with `wid` on zombie
## `z` (host side; its show reaches the players' machines as "t3" events): CHAIN SPARK arcs to the
## zombies around, FROSTBITE slows, DRAGONFIRE burns, DEADEYE kills with a headshot, SHOCKWAVE throws
## the crowd off balance (its bigger blast that spares the shooter is in the weapon), BLOODLUST heals.
## The damage of the hit, as it lands.
func ascend_hit(z, a, wid: String, amount: float, headshot: bool, explode: bool) -> float:
	if wid.begins_with("ascend_") or a == null: return amount
	var w = ARS.owned(a, wid)
	if not ARS.is_ascended(w): return amount
	match w.type:
		Weapon.HANDGUN, Weapon.SMG:
			var now := Time.get_ticks_msec()
			if randf() < float(ARS.SPARK_CHANCE[w.type]) and now - int(a.get_meta("spark_ms", 0)) > 120:
				a.set_meta("spark_ms", now)
				_spark(z, a, amount * ARS.SPARK_SHARE)
		Weapon.HEAVY:
			z.chill(ARS.FROST_TIME, ARS.FROST_BOSS if z.is_big() else ARS.FROST_SLOW)
		Weapon.SHOTGUN:
			z.ignite(amount * ARS.FIRE_SHARE, ARS.FIRE_TIME, a)
		Weapon.SNIPER:
			if headshot: amount = amount * ARS.DEADEYE_BOSS if z.is_big() else maxf(amount, z.hp + 1.0)
		Weapon.ROCKET:
			if explode and not z.is_big(): z.stagger(0.6)
		Weapon.KNIFE:
			if a.alive and a.hp < a.max_hp: a.heal(a.max_hp * ARS.BLOOD_HEAL)
	return amount

## CHAIN SPARK: from `z` to the nearest zombie standing within SPARK_RANGE, and on, SPARK_JUMPS times.
func _spark(z, a, dmg: float) -> void:
	var hit: Array = [z]
	var pts := PackedVector3Array([z.global_position + Vector3.UP * 1.2 * z.size])
	var cur = z
	for k in ARS.SPARK_JUMPS:
		var best = null
		var bd: float = ARS.SPARK_RANGE
		for o in zombies:
			if not o.alive or o.rising > 0.0 or hit.has(o): continue
			var d: float = o.global_position.distance_to(cur.global_position)
			if d < bd: bd = d; best = o
		if best == null: break
		hit.append(best)
		cur = best
		pts.append(best.global_position + Vector3.UP * 1.2 * best.size)
		best.take_damage(dmg, a, false, "ascend_spark")
	if pts.size() < 2: return
	arc_fx(pts)
	send("t3", ["spark", pts])

## The lightning of CHAIN SPARK along `pts`: each leg broken into a jagged line, gone in a blink.
func arc_fx(pts: PackedVector3Array) -> void:
	for i in pts.size() - 1:
		var a: Vector3 = pts[i]
		var b: Vector3 = pts[i + 1]
		var prev := a
		for k in range(1, 5):
			var q: Vector3 = a.lerp(b, k / 4.0)
			if k < 4: q += Vector3(randf_range(-0.35, 0.35), randf_range(-0.3, 0.3), randf_range(-0.35, 0.35))
			FX.tracer(m, prev, q, Color(0.55, 0.85, 1.0, 1.0), 0.05)
			FX.tracer(m, prev, q, Color(1.0, 1.0, 1.0, 0.9), 0.018)
			prev = q
	Sfx.play3d(m, "Weap_alien_ShotLaserGun01", pts[0], -6.0, 30.0)

# ---------------------------------------------------------------- Z3 kinds: blasts, slams, roars
## An exploder killed: its blast goes off a moment later (a chain of them ripples through a crowd).
func blast_later(z, by, wid: String) -> void:
	var life: int = z._life_id
	get_tree().create_timer(0.12).timeout.connect(func():
		if is_instance_valid(z) and z._life_id == life: blast(z, by, wid))

## The exploder `z` blows up: it hurts the player in BLAST_RADIUS (through no wall) and tears into
## every zombie there, those kills the player's when he set it off (`by`). Not the player when the
## Nuke set it off.
func blast(z, by, wid: String) -> void:
	if z.blown: return
	z.blown = true
	blasts += 1
	var pos: Vector3 = z.global_position + Vector3.UP * 0.9
	if z.alive:   # went off on its own next to the player: nobody's kill
		z.last_attacker = null
		z.take_damage(z.hp + 1.0, null, false, "zombie_blast")
	_blast_fx(z)
	send("blast", [z.net_index])
	open_hole(z.global_position, 1.25)   # a scorched crater where it stood
	var r: float = KINDS.BLAST_RADIUS
	for a in (targets() if wid != "nuke" else []):
		var d: float = (a.global_position + Vector3.UP * 0.9).distance_to(pos)
		if d < r and _blast_reaches(pos, a.global_position + Vector3.UP * 1.0):
			a.take_damage(a.max_hp * KINDS.BLAST_PLAYER * (1.0 - 0.5 * d / r), z, false, "zombie_blast", false, true)
	var credit = by if is_member(by) else null
	var dmg := round_hp(round_no) * KINDS.BLAST_ZOMBIES
	for o in zombies:
		if o == z or not o.alive: continue
		var d: float = (o.global_position + Vector3.UP * 0.9).distance_to(pos)
		if d < r and _blast_reaches(pos, o.global_position + Vector3.UP * 1.0):
			o.take_damage(dmg * (1.0 - 0.4 * d / r), credit, false, "zombie_blast", false, true)

## What the others see of a blast (N2: a player's machine gets "blast" after the zombie's death).
func _blast_fx(z) -> void:
	var pos: Vector3 = z.global_position + Vector3.UP * 0.9
	z.blown = true
	z.rig.visible = false   # blown to bits
	z.dead_t = maxf(z.dead_t, ZOMBIE.CORPSE_TIME - 0.8)
	UnityFX.spawn(m, "propseffect/Prop_Frankenstein_Head_BOOM", Transform3D(Basis.IDENTITY, pos))
	FX.explosion(m, pos, 2.2)
	Sfx.play3d(m, "Weap_explo_med", pos, 3.0, 80.0)

func _blast_reaches(from: Vector3, to: Vector3) -> bool:
	return m.get_world_3d().direct_space_state.intersect_ray(PhysicsRayQueryParameters3D.create(from, to, 1)).is_empty()

## The boss's claws hit the ground: a crater in front of it and a thud.
func slam(z) -> void:
	var fwd := Vector3(-sin(z.aim_yaw), 0.0, -cos(z.aim_yaw))
	var pos: Vector3 = z.global_position + fwd * 1.6
	open_hole(pos, 1.3)
	send("slam", [z.net_index])
	Sfx.play3d(m, "imp_stone_metal_hvy", pos + Vector3.UP * 0.5, 2.0, 50.0)

## Z10: a jolt at `pos` this strong (0..1) shakes the player's view, less the farther he is (a show:
## every machine shakes its own player).
func shake_at(pos: Vector3, amount: float, reach: float) -> void:
	if player == null or not is_instance_valid(player): return
	var d: float = player.global_position.distance_to(pos)
	if d >= reach: return
	var pc = player.get_node_or_null("Controller")
	if pc and pc.has_method("shake"): pc.shake(amount * (1.0 - d / reach))

## A deep roar (the boss rising or winding up a charge, a brute rising).
func roar(z) -> void:
	send("roar", [z.net_index])
	_voice3d("Vox_death", z.global_position + Vector3.UP * 2.0, randf_range(0.3, 0.36), 4.0, 70.0)

# ---------------------------------------------------------------- points
## `scored`: points earned in the fight (doubled by Double Points, counted in the run's total), not
## a refund.
## Z4: to member `who` (the player by default); a bot's points live in the squad, and the run's
## total (`earned`, the rewards) counts the player's only.
func add_points(n: int, scored := true, who = null) -> void:
	if n == 0: return
	if who == null: who = player
	if n > 0 and scored: n *= powerups.points_mul() if powerups else 1
	if who != player and squad and squad.info.has(who):
		squad.info[who].points = int(squad.info[who].points) + n
		if n > 0 and scored: squad.info[who].earned += n
		return
	if n > 0 and scored: earned += n
	points += n
	points_changed.emit(points, n)

func _on_zombie_damaged(amount: float, attacker, _headshot: bool, z) -> void:
	if net_view: return
	if is_member(attacker) and amount > 0.0 and z.hp > 0.0: add_points(HIT_POINTS, true, attacker)   # the killing hit pays the kill only

func _on_zombie_died(z, killer, wid: String, headshot: bool) -> void:
	if net_host: m.net.on_died(z, killer, wid, headshot)
	var mul: int = powerups.points_mul() if powerups else 1
	if z == overlord:
		_overlord_died(z, killer, mul)
		if net_view or not is_member(killer): return
	if net_view:   # N2: the host pays for it; this machine says who slew the boss
		if z.kind == "boss" and is_member(killer):
			announce.emit(KINDS.BOSS_NAME + " SLAIN", ("+%d" % (KINDS.KINDS.boss.bonus * mul)) if killer == player else "BY " + killer.display_name.to_upper())
		return
	if not is_member(killer): return
	if z == overlord: pass
	elif z.kind == "boss":   # always a Max Ammo where it fell
		boss_kills += 1
		if powerups: powerups.spawn("max_ammo", z.global_position)
		announce.emit(KINDS.BOSS_NAME + " SLAIN", ("+%d" % (KINDS.KINDS.boss.bonus * mul)) if killer == player else "BY " + killer.display_name.to_upper())
	elif powerups: powerups.on_kill(z.global_position)
	killer.kills += 1
	var knife: bool = DB.WEAPONS.has(wid) and int(DB.WEAPONS[wid].Type) == Weapon.KNIFE
	if killer == player:   # the run's stats are the player's (results, rewards)
		kills += 1
		if knife: knife_kills += 1
		if headshot: headshots += 1
	elif squad.info.has(killer):
		squad.info[killer].kills += 1
		if knife: squad.info[killer].knife += 1
		if headshot: squad.info[killer].heads += 1
	add_points((KNIFE_POINTS if knife else (HEAD_POINTS if headshot else KILL_POINTS)) + int(KINDS.KINDS[z.kind].bonus), true, killer)

## A member's health ran out: Second Wind gets him back up; else, with a squad, he goes down
## (ZombieSquad); the run ends when nobody is left standing (solo: at once).
func _on_member_died(victim, _killer, _wid, _headshot) -> void:
	if state == OVER or net_view: return
	if stations and stations.has_perk("second_wind", victim):
		_second_wind(victim)
		return
	if squad.size() > 1:
		if stations: stations.lose_perks(victim, champion(victim))   # Z9: a slayer keeps his perks
		if squad.go_down(victim): return
	_game_over()

func _game_over() -> void:
	if net_host:   # every player's run as the host counted it
		var stats := []
		for a in squad.members:
			var s: Dictionary = squad.info[a]
			stats.append([kills, headshots, knife_kills, earned] if a == player else [s.kills, s.heads, s.knife, s.earned])
		send("zover", [round_no, stats])
	state = OVER
	prompt = {}
	if powerups: powerups.clear()
	for z in zombies:
		z.trigger = false
		if z.alive: z.rig.set_clip("ZIdle")
	m.zombies_over.call_deferred()

func result() -> Dictionary:
	if not net_result.is_empty(): return net_result
	return {"round": round_no, "survived": maxi(0, round_no - 1), "kills": kills, "headshots": headshots,
		"knife_kills": knife_kills, "points": earned}

# ---------------------------------------------------------------- zones and doors
func zone_at(p: Vector3) -> String:
	var base: float = layout.get("base_y", 0.0)
	var band: Array = layout.get("y_band", [-1e9, 1e9])
	if p.y < base + float(band[0]) or p.y > base + float(band[1]): return ""
	for zid in layout.zones:
		for r in layout.zones[zid].rects:
			if p.x >= r[0] and p.z >= r[1] and p.x < r[2] and p.z < r[3]: return zid
	return ""

func zone_open(zid: String) -> bool:
	return _open_zones.has(zid)

## Where a zombie heads: the player, or the far side of the next open passage on the way to his
## zone (the baked navmesh runs through closed barriers, so a closed one must never be in a path).
func route_goal(z) -> Vector3:
	var t = z.target if is_instance_valid(z.target) else player
	return route_point(z.global_position, t.global_position)

## The next waypoint from `at` towards `pp` through the open passages (Z4: the bots walk this way
## too): `pp` itself in the same zone or when no open route exists.
func route_point(at: Vector3, pp: Vector3) -> Vector3:
	var from := zone_at(at)
	var to := zone_at(pp)
	if from == to or from == "" or to == "": return pp
	var key := from + ">" + to
	if not _hops.has(key): _hops[key] = _first_hop(from, to)
	var hop = _hops[key]
	if hop == null: return pp
	return hop.pb if hop.a == from else hop.pa

## Breadth-first over the open barriers: the first passage on a shortest route.
func _first_hop(from: String, to: String):
	var first := {from: null}
	var queue := [from]
	while not queue.is_empty():
		var cur: String = queue.pop_front()
		if cur == to: return first[cur]
		for d in _doors:
			if not d.open: continue
			for b in d.barriers:
				var nxt := ""
				if b.a == cur: nxt = b.b
				elif b.b == cur: nxt = b.a
				if nxt == "" or first.has(nxt): continue
				first[nxt] = first[cur] if first[cur] != null else b
				queue.append(nxt)
	return null

func _build_door(d: Dictionary) -> void:
	var door := {"id": d.id, "name": d.name, "cost": int(d.cost), "open": false, "barriers": []}
	var mat := ShaderMaterial.new()
	mat.shader = BARRIER_SHADER
	for b in d.barriers:
		var pos := Vector3(b.pos[0], b.floor, b.pos[1])
		var w := float(b.width)
		var body := StaticBody3D.new()
		body.name = "Barrier_%s" % d.id
		body.collision_layer = 1   # world: blocks walking, shots and sight like a wall
		body.collision_mask = 0
		var cs := CollisionShape3D.new()
		var box := BoxShape3D.new(); box.size = Vector3(0.5, 4.0, w)
		cs.shape = box
		cs.position.y = 2.0
		body.add_child(cs)
		var mi := MeshInstance3D.new()
		var q := QuadMesh.new(); q.size = Vector2(w, 3.6)
		mi.mesh = q
		mi.material_override = mat
		mi.rotation.y = PI * 0.5
		mi.position.y = 1.8
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		body.add_child(mi)
		for side in [-1.0, 1.0]:
			var l := Label3D.new()
			l.text = "%s\n%d" % [d.name, int(d.cost)]
			l.font_size = 72
			l.pixel_size = 0.008 * minf(1.0, w / 7.0)   # a narrow door frame takes a smaller sign
			l.outline_size = 18
			l.modulate = Color(1.0, 0.82, 0.35)
			l.outline_modulate = Color(0.15, 0.03, 0.0)
			l.position = Vector3(side * 0.3, 2.6, 0)
			l.rotation.y = PI * 0.5 if side > 0 else -PI * 0.5
			l.font = NGUIView.font("res://game/ui/fonts/BN Elements.ttf")
			l.double_sided = false   # one sign per side: the other shows through the field mirrored
			body.add_child(l)
		m.add_child(body)
		body.global_position = pos
		var along_z: bool = String(b.get("axis", "x")) == "z"
		if along_z: body.rotation.y = PI * 0.5   # the field spans x, the passage runs along z
		door.barriers.append({"body": body, "a": b.a, "b": b.b, "pos": pos, "width": w, "along_z": along_z,
			"pa": Vector3(b.pa[0], b.floor, b.pa[1]), "pb": Vector3(b.pb[0], b.floor, b.pb[1])})
	_doors.append(door)

func doors() -> Array:
	return _doors

func open_door(door: Dictionary) -> void:
	if door.open: return
	door.open = true
	for b in door.barriers:
		_open_zones[b.a] = true
		_open_zones[b.b] = true
		var body: StaticBody3D = b.body
		body.collision_layer = 0
		for c in body.get_children():
			if c is CollisionShape3D: c.disabled = true
		var tw := body.create_tween()
		tw.tween_property(body, "scale", Vector3(1, 0.02, 1), 0.45).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_IN)
		tw.tween_callback(body.queue_free)
		Sfx.play3d(m, "UI_unlock", b.pos + Vector3.UP, 0.0, 40.0)
	_hops.clear()
	send("door", [_doors.find(door)])

## Second Wind: back on his feet where he fell (the original revival effect), all perks gone, the
## zombies around him knocked back for a moment.
func _second_wind(a = null) -> void:
	if a == null: a = player
	stations.lose_perks(a, champion(a))   # Z9: a slayer only loses the Second Wind he used
	a.spawn_at(Transform3D(Basis(Vector3.UP, a.aim_yaw), a.global_position))
	net_spawned(a)
	send("sw", [a.net_index])
	a.invuln = 3.0
	for z in zombies:
		if z.alive and z.global_position.distance_to(a.global_position) < 7.0: z.stagger(1.2)
	announce.emit("SECOND WIND", "BACK ON YOUR FEET" if a == player else a.display_name.to_upper() + " IS BACK UP")

# ---------------------------------------------------------------- Z2 hooks (stations, box, power-ups)
func max_ammo() -> void:
	for a in squad.members:
		for w in a.weapons: ARS.refill(w)

## Nuke: every zombie on the map dies within a moment, for a flat bonus (no points per zombie).
func nuke(bonus: int) -> void:
	nuke_fx()
	for z in zombies:
		if not z.alive or z.is_big(): continue   # the bosses shrug off the Nuke
		var life: int = z._life_id
		get_tree().create_timer(randf_range(0.05, 0.9)).timeout.connect(func():
			if is_instance_valid(z) and z.alive and z._life_id == life:
				z.last_attacker = null
				z.take_damage(z.hp + 1.0, null, false, "nuke"))
	for a in squad.members: add_points(bonus, true, a)   # everyone's bonus (Black Ops)

func nuke_fx() -> void:
	if hud_node: hud_node.flash(Color(1.0, 0.95, 0.8), 0.9)
	Sfx.play2d(self, "Weap_explo_med", 2.0)

## Weapon `id` into member `who`'s hands (a wall buy, the box). N2: the host says which slot it took,
## so every machine ends up with the same weapons in the same order.
func give_weapon(who, id: String) -> void:
	var i: int = ARS.give_slot(who, id)
	ARS.give(who, id, i)
	send("give", [who.net_index, id, i])
	if who == player: notify_weapon(id)

func notify_weapon(id: String, upgraded := false) -> void:
	weapon_bought.emit(id, upgraded)

func box_moving() -> void:
	announce.emit("THE BOX IS MOVING", "POINTS REFUNDED")

## Z7: the box stands somewhere new: where (and the HUD points at it for a while).
func box_landed(zone: String) -> void:
	announce.emit("THE BOX HAS MOVED", ("TO THE " + zone) if zone != "" else "")

## A pitched-down fighter voice over the whole map (the box's laugh when it moves).
func voice_line(family: String, pitch: float) -> void:
	var s := Sfx.stream(family)
	if s == null: return
	var p := AudioStreamPlayer.new()
	p.stream = s
	p.pitch_scale = pitch
	p.bus = "SFX" if AudioServer.get_bus_index("SFX") != -1 else "Master"
	add_child(p)
	p.finished.connect(p.queue_free)
	p.play()

## The barrier `pp` is at (either side, within reach), or {}.
func _door_here(pp: Vector3) -> Dictionary:
	for d in _doors:
		if d.open: continue
		for b in d.barriers:
			var off: Vector3 = pp - b.pos
			if b.along_z: off = Vector3(off.z, off.y, off.x)
			if absf(off.x) < BUY_RANGE and absf(off.z) < b.width * 0.5 + 0.5 and absf(off.y) < 2.5:
				return d
	return {}

## What member `a` can buy where he stands (Z4: the bots shop through this too): the barrier he is
## at, the stations and the box within reach, each {text, cost, ok, buy, dist, key}.
func options_for(a) -> Array:
	var out: Array = []
	if a == null or not a.alive: return out
	var pp: Vector3 = a.global_position
	var d := _door_here(pp)
	if not d.is_empty():
		out.append({"text": "OPEN %s" % d.name, "cost": d.cost, "ok": purse(a) >= d.cost, "buy": open_door.bind(d),
			"dist": BUY_RANGE, "key": "door:" + String(d.id)})
	if stations: out.append_array(stations.prompts(pp, a))
	if box: out.append_array(box.prompts(pp, a))
	return out

## What the player can buy where he stands: the nearest of the barriers, stations and the box.
func _update_prompt() -> void:
	prompt = {}
	var best_d := INF
	for o in options_for(player):
		if float(o.dist) < best_d:
			best_d = o.dist
			prompt = o

## Member `a` pays for option `o` (from options_for). False: not enough points or not for sale.
func buy(a, o: Dictionary) -> bool:
	if o.is_empty() or state == OVER or not a.alive: return false
	if not o.ok or purse(a) < int(o.cost): return false
	if int(o.cost) > 0: add_points(-int(o.cost), false, a)
	_buy_sound(a)
	send("bought", [a.net_index])
	o.buy.call()
	return true

func _buy_sound(a) -> void:
	if a == player: Sfx.play2d(self, "UI_buy", -2.0)
	else: Sfx.play3d(m, "UI_buy", a.global_position + Vector3.UP, -6.0, 18.0)

## The interact key / BUY button: pays for what the prompt offers.
func try_buy() -> bool:
	if prompt.is_empty() or state == OVER: return false
	if net_view and prompt.ok and purse(player) >= int(prompt.cost):   # N2: the host sells it
		Net.send_request("buy", [prompt.key])
		prompt = {}
		return true
	if net_view or not buy(player, prompt):
		Sfx.play2d(self, "UI_back", -4.0)
		if hud_node: hud_node.flash_poor()
		return false
	prompt = {}
	return true

# ---------------------------------------------------------------- N2 LAN co-op
## Host: tell the players (a no-op off the network and on a player's machine).
func send(kind: String, arr: Array) -> void:
	if net_host and Net.in_match: Net.send_event(kind, arr)

## Host: member `a` stood up somewhere new (the start, a revive, Second Wind, back next round).
func net_spawned(a) -> void:
	if net_host: m.net.on_spawn(a)

func _actor(i) -> Actor:
	return m.net.actor(int(i)) if m.net else null

## Host: a player asks to buy what his prompt offers (the key of an option of options_for).
func net_request(a, kind: String, d: Array) -> void:
	if kind != "buy" or d.is_empty() or state == OVER: return
	for o in options_for(a):
		if String(o.get("key", "")) == str(d[0]):
			buy(a, o)
			return

## Host: the round, every member's points and squad state, and every zombie on the map.
func net_snapshot() -> Array:
	var mem := []
	for a in squad.members:
		var s: Dictionary = squad.info[a]
		mem.append([purse(a), s.down, s.bleed, s.revive, m.net.idx(s.by), s.out])
	var zs := []
	for z in zombies:
		if not z.alive:
			zs.append(0)
			continue
		zs.append([z.global_position, z.aim_yaw, z.rig.clip, z.rig.anim.speed_scale, z.rig.starts, z.hp, 1 if z.primed() else 0])
	var pt: Dictionary = powerups.timers if powerups else {}
	return [state, state_t, round_no, to_spawn, _last_t, float(pt.get("double", 0.0)), float(pt.get("insta", 0.0)), mem, zs]

## A player's machine: the host's snapshot.
func net_apply(d: Array) -> void:
	if state == OVER or d.size() < 9: return
	var st := int(d[0])
	var r := int(d[2])
	if st == ACTIVE and r != round_no:
		round_no = r
		state = ACTIVE
		round_started.emit(r)
		Sfx.play2d(self, "UI_unlock", -2.0)
	elif state == ACTIVE and st == BREAK:
		state = BREAK
		round_ended.emit(round_no)
		Sfx.play2d(self, "UI_bonus_get", -2.0)
	round_no = r
	if st != OVER: state = st
	state_t = float(d[1])
	to_spawn = int(d[3])
	_last_t = float(d[4])
	if powerups:
		powerups.timers["double"] = float(d[5])
		powerups.timers["insta"] = float(d[6])
	var mem: Array = d[7]
	for i in mini(mem.size(), squad.size()):
		var a = squad.members[i]
		var e: Array = mem[i]
		if a == player and int(e[0]) != points:
			var delta := int(e[0]) - points
			points = int(e[0])
			points_changed.emit(points, delta)
		squad.net_apply(a, e, _actor(e[4]) if int(e[4]) >= 0 else null)
	var zs: Array = d[8]
	for i in mini(zs.size(), zombies.size()):
		if zs[i] is Array: zombies[i].net_snap(zs[i])

## N6 host: what the snapshots do not carry, for a player who comes back mid-run: the open doors,
## where the box stands, every member's guns (with their Forge tier) and perks, the zombies up.
func net_catchup() -> Dictionary:
	var dr := []
	for i in _doors.size():
		if _doors[i].open: dr.append(i)
	var mem := []
	for a in squad.members:
		var ws := []
		for w in a.weapons: ws.append([w.id, ARS.pap_level(w)])
		mem.append([a.net_index, ws, a.slot, (stations.perks_of(a) as Array).duplicate() if stations else []])
	var zs := []
	for z in zombies:
		if z.alive: zs.append([z.net_index, z.kind, z.max_hp, z.hp, z.global_position, z.aim_yaw, 1])
	return {"doors": dr, "box": box.spot_i if box else -1, "mem": mem, "zs": zs}

## N6, a player who comes back: the run as the host has it.
func net_catchup_apply(d: Dictionary) -> void:
	for i in d.get("doors", []):
		if int(i) >= 0 and int(i) < _doors.size(): open_door(_doors[int(i)])
	if box and int(d.get("box", -1)) >= 0 and int(d.box) != box.spot_i: box._reappear_at(int(d.box))
	for e in d.get("mem", []):
		var a = _actor(e[0])
		if a == null: continue
		var ws: Array = e[1]
		for i in ws.size():
			var id := str(ws[i][0])
			var w = a.weapons[i] if i < a.weapons.size() else null
			if w == null or w.id != id: w = ARS.give(a, id, i if i < a.weapons.size() else -1)
			if w == null: continue
			for k in ARS.MAX_PAP:   # (bounded: a tier that does not take stops here)
				if ARS.pap_level(w) >= mini(int(ws[i][1]), ARS.MAX_PAP): break
				ARS.pap(w)
		if a == player and int(e[2]) >= 0 and int(e[2]) < a.weapons.size(): a._select(int(e[2]))
		if stations:
			var p: Array = stations.perks_of(a)
			p.clear()
			p.append_array(e[3])
			stations.apply_perks(false, a)
			if a == player: perks_changed.emit(stations.perks)
	for z in d.get("zs", []): net_event("zs", z)

## A player's machine: what happened on the host.
func net_event(kind: String, d: Array) -> void:
	match kind:
		"zs":   # a zombie rises (or rises again elsewhere: relocated)
			var z = _actor(d[0])
			if z == null: return
			z.apply_kind(str(d[1]), maxi(1, round_no), crew_hp(maxi(1, round_no)), round_damage(maxi(1, round_no)), 0.0)
			z.max_hp = float(d[2])
			z.spawn_at(Transform3D(Basis(Vector3.UP, float(d[5])), d[4]))
			z.hp = float(d[3])
			z.net_rise()
			if z.kind == "boss" and int(d[6]) == 0: announce.emit(KINDS.BOSS_NAME, "HAS RISEN")
			if z.kind == "overlord" and int(d[6]) == 0: _overlord_risen(z)
		"hole": open_hole(d[0], float(d[1]))
		"blast":
			var z = _actor(d[0])
			if z: _blast_fx(z)
		"t3":   # Z8: an Ascended weapon's gift, the show only (the host deals the damage)
			match str(d[0]):
				"spark": arc_fx(d[1])
				"chill":
					var z = _actor(d[1])
					if z: z.chill(float(d[2]), float(d[3]))
				"fire":
					var z = _actor(d[1])
					if z: z.ignite(0.0, float(d[2]), null)
		"slam":
			var z = _actor(d[0])
			if z: Sfx.play3d(m, "imp_stone_metal_hvy", z.global_position + Vector3.UP * 0.5, 2.0, 50.0)
		"roar":
			var z = _actor(d[0])
			if z: roar(z)
		"door":
			var i := int(d[0])
			if i >= 0 and i < _doors.size(): open_door(_doors[i])
		"give":
			var a = _actor(d[0])
			if a == null: return
			ARS.give(a, str(d[1]), int(d[2]))
			if a == player: notify_weapon(str(d[1]))
		"ammo":
			var a = _actor(d[0])
			if a and stations: stations._buy_ammo(str(d[1]), a)
		"perk":
			var a = _actor(d[0])
			if a and stations: stations._buy_perk(str(d[1]), a)
		"noperks":
			var a = _actor(d[0])
			if a and stations: stations.lose_perks(a, d.size() > 1 and bool(d[1]))
		"ov":   # Z9: THE OVERLORD's attacks, the show
			var z = _actor(d[0])
			if z and z.has_method("net_fx"): z.net_fx(d)
		"ovwin":   # Z9: THE OVERLORD fell: everyone in the squad is its slayer
			crown_champions()
		"kit":
			var a = _actor(d[0])
			if a == null: return
			ARS.start_kit(a)
			if stations: stations.apply_perks(false, a)
		"forge":
			var a = _actor(d[0])
			var i := int(d[1])
			if a and stations and i >= 0 and i < a.weapons.size(): stations._forge_start(a.weapons[i], a)
		"box":
			if box: box.net_event(d)
		"pu":
			if powerups: powerups.net_event(d)
		"sw":
			var a = _actor(d[0])
			if a: announce.emit("SECOND WIND", "BACK ON YOUR FEET" if a == player else a.display_name.to_upper() + " IS BACK UP")
		"bought":
			var a = _actor(d[0])
			if a: _buy_sound(a)
		"zover":
			var stats: Array = d[1]
			var i: int = squad.members.find(player)
			var mine: Array = stats[i] if i >= 0 and i < stats.size() else [0, 0, 0, 0]
			round_no = int(d[0])
			net_result = {"round": round_no, "survived": maxi(0, round_no - 1), "kills": int(mine[0]), "headshots": int(mine[1]),
				"knife_kills": int(mine[2]), "points": int(mine[3])}
			_game_over()
