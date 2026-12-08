extends Node
## LAN (N1): the match's network side, a child "NetSync" of the match while Net is active.
## Host: 30 snapshots a second (time, score, every fighter), and reliable events (hits, deaths,
## spawns, a player who left, the end). A player: sends his fighter every physics tick and applies
## what the host says. Fighters are matched by their roster index (the same on every machine).
## N2 Zombies: the zombie pool follows the fighters in the same numbering (ZombieMode builds the same
## pool on every machine); the mode's own state rides on the snapshots (ZombieMode.net_snapshot) and
## its events and the players' requests go through ZombieMode.net_event / net_request.

const SNAP_EVERY := 1.0 / 30.0
const PING_EVERY := 0.5   # N5: the network light (Hola_GameUI_ForUser.UpdateNetworkIndicator) is refreshed this often
const QUIET := 1.5        # N5, a player's machine: no snapshot for this long: the light goes red, "WAITING FOR THE HOST"

var m              # the match
var actors: Array = []   # the fighters
var all: Array = []      # the fighters, then the zombies (N2): what an index names
var ext = null           # the mode's own net side (N2: ZombieMode; N3: KOHMode, BombMode)
var by_peer := {}  # peer id -> Actor
var me: Actor      # this machine's fighter
var host := false
var _snap_t := 0.0
var _hits: Array = []
var _shots := {}   # Actor -> shots fired (host: every fighter; a player: his own)
var snaps := 0     # snapshots / events applied (tests)
var events := 0
var ping := -1     # N5: round trip in ms (a player: to the host; the host: the slowest player), -1 unknown
var quiet := 0.0   # N5, a player's machine: seconds since the last snapshot
var _ping_t := 0.0
var _quiet_note := 0.0
var dropped := {}  # N6 host: fighter index -> {name, uid} of a player who dropped (a bot plays it; he may come back)

func setup(match_node, list: Array) -> void:
	m = match_node
	actors = list
	all = list.duplicate()
	host = Net.is_host()
	Net.sync = self
	for i in actors.size():
		var a: Actor = actors[i]
		a.net_index = i
		_shots[a] = 0
		a.weapon_fired.connect(func(): _shots[a] += 1)
		if host: a.damaged.connect(_on_damaged.bind(a))
	set_physics_process(true)

## N2: the zombie pool, numbered after the fighters.
func add_zombies(list: Array, mode) -> void:
	ext = mode
	for z in list:
		z.net_index = all.size()
		all.append(z)
		if host: z.damaged.connect(_on_damaged.bind(z))

func idx(a) -> int:
	return a.net_index if a != null and is_instance_valid(a) and a is Actor else -1

func actor(i: int) -> Actor:
	return all[i] if i >= 0 and i < all.size() else null

# ---------------------------------------------------------------- start
## Host: where everyone stands when the match starts (Net._go). N6 `full` (a rejoin): also who is
## dead and how long until he is back.
func go_table(full := false) -> Array:
	var t := []
	for a in actors:
		var e := [a.global_position - Vector3.UP * 0.1, a.aim_yaw, a.net_life]
		if full: e.append_array([a.alive, m.respawn_in(a)])
		t.append(e)
	return t

## N6 host: the match as it stands, for a player who comes back (the rest rides the snapshots).
func catchup() -> Dictionary:
	return {"time": m.time_left, "score": m.score.duplicate(),
		"ext": ext.net_catchup() if ext and ext.has_method("net_catchup") else null}

## A player: the host's start positions (N6: and, coming back, the match as it stands).
func apply_go(t: Array, extra := {}) -> void:
	for i in mini(t.size(), actors.size()):
		_spawn(actors[i], t[i][0], t[i][1], int(t[i][2]))
		if t[i].size() > 4 and not bool(t[i][3]) and not m.is_zombies: _dead_now(actors[i], float(t[i][4]))
	if extra.has("time"):
		m.time_left = float(extra.time)
		m.score = [int(extra.score[0]), int(extra.score[1])]
	if ext and extra.get("ext") != null and ext.has_method("net_catchup_apply"): ext.net_catchup_apply(extra.ext)

