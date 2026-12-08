extends RefCounted
## G25 Zombies (Z3): the kinds of zombie. Every pooled zombie can rise as any kind; ZombieMode
## picks it for each spawn (pick) and Zombie.apply_kind sets its stats, size and skin tint.
##   walker    the common dead: walks, from round 3 more and more of them run (runner_share)
##   sprinter  lean and fast, weak: sprints from round 4
##   exploder  glowing orange, swollen: runs at the player, stops, hisses and blows up (also when
##             killed); its blast kills the zombies around it too, so shooting it in a crowd pays
##   brute     big and slow, hard to kill, hits twice as hard and does not flinch
##   boss      the BEHEMOTH, on every fifth round: huge, a health bar on the HUD, charges at the
##             player and slams the ground around it; not killed by Insta-Kill or the Nuke
## All numbers are inventions (README_AR G25 Z3: assumptions).

const KINDS := {
	"walker": {"hp": 1.0, "dmg": 1.0, "size": 1.0, "tint": Color(1, 1, 1), "bonus": 0},
	"sprinter": {"hp": 0.6, "dmg": 0.75, "size": 0.93, "tint": Color(0.78, 1.0, 0.86), "bonus": 20},
	"exploder": {"hp": 0.7, "dmg": 0.0, "size": 1.06, "tint": Color(1.45, 0.78, 0.42), "bonus": 40},
	"brute": {"hp": 3.5, "dmg": 1.8, "size": 1.32, "tint": Color(0.8, 0.58, 0.52), "bonus": 140},
	"boss": {"hp": 0.0, "dmg": 2.2, "size": 1.75, "tint": Color(0.92, 0.6, 1.2), "bonus": 1000},
	"overlord": {"hp": 0.0, "dmg": 1.0, "size": 2.5, "tint": Color(1, 1, 1), "bonus": 5000},
}

const BOSS_NAME := "BEHEMOTH"
## Z9: THE OVERLORD (game/zombies/overlord.gd), the final boss: it comes once a run, in round
## OVERLORD_ROUND instead of the BEHEMOTHs, with OVERLORD_HP x a BEHEMOTH's health.
const OVERLORD_NAME := "THE OVERLORD"
const OVERLORD_ROUND := 20
const OVERLORD_HP := 6.0
const HIT_CAP := 0.8            # Z6: no zombie hit takes more than this share of a fighter's health
const BOSS_EVERY := 5           # boss rounds: 5, 10, 15, ...
const BOSS_AFTER := 0.3         # it rises once this share of the round has risen

## Exploder: primes this close to the player, blows up PRIME_TIME later.
const PRIME_RANGE := 2.3
const PRIME_TIME := 0.85
const BLAST_RADIUS := 4.2
const BLAST_PLAYER := 0.5       # of the player's max health at the centre, half at the edge
const BLAST_ZOMBIES := 2.5      # x the round's walker health to every zombie in the blast

## Boss: charge and slam.
const CHARGE_MIN := 5.0
const CHARGE_MAX := 16.0
const CHARGE_COOL := 7.5
const CHARGE_WINDUP := 0.7
const CHARGE_SPEED := 10.0
const CHARGE_TIME := 1.5
const CHARGE_DMG := 1.3         # x its claw damage
const SLAM_RADIUS := 3.3

## A walker's health in round r: +100 a round up to round 9 (150 -> 950), then x1.1 a round, like
## Black Ops (ZombieMode.round_hp).
static func walker_hp(r: int) -> float:
	if r < 10: return 150.0 + 100.0 * (r - 1)
	return 950.0 * pow(1.1, r - 9)

## Health of a boss in round r: 8 walkers plus 1500 (5900 at round 5, 9860 at 10).
static func boss_hp(r: int) -> float:
	return 8.0 * walker_hp(r) + 1500.0

static func overlord_hp(r: int) -> float:
	return boss_hp(r) * OVERLORD_HP

static func is_boss_round(r: int) -> bool:
	return r >= BOSS_EVERY and r % BOSS_EVERY == 0

## Bosses in a boss round: one, two from round 20.
static func boss_count(r: int) -> int:
	return (1 + int(r >= 20)) if is_boss_round(r) else 0

## Chance of each special kind in round r (the rest are walkers).
static func share(kind: String, r: int) -> float:
	match kind:
		"sprinter": return 0.0 if r < 4 else minf(0.06 + 0.012 * (r - 4), 0.16)
		"exploder": return 0.0 if r < 5 else minf(0.05 + 0.01 * (r - 5), 0.12)
		"brute": return 0.0 if r < 6 else minf(0.04 + 0.008 * (r - 6), 0.1)
	return 0.0

## Most of a kind on the map at once (the crowd stays readable, and an exploder chain stays short).
static func cap(kind: String, r: int) -> int:
	match kind:
		"exploder": return 3
		"brute": return 1 + int(r >= 12) + int(r >= 18)
	return 99

## The kind of the next walking dead (not a boss): `alive` counts the kinds on the map.
static func pick(r: int, alive: Dictionary) -> String:
	var x := randf()
	for k in ["brute", "exploder", "sprinter"]:
		var s := share(k, r)
		if x < s and int(alive.get(k, 0)) < cap(k, r): return k
		x -= s
	return "walker"

