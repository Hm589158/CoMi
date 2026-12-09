# Licensing: what you may use in a mod

This file separates the code and the assets of the Call of Mini Infinity Godot port by who holds
their rights. **It is not legal advice.** Where a licence has not been chosen yet, it says so: no
permission is granted by this file that the rights holder has not given.

| What | Where | Rights | In a mod you share |
|---|---|---|---|
| **The original game's assets**: models, textures, UI atlases, sounds, music, fonts (BN Elements), configs and texts of *Call of Mini Infinity* | `Assets/`, `game/ui/ngui/*.json` atlases | The original game's rights holders. This project does not license them. | **Do not copy them into your mod.** Refer to them by their `res://` path (a weapon `{"base": "weapon_005"}`, a map scene `res://Assets/Scenes/...`): the player's own copy of the game supplies them. |
| **Assets derived from the original ones** for the port: the zombie and OVERLORD skins (original avatar textures, re-coloured and baked) | CoMI-Mod-Registry `sources/comi_zombies/mod/textures/` | Contain the original artwork: same as the row above. | Same: do not redistribute; refer by path. |
| **Assets made from scratch for the port**: the Zombies station props and OVERLORD parts (built by its `tools/blender/*.py`), the SDK's template icon | CoMI-Mod-Registry `sources/comi_zombies/mod/models/*.glb` (props, parts), `sdk/templates/content/icon.png` | The project owner. **Licence not chosen yet.** | Ask the owner, or wait for the licence. The template icon may be used in mods made from the template. |
| **The port's code**: the game scripts, the mod runtime (`addons/modkit`), the tools | `game/`, `addons/modkit/`, `tools/`, CoMI-Mod-Registry `sources/comi_zombies/mod/*.gd` | The project owner. **Licence not chosen yet** (no LICENSE file in the repository). | You call the API from your own code; you do not need to copy game code. |
| **The SDK's own code**: Mod Creator plugin, `tools/mod_sdk.gd`, the CLI, the generated stubs and docs | `sdk/` | The project owner. **Licence not chosen yet.** | Use the SDK to make mods; the stubs in `sdk/api/` are never packed into a mod (ModExporter packs only your mod's folder). |
| **Templates and examples** | `sdk/templates/`, `sdk/examples/` | The project owner. Meant to be copied into mods; **licence not chosen yet** (a permissive one such as CC0 or MIT is the natural choice, for the owner to decide). | Start from them; your mod's `license` field states the licence of *your* work. |
| **Godot Engine** | the engine | MIT (godotengine.org/license) | Free to use. |
| **Unidot importer** (used to convert the original Unity project) | only its runtime script `addons/unidot_importer/runtime/anim_tree.gd`, used by two converted maps | MIT (`addons/unidot_importer/LICENSE.txt`) | Not needed for mods. |

## Your mod's licence

`mod.json` has a `license` field: the licence of what **you** made (your code, your assets). Use an
SPDX id (`MIT`, `CC0-1.0`, `CC-BY-4.0`, ...) or a short text. It does not, and cannot, cover the
game's assets your mod refers to.

## For the project owner (decisions left open)

1. A licence for the port's code (a `LICENSE` file at the root), and whether `addons/modkit` and
   `sdk/` get a more permissive one so mods may copy from them.
2. A licence for the port-made assets (props, OVERLORD parts, template icon).
3. A licence for the templates and examples (CC0 lets modders copy them without attribution).