## N6: a fighter dead on the host when this player comes back: dead here too, back when the host says.
func _dead_now(a: Actor, respawn_left: float) -> void:
	m.catching_up = true
	Net.applying = true
	a._die(null, "", false)
	Net.applying = false
	m.catching_up = false
	m._respawn[a] = respawn_left

func _spawn(a: Actor, pos: Vector3, yaw: float, life: int) -> void:
	a.net_life = life
	Net.applying = true
	a.spawn_at(Transform3D(Basis(Vector3.UP, yaw), pos))
	Net.applying = false
	m._respawn.erase(a)
	var c = a.get_node_or_null("Controller")
	if a == me:
		if c and c.has_method("on_respawn"): c.on_respawn()
	elif c and c.has_method("reset"):
		c.reset(a.global_position)

# ---------------------------------------------------------------- host
func _on_damaged(amount: float, attacker, head: bool, victim: Actor) -> void:
	if amount <= 0.0: return
	_hits.append([victim.net_index, idx(attacker), amount, head, victim.last_hit_explode, victim.last_hit_had_shield,
		victim.last_hit_pierce])

func on_input(peer: int, d: Array) -> void:
	var a: Actor = by_peer.get(peer)
	if a == null or d.size() < 11: return
	var c = a.get_node_or_null("Controller")
	if c and c.has_method("on_input"): c.on_input(d)

## Match._place: a fighter (re)spawned on the host.
func on_spawn(a: Actor) -> void:
	a.net_life += 1
	var c = a.get_node_or_null("Controller")
	if c and c.has_method("reset"): c.reset(a.global_position)
	if not Net.in_match or not host: return
	Net.send_event("spawn", [a.net_index, a.global_position - Vector3.UP * 0.1, a.aim_yaw, a.net_life])

## Match._on_died, on the host.
func on_died(victim: Actor, killer, wid: String, head: bool) -> void:
	_flush_hits()   # the killing blow arrives before the death
	Net.send_event("died", [victim.net_index, idx(killer), wid, head])

## Match._end, on the host: everyone ends with the host's score and table.
func on_end() -> void:
	_flush_hits()
	var stats := []
	for a in actors: stats.append([a.kills, a.deaths])
	Net.send_event("end", [m.score[0], m.score[1], m.time_left, stats])

## Net: a player dropped out mid-match; a bot takes over his fighter.
func peer_left(peer: int, who: String, uid := "") -> void:
	var a: Actor = by_peer.get(peer)
	by_peer.erase(peer)
	if a == null: return
	dropped[a.net_index] = {"name": who, "uid": uid}   # N6: he may come back to it
	var c = a.get_node_or_null("Controller")
	if c:
		a.remove_child(c)
		c.queue_free()
	a.net_puppet = false
	a.trigger = false
	a.zoomed = false
	a.move_input = Vector3.ZERO
	if a.hero: a.hero.net_release()   # N5: his unit, his hover end with him
	a.set_meta("net_peer", 0)   # a bot from now on (N2: the Zombies squad counts him as one)
	var bc: Node = load(GameModes.path("Zombies", "bot_brain")).new() if m.is_zombies else BotController.new()
	bc.name = "Controller"
	a.add_child(bc)
	m.hud.show_notice("%s LEFT" % who)
	Net.send_event("left", [a.net_index, who])

## N6 host: the names a dropped player can come back as (the room beacon carries them).
func dropped_names() -> Array:
	var out := []
	for i in dropped: out.append(str(dropped[i].name))
	return out

## N6 host: the fighter of the player who knocks (the same run of the game first, else his name), -1 none.
func rejoin_slot(who: String, uid: String) -> int:
	var by_name := -1
	for i in dropped:
		var a: Actor = actors[i]
		if a.net_puppet or int(a.get_meta("net_peer", 0)) != 0: continue
		if uid != "" and str(dropped[i].uid) == uid: return int(i)
		if by_name < 0 and str(dropped[i].name) == who: by_name = int(i)
	return by_name

