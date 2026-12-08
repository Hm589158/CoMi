extends Node
## G25 Zombies (Z4): the squad. The player and up to three bots (the lobby's squad picker, Game
## settings "zombie_squad" 1..4) fight together, each with his own points, weapons and perks. With
## a squad, a fighter whose health runs out goes DOWN instead of ending the run: he lies there for
## BLEED_TIME seconds, and a teammate who stays within REVIVE_RANGE of him for REVIVE_TIME seconds
## (half that with Second Wind, Z7)
## gets him back up with half his health (his perks are gone, as in Black Ops). Left too long he
## bleeds out and sits the round out; he comes back at the start of the next round with the start
## kit (his points stay). The run ends when nobody is left standing. Solo plays as before (Second
## Wind, then the end).
## N2 LAN: the squad is the room's players (and bots); on a player's machine the host's snapshots set
## everyone's state (net_apply) and the notes come from what changed.

signal changed                 # someone went down, got up, bled out or came back (HUD)
signal note(text: String)      # the same, as a line for the HUD ("ROOK IS DOWN")

const BLEED_TIME := 30.0
const REVIVE_TIME := 3.0
const REVIVE_RANGE := 1.9
const REVIVE_HP := 0.5
const QUICK_REVIVE := 2.0      # Z7: Second Wind also revives teammates this much faster (Quick Revive)
const NAMES := ["Rook", "Vega", "Mako", "Juno", "Kilo", "Nova", "Bishop", "Rex"]

var zm
var members: Array = []        # Actors, the player first
var info := {}                 # actor -> {points, down, bleed, revive, by, out, kills, downs}

func setup(mode) -> void:
	zm = mode

func add(a, pts: int) -> void:
	members.append(a)
	info[a] = {"points": pts, "down": false, "bleed": 0.0, "revive": 0.0, "by": null, "out": false,
		"kills": 0, "downs": 0, "revives": 0, "heads": 0, "knife": 0, "earned": 0}

func size() -> int:
	return members.size()

func is_member(a) -> bool:
	return a != null and info.has(a)

## A person plays this member: this machine's player, or another LAN player (N2).
static func is_human(a) -> bool:
	return a.is_player or int(a.get_meta("net_peer", 0)) != 0

func is_bot(a) -> bool:
	return info.has(a) and not is_human(a)

func bots() -> Array:
	return members.filter(func(a): return not is_human(a))

## Everyone but this machine's player (the HUD's squad list).
func mates() -> Array:
	return members.filter(func(a): return a != zm.player)

## Standing and fighting (not down, not bled out).
func up() -> Array:
	return members.filter(func(a): return is_instance_valid(a) and a.alive)

func is_down(a) -> bool:
	return info.has(a) and info[a].down

func is_out(a) -> bool:
	return info.has(a) and info[a].out

func downed() -> Array:
	return members.filter(func(a): return info[a].down)

## A member's health ran out (Second Wind already ruled out). False: nobody is left standing.
func go_down(a) -> bool:
	var s: Dictionary = info[a]
	s.down = true
	s.bleed = BLEED_TIME
	s.revive = 0.0
	s.by = null
	s.downs += 1
	changed.emit()
	var left := not up().is_empty()
	if left: note.emit("YOU ARE DOWN" if a.is_player else "%s IS DOWN" % a.display_name.to_upper())
	return left

## The bleed clocks and the revives (every frame while the run is on).
func tick(delta: float) -> void:
	for a in members:
		var s: Dictionary = info[a]
		if not s.down: continue
		var r = reviver(a)
		if r != null:
			s.by = r
			s.revive += delta * revive_rate(r)
			if s.revive >= REVIVE_TIME: revive(a, r)
			continue
		s.by = null
		s.revive = maxf(0.0, s.revive - delta * 2.0)
		s.bleed -= delta
		if s.bleed <= 0.0: bleed_out(a)

