# Modding guide

For Call of Mini Infinity (Godot port) 0.19+, modding API 1.x. The reference for every name
below is in [docs/api/](docs/api/); this guide explains how the pieces fit.

## 1. What a mod is

A folder (or a `.zip` / `.pck`) with a `mod.json` at its root. The game finds mods in two places:

- `res://mods/<id>/`: mods built into the game (the game ships none now; Zombies is a Workshop mod);
- `user://mods/`: the player's mods, put there by **MAP > MODS > IMPORT** (the MODS card beside BASE on the main map). On a PC `user://` is
  `%APPDATA%\Godot\app_userdata\Call of Mini Infinity (Godot Port)\` (Windows) or
  `~/.local/share/godot/app_userdata/Call of Mini Infinity (Godot Port)/` (Linux); on Android it is
  private to the app, so mods are imported with the system file picker (no root needed).

While you work, point the game at your SDK folder: `godot --path <game> -- --mods-dir=<sdk>/mods`.

Working mods to copy from are in [examples/](examples/): `neon_arsenal` (content),
`neon_arsenal_plus` (a dependency), `vampire_rules` (a play mode), `hardcore` (combat rules),
`streak_hud` (an overlay) and `veteran_ranks` (progression with a save migration); the game's
test `tools/modding_examples_test.gd` installs and plays every one of them. The platform's
reference mods (§9) go further: a library, Shadow Army, Nemesis, Tower Defense and a total conversion.

### Levels

| `type` | What it may contain | Runs code | Player must trust it |
|---|---|---|---|
| `data` | JSON (and text) changing the game's tables | no | no |
| `content` | data + assets: images, sounds, glTF models, text scenes/resources without scripts | no | no |
| `script` | content + GDScript | yes | **yes** |
| `overhaul` | a script mod that adds or replaces whole systems (a play mode) | yes | yes |
| `total_conversion` | an overhaul that takes over the menus (see §8) | yes | yes |

**There is no sandbox for GDScript.** A script mod the player trusted can do anything the game can
(read and write files, open links). The game never loads code from a data or content mod, never
loads native libraries from any mod, and asks the player again when a trusted mod's files change.
Say plainly in your description what your mod does.

## 2. mod.json

```json
{
  "id": "laser_pack",            "name": "Laser Pack",       "version": "1.2.0",
  "type": "data",                "game_version": ">=0.19",   "api_version": "^1",
  "description": "...",          "authors": ["you"],         "license": "CC0-1.0",
  "data": ["content.json"],      "entry": "main.gd",
  "dependencies": {"other_mod": "^2.1"},   "optional_dependencies": {"nice_to_have": "*"},
  "conflicts": {"rival_mod": "<3"},        "load_after": ["x"], "load_before": ["y"], "priority": 0,
  "replaces": ["main_menu"],     "network": "content",       "save_version": 1,
  "settings": [{"key": "power", "type": "float", "default": 1.0, "min": 0.5, "max": 3, "label": "Power"}]
}
```

- `id`: lowercase letters, digits and `_`, 2-64 characters, starting with a letter. It is also the
  namespace of everything the mod adds (`laser_pack:laser`).
- Versions are [semantic versions](https://semver.org); ranges: `^1.2` (>=1.2.0 <2.0.0), `~1.2`,
  `>=1.0 <2`, `1.x`, `*`.
- `network`: `content` (default: everyone in a LAN room needs the same version), `client` (only
  on this machine: a HUD, sounds), `mode` (needed only in rooms playing the mod's mode).
- `settings` types: `bool`, `int`, `float`, `string`, `enum` (`options`), `color` (`"#rrggbbaa"`).
  The player changes them in the Mod Manager; you read `ctx.setting(key)`.

The full list is in [docs/api/manifest.md](docs/api/manifest.md). The Mod Creator's **Save
mod.json** and the CLI's `manifest` command fill and check it for you.

## 3. Data mods

`"data": ["content.json"]` lists JSON files applied in order when the mod loads:

```json
[
  {"registry": "weapons",
   "entries":   {"laser": {"base": "weapon_005", "TextName": "LASER RIFLE", "AttrDMG": 77}},
   "patches":   {"weapon_001": {"AttrRPM": 520}},
   "overrides": {},
   "removes":   []},
  {"registry": "maps",
   "entries": {"arena": {"name": "Laser Arena", "modes": ["tdm"], "scene": "res://Assets/Scenes/CoMHalo_Map010_Net.scn",
                          "base_map": "Map010_Net", "art": "loading_d"}}}
]
```

- `entries` are new, in your namespace (`laser_pack:laser`). Weapons and avatars start from an
  original row (`base`, default `weapon_001` / `epuip_002`) and change only what you give.
- `patches` merge fields into an existing entry; `overrides` replace it; `removes` hide it.
- Two mods patching the same field: the later in load order wins, and the Mod Manager lists the
  conflict. Everything is undone when the mod is turned off.

Registries and their fields: [docs/api/registries.md](docs/api/registries.md) (weapons, avatars,
skills, talents, professions, hero_skills, props, explosions, tasks, play_modes, modes, maps, levels).

## 4. Content mods (assets)

Two ways to ship your own files:

- **Flat `.zip`**: raw files beside mod.json. The game reads png/jpg/webp/svg, ogg/wav/mp3 and
  glb/gltf as they are, through `ctx.load_resource("icon.png")` (script mods) or paths in data.
- **Pack (`.pck`, or a `.zip` exported as a pack)**: the SDK imports your assets (open the project
  once, or `godot --path sdk --import`) and **Export .pck** packs them with their imported versions.
  The game mounts the pack at `res://mods/<id>/`. Use a pack for scenes (`.tscn`), materials
  (`.tres`) and anything that needs Godot's import.

