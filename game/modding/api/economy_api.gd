class_name EconomyAPI
extends RefCounted
## api.economy: currencies (the "currencies" registry). The game's gold, crystal and obsidian live
## in the profile; a mod's currencies ({name, color, start, max, icon}) are saved with it too. Every
## gain goes through hook economy.gain (modify: the amount; args currency, amount, reason), so a mod can double
## the gold of a weekend or tax a currency; event economy.changed {currency, amount, balance, reason}.

func currencies() -> Array: return Economy.table.keys()
func info(id: String) -> Dictionary: return (Economy.table.get(id, {}) as Dictionary).duplicate(true)
func balance(id: String) -> int: return Economy.balance(id)
## Adds `amount` (through hook economy.gain); returns what was added.
func add(id: String, amount: int, reason := "mod") -> int: return Economy.add(id, amount, reason)
## Takes `amount` when the balance has it.
func spend(id: String, amount: int, reason := "mod") -> bool: return Economy.spend(id, amount, reason)
func can_afford(id: String, amount: int) -> bool: return Economy.balance(id) >= amount
func set_balance(id: String, value: int, reason := "mod") -> void: Economy.set_balance(id, value, reason)
