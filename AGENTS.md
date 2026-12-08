# AGENTS.md — CoMI team rules (read first)

> العربية باختصار: المشروع نقل للعبة Call of Mini Infinity إلى Godot 4.7.2 (أوفلاين ضد البوتات، أندرويد).
> منذ G16 انسحب GPT Codex من المشروع، وClaude هو المطوّر الوحيد ومسؤول الجودة والدمج.
> كل عمل في فرع مستقل ويصل إلى `main` عبر Pull Request فقط بعد نجاح الاختبارات والمراجعة.

This file holds the project rules for any AI developer. `CLAUDE.md` points here. Since G16 GPT
Codex has left the project and Claude is the only developer. The repository on GitHub (`Hm589158/CoMi`) is the single source of truth.

## 1. The project

- Port of **Call of Mini Infinity** (Unity 5.4, Triniti) to **Godot 4.7.2**, GDScript, offline
  matches against bots, Android arm64 (Vulkan Mobile), package `com.hamani.comi.offline`.
- **Faithful port:** original values, assets and visuals. The reference is the original C#
  (`Assembly-CSharp`) and XML configs (`Assets/Resources/config/`) of the Unity recovery kit. The kit
  and the Unity conversion tools (Unidot import, data/FX/material/animation extractors) are **not in
  this public repository**: they stay in the owner's private development repository, read-only.
  When the code and the in-game text disagree, follow the code. Anything invented must be written
  down as an assumption in `README_AR.md`.
- `README_AR.md` is the project log: one section per stage, newest first (what changed, original
  sources, assumptions, known gaps, tests).

## 2. Team and roles

| Member | Role | Owns |
|---|---|---|
| **Claude** (Claude Code) | Lead Developer & Integration Manager | New systems and features, architecture, reviewing every PR, merging into `main`, checking `main` after merges |
| ~~GPT Codex~~ | Left the project (G16) | Its former duties (QA, root-causing bugs, stability and performance, game feel, UI/VFX polish, tests) now belong to Claude |
| **Owner** (Hm589158) | Product owner | Direction and priorities; may override any rule |

## 3. Branches

- `main` must always build and pass the tests. Nobody pushes to `main` directly.
- Claude works on `claude/<topic>` (or the branch the session names). One topic per branch and PR.
- Start every branch from the latest `origin/main`. Keep PRs small enough to review in one sitting.
- Never rewrite someone else's branch (no force-push / rebase on it). To fix a teammate's PR,
  comment, or push a follow-up commit only when they asked, or open your own PR on top.
- Do not revert or overwrite a teammate's change without discussing it in a PR.

## 4. Pull request flow

1. **Open the PR** with the template (`.github/pull_request_template.md`): what and why, original
   source checked, tests run with their results, screenshots for anything visual, risks.
2. **CI** (`.github/workflows/android-apk.yml`) must be green: script check + Android APK export.
3. **Review** — with no second developer, Claude self-reviews every PR against the checklist below
   (re-reading the whole diff adversarially, or running the `code-review` skill) before merging.
   An automated review bot that still comments on a PR is weighed like any bot finding: verify
   the claimed failure path, fix what is real, answer the rest on its thread.
4. **Fixes** go into the same PR as new commits. Reply on each comment with the commit that fixes it
   or the reason it stays.
5. **Merge** — Claude merges only when CI is green, the tests below pass, no open blocking
   comment, no conflict with `main`, and the PR is **not a draft**.
6. **After merge** — Claude checks `main` (CI run and tests) and restarts his branch from `main`.

Silence is not approval: a review counts only when it is visible on GitHub.

### Review checklist (used for every PR)

- Does it do what the description says, and is the root cause fixed (not just the symptom)?
- Faithful to the original (values, timings, assets)? Any invention documented in `README_AR.md`?
- No regressions: the tests in section 5 pass; new behavior has a test.
- Fits the existing structure (see section 6); no unrelated refactors or renames.
- Generated files regenerated with their tools, not hand-edited (`game/data/db.gd`,
  `game/anim/player_anims.res`, `game/data/materials.json` entries).
- Visual or UI changes come with screenshots at 2576x1189, checked in Arabic (RTL).
- Android: nothing desktop-only (paths, input) breaks touch or mobile rendering.

## 5. Tests (run before opening or merging a PR)

Godot 4.7.2 must be on the PATH as `godot`. Headless tests:

```
godot --headless --path . --script tools/check_scripts.gd            # every script compiles
godot --headless --path . --script tools/regression_g46.gd -- ar     # core match regression
godot --headless --path . --script tools/accuracy_g47_test.gd
godot --headless --path . --script tools/koh_test.gd
godot --headless --path . --script tools/skills_test.gd
godot --headless --path . --script tools/talents_test.gd
godot --headless --path . --script tools/heroes_test.gd
godot --headless --path . --script tools/hero_skills_test.gd
godot --headless --path . --script tools/hero_skills_56_test.gd
godot --headless --path . --script tools/combat_lifecycle_test.gd
godot --headless --path . --script tools/hud_input_polish_test.gd
godot --headless --path . --script tools/diagnostic_logger_test.gd
godot --headless --path . --script tools/hero_skills_810_test.gd
godot --headless --path . --script tools/hero_skills_7_test.gd
godot --headless --path . --script tools/unity_fx_test.gd
godot --headless --path . --script tools/alien_weapons_test.gd
godot --headless --path . --script tools/props_test.gd
godot --headless --path . --script tools/prop_effects_test.gd
godot --headless --path . --script tools/top_currency_fit_test.gd
godot --headless --path . --script tools/bomb_test.gd
godot --headless --path . --script tools/tasks_test.gd
godot --headless --path . --script tools/bot_tier_test.gd
godot --headless --path . --script tools/hit_system_test.gd
godot --headless --path . --script tools/economy_g14_test.gd
godot --headless --path . --script tools/map_fixes_test.gd
godot --headless --path . --script tools/prematch_test.gd
godot --headless --path . --script tools/wing_test.gd
godot --headless --path . --script tools/perf_test.gd
godot --headless --path . --fixed-fps 60 --script tools/anim_test.gd   # split-body animation
godot --headless --path . --script tools/legacy_anim_test.gd            # legacy Unity Animation clips, UV scroll
godot --headless --path . --script tools/smooth_g19_test.gd            # physics interpolation, room frame/seats, preview size
godot --headless --path . --script tools/hit_feel_g20_test.gd          # full-screen hit effect, hit camera roll, dead FOV
godot --headless --path . --script tools/smooth_g21_test.gd           # per-frame camera, look latency, aim through the centre
godot --headless --path . --script tools/intro_test.gd                 # original PreStartUI intro: movie (the intro music Mus_intro is not in this repository); tap to skip
godot --headless --path . --script tools/wheel_test.gd                 # G23 lucky wheel: daily slots, tiers, owned items leave, free spin then 5 crystals
godot --headless --path . --script tools/revive_fx_test.gd             # G24 original respawn effects: player chevron, revival ring for the spawn protection
godot --headless --path . --script tools/train_test.gd                 # shooting range: targets, score, reward 150 + score/75, daily runs
godot --headless --path . --script tools/zombies_test.gd               # G25 Extended: Zombies on Map011 — rounds, AI, spawn holes/clearance, stuck moves, points, barriers, game over; Classic gating
godot --headless --path . --script tools/zombies_z2_test.gd            # G25 Z2: wall buys/ammo/reserve, perks, Second Wind, Mystery Box, Power Forge, power-ups, regen
godot --headless --path . --script tools/zombies_z3_test.gd            # G25 Z3: zombie kinds (sprinter, exploder, brute, boss): curves, stats, blasts/chains, boss charge/slam/HUD bar; Z3d rise spots (near zones, walk length, on the floor, not pushed); Z3e last few run + HUD marks, camera self-fade, headshot head pop; Z3f started through the loading screen (built disabled): pool start, stations on the floor
godot --headless --path . --script tools/zombies_z4_test.gd            # G25 Z4 squad bots: lobby squad size, bots by the player with the start kit, scaling (count/health/up at once), nearest-member targeting, bots fight for their own points, down/revive (bot and player), no respawn screen, HUD down/revive/OUT, bleed-out + back next round, bots shop (own points, reachable perks, no gun ping-pong, barriers, Titan), box only for its buyer, Max Ammo for all, game over when nobody stands, Z5: drained energy gun is dry, bots buy the 2nd Forge tier
godot --headless --path . --script tools/zombies_z5_test.gd            # G25 Z5: zombies navmesh reaches the Forge room (zombies come in), knife through the Forge, 2nd tier (10000, x3.2, crimson camo, banner), then the 3rd offered (ASCEND, 20000), tier-coloured bullets/tracer/knife hits, energy guns' finite charge reserve (recharge drains it, EMPTY on HUD, Max Ammo, Forge, endless outside Zombies), no perk cap
godot --headless --path . --script tools/zombies_z6_test.gd            # G25 Z6: claw flat at 95 from round 8 (3 hits down), no zombie hit over 80% of health (boss claw/charge), boss claw at full health leaves the player up, bot knife only when it kills in 2 swings / Insta-Kill / all guns dry, bots save 5500 for the Forge from round 5 (no perks/box/wall gun), then spend again
godot --headless --path . --script tools/zombies_z7_test.gd            # G25 Z7: Mystery Box moves among its start-zone spots, doors shut or open (Z8; announces + HUD mark), Zombies damage table (ZDPS / bench rate: bazooka x8.3, a real rocket, TTK at rounds 10/15 upgraded), Second Wind revives x2, bots: own open posts apart, no walking to the player, look round, eased stick, strafe + keep range in a fight
godot --headless --path . --script tools/zombies_z3c_test.gd           # G25 Z3c: boss health by squad (x0.6 solo, +0.25 a mate), every weapon of the run loaded before round 1 (first take < 60 ms), a bot holds its launcher inside 5.5 m and shoots the other gun
godot --headless --path . --script tools/zombies_z8_test.gd            # G25 Z8: Mystery Box spots all in the start zone (a spot behind a barrier left out, moves with every door shut), Forge 3rd tier ASCENDED (5000/10000/20000, x4.8, ascend_camo finish, embers, gold shots, HUD gift banner), gifts by kind: CHAIN SPARK, FROSTBITE (boss less, thaws), DRAGONFIRE burn, DEADEYE headshot (boss x2), SHOCKWAVE (x1.75 blast, spares the shooter), BLOODLUST heal
godot --headless --path . --script tools/zombies_z9_test.gd            # G25 Z9 THE OVERLORD (round 20 final boss): the crimson Engi body (Blender parts on its bones, skin), round 20 (no BEHEMOTH, half the horde, rises after 6 s), x6 BEHEMOTH health, immune rising/changing phase, not killed by Insta-Kill/Nuke, flies, 3 phases and every attack (bolts, dive, fans, meteors, summon, laser, rings jumped), Z10: x2.5 and hunches under a low ceiling, slam camera shake, 7-blast death fall; its fall: run goes on to 21/40, slayer saved; next run 30000 points + every perk kept on going down (but Second Wind), LAN champ (protocol 6)
godot --headless --path . --script tools/modkit_test.gd               # Modding M2 core (addons/modkit): semver/ranges, manifests, resolver (deps, optional, conflicts, cycles, order), events, hooks (before/modify/replace/after, cancel, conditions, owners), registries (namespaces, patch layers, revert), folder/zip/pck packages, traversal/zip bomb/code in content, save store (migration, backups, downgrade read-only), manager (trust, failed mod undone, safe mode, sentinel, import/update/uninstall)
godot --headless --path . --script tools/modding_api_test.gd           # Modding M3-M5: a data mod (weapon inheriting weapon_005, patch, mod map on the Map010 scene, level table) and a trusted script mod (every hook point and event, settings, input action, save) in a real match on the mod map; shop lists the mod weapon; shutdown restores every table
godot --headless --path . --script tools/modding_modes_saves_test.gd   # Modding M6-M8: Zombies = built-in mod comi_zombies (modes registry, Extended/Classic availability, LAN modes), its progress store (never lowered, restores the profile), parking of a missing mod's items/slots and their return, player.cfg save_version 2 + .bak1, LAN fingerprint/protocol 7, dependencies/optional/conflict/cycle/game and API versions/load_before/player order on real mod folders
godot --headless --path . --script tools/mod_manager_ui_test.gd       # Modding M9: the main map's MODS card (badge) and the Mod Manager on a test folder: states, details (no-sandbox warning, why blocked/invalid), settings of loaded and inactive mods, TRUST & ENABLE via its confirm then the restart offer, ENABLE/DISABLE, order, IMPORT .zip, profiles, DELETE to .trash, SAFE MODE next start; add `-- ar` for the Arabic (RTL) layout checks, `-- --shots=log/QA_xx` under xvfb for pictures
godot --headless --path . --script tools/modding_security_perf_test.gd # Modding M10: untrusted code never runs, wrong-type modifier ignored, error budget switches a mod off (content kept), hidden script / path escape refused at import, --no-user-mods; costs: unused hook/event, modifier chain, 40-mod boot/undo, a mod on every hook in a real match (prints the numbers)
godot --headless --path . --script tools/gen_mod_sdk.gd -- --check    # Modding M11: sdk/ (runtime copy, API stubs, docs/api, sdk_info.json) matches the game; without --check it rewrites them (run after changing modkit, the API, hooks, events or registries)
godot --headless --path sdk --import && godot --headless --path sdk --script tests/sdk_test.gd   # Modding M11: SDK templates, mod.json, checks, export zip/pck (examples with imported assets), the Mod Creator dock, the CLI
godot --headless --path . --script tools/modding_examples_test.gd     # Modding M12: the six SDK examples (sdk/examples) imported as flat zips, trusted, in a real Classic match (rules mode Vampire Deathmatch, Hardcore damage/shields/gold, Streak HUD overlay, Veteran Ranks crystals/exp); update 1.0.0 -> 1.1.0 (.backup, trust again, save migrated); parking when a mod is off, missing / circular dependency, "replaces" conflict and the player's order, truncated zip, broken mod.json, damaged mod save from its backup, disabling, safe mode, no mods = tables as before, costs; under xvfb saves log/QA_mods/examples_*.png
tools/exported_build_test.sh                                            # Modding M12 + Workshop (also in CI): exports the Classic pack, packs Zombies as a mod .pck, runs the pack (--main-pack): no Zombies/SDK inside, IMPORT the pck, trust, Zombies match from the pack, uninstall; then the Workshop in the same build on the demo registry served locally (install, update, dependency, script trust, restart, RESTORE, blocklist at start)
godot --headless --path . --script tools/workshop_test.gd              # Workshop core (addons/modkit/workshop_*): index and URL rules, refresh/ETag/304/offline/refused index, search, statuses, install plans (deps, conflicts, blocklist, withdrawn, compat), downloads (progress, cancel, retry), integrity (SHA-256, manifest, traversal, ZIP bomb, script in data), trust, update/backups/rollback, uninstall, boot blocklist, favourites, images, report/publish links, publisher
godot --headless --path . --script tools/workshop_ui_test.gd           # Workshop screen on workshop/registry served locally: list, search/type/tabs, versions/changelog, install older then UPDATE, dependencies confirmed, code warning then TRUST & INSTALL, FAVORITE, UNINSTALL, REPORT link, RESTORE, offline; `-- ar` (RTL), `-- --shots=log/QA_workshop` under xvfb
(cd workshop/registry && python3 tools/registry.py check && python3 -m unittest discover -s tests)   # Workshop registry template: schemas, rules, index up to date, package checks (needs: pip install jsonschema)
godot --headless --path . --script tools/net_test.gd                  # N1 LAN, two processes (starts tools/net_peer.gd): beacon finds the room, join, teams, Duel seats, roster, START, both load, peer movement reaches the host, peer shots kill a bot on the host (hits/kill come back), host-side death + respawn reach the peer, the end + results for both, back to the room, a peer leaving mid-match becomes a bot
godot --headless --path . --script tools/net_zombies_test.gd          # N2 LAN Zombies co-op, two processes (starts tools/net_zombies_peer.gd): Extended-only room, one squad (+bots to 4), host's zombie pool, round 1 on both, peer's kill paid by the host, perk/wall gun/door bought through the host, down + revived by the host's player, game over + results for both, back to the room
godot --headless --path . --script tools/net_objective_test.gd        # N3 LAN, two processes (starts tools/net_objective_peer.gd): KOH + Bomb rooms and maps; skills over LAN (turret built/broken by the host on both, cloak); KOH hold scores on both, a bag flies on both and pays its taker, the hill moves on both, red 300 ends both; Bomb pick-up/carry/score (reward + trip back on his machine), back at base, drop on death, time-out 1-0 on both, back to the room
godot --headless --path . --script tools/net_heroes_test.gd           # N4 LAN, two processes (starts tools/net_heroes_peer.gd): hero sets in the room (SET), hero and levels in the roster; his Spider Landmine built by the host, steered from his machine, blown up by his stop button (blast on the host); his plane hits the host, the host breaks it on both; the host's Teleport and Replication on his machine; back to the room
godot --headless --path . --script tools/net_stability_test.gd        # N5 LAN, two processes (starts tools/net_stability_peer.gd three times): OTHER VERSION rooms; a player killed while loading (the host starts without the 45 s wait, a bot takes him); a Mecha smith killed while flying his plane (let go within 8 s, plane home, the bot shoots); the network light, ping, snapshot size; on a player's machine a frozen host (red light, WAITING FOR THE HOST..., wakes up) and a closed room (THE HOST CLOSED THE ROOM)
godot --headless --path . --script tools/net_rejoin_test.gd           # N6 LAN, two processes (starts tools/net_rejoin_peer.gd): TDM, his machine frozen past the timeout: a bot plays his fighter, the beacon names him; it wakes: RECONNECTING..., the match frozen, he takes back his fighter (dead: the countdown runs), steers it, the end; Zombies, his game killed: a door, a Forged gun and a perk meanwhile; a new run finds REJOIN and comes back with all of it; the match ends while his comeback loads: back in the room (no offline match)
```

