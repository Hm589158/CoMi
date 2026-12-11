# CoMI modding: architecture analysis and plan

This document records how the game is built today, what has to change for mods, and the
architecture of the modding system built on top. Read it first, before changing the modding code
or the game systems it hooks into. Developer guides: [MODDING_GUIDE.md](../../sdk/MODDING_GUIDE.md)
(making mods), [API reference](../../sdk/docs/api/api.md) (generated), [CONTRIBUTING.md](../../sdk/CONTRIBUTING.md)
(changing the game itself).

## 0. Status

| Phase | State |
|---|---|
| M1 analysis and plan | done (this file) |
| M2 core (`addons/modkit`, autoload `Mods`) | done: `tools/modkit_test.gd` (semver, manifests, resolver, events, hooks, registries, folder/zip/pck packages, path traversal, zip bombs, save store, manager boot/trust/safe mode/import/update/uninstall) |
| M3–M5 API, hook points, registries | done: `game/modding/mod_api.gd` + `api/*.gd` (14 APIs), `game_hooks.gd` (10 hook points, 11 events), `game_registries.gd` (12 registries bound to DB tables; `DB` tables are `static var` now); `tools/modding_api_test.gd` plays a match on a mod map with a data mod and a script mod |
| M6–M8 modes, Zombies as a mod, saves | done: "modes" registry + `GameModes`; Zombies moved to the built-in mod `mods/comi_zombies/` (since then a Workshop mod in CoMI-Mod-Registry) (the game asks the registry for its controller, bot brain, layouts, navmesh); progress mirrored in the mod's store; `ModdedSave` parks the items of missing mods; `player.cfg` save_version 2 + 3 backups; LAN protocol 7 with a mod fingerprint; `tools/modding_modes_saves_test.gd` |
| M9 Mod Manager UI | done: `game/ui/screens/mods.gd` (the MODS card of the main map, beside BASE): list, details, settings (loaded or not: `ModManager.setting_values/set_setting`), ENABLE/DISABLE, order, TRUST & ENABLE with confirm, DELETE, LOG, IMPORT (native picker on Android), profiles, SAFE MODE, APPLY (`Mods.apply_changes`, in the session; `Mods.restart` kept as a last resort); `tools/mod_manager_ui_test.gd` |
| M10 security and performance | done: wrong-type modifiers ignored, runtime error budget (`ModManager.mute`), guards table and costs in §3.2; `tools/modding_security_perf_test.gd` |
| M11 SDK | done: `sdk/` (own Godot project, hidden from the game by `sdk/.gdignore`): Mod Creator dock, `ModSDK` + CLI (new / manifest / validate / export), four templates, generated API stubs and reference (`tools/gen_mod_sdk.gd`, `--check` in CI), MODDING_GUIDE, CONTRIBUTING, LICENSING; `ModExporter` (flat zip, pack zip, pck with imported assets) in modkit; raw assets in folder/zip mods (`ctx.load_resource`); rules modes (a mod mode on the deathmatch flow, lobby card); `replaces` conflicts; CI packs Zombies as a `.pck` release asset; `sdk/tests/sdk_test.gd` |
| M12 example mods, exported build | done: six examples in `sdk/examples` (content, dependency, gameplay rules mode, system, UI, progression with a save migration), `tools/modding_examples_test.gd` (installed through IMPORT, played in a match, update, parking, conflicts, corruption, safe mode, no-mods run, costs), `tools/exported_build_test.sh` (exported Classic pack + the Zombies mod .pck, in CI); the loader reads a player mod's entry script from disk (no cached older version) and a mounted player pack is never taken for a built-in mod |
| Platform (API 1.1) | done, see §5: services and switchable systems (`ModServiceRegistry`), mods' own hook points / events / registries, components (`ModComponent`), resources owned by `ctx` (nodes, timers, signals, components, spawned fighters); the game's systems as extension points (factions, status effects, abilities, bot brains, weapon behaviours, entities, currencies, progression tracks and achievements, menu screens and entries, net messages, native systems); 10 new API facades; SDK templates library / total_conversion, validator checks for services and paths; five reference mods built with the SDK only (`sdk/examples`: wave_kit, shadow_army, nemesis, tower_defense, iron_frontier); `tools/modkit_platform_test.gd`, `tools/modding_platform_test.gd`, `tools/modding_reference_mods_test.gd` |
| Workshop | done: community mod Workshop on a public GitHub registry (`workshop/registry/`: schemas, CI, blocklist), `WorkshopService` + providers + download queue in modkit, the WORKSHOP screen, SDK `publish` / `registry-check` / `serve`; see [WORKSHOP.md](WORKSHOP.md); `tools/workshop_test.gd`, `tools/workshop_ui_test.gd`, the exported build test |

