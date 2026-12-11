# {{name}} (library)

A mod that other mods build on. It **provides** a service (`{{id}}.counter`) and its own extension
points: a hook point (`{{id}}.points`), an event (`{{id}}.scored`) and a content registry
(`{{id}}.bonuses`).

A mod that uses it lists the service in its `mod.json`:

```json
"services": {"{{id}}.counter": "^1"}
```

and gets it in `_mod_init`:

```gdscript
var counter = ctx.service("{{id}}.counter", "^1")
ctx.modify("{{id}}.points", func(v, a): return v * 2)       # its hook point
ctx.on("{{id}}.scored", func(p): print(p.total))            # its event
ctx.register("{{id}}.bonuses", "headhunter", {"points": 1})  # its registry
```

For an optional integration use `"optional_services"` and `ctx.when_service(name, cb)`.
See `docs/api/services.md` and the guide's "Platform" chapter.