Playtest (G17): the player is driven by a bot on every map, with anomaly checks (T-pose, frozen
run cycle, NaN, below the world, stuck, embedded), animation clip audit, frame spikes and pictures:

```
godot --headless --path . --fixed-fps 60 --script tools/playtest.gd -- seconds=40 log/QA_xx/
godot --headless --path . --fixed-fps 60 --script tools/zombies_playtest.gd -- rounds=16 minutes=40 [squad=4] [seed=1] [trace=10]   # G25 Z6 Zombies autoplay: bots drive the player too; per round downs/revives/points, buys, stuck zombies/fighters, slow rounds, real-time hitches, engine errors
godot --headless --path . --script tools/zombies_perf_probe.gd -- [squad=4] [secs=20] [low] [off=rig|zai|bots|sep|hud] [weapons]   # G25 Z3c Zombies CPU probe (a measurement): full pool at round 14, process/physics ms mean/p95, one part off; `weapons`: cold/warm weapon take times
godot --headless --path . --fixed-fps 60 --script tools/zombies_weapon_bench.gd -- [ids=weapon_001,weapon_005] [seconds=12]   # G25 Z7 weapon bench: each weapon 12 s at a standing zombie; raw / Zombies damage a second vs the ZDPS target (rebuild RAW_DPS after changing a weapon)
xvfb-run -a -s '-screen 0 2576x1189x24' godot --path . --rendering-driver vulkan --resolution 2576x1189 --fixed-fps 60 --script tools/playtest.gd -- ar log/QA_xx/ seconds=12 maps=Map010_Net gallery
xvfb-run -a -s '-screen 0 2576x1189x24' godot --path . --rendering-driver vulkan --resolution 2576x1189 --script tools/zombies_z8_shots.gd -- ar log/QA_xx/   # G25 Z8 pictures: the box moved with every door shut, the rebuilt Power Forge (front, three-quarter), ASCEND prompt, ascending, the burst, an Ascended gun in hand + gift banner, frost/fire/spark on zombies
xvfb-run -a -s '-screen 0 2576x1189x24' godot --path . --rendering-driver vulkan --resolution 2576x1189 --script tools/zombies_z9_shots.gd -- ar log/QA_xx/   # G25 Z9 pictures: round 20 banner, THE OVERLORD rising, phase 1 bolts, phase 2 meteors, phase 3 laser and rings, slain (the run goes on), the next run's 30000 + every perk
xvfb-run -a -s '-screen 0 2576x1189x24' godot --path . --rendering-driver vulkan --resolution 2576x1189 --script tools/net_shots.gd -- ar log/QA_xx/   # N1 LAN screen pictures: rooms found, join by IP, host's room, a teammate in the match (add zombies / koh / bomb / heroes for that mode's room and match)
```