## 1. The game today (analysis)

Godot 4.7.2, GDScript, mobile renderer, Jolt physics. One project, one app
(`com.hamani.comi.offline`, the original game as ported). The Extended export (G25) is gone: its
Zombies survival mode is the Workshop mod `comi_zombies` (CoMI-Mod-Registry, `sources/comi_zombies`).
The analysis below (sections 1-3) was written while Zombies was built in; the file references to
`res://mods/comi_zombies/` now point into that mod.

### 1.1 Autoloads (global services)

| Autoload | Role | Modding relevance |
|---|---|---|
| `Game` (`game/core/game.gd`) | settings (`user://profile.cfg`), map lists, scene switching, music, input map | maps, screens, input actions, music |
| `Profile` (`game/core/profile.gd`) | the player's save (`user://player.cfg`): currencies, level/exp, owned items, loadouts, skills, talents, heroes, accessories, tasks | progression, inventory, economy, save |
| `Diag` | diagnostic log | errors of mods are routed next to it |
| `Perf` | quality presets, FPS cap | performance budget for hooks |
| `Net` | LAN rooms (ENet), protocol, roster | every machine in a room must run the same content |

### 1.2 Data

`game/data/db.gd` (class `DB`) is generated by `tools/gen_data.py` from the original
`Resources/config/*.txt` tables: `WEAPONS`, `AVATARS`, `SKILLS`, `TALENTS`, `PROFESSIONS` (heroes),
`HERO_SKILLS`, `PROPS` (accessories), `EXPLOSIONS`, `TASKS`, `DAILY_TASKS`, `PLAY_MODES`, `LEVEL_EXP`,
`TRAIN`, `MISC`, `LOADING_TIPS`, `MAP_CONFIG`. Every system reads them directly
(`DB.WEAPONS[id].Damage`, about 200 call sites). JSON files in `game/data/` hold map fixes, KOH and
Bomb layouts, effects and legacy animations.

**Closed:** the tables were `const`, i.e. read-only dictionaries; nothing could add or change a
weapon without editing generated code. `Game.MAPS`, `KOH_MAPS` and `BOMB_MAPS` were constants too.

### 1.3 Match and modes

`game/match.gd` builds a match from `Game.settings`: loads the map scene, bakes or loads the
navmesh, spawns the teams (`_make_actor` + `BotController` / `PlayerController`), and runs one
mode controller chosen by **hard-coded flags**: `is_training` (`TrainRange`), `is_koh`
(`KOHMode`), `is_bomb` (`BombMode`), `is_zombies` (`res://mods/comi_zombies/zombie_mode.gd`, loaded
by path because Classic does not ship it). The end of a match (`_end`, `zombies_over`,
`koh_finished`, ...) pays the rewards through `Profile.apply_match` / `apply_zombies`.

**Closed:** a new mode means editing `match.gd`, `hud.gd`, `lobby.gd`, `end.gd`, `net.gd` and
`net_sync.gd`. Zombies is spread across those 6 files (138 references) behind `Edition.extended()`.

### 1.4 Actors and combat

`Actor` (`CharacterBody3D`) holds health, shield, weapons, skills (`SkillSet`), hero
(`HeroSkills`), accessories (`PropEffects`) and talents. Damage path:
`Weapon` fires → `Actor.handle_hit` (crit, outgoing multipliers, on the shooter) →
`Actor.take_damage` (friendly fire, immunity, dodge, reductions, shield then HP) → `_die` →
`died` signal → `match._on_died` (score, streaks, tasks, kill feed, respawn).