## How fast `r` revives a teammate: x2 with Second Wind (Z7, like Black Ops' Quick Revive).
func revive_rate(r) -> float:
	return QUICK_REVIVE if zm and zm.stations and zm.stations.has_perk("second_wind", r) else 1.0

## The teammate reviving `a`: a standing one within reach (a bot only once it has stopped there).
func reviver(a):
	var best = null
	var best_d := REVIVE_RANGE
	for o in up():
		if not is_human(o) and not o.has_meta("z_reviving"): continue
		if not is_human(o) and o.get_meta("z_reviving") != a: continue
		var off: Vector3 = o.global_position - a.global_position
		var d := Vector2(off.x, off.z).length()
		if d < best_d and absf(off.y) < 1.6: best = o; best_d = d
	return best

func revive(a, by = null) -> void:
	var s: Dictionary = info[a]
	s.down = false
	s.revive = 0.0
	s.by = null
	if by != null and info.has(by): info[by].revives += 1
	a.spawn_at(Transform3D(Basis(Vector3.UP, a.aim_yaw), a.global_position))
	zm.net_spawned(a)
	if zm.stations: zm.stations.apply_perks(false, a)
	a.hp = a.max_hp * REVIVE_HP
	a.invuln = 1.5
	changed.emit()
	note.emit(_revived_line(a, by))

func bleed_out(a) -> void:
	var s: Dictionary = info[a]
	s.down = false
	s.out = true
	changed.emit()
	note.emit("YOU BLED OUT" if a.is_player else "%s BLED OUT" % a.display_name.to_upper())

## Round start: the bled-out ones are back next to a teammate who is up, with the start kit.
func return_out() -> void:
	var standing := up()
	if standing.is_empty(): return
	for a in members:
		var s: Dictionary = info[a]
		if not s.out: continue
		var near = standing[randi() % standing.size()]
		s.out = false
		zm.place_near(a, near.global_position)
		zm.net_spawned(a)
		zm.ARS.start_kit(a)
		zm.send("kit", [a.net_index])
		if zm.stations: zm.stations.apply_perks(false, a)
		changed.emit()
		note.emit("YOU ARE BACK" if a.is_player else "%s IS BACK" % a.display_name.to_upper())

func _revived_line(a, by) -> String:
	var who: String = "SOMEONE" if by == null else ("YOU" if by.is_player else by.display_name.to_upper())
	if a.is_player: return "%s REVIVED YOU" % who
	return "%s REVIVED %s" % [who, a.display_name.to_upper()]

## N2, a player's machine: member `a` as the host's snapshot has him [points, down, bleed, revive,
## by, out] (by: who is reviving him); a change makes the same note the host's squad made.
func net_apply(a, e: Array, by) -> void:
	var s: Dictionary = info[a]
	var down := bool(e[1])
	var out := bool(e[5])
	var was_down: bool = s.down
	var was_out: bool = s.out
	var was_by = s.by
	if a != zm.player: s.points = int(e[0])
	s.down = down
	s.bleed = float(e[2])
	s.revive = float(e[3])
	s.by = by
	s.out = out
	if down and not was_down:
		s.downs += 1
		changed.emit()
		note.emit("YOU ARE DOWN" if a == zm.player else "%s IS DOWN" % a.display_name.to_upper())
	elif was_down and not down and not out:
		changed.emit()
		note.emit(_revived_line_net(a, was_by))
	elif out and not was_out:
		changed.emit()
		note.emit("YOU BLED OUT" if a == zm.player else "%s BLED OUT" % a.display_name.to_upper())
	elif was_out and not out:
		changed.emit()
		note.emit("YOU ARE BACK" if a == zm.player else "%s IS BACK" % a.display_name.to_upper())

func _revived_line_net(a, by) -> String:
	var who: String = "SOMEONE" if by == null else ("YOU" if by == zm.player else by.display_name.to_upper())
	if a == zm.player: return "%s REVIVED YOU" % who
	return "%s REVIVED %s" % [who, a.display_name.to_upper()]

## A free name for a bot.
static func bot_name(i: int) -> String:
	return NAMES[i % NAMES.size()]