## N6 host: he is back: the bot hands his fighter over, his machine steers it again.
func rejoin(peer: int, slot: int, who: String) -> void:
	var a: Actor = actors[slot]
	dropped.erase(slot)
	var c = a.get_node_or_null("Controller")
	if c:
		a.remove_child(c)
		c.queue_free()
	a.trigger = false
	a.zoomed = false
	a.move_input = Vector3.ZERO
	if a.hero: a.hero.net_release()
	var nc: Node = load("res://game/net/net_controller.gd").new()
	nc.host_side = true
	nc.name = "Controller"
	a.add_child(nc)
	nc.reset(a.global_position)
	a.set_meta("net_peer", peer)
	by_peer[peer] = a
	m.hud.show_notice("%s IS BACK" % who)
	Net.send_event("back", [slot, who])

func _flush_hits() -> void:
	if _hits.is_empty(): return
	Net.send_event("hits", _hits)
	_hits = []

func _snapshot() -> Array:
	var list := []
	for a in actors:
		var f := (2 if a.trigger else 0) | (4 if a.weapon.reloading else 0) | (8 if a.zoomed else 0)
		list.append([a.global_position, a.velocity if not a.net_puppet else a.net_vel, a.aim_yaw, a.aim_pitch, a.aim_to,
			f, a.slot, a.weapon.ammo, _shots[a], a.hp, a.shield, a.kills, a.deaths,
			a.hero.hover_code() if a.hero else 0, a.hero.unit_state() if a.hero else []])   # N4: hover, steered unit
	return [m.time_left, m.score[0], m.score[1], list, ext.net_snapshot() if ext else null]

func _physics_process(delta: float) -> void:
	if not Net.in_match or m == null or m.over or m.reconnect_wait: return   # (N6: frozen while it knocks again)
	_watch_link(delta)
	if host:
		_snap_t -= delta
		if _snap_t <= 0.0:
			_snap_t += SNAP_EVERY
			if _snap_t < 0.0: _snap_t = SNAP_EVERY
			_flush_hits()
			Net.send_snap(_snapshot())
			snaps += 1
	elif me:
		var w: Weapon = me.weapon
		var f := (1 if me.trigger else 0) | (2 if me.zoomed else 0) | (4 if w.reloading else 0)
		Net.send_input([me.net_life, me.global_position, me.velocity, me.aim_yaw, me.aim_pitch, me.aim_from, me.aim_to,
			f, me.slot, w.ammo, _shots[me], w.reserve,
			me.hero.hover_code() if me.hero else 0, me.hero.unit_state() if me.hero else []])   # N4: hover, steered unit

## N5: the original's network light (Hola_GameUI_ForUser.UpdateNetworkIndicator: green up to 200 ms
## of average ping, yellow up to 400, red beyond). Port additions: a player's machine that hears no
## snapshot for QUIET s turns it red and says so; the host shows his slowest player's.
func _watch_link(delta: float) -> void:
	if not host:
		quiet += delta
		if quiet > QUIET:
			_quiet_note -= delta
			if _quiet_note <= 0.0:
				_quiet_note = 1.6
				m.hud.show_notice("WAITING FOR THE HOST...")
	_ping_t -= delta
	if _ping_t > 0.0: return
	_ping_t = PING_EVERY
	ping = Net.ping_ms()
	var c := Color.GREEN if ping <= 200 else (Color.YELLOW if ping <= 400 else Color.RED)
	if not host and quiet > QUIET: c = Color.RED
	m.hud.set_net_indicator(true, c)

# ---------------------------------------------------------------- a player
func on_snap(d: Array) -> void:
	if m == null or m.over: return
	Net.applying = false   # N5: never left on by an earlier handler
	quiet = 0.0
	_quiet_note = 0.0
	snaps += 1
	m.time_left = float(d[0])
	m.score = [int(d[1]), int(d[2])]
	var list: Array = d[3]
	for i in mini(list.size(), actors.size()):
		var a: Actor = actors[i]
		var e: Array = list[i]
		a.hp = float(e[9]); a.shield = float(e[10])
		a.kills = int(e[11]); a.deaths = int(e[12])
		if a == me: continue
		var c = a.get_node_or_null("Controller")
		if c and c.has_method("on_snap"): c.on_snap(e)
	if ext and d.size() > 4 and d[4] != null: ext.net_apply(d[4])

