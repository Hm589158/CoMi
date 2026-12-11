# Wave Kit (library)

A library mod: it adds nothing to the game by itself. Other mods use its **service**
`wave_kit.waves` to send enemy waves, add **unit types** to its registry and change wave sizes
through its **hook point**.

```json
"services": {"wave_kit.waves": "^1"}
```
```gdscript
var waves = ctx.service("wave_kit.waves", "^1")
var run = waves.run(ctx, {"team": 0, "waves": [{"unit": "wave_kit:grunt", "count": 4}], "interval": 6})
ctx.on("wave_kit.all_cleared", func(p): if p.run == run: api.world.end_match(true))
ctx.register("wave_kit.unit_types", "tank", {"name": "Tank", "weapon": "weapon_005", "level": 5})
ctx.modify("wave_kit.wave_size", func(n, a): return n + 2)
```
Used by `tower_defense` and (optionally) `iron_frontier`.
