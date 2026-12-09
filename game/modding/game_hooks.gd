class_name GameHooks
extends RefCounted
## The catalogue of CoMI's hook points and events: names, arguments, values and docs. It is the
## single source for the declarations the game makes at start (`declare_all`) and for the generated
## reference (sdk/docs/api/hooks.md, sdk/api). Every name here is part of the public modding API
## (API_VERSION in mods.gd): a name or argument is never removed or changed within a major version.
##
## Host code calls a hook point only when a mod uses it:
##   if Mods.hooks.active("combat.damage_taken"): amount = ...
## so the game pays one dictionary lookup per call site when no mod is loaded.

## name -> {cancellable, doc, args: {arg: doc}, value: doc}
const POINTS := {
	"combat.damage_taken": {"cancellable": true,
		"doc": "An actor is about to lose health or shield from a hit, after the game's own reductions (talents, cloak, suits). BEFORE may cancel the hit; MODIFY changes the damage.",
		"args": {"target": "Actor hit", "attacker": "Actor or null (falls, the world)", "amount": "float, damage after reductions",
			"headshot": "bool", "weapon": "String weapon id (\"\" for none)", "pierce": "bool, goes past the shield", "explode": "bool, splash damage"},
		"value": "float damage to apply (0 or less: no damage)"},
	"combat.damage_dealt": {"cancellable": false,
		"doc": "An actor's outgoing damage for one hit, after critical hits and its damage multipliers, before the target's reductions.",
		"args": {"attacker": "Actor", "base": "float weapon damage", "crit_mul": "float (1 = no critical hit)"},
		"value": "float damage"},
	"actor.max_hp": {"cancellable": false,
		"doc": "An actor's maximum health when it is equipped (spawn, avatar change).",
		"args": {"actor": "Actor", "avatar": "String avatar id", "is_player": "bool"},
		"value": "float max health"},
	"actor.max_shield": {"cancellable": false,
		"doc": "An actor's maximum shield when it is equipped.",
		"args": {"actor": "Actor", "avatar": "String avatar id", "is_player": "bool"},
		"value": "float max shield"},
	"actor.speed": {"cancellable": false,
		"doc": "An actor's walking speed, asked every physics frame: keep handlers cheap.",
		"args": {"actor": "Actor"},
		"value": "float metres a second"},
	"weapon.stats": {"cancellable": false,
		"doc": "A weapon's data when an actor takes it (a copy: changes affect only this weapon instance).",
		"args": {"weapon": "Weapon", "id": "String weapon id", "actor": "Actor owner"},
		"value": "Dictionary, the weapon's WEAPONS row (copy)"},
	"match.bot_spawn": {"cancellable": true,
		"doc": "The match is about to add a bot. BEFORE may cancel it or change its team, name, avatar and weapons in args.",
		"args": {"team": "int", "name": "String", "avatar": "String avatar id", "weapon": "String weapon id", "secondary": "String weapon id", "mode": "String mode name"},
		"value": "unused (BEFORE only)"},
	"match.rewards": {"cancellable": false,
		"doc": "The rewards of a finished match, before they are paid to the player.",
		"args": {"mode": "String mode name", "kills": "int", "deaths": "int", "won": "bool", "score": "int"},
		"value": "Dictionary {gold: int, exp: int, crystal: int}"},
	"progression.exp_gain": {"cancellable": false,
		"doc": "Experience the player is about to receive (match end, tasks, shooting range).",
		"args": {"source": "String: match, task, train, zombies", "amount": "int"},
		"value": "int experience"},
	"shop.price": {"cancellable": false,
		"doc": "The price of buying (level 0) or upgrading an item in the shop.",
		"args": {"id": "String item id", "level": "int current level (0 = not owned)"},
		"value": "Array [gold, crystal] or [gold, crystal, obsidian]"},
}

## name -> {doc, payload: {key: doc}}
const EVENTS := {
	"mods.loaded": {"doc": "Every mod has been loaded (before the first scene).", "payload": {"active": "Array of mod ids in load order"}},
	"game.ready": {"doc": "Every mod's _mod_ready ran; the first scene is up.", "payload": {}},
	"mods.applied": {"doc": "Mod changes were applied in this session (Mods.apply_changes: every mod was shut down and loaded again; a mod that just loaded hears it too).", "payload": {"active": "Array of active mod ids", "added": "Array of ids turned on", "removed": "Array of ids turned off or uninstalled", "updated": "Array of ids whose version changed", "failed": "Array of ids that newly could not load (on, but failed, blocked or invalid)", "ok": "bool"}},
	"screen.opened": {"doc": "A menu screen was opened.", "payload": {"screen": "String: lobby, shop, options, ...", "node": "the screen's root Node"}},
	"match.started": {"doc": "A match began (fighters spawned).", "payload": {"mode": "String", "map": "String map id", "match": "the match Node"}},
	"match.ended": {"doc": "A match finished; rewards are paid.", "payload": {"mode": "String", "map": "String", "result": "Dictionary (won, kills, deaths, rewards, ...)"}},
	"actor.spawned": {"doc": "An actor (player or bot) spawned or respawned.", "payload": {"actor": "Actor", "is_player": "bool", "team": "int"}},
	"actor.damaged": {"doc": "An actor lost health or shield.", "payload": {"actor": "Actor", "amount": "float", "attacker": "Actor or null", "headshot": "bool"}},
	"actor.died": {"doc": "An actor died.", "payload": {"actor": "Actor", "killer": "Actor or null", "weapon": "String", "headshot": "bool"}},
	"weapon.fired": {"doc": "An actor fired its weapon (once a shot; keep listeners cheap).", "payload": {"actor": "Actor", "weapon": "String weapon id"}},
	"player.level_up": {"doc": "The player gained levels.", "payload": {"level": "int new level", "gained": "int"}},
	"profile.changed": {"doc": "The player's profile was saved after a change (gold, items, levels).", "payload": {}},
}

static func declare_all(hooks: ModHookBus, events: ModEventBus) -> void:
	for n in POINTS:
		var p: Dictionary = POINTS[n]
		hooks.declare(n, bool(p.cancellable), str(p.doc), p.args, str(p.value))
	for n in EVENTS:
		events.declare(n, str(EVENTS[n].doc), EVENTS[n].payload)