In a content mod, scenes and resources must not carry scripts (the game refuses them), and binary
`.scn` / `.res` files are refused because they cannot be checked: save as `.tscn` / `.tres`.

Never ship assets extracted from the original game: refer to them by `res://` path
([LICENSING.md](LICENSING.md)).

## 5. Script mods

`"entry": "main.gd"`. The game makes one instance of it (a `RefCounted`, or a `Node` placed under
the mod manager) and calls:

| | |
|---|---|
| `_mod_init(ctx: ModContext)` | register content, hooks and listeners. The player's profile is **not loaded yet**. |
| `_mod_ready()` | every mod is up. |
| `_mod_setting_changed(key, value)` | the player changed a setting. |
| `_mod_shutdown()` | the game is closing / the mod is turned off: save what you need. |

For anything that needs the profile, wait for the `game.ready` event.

### Hooks: take part in the game's operations

```gdscript
ctx.modify("combat.damage_dealt", func(v: float, a: Dictionary) -> float:
	return v * 1.5 if a.attacker.is_player else v)
ctx.before("combat.damage_taken", func(a: Dictionary): if a.headshot: a.cancel = true)   # cancellable points only
ctx.modify("shop.price", func(p, a): return [1, 0], 0, func(a): return a.id == "laser_pack:laser")   # with a condition
```

Phases run BEFORE (may cancel), REPLACE (one replacer computes the value), MODIFY (a chain), AFTER
(observe). Order: higher `priority` first, then load order. A modifier must return a value of the
same type; anything else is ignored and counted against your mod. Hook points and their arguments:
[docs/api/hooks.md](docs/api/hooks.md). Hot points (`actor.speed`, every physics frame) need cheap
handlers.

### Events: hear what happens

```gdscript
ctx.on("actor.died", func(p): if p.killer == ctx.api.player.actor(): ctx.api.ui.notify("+1"))
ctx.emit("my_mod.boss_down", {"round": 20})   # your own events start with your id
```

[docs/api/events.md](docs/api/events.md).

### The API (`ctx.api`)

`game, player, combat, entity, world, inventory, skills, stats, quest, ui, save, audio, input,
content`, and since 1.1 `factions, ai, status, abilities, movement, weapons, economy, progression,
net, systems` (§9): [docs/api/api.md](docs/api/api.md). Within API 1.x these only grow. The game's own
scripts (`game/...`) are **not** part of the API: using them works but may break in any update.

### Your own save data

```gdscript
ctx.save.save_slot({"deaths": deaths}, "state")
var st := ctx.save.load_slot("state", {})
ctx.save.add_migration(1, func(d): d["deaths"] = d.get("died", 0); return d)   # when save_version goes 1 -> 2
```

It lives in `user://mod_data/<id>/`, with backups, and is **kept** when the mod is turned off or
removed. Data written by a newer version of your mod is opened read-only by an older one.

### The player's save

Items your mod adds (`laser_pack:laser`) are saved by id in the player's profile. When your mod is
missing, the game **parks** them (keeps them aside, slots fall back to the starter items) and gives
them back when the mod returns. Nothing is deleted.

### Rules for code

- Load your other scripts with `preload("res://mods/<id>/x.gd")` or `load(ctx.path("x.gd"))`:
  a mod cannot add global `class_name`s (the SDK warns).
- Add nodes with `ctx.add_node(node)` (removed for you) and overlays with `api.ui.add_overlay(ctx, control)`.
- Input: `api.input.add_action(ctx, "boost", [api.input.key(KEY_G)])` makes `"<id>.boost"`.
- Errors are charged to your mod (see its LOG in the Mod Manager). After 100 errors in one run its
  hooks and listeners are switched off until the mods are applied again (APPLY) or the game restarts.

## 6. Play modes (overhaul)