Menu tour (G18): opens every front-end screen and presses each button with real mouse input
(breadth first, replaying the route), then plays one match per mode for the HUD, the pause panel
and the battle report. Every state is photographed with its problems boxed (missing glyph or
texture, text past the screen or its box, overlapping texts, a click that reaches no button or
the wrong one, dead buttons, engine errors); a report and contact sheets go to the folder. Look
at the pictures after any UI change:

```
xvfb-run -a -s '-screen 0 2576x1189x24' godot --path . --rendering-driver vulkan --resolution 2576x1189 --script tools/menu_tour.gd -- ar --touch log/QA_xx/menus/
godot --headless --path . --script tools/menu_tour.gd -- ar --touch screens=options depth=1 nomatch   # quick check, no pictures
```

Tests that render (Xvfb). Real-input UI tests run in Vulkan at the phone resolution, in Arabic:

```
xvfb-run -a godot --path . --rendering-driver opengl3 --script tools/flow_test.gd
xvfb-run -a godot --path . --rendering-driver opengl3 --script tools/features_g47_test.gd
xvfb-run -a -s '-screen 0 2576x1189x24' godot --path . --rendering-driver opengl3 --script tools/hud_ammo_render_test.gd -- log/QA_Codex/
xvfb-run -a -s '-screen 0 2576x1189x24' godot --path . --rendering-driver vulkan --resolution 2576x1189 --script tools/<name>.gd -- ar log/QA_xx/
#   <name>: input_test, input_test2, train_lobby_test, koh_lobby_test, skills_ui_test,
#           talents_ui_test, heroes_ui_test, weapon_fx_test, prematch_test, hit_system_test,
#           wing_test, perf_test,
#           hero_skills_shots (screenshots only)
```