**Closed:** the formulas are inline; there is no way to change damage, health or speed except by
editing the code.

### 1.5 UI

Screens (`game/ui/screens/*.gd`, base class `Screen`) are rebuilt from the original NGUI layouts
(`game/ui/ngui/*.json`, `NGUIView`), with code-built overlays for port additions (LAN room,
graphics options). The match HUD is `game/ui/hud.gd`, with mode layers (`setup_koh`,
`setup_bomb`, `setup_zombies`) and a registry of mode buttons (`add_mode_button`).

**Closed:** the lobby's mode cards are a constant table; screens are reached only by name
through `Game.goto(name)` with a fixed path pattern.

### 1.6 Saving

Two `ConfigFile`s: `user://profile.cfg` (settings, stats) and `user://player.cfg` (`Profile`,
an explicit list of keys). No versioning, no backups. Owned items are stored by id
(`weapons`, `avatars`, `props`, ...); an unknown id would crash the shop or the match.

### 1.7 LAN

Host-authoritative ENet; `Net.PROTOCOL` refuses other builds. A room's mode list and the
"everyone runs Extended" check are hard-coded for Zombies.

## 2. What has to change (closed systems → extension points)

| System | Change | Compatibility |
|---|---|---|
| `DB` tables, map lists | `const` → `static var`, wrapped by content registries | every `DB.X[...]` call site keeps working and sees modded content |
| Game modes | a **mode registry**: match, lobby, HUD, end screen and LAN ask the registry; Zombies becomes a mod (`res://mods/comi_zombies/`) that registers its mode through the public API | Extended ships the mod built in; Classic can load it as an external pack |
| Combat, stats, progression, rewards, bot spawns, weapon stats, prices | **hook points** (value modifiers, before/after, cancellation) at the existing code paths | one dictionary lookup per call when no mod uses the hook |
| UI | events when a screen opens, a registry of lobby entries and screens, HUD layers | screens keep their code |
| Save | per-mod namespaced, versioned, backed-up storage; profile references to missing content are parked, never deleted | old saves load unchanged |
| LAN | the room compares the players' mod fingerprints (content mods) | protocol 7 |

What does **not** change: the systems that need no extension (rendering, animation, NGUI view,
physics, effects import) keep their code; mods reach them through Godot itself.

## 3. Architecture

```
addons/modkit/            reusable Godot 4 mod framework (no CoMI code): any project can copy it
  mod_manager.gd          ModManager: discovery → validation → resolution → mount → load → lifecycle
  mod_manifest.gd         ModManifest: mod.json schema and parsing
  mod_semver.gd           ModSemVer: versions and ranges (^ ~ >= < || x *)
  mod_resolver.gd         ModResolver: dependencies, optional deps, conflicts, load order, cycles
  mod_validator.gd        ModValidator: manifest + package checks, path traversal, size limits, code scan
  mod_package.gd          ModPackage: folder / .zip / .pck reading (PCK directory parser), safe import
  mod_registry.gd         ModRegistry: the known mods and their state
  mod_lifecycle.gd        ModLifecycle: per-mod state machine and entry-script callbacks
  mod_loader.gd           ModLoader: mount, data files, entry script; undoes a mod that fails half-way
  mod_error_trap.gd       ModErrorTrap: engine Logger that charges script errors to the mod whose files raised them
  mod_entry.gd            ModEntry: one discovered mod (manifest, package, state, errors, context)
  mod_context.gd          ModContext: what a mod receives (scoped events, hooks, registries, save, logger)
  mod_logger.gd           ModLogger: per-mod log (ring buffer + file)
  mod_event_bus.gd        ModEventBus: named events, priorities, owner-scoped subscriptions
  mod_hook_bus.gd         ModHookBus: before / modify / after / replace hooks, cancellation, conditions
  mod_content_registry.gd ModContentRegistry: namespaced registries with ownership and restore
  mod_save_store.gd       ModSaveStore: namespaced, versioned, migrated, backed-up mod data
  mod_config.gd           ModConfig: enabled set, order, profiles, trust, safe mode (user://mods/mods.cfg)
game/modding/             CoMI host: the public game API
  mods.gd                 autoload "Mods" (first autoload): runs ModManager for this game
  mod_api.gd              ModAPI root (VERSION, sub-APIs) = ctx.api
  api/*.gd                GameAPI, PlayerAPI, CombatAPI, EntityAPI, WorldAPI, InventoryAPI, SkillsAPI,
                          StatsAPI, QuestAPI, UIAPI, SaveAPI, AudioAPI, InputAPI, ContentAPI (ModesAPI: M6)
  game_hooks.gd           GameHooks: the catalogue of hook points and events (names, args, docs)
  game_registries.gd      GameRegistries: the game's registries bound to the DB tables, the map list
mods/<mod_id>/            built-in mods (same layout as external ones): none ship now
user://mods/              installed mods: folders, .zip, .pck; mods.cfg; logs/
user://mod_data/<id>/     each mod's saved data
sdk/                      the standalone modding SDK (Godot project, generated API, templates, tools)
```

