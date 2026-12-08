# CoMI — Call of Mini Infinity, Godot port

An offline port of **Call of Mini Infinity** (Unity 5.4, Triniti) to **Godot 4.7.2** in typed
GDScript: matches against bots in Team Deathmatch, Duel, Shooting Range, King of the Hill and Drop
the Bomb, on the original maps, characters, weapons and sounds. Android (arm64, Vulkan Mobile) and PC.

Two apps come from this one project:
- **Classic**: the original game.
- **Extended**: new modes, starting with Zombies Survival. Zombies is a built-in mod (`mods/comi_zombies/`).

Arabic notes, the project log and design decisions are in [README_AR.md](README_AR.md).

## Run it

1. Install [Godot 4.7.2](https://godotengine.org/download/archive/4.7.2-stable/) (standard build).
2. Open `project.godot`, or run from the command line:

   ```
   godot --path .                     # the game
   godot --headless --path . --import # first import, e.g. on CI
   ```

3. Android APKs: the `Android APK` workflow builds both apps on every push to `main` and publishes
   them as the `latest` release. Export presets are in `export_presets.cfg`.

## Modding and the Workshop

| | |
| --- | --- |
| [sdk/](sdk/) | The Mod SDK (its own Godot project): templates, examples, API reference, CLI, Mod Creator panel. Start with [sdk/README.md](sdk/README.md). |
| [sdk/WORKSHOP_GUIDE.md](sdk/WORKSHOP_GUIDE.md) | Publish and update a mod on the community Workshop. |
| [docs/modding/](docs/modding/) | The mod system's architecture, and the Workshop's design, security model and limits. |
| [Hm589158/CoMI-Mod-Registry](https://github.com/Hm589158/CoMI-Mod-Registry) | The community registry the in-game Workshop reads. Its CI checks packages with this repository's SDK. |

## Layout

| Folder | What |
| --- | --- |
| `game/` | The port: core gameplay, bots, modes, UI screens (NGUI layouts rebuilt in Godot), data, networking (LAN), modding API. |
| `Assets/` | The original game's assets, converted from the Unity project (meshes, materials, textures, animations, scenes, sounds). |
| `mods/` | Built-in mods (Zombies). |
| `addons/modkit/` | The mod runtime and the Workshop client. `addons/unidot_importer/` keeps only the one runtime script two converted maps use. |
| `sdk/` | The Mod SDK. |
| `workshop/registry/` | The template the community registry was made from. |
| `tools/` | Tests, checks, the exported-build test, and generators that work on this project (Blender scripts for the Zombies assets, the SDK generator). |
| `docs/` | Modding docs and QA notes. |

## Tests

[AGENTS.md](AGENTS.md) §5 lists every test and what it covers. The usual quick set:

```
godot --headless --path . --script tools/check_scripts.gd     # every script compiles
godot --headless --path . --script tools/regression_g46.gd    # core match regression
godot --headless --path . --script tools/modkit_test.gd       # mod runtime
godot --headless --path . --script tools/workshop_test.gd     # Workshop client
tools/exported_build_test.sh godot                            # exported build, mods and Workshop inside it
```

## What is not in this repository

This public repository was made from the owner's private development repository, with a new history.
It does not hold the following, which stay private:
- the Unity recovery kit (the decompiled original project, its C# and configs, the original APK files);
- the Unity conversion tools that read it (Unidot import, data / FX / material / animation / map extractors);
- the QA screenshot archive.

The converted results those tools produced (`Assets/`, `game/data/`) are here, and are what the game uses.

## Rights and licences

- **The original game's assets and texts** (in `Assets/`, the UI atlases, sounds, music, fonts and
  configs) belong to the original game's rights holders. This project does not license them.
- **The port's own code** (`game/`, `addons/modkit/`, `sdk/`, `tools/`): licence not chosen yet.
- **Third-party code** keeps its own licence: Godot Engine is MIT; the Unidot runtime script is MIT (`addons/unidot_importer/LICENSE.txt`).

[sdk/LICENSING.md](sdk/LICENSING.md) has the details, including what a mod may contain.