## Host: a player's request (Net._req), for the mode's net side.
func on_request(peer: int, kind: String, d: Array) -> void:
	var a: Actor = by_peer.get(peer)
	if a == null or m == null or m.over: return
	if kind == "skill":   # N3: his skill button (SkillSet.use sends "skill" to everyone when it works)
		if a.skills and not d.is_empty() and int(d[0]) >= 0 and int(d[0]) < a.skills.count(): a.skills.use(int(d[0]))
		return
	if kind == "hskill":   # N4: his hero skill (HeroSkills.use sends "hskill")
		if a.hero and not d.is_empty() and int(d[0]) >= 0 and int(d[0]) < a.hero.count(): a.hero.use(int(d[0]))
		return
	if kind == "hstop":   # N4: a stop button of his running skill (HeroSkills.manual_stop sends "hstop")
		if a.hero and not d.is_empty(): a.hero.manual_stop(int(d[0]))
		return
	if ext: ext.net_request(a, kind, d)

func on_event(kind: String, d: Array) -> void:
	if m == null: return
	Net.applying = false   # N5: never left on by an earlier handler
	events += 1
	match kind:
		"hits":
			for h in d:
				var v := actor(int(h[0]))
				if v == null: continue
				var by := actor(int(h[1]))
				v.last_hit_explode = h[4]; v.last_hit_had_shield = h[5]; v.last_hit_pierce = h[6]
				v.damaged.emit(float(h[2]), by, bool(h[3]))
				if by != null and by.get("kind") != null and v.get("kind") == null:   # a zombie's claw on a fighter
					Sfx.play3d(m, "fs_jump_hvy" if bool(h[4]) else "act_imp_knife", v.global_position, -4.0, 25.0)
		"died":
			var v := actor(int(d[0]))
			if v == null or not v.alive: return
			Net.applying = true
			v._die(actor(int(d[1])), str(d[2]), bool(d[3]))
			Net.applying = false
		"spawn":
			var a := actor(int(d[0]))
			if a: _spawn(a, d[1], float(d[2]), int(d[3]))
		"left":
			m.hud.show_notice("%s LEFT" % str(d[1]))
		"back":   # N6: a player who dropped came back to his fighter
			m.hud.show_notice("%s IS BACK" % str(d[1]))
		"skill":   # N3: a fighter used a skill on the host
			var a := actor(int(d[0]))
			if a == null or a.skills == null: return
			Net.applying = true
			var ok: bool = a.skills.use(int(d[1]))
			Net.applying = false
			if ok and a == me: a.net_skill_used(int(d[1]))
		"hskill":   # N4: a hero used a hero skill on the host
			var a := actor(int(d[0]))
			if a == null or a.hero == null: return
			Net.applying = true
			var ok: bool = a.hero.use(int(d[1]))
			Net.applying = false
			if ok and a == me: a.net_skill_used(int(d[1]), true)
		"hstop":   # N4: his running skill was stopped on the host
			var a := actor(int(d[0]))
			if a and a.hero: a.hero.manual_stop(int(d[1]))
		"idie":   # N3: a skill object broke on the host (its own blast, if any, is the look only here)
			var o := actor(int(d[0]))
			for it in get_tree().get_nodes_in_group("skill_items"):
				if it.owner_actor == o and it.net_key == int(d[1]):
					it.die()
					break
		"end":
			if m.over: return
			m.score = [int(d[0]), int(d[1])]
			m.time_left = float(d[2])
			var stats: Array = d[3]
			for i in mini(stats.size(), actors.size()):
				actors[i].kills = int(stats[i][0]); actors[i].deaths = int(stats[i][1])
			m._end()
		_:
			if ext: ext.net_event(kind, d)
