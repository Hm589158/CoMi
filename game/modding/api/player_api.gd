class_name PlayerAPI
extends RefCounted
## api.player: the player's profile (persistent) and, during a match, the player's fighter.
## Changes go through the game's own save (Profile), like any reward.

func name() -> String: return Profile.player_name
func level() -> int: return Profile.level
func exp() -> int: return Profile.exp
func exp_to_next() -> int: return Profile.exp_to_next()
func gold() -> int: return Profile.gold
func crystal() -> int: return Profile.crystal
func obsidian() -> int: return Profile.obsidian
## {kills, deaths, wins, matches} over the player's whole career.
func career() -> Dictionary:
	return {"kills": Profile.kills, "deaths": Profile.deaths, "wins": Profile.wins, "matches": Profile.matches}

## Pays gold and/or experience (level-ups included, hook progression.exp_gain applies). Returns the
## levels gained.
func reward(gold_amount: int, exp_amount := 0) -> int:
	return Profile.add_reward(maxi(0, gold_amount), maxi(0, exp_amount))

func add_crystal(n: int) -> void:
	Profile.crystal = maxi(0, Profile.crystal + n)
	Profile._save_changed()

## Takes gold if the player has enough. False (nothing taken) otherwise.
func spend_gold(n: int) -> bool:
	if n < 0 or Profile.gold < n: return false
	Profile.gold -= n
	Profile._save_changed()
	return true

## The player's fighter in the current match (an Actor), or null.
func actor() -> Actor:
	var m := Mods.api.world.current_match()
	return m.player if m and is_instance_valid(m.player) else null
