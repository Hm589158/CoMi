class_name ProgressionAPI
extends RefCounted
## api.progression: a mod's own progression, saved with the profile. Tracks ("tracks" registry:
## {name, levels: [exp to reach level 2, 3, ...] or step, max_level}) level up with exp; counters
## count anything; achievements ("achievements" registry: {name, desc, counter, goal, reward:
## {currency: n}}) unlock by hand or when their counter reaches the goal, and pay their reward.
## Events progression.level_up {track, level}, achievement.unlocked {id}. The player's own level
## and exp: api.player.

func tracks() -> Array: return Progression.tracks.keys()
func exp(track: String) -> int: return Progression.exp_of(track)
func level(track: String) -> int: return Progression.level_of(track)
## The exp from level `lv` to level `lv` + 1 (0: the last level).
func exp_for(track: String, lv: int) -> int: return Progression.exp_for(track, lv)
## Adds exp; returns the levels gained (event progression.level_up when > 0).
func add_exp(track: String, amount: int) -> int: return Progression.add_exp(track, amount)

func counter(name: String) -> int: return Progression.counter(name)
## Adds `n` to a counter (achievements that watch it may unlock); returns the new value.
func count(name: String, n := 1) -> int: return Progression.count(name, n)

func achievements() -> Array: return Progression.achievements.keys()
func unlocked(id: String) -> bool: return Progression.unlocked(id)
func unlock(id: String) -> bool: return Progression.unlock(id)