A test prints `... PASS (0 failures)` and exits 0. Look at screenshots yourself before claiming a
visual result. The "Lambda capture ... was freed" log line is a known pre-existing warning.

## 6. Code map and conventions

- `game/core/` gameplay: `actor.gd` (fighter), `weapon.gd`, `projectile.gd`, `skill_set.gd`
  (common skills), `hero_skills.gd` (hero skills/passives), `skill_*.gd` (placed objects),
  `bot_controller.gd`, `player_controller.gd`, `profile.gd` (save/economy), `koh_mode.gd`.
- `game/ui/` NGUI JSON layouts rendered by `ngui_view.gd`; screens in `game/ui/screens/`.
- `game/data/db.gd` was generated from the original XML configs (the generator, like every tool that
  reads the Unity project, is in the private development repository; edit with care).
- Match the style around you: tabs, typed GDScript, short `##` doc comments naming the original
  C# class/method a piece of logic comes from.
- Test scripts (`extends SceneTree`) must not use static class types such as `Actor` or `Weapon`
  (they compile before autoloads); keep variables untyped there.
- After adding a new `class_name` script run `godot --headless --import --path .` once so the class
  cache knows it.
- **Editions (G25):** one project, two apps. Classic (`com.hamani.comi.offline`, the original game)
  and Extended (`com.hamani.comi.extended`, custom feature `extended`, new systems such as Zombies).
  Zombies is a built-in **mod** (`mods/comi_zombies/`, excluded from the Classic export, importable
  into Classic as a pack). Game code never names its scripts: the mod registers the mode in the
  "modes" registry and the game asks `GameModes` (`available`, `path`), then uses `load()` and
  duck typing. Mod scripts load each other by path, never by `class_name`.
  Tests switch with `load("res://game/core/edition.gd").force(1)` and reset with `force(-1)`.
  Zombie assets come from the Blender scripts in `tools/blender/` (see their headers).
- Unity particle systems and trails do not import: `game/data/fx.json` holds their data (extracted
  from the original prefabs) and `UnityFX` rebuilds them (`UnityFX.create("folder/Prefab"[, "Child"])`).
- The converted assets in `Assets/` and the data in `game/data/*.json` came from the Unity project
  with tools that need it (Unidot import, FX / material / animation / map-data extractors). Those
  tools and the project are not in this public repository; the converted results here are what the
  game uses.
- Tests must leave the saved profile and `Game.settings` as they found them (soldier, default map).

## 7. Communication

- Talk through GitHub: PR descriptions, review comments, and issues for anything bigger than a PR.
- Disagreements are settled with evidence (original source, tests, screenshots), not opinions.
- If you cannot do something (no permission, tool missing), say so plainly; never claim it is done.
- The owner writes in Arabic; reports to the owner are in Arabic.

## 8. Work assignment

Codex left the project at G16 (owner's decision); its stand-down routine no longer applies.
Tasks come from the owner. Claude keeps the roadmap issue (#28) and `README_AR.md` current, and
owns QA, tests, performance and polish as well as features.

**The owner overrides everything here.** An owner instruction comes first.
