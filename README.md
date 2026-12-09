# Call of Mini Infinity — Godot Port

[![Android APK](https://github.com/Hm589158/CoMi/actions/workflows/android-apk.yml/badge.svg?branch=main)](https://github.com/Hm589158/CoMi/actions/workflows/android-apk.yml)
[![Release](https://img.shields.io/github/v/release/Hm589158/CoMi?label=download)](https://github.com/Hm589158/CoMi/releases/latest)

![A Team Deathmatch fight on an original map](docs/images/gameplay.jpg)

An offline port of **Call of Mini Infinity** to **Godot 4.7.2**, written in typed GDScript.
It keeps the original maps, characters, weapons and sounds, and runs on Android and PC.

| Main map | In battle |
| --- | --- |
| ![The main map with the level badge, currencies and the MODS card](docs/images/lobby.jpg) | ![Bots trading fire across an original map](docs/images/battle.jpg) |

## Download

**[Download the latest Android APK](https://github.com/Hm589158/CoMi/releases/latest)**: open the
release page and install the `.apk` file under **Assets** (arm64 devices; allow installs from unknown
sources if Android asks).

A new build is published to that release automatically after every change to `main`.

## Features

- **Game modes:** Team Deathmatch, Duel, Shooting Range, King of the Hill and Drop the Bomb, against bots.
- **Progression:** weapons, armour, heroes, skills, talents and accessories, each with upgrade levels.
- **Offline first:** no account or server needed; local network (LAN) rooms for playing together.
- **Mods and Workshop:** browse, install and apply mods in game, with no restart needed
  (**MAP → MODS → WORKSHOP**).

## Mods

Mods are listed in the community registry,
[CoMI-Mod-Registry](https://github.com/Hm589158/CoMI-Mod-Registry). Official mods:

| Mod | Description |
| --- | --- |
| **Zombies Survival** | Wave survival against the undead, with perks, squad bots and LAN co-op. |
| **Max Everything** | Unlocks and maxes all items, skills, talents and levels, and sets currencies to 999,999. |

To make your own mod, start with the [Mod SDK](sdk/README.md) and the
[Workshop guide](sdk/WORKSHOP_GUIDE.md).

## Build from source

1. Install [Godot 4.7.2](https://godotengine.org/download/archive/4.7.2-stable/) (standard build).
2. Clone this repository and open `project.godot` in Godot, or run:

   ```sh
   godot --headless --path . --import   # first import
   godot --path .                       # run the game
   ```

3. Export presets for Android, Windows and Linux are in `export_presets.cfg`.

## Tests

```sh
godot --headless --path . --script tools/check_scripts.gd    # every script compiles
godot --headless --path . --script tools/regression_g46.gd   # core match regression
godot --headless --path . --script tools/modkit_test.gd      # mod runtime
godot --headless --path . --script tools/workshop_test.gd    # Workshop client
```

The full list is in [AGENTS.md](AGENTS.md).

## Project layout

| Folder | Contents |
| --- | --- |
| `game/` | Gameplay, bots, modes, UI screens, data, LAN networking and the modding API. |
| `Assets/` | The original game's assets, converted from Unity. |
| `addons/modkit/` | Mod runtime and Workshop client. |
| `sdk/` | Mod SDK: templates, examples, API reference and CLI. |
| `docs/` | Modding architecture and Workshop design. |
| `tools/` | Tests and build tools. |

## Rights

The original game's assets, texts, music and fonts belong to their respective rights holders and are
not licensed by this project. Third-party code keeps its own licence (Godot Engine: MIT). See
[sdk/LICENSING.md](sdk/LICENSING.md) for details, including what a mod may contain.
