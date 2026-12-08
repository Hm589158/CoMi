# CoMI Mod SDK

Make mods for **Call of Mini Infinity** (Godot port), game 0.19+, modding API 1.x.

Open this folder (`sdk/`) in **Godot 4.7**. The **Mod Creator** dock (right side) makes a new mod
from a template, edits its `mod.json`, runs the game's own checks and exports a `.zip` or `.pck`
that players import in the game (MAP > MODS > IMPORT).

| | |
|---|---|
| [MODDING_GUIDE.md](MODDING_GUIDE.md) | how mods work, step by step |
| [docs/api/](docs/api/) | the reference: API, hook points, events, registries, mod.json (generated) |
| [templates/](templates/) | data, content, script, overhaul |
| [examples/](examples/) | working mods: content, gameplay, system, UI, dependency, progression |
| [WORKSHOP_GUIDE.md](WORKSHOP_GUIDE.md) | publish and update a mod on the community Workshop (in-game browser) |
| [workshop_template/](workshop_template/) | a ready mod repository with a release workflow |
| [LICENSING.md](LICENSING.md) | what you may put in a mod |
| [CONTRIBUTING.md](CONTRIBUTING.md) | changing the SDK or the API |

Command line (same operations as the dock):

    godot --headless --path sdk --script tools/mod_cli.gd -- info
    godot --headless --path sdk --script tools/mod_cli.gd -- new script my_mod "My Mod"
    godot --headless --path sdk --script tools/mod_cli.gd -- validate my_mod
    godot --headless --path sdk --script tools/mod_cli.gd -- export my_mod pck
    # Workshop (see WORKSHOP_GUIDE.md): a registry entry for a release, checks, a local test server
    godot --headless --path sdk --script tools/mod_cli.gd -- publish my_mod --url=<release asset url> --registry=<registry clone>
    godot --headless --path sdk --script tools/mod_cli.gd -- registry-check <registry clone>
    godot --headless --path sdk --script tools/mod_cli.gd -- serve <registry clone>

Exporting mods with imported assets (a `.pck`, or a `.zip` pack) needs the assets imported first:
open the project in the editor once, or run `godot --headless --path sdk --import`.
