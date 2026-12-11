class_name Economy
extends RefCounted
## Currencies. The "currencies" registry (GameRegistries) holds the game's three ("gold",
## "crystal", "obsidian": fields of the profile) and the ones mods add ("<mod>:<id>", kept in the
## player's save, Profile.mod_wallet). Every currency is read and changed the same way, through
## api.economy; gold the game pays as a reward goes through the same hook (economy.gain).
##
## A currency entry: {name, color "#rrggbb", start (amount a new player has, default 0),
## max (cap, default none), icon (image path)}. The game's: {..., "field": "<Profile var>"}.

const BASE := {
	"gold": {"name": "Gold", "color": "#ffd24a", "field": "gold"},
	"crystal": {"name": "Crystal", "color": "#6ad8ff", "field": "crystal"},
	"obsidian": {"name": "Obsidian", "color": "#b07aff", "field": "obsidian"},
}
static var table := BASE.duplicate(true)

static func _profile() -> Node:
	var t := Engine.get_main_loop() as SceneTree
	return t.root.get_node_or_null("Profile") if t else null

static func exists(id: String) -> bool:
	return table.has(id)

static func balance(id: String) -> int:
	var p := _profile()
	if p == null or not table.has(id): return 0
	var f := str(table[id].get("field", ""))
	if f != "": return int(p.get(f))
	return int(p.mod_wallet.get(id, int(table[id].get("start", 0))))

## An amount about to be gained, after the hook economy.gain (the game's own rewards pass here too).
static func gained(id: String, amount: int, reason := "") -> int:
	if amount <= 0 or not GameMods.m().hooks.active("economy.gain"): return amount
	return maxi(0, int(GameMods.m().hooks.modify("economy.gain", amount, {"currency": id, "amount": amount, "reason": reason})))

## Adds (or, negative, takes) an amount; capped at the currency's max and never below 0. Returns
## the new balance. `reason` reaches the hook and the event (e.g. "kill", "wave", "shop").
static func add(id: String, amount: int, reason := "") -> int:
	var p := _profile()
	if p == null or not table.has(id) or amount == 0: return balance(id)
	if amount > 0: amount = gained(id, amount, reason)
	var v := maxi(0, balance(id) + amount)
	if table[id].has("max"): v = mini(v, int(table[id].max))
	_store(p, id, v)
	_changed(id, amount, v, reason)
	return v

## Takes `amount` if the player has it. False (nothing taken) otherwise.
static func spend(id: String, amount: int, reason := "") -> bool:
	if amount < 0 or balance(id) < amount: return false
	var p := _profile()
	if p == null: return false
	_store(p, id, balance(id) - amount)
	_changed(id, -amount, balance(id), reason)
	return true

## Sets a balance outright (a mode's own match money starts at 0, a reset).
static func set_balance(id: String, value: int, reason := "") -> void:
	var p := _profile()
	if p == null or not table.has(id): return
	var before := balance(id)
	_store(p, id, maxi(0, value))
	_changed(id, balance(id) - before, balance(id), reason)

static func _store(p: Node, id: String, v: int) -> void:
	var f := str(table[id].get("field", ""))
	if f != "": p.set(f, v)
	else: p.mod_wallet[id] = v

static func _changed(id: String, amount: int, v: int, reason: String) -> void:
	var p := _profile()
	if p: p._save_changed()
	if GameMods.m().events.has_listeners("economy.changed"):
		GameMods.m().events.emit("economy.changed", {"currency": id, "amount": amount, "balance": v, "reason": reason})