### 3.1 Layering rules

- `addons/modkit` never names a CoMI class or autoload. The game passes it a **host** object
  (game version, API version, the API object, built-in mod folder).
- Mods talk to `ctx.api` (the public API) and to the registries; they should not reach into
  `game/` scripts. The API is the compatibility promise; internals may change between versions.
- The game's own content goes through the same registries; Zombies goes through the same API
  as any mod.

### 3.2 Mod kinds and trust

| Kind (`type`) | May contain | Runs code | Needs the player's trust |
|---|---|---|---|
| `data` | JSON, text, images, audio | no | no |
| `content` | data + Godot resources (text scenes without scripts, imported assets) | no | no |
| `script` | content + GDScript | yes | **yes** |
| `overhaul` | script mod that replaces game systems | yes | yes |
| `total_conversion` | overhaul that may replace the main menu and disable base content | yes | yes |

GDScript has **no sandbox**: a script mod can do anything the game can. The manager therefore
loads code only from mods the player marked as trusted (trust is tied to the package hash, so
an update asks again). Data and content mods are scanned so they cannot carry code.

What the runtime does guard against (mistakes and bad packages, **not** a hostile mod the player
trusted, which can do anything the game can):

| Risk | Guard | Test |
|---|---|---|
| a package escaping its folder (`..`, absolute paths), ZIP bombs, oversize files | refused at discovery and import | modkit, modding_security_perf |
| code hidden in a data/content mod (`.gd`, scripts inside `.tscn/.tres`, binary scenes) | refused | modkit, modding_security_perf |
| native code (`.so`, `.dll`, GDExtension, ...) and engine files (`project.godot`, `override.cfg`) | refused | modkit |
| an untrusted code mod | its entry script is never loaded | modding_security_perf |
| a changed package of a trusted mod | trust is tied to the SHA-256 of the package: asks again | modkit |
| a script error while loading | the mod fails, every registration it made is undone | modkit |
| a modifier returning the wrong type | ignored (value kept), charged to the mod | modding_security_perf |
| a mod raising errors at runtime | errors charged to it by file (Logger); past `error_budget` (100 a run) its hooks and listeners are switched off, its content stays until the next apply or start | modding_security_perf |
| a mod that stops the game from starting | two starts without the menu → safe mode; SAFE MODE in the Mod Manager | modkit, mod_manager_ui |

Cost (`tools/modding_security_perf_test.gd`, headless, this machine): a hook point nobody uses
≈0.15 µs per call site, an unheard event ≈0.3 µs (with its payload), a three-modifier chain ≈2 µs;
40 data mods with 800 weapons boot in ≈45 ms and undo in ≈25 ms; a mod on every hook point and
event spends ≈0.03 ms of a match frame in its handlers. Hook sites build their arguments only
when `active()` is true, so the game without mods pays one dictionary lookup per site.

### 3.3 Startup pipeline

`Mods` is the first autoload, so mod content is registered before `Game` validates the saved
loadout.

1. Read `user://mods/mods.cfg`. **Safe mode** (flag, `--safe-mode`, or the boot sentinel left by two
   crashed starts in a row) skips every external mod.