```gdscript
func _mod_init(c: ModContext) -> void:
	c.register("modes", "mode", {"name": "Vampire Deathmatch", "controller": c.path("mode.gd"),
		"desc": "Every kill heals the killer.", "lan": false})
```

A mode without a `layout` is a **rules mode**: it plays on the deathmatch maps with the deathmatch
flow (teams, bots, kill limit, rewards). The match adds your controller (a `Node`) and calls
`setup(match) -> bool`; it changes the rules through hooks, events and the API. The lobby offers
rules modes on the **Fight for Cash** card (several: tap the picture to switch). Rules modes are
single-player for now (not in LAN rooms). Zombies (`comi_zombies`) is a full mode with its own map
layouts, controller and bot brain, built as a mod: read it for a large example (its source is in
[CoMI-Mod-Registry](https://github.com/Hm589158/CoMI-Mod-Registry/tree/main/sources/comi_zombies)).

## 7. Dependencies, conflicts, order

- A **dependency** must be installed, enabled, in range and loadable, or your mod is blocked with
  the reason. **Optional** dependencies only order the load (your mod loads after them if present).
- **Conflicts** (either side may declare them) and two mods with the same `replaces` entry cannot
  load together: the one later in the player's order is blocked.
- A cycle of dependencies blocks every mod in it.
- Order: dependencies first, then the player's order (UP / DOWN in the Mod Manager), then higher
  `priority`, then id. `load_after` / `load_before` add soft rules. The order is the same on every machine.
- `"game_version"` / `"api_version"` outside the game's versions: the mod is refused with the reason.

## 8. Total conversions

A `total_conversion` keeps the game's engine (fighters, weapons, maps, net code) and replaces what
the player sees and plays. Start from the **total_conversion** template:

- **Main menu**: override the `screens` entry `lobby` with your screen
  (`{"registry": "screens", "overrides": {"lobby": {"script": "./screens/menu.gd"}}}`). Every way back
  to the menu (end screen, pause, back buttons) then leads to it. A screen is a scene (`scene`) or a
  `Control` script built in code (`script`: works from a folder or zip without a pack). Add screens of
  your own (`my_tc:armory`) and open them with `api.game.goto("my_tc:armory")`. Start a match from
  your menu with `api.world.start_match(mode, map, {bots_per_team, kill_limit, time_limit})`.
- **Rules**: your own mode (`modes`, with `time_limit`, `kill_limit`, `bots`, `respawn`), factions,
  bot brains, currencies, effects, abilities (§9).
- **Systems**: switch off what you do not want: `ctx.disable("comi.tasks")`, `comi.daily_missions`,
  `comi.killstreak_voice`, `comi.bot_form`, `comi.kill_feed`, `comi.match_music`, `comi.bots`,
  `comi.respawn` ([docs/api/services.md](docs/api/services.md)).
- Declare `"replaces": ["lobby"]` so that two conversions never load together.
- The Mod Manager, the Workshop and the loading screen cannot be replaced: give your menu a MODS
  button (`api.game.goto("mods")`). Turning the mod off gives the player the original game back.
  Base content can be hidden with `remove` in data, and is restored when the mod is turned off.

## 9. The platform: systems, services and extension points (API 1.1)

Everything below is undone when the mod shuts down, and the game's own content goes through the same
registries, hooks and services as yours.

**Services between mods.** A mod offers an object under a name and others use it:

```json
"provides": {"waves.spawner": "1.2.0"}           // the library's mod.json
"services": {"waves.spawner": "^1.2"}            // a user's mod.json ("optional_services": soft)
```
```gdscript
ctx.provide("waves.spawner", spawner)            // the library
var sp = ctx.service("waves.spawner", "^1")      // a user (null when missing / off / out of range)
ctx.when_service("waves.spawner", func(sp): ...) // optional integration
ctx.replace_service("comi.bot_brain", "my_mod:guard")   // put your implementation over one
```
Look a service up when you use it (`ctx.service`), and do not keep it in a variable: its provider
can be turned off while your mod runs, and a kept one would point at a stopped mod. `when_service`
is for work to do once it appears (registering your entries in its registry). A service object and
its mod's script often point at each other; let go in `_mod_shutdown` (`service.lib = null`) so the
two are freed when the mod stops or is reloaded.
The resolver loads providers first, blocks a mod whose required service is missing or out of range
and refuses two providers of one name. A library also declares **its own** hook points
(`ctx.declare_hook("wave_size")` → `waves.wave_size`), events (`ctx.declare_event`) and registries
(`ctx.create_registry("spawn_tables")`); other mods use them exactly like the game's. Template:
**library**.

**Game systems** are switches (`ctx.disable(name)`, `api.systems`); a system stays off while any mod
keeps it off.

| Area | Registry (data) | API | Hooks / events |
|---|---|---|---|
| Factions | `factions` {name, team, color, relations} | `api.factions` (of, set_faction, hostile, set_relation) | every hostility check of the game asks them |
| Fighters | — | `api.entity.spawn_bot(spec, ctx)`, `despawn`, `revive`, `in_radius`, `allies_of` | `actor.death` (keep alive), `actor.respawn_time`, `match.kill_score` |
| AI | `brains` {name, script extends `BotBrain`} | `api.ai` (set_brain, move_to, follow, attack, target_of) | `ai.target`; service `comi.bot_brain` |
| Stats, movement | — | `api.stats.add_modifier(a, stat, key, mul, add, seconds)`, `api.movement` (knockback, teleport, can_act) | `actor.speed`, `actor.jump`, `combat.crit_chance`, `combat.heal` |
| Status effects | `status_effects` {duration, tick, damage, heal, stats, adds, stacks, independent, script} | `api.status` | `status.apply`; `status.applied` / `status.removed` |
| Abilities | `abilities` {name, cooldown, charges, script, key, color, icon} | `api.abilities` (grant, use, revoke) | `ability.use`; `ability.used/granted/revoked` |
| Weapons | `weapon_behaviors` {script}; a weapon row's `"behavior"` | `api.weapons` (give, held, shoot) | `weapon.fire`, `weapon.stats` |
| World | `entities` {scene or script}; a map's `"script"` controller | `api.world` (spawn_entity, raycast, line_of_sight, nav_point, end_match, add_score, start_match) | — |
| Modes | `modes` + `bots`, `time_limit` (0: no limit), `kill_limit` (0: none), `respawn` | the controller's `setup`, `on_died` (true: handled), `result()` | `match.*` |
| UI | `screens`, `menu_entries` {label, screen, color, order} | `api.ui.add_hud`, `add_hud_button`, `open_screen` | `ui.screen` |
| Economy | `currencies` {name, color, start, max} | `api.economy` (add, spend, balance; gold/crystal/obsidian too) | `economy.gain`; `economy.changed` |
| Progression | `tracks`, `achievements` | `api.progression` (add_exp, level, count, unlock) | `progression.level_up`, `achievement.unlocked` |
| Save | — | `api.save.profile_data(ctx)` / `set_profile_data` (inside the player's profile) | — |
| LAN | — | `api.net.send(ctx, name, data)`, `listen(ctx, channel, cb)`, `is_authority` | — |
| Components | — | `ctx.attach(node, ModComponent, "id")`, `api.entity.component`, `with_component` | — |

**Paths in data.** A text starting with `./` names a file of your mod wherever it is installed
(`"script": "./brains/guard.gd"`). An entry may name the game's scripts, and your mod's own scripts
only when your mod runs code: a data mod naming another mod's script is refused (that would run code
the player never trusted).

**Reference mods** built only with this SDK are in [examples/](examples/): `wave_kit` (a library
service), `shadow_army`, `nemesis`, `tower_defense` and `iron_frontier` (a total conversion). The
game's test `tools/modding_reference_mods_test.gd` plays every one of them. `royal_throne` is a
showcase of a mod's own 3D screen in the game's style: a glTF hall (made in code with Three.js, read
at runtime) dressed in the game's own map textures, the game's fighters in dress liveries with
animation clips built on the game's skeleton, its own lights, particles, shaders, sounds and audio
bus (`tools/royal_throne_test.gd`).

## 10. Testing, packaging, troubleshooting

1. **Check**: the dock's *Check* or `mod_cli.gd -- validate <id>` runs the game's own checks and
   warns about hook, event and registry names the game does not have.
2. **Export** `.zip` (flat) or `.pck` (pack). The exported file is checked again.
3. **Import** it in the game (MAP > MODS > IMPORT) and press **TRUST & ENABLE** if it runs code. The
   change applies in the same session, no restart: every mod is shut down and loaded again (it also
   applies by itself back in the menus; APPLY does it at once). During a match or in a LAN room it
   waits. So `_mod_shutdown` must undo everything your mod did outside `ctx` (nodes it added
   elsewhere, signals it connected, values it changed): the game runs on afterwards. A new version of
   a `.pck` is mounted over the old one, and your scripts are read again from disk. The
   `mods.applied` event tells mods that stay loaded when the set changed.
4. Problems: the mod's **LOG** in the Mod Manager, `user://mods/logs/<id>.log`, and the state line
   (blocked: why; invalid: what is wrong). If the game cannot start, it falls back to **safe mode**
   (no player mods) after two failed starts; SAFE MODE in the Mod Manager does the same on request.
5. Updating: import the new version over the old one; the old package is kept in `user://mods/.backup/`.
   Your mod's saved data is migrated by `save_version`.
6. Sharing: publish it on the community **Workshop** so players can install and update it from
   inside the game: [WORKSHOP_GUIDE.md](WORKSHOP_GUIDE.md) (`mod_cli.gd -- publish`, a pull request to
   the registry).
