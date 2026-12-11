# {{name}} (total conversion)

Replaces what the player sees and plays while keeping the game's engine:

| Part | Where | How |
|---|---|---|
| Main menu | `screens/menu.gd` | `screens` registry: override `lobby` |
| Mode | `mode.gd` | `modes` registry: a rules mode with `time_limit`, `kill_limit`, `bots` |
| Factions | `data/content.json` | `factions` registry, `api.factions.set_faction` |
| Bots | `brains/raider.gd` | `brains` registry + `ctx.replace_service("comi.bot_brain", ...)` |
| Currency, effects | `data/content.json` | `currencies`, `status_effects` |
| Systems off | `main.gd` | `ctx.disable("comi.tasks")`, ... |

`"replaces": ["lobby"]` in mod.json tells the resolver that only one mod may replace the main
menu at a time. The Mod Manager stays reachable from your menu (and the game never lets a mod
replace it), so the player can always turn the conversion off.