2. Discover: `res://mods/*/mod.json` (built in) and `user://mods/` (folder, `.zip`, `.pck`).
3. Validate each manifest and package (no mount yet; PCK directories are parsed without loading).
4. Resolve: enabled set, versions (game, API, dependencies), conflicts, cycles, load order.
5. Mount packages (`ProjectSettings.load_resource_pack`, never replacing game files).
6. Load data files into registries; instantiate entry scripts of trusted code mods; call
   `_mod_init(ctx)` in load order; after the first frame `_mod_ready()`.
7. The game runs. Hooks and events are dispatched to the enabled mods.

Changes apply **in the session** (`ModManager.reload`, called by `Mods.apply_changes`): every mod
is shut down (content, hooks, listeners, nodes undone), a frame passes, and the steps above run
again. Changes made in the menus apply by themselves; during a match or in a LAN room they wait
(`Mods.apply_blocker`) and apply when the player is back in the menus. Save items of a mod that went
away are parked, those of one that came back unparked, and maps refreshed. Event `mods.applied`.

### 3.4 Hook points (first set)

| Hook | Kind | Where |
|---|---|---|
| `combat.damage_taken` | before (cancel) + modify `amount` | `Actor.take_damage` |
| `combat.damage_dealt` | modify outgoing damage | `Actor.handle_hit` |
| `actor.max_hp`, `actor.speed` | modify | `Actor` setup / `speed()` |
| `weapon.stats` | modify the weapon's data copy | `Weapon.setup` |
| `match.bot_spawn` | before (cancel) + modify the bot | `match._spawn_teams` |
| `match.rewards` | modify gold / exp / crystal | `Profile.apply_match` |
| `progression.exp_gain` | modify | every exp award |
| `shop.price` | modify | `Profile.price` |
| events | `game.ready`, `screen.opened`, `match.started`, `match.ended`, `actor.spawned`, `actor.damaged`, `actor.died`, `weapon.fired`, `player.level_up`, `profile.changed`, `mods.loaded` | |

The full, generated list is in `sdk/docs/api/hooks.md`.

### 3.5 Save policy

- Each mod owns `user://mod_data/<id>/` (persistent state, settings), versioned with the
  manifest's `save_version`; older data is migrated by the mod's migration steps, after a backup.
- The game's own save keeps ids of modded content (`mymod:laser_rifle`). If the mod is missing,
  its items stay in the save; references in active slots (equipped weapons, avatar, accessories,
  skills) are **parked** and restored when the content returns. Nothing is deleted automatically.
- The Mod Manager lists the mods a save refers to but that are not loaded (`Mods.missing_mods()`:
  parked items and mods with stored data).
- `player.cfg` carries `[meta] save_version` (2 since modding; 1 = older saves, read as they are)
  and is copied to `player.cfg.bak1..3` before the first write of each run.

### 3.6 LAN policy

Protocol 7. A machine joins a room only when it has the same `network: "content"` mods (id +
version) as the host: the beacon and the hello carry `ModManager.fingerprint()`; the room list shows
OTHER MODS and the refusal names the mods that differ. `network: "client"` mods (cosmetic, local) do
not count. `network: "mode"` mods (Zombies) matter only in rooms of the mode they add: such a room
requires every player to have the mode available (`GameModes.available`).

### 3.7 Modes and Zombies

The "modes" registry (`GameModes.table`) holds the five original modes and the modes mods add:
`{name, controller, bot_brain, layout, nav, lan, edition}`. Zombies is the Workshop
mod `comi_zombies` (type `overhaul`, CoMI-Mod-Registry): its entry script registers the mode, and
the game (match, lobby, LAN) asks `GameModes` for whether the mode is available and which scripts
and files it uses. (Until 1.0.1 it was built into the game with `edition: "extended"`, which shows a
built-in copy only in an Extended build; the rule stays in `GameModes` for other mods.) Zombies progress (best round, OVERLORD
slain) stays in the profile for the lobby, the end screen and LAN, and is mirrored in the mod's
store (`user://mod_data/comi_zombies/progress.json`), which only ever grows and restores the profile
after a reset.

## 4. Decisions and limits

- **The SDK is a second Godot project** inside the repository (`sdk/`, ignored by the game through
  `sdk/.gdignore`). Its runtime copy, API stubs and docs are generated from the game; CI fails when
  they are stale (`tools/gen_mod_sdk.gd -- --check`).
- **Rules modes** (a mod's mode without a map layout) play single-player on the deathmatch maps
  with the deathmatch flow; a mod mode with its own layouts and LAN support needs game code like
  Zombies has (match, net). Not yet generic.
- **Raw assets** in folder and flat-zip mods: images, ogg/wav/mp3 and glTF load from the raw file;
  scenes and other resources need a pack.

- **Starts without the menu.** The boot sentinel counts starts; the lobby clears it. Tool runs
  (`--script`) are not counted, so headless tests never push the game into safe mode.

- **Applied in the session, with Godot's limits.** Godot cannot unmount a resource pack or unload a
  compiled script. A reload reads a player mod's scripts from disk again (`CACHE_MODE_IGNORE`: its
  preloads are recompiled, the game's own scripts stay the same objects), mounts a pack only when
  its SHA-256 changed, over the old one (`replace_files`), and never lets a pack replace an import
  the game or another mod already has (ModLoader; ModValidator only allows `.import`s named after the
  mod's own files). A removed pack stays mounted, unused, until the game closes. A code mod that
  changes things outside `ctx` and does not undo them in `_mod_shutdown` leaves them behind: the
  Mod Manager keeps `Mods.restart` for that case (`tools/mod_hot_apply_test.gd`).
- **No security sandbox for scripts.** Trust is the player's decision; data/content mods are
  checked so they cannot run code.
- **Class names in mods.** A pack cannot add to the global class cache, so mod scripts reference
  each other with `preload`/`load`, not `class_name` (the SDK's validator warns).
- **Android import** uses the system file picker (no root): the picked file is copied into
  `user://mods/`. Folders cannot be picked there; mods are imported as `.zip` or `.pck`.
- **Mod maps.** A map entry names its scene; `base_map` lends it an original map's per-map data
  (invisible walls, decor fixes, navmesh) when it reuses an original layout; `nav` names its own
  navmesh. Bots need a navmesh; spawn points are found by the original node names
  (`PlayerRespawnPoint*` under team groups).
- **Weapon rows** carry their own id in `Name` (the registry sets it); the shown name is `TextName`.
  A mod weapon usually starts from an original one: `{"base": "weapon_005", ...}`.
- **Tool scripts and the Actor type.** A `--script` tool that names `Actor` compiles it before the
  autoloads exist, which breaks Actor for the run (true before modding too). Tests use it untyped.
- **IDs.** Content added by mods uses `mod_id:item_id`. The original content keeps its ids
  (`weapon_001`); in registries it belongs to the `comi` namespace.

## 5. The platform (API 1.1)

The goal: a mod builds a new system, a large overhaul or a total conversion with the SDK alone,
never editing the game. Every part of the game a mod may change goes through one of five generic
mechanisms, and **the game's own systems use the same ones** (no private back door):

| Mechanism | Where | What it is for |
|---|---|---|
| Registries | `ModContentRegistry`, `GameRegistries` | data tables (add, override, patch in layers, undone per owner). Mods create their own (`ctx.create_registry`) |
| Hook points | `ModHookBus`, `GameHooks.POINTS` | the game asks mods while it works (before / modify / replace / after, cancel). Mods declare their own (`ctx.declare_hook`) |
| Events | `ModEventBus`, `GameHooks.EVENTS` | the game tells mods what happened. Mods declare and emit their own |
| Services and systems | `ModServiceRegistry`, `GameSystems` | named implementations with a version: a mod provides one (`ctx.provide`), others require it in mod.json (`services`, `optional_services`, resolved before loading) or replace it (`ctx.replace_service`, `replaces` for exclusivity). A *system* is a game feature that can be switched off (`ctx.disable`) |
| Components | `ModComponent` | a node a mod attaches to any game node (`ctx.attach`), found by id (`api.entity.component`, `with_component`) |

### 5.1 The game's systems behind them

| Area | Extension point (static host class in `game/modding/`) | API facade |
|---|---|---|
| Factions / teams | `Factions` (registry `factions`, relations; `simple` fast path compares teams while no mod states a relation or gives a fighter a faction) | `api.factions` |
| Spawning, entities | `match.spawn_actor / remove_actor`, registry `entities` (scenes or scripts with `setup(match, params)`) | `api.entity`, `api.world.spawn_entity` |
| AI | registry `brains` (scripts extending the game's `BotBrain`: `choose_target`, `roam_goal`, orders), service `comi.bot_brain` (the brain every bot gets), hook `ai.target` | `api.ai` |
| Movement, stats | stat modifiers on the actor (speed, damage in / out, ...), knockback, teleport | `api.movement`, `api.stats` |
| Combat, weapons | hooks `combat.crit_chance`, `combat.heal`, `weapon.fire`, `actor.death` (cancel = stays up), registry `weapon_behaviors` | `api.combat`, `api.weapons` |
| Status effects, abilities | `StatusEffects`, `AbilitySet` (registries `status_effects`, `abilities`: a key and a HUD button) | `api.status`, `api.abilities` |
| Modes, maps | registry `modes` (rules modes: `bots`, `time_limit` 0 = timeless, `kill_limit`, `respawn`; a controller with `setup`, `on_died`, `result`), `maps` with a map `script` | `api.world` (`start_match`, `end_match`, `set_time_left`, ...) |
| UI | `Screens` (registry `screens`: override "lobby" for a new main menu, add screens), `menu_entries`, HUD nodes and buttons owned by the mod | `api.ui`, `api.game.goto` |
| Economy, progression | `Economy` (currencies), `Progression` (tracks, counters, achievements with rewards); saved in the profile | `api.economy`, `api.progression` |
| Saving | the mod's own store, plus `api.save.profile_data` (kept in the player's profile) | `api.save` |
| Networking | `NetMessages` (a mod's own LAN messages, namespaced) | `api.net` |
| Native systems | `GameSystems` (daily missions, tasks, streak voices, bot form, respawn, ...: switchable) | `api.systems` |

### 5.2 Lifecycle and resources

Everything a mod makes through `ctx` belongs to it and is undone when it stops or reloads:
registry layers, hooks, listeners, services and replacement layers, switched-off systems, nodes,
timers, signal connections, components, fighters it spawned (`api.entity.spawn_bot(spec, ctx)`) and
cleanup callbacks. A callback tied to an object (`ctx.on_cleanup(cb, obj)`) is dropped once that
object is freed, and `ctx` tidies freed nodes as it grows, so a mod spawning thousands of things in
a session does not accumulate them. The reference test checks that the five mods' scripts are
freed after shutdown (a service that points back at its mod lets go in `_mod_shutdown`).

### 5.3 Conflicts and order

The resolver orders providers before their users (`services`, `optional_services`), refuses a mod
whose required service is missing or out of range, refuses two providers of one service and two
mods that `replaces` the same thing. Several mods may stack replacement layers on a service without
`replaces`; the last to load answers. Registries keep a layer per owner; removing a mod removes its
layers only.

### 5.4 Limits found and handled

- A freed node compares equal to `null` in Godot 4: code holding a fighter a mod may remove checks
  `is_instance_valid` (the bot's target check also looks at its FIGHT state).
- A fighter that leaves the match is removed from the `actors` group before it is freed.
- Mods extend the game's classes (the Zombies mod's fighter extends `Actor`): a new member of a
  base class must not take a name a published mod already uses (`push` clashed with the Zombies
  fighter and broke its scripts, so the knockback is `knockback_velocity`). The exported build test
  plays the registry's Zombies package in CI to catch this.
- Tool scripts compile before the autoloads: host classes reach the `Mods` autoload through
  `GameMods.m()` and load `BotController` by path.
- Mod scripts may live only in the mod's own folder (`./`), and only in a mod that runs code;
  scenes and resources of another mod's folder are refused (`ModContext.script_problem`).
- Rules modes are offline; LAN play of a mod mode still needs game code (net sync of its state).
- No sandbox: code mods are trusted by the player (§3.2).

