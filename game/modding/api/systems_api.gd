class_name SystemsAPI
extends RefCounted
## api.systems: the game's systems and the services the game and mods offer (Mods.services). A
## system is a switch the game checks before it runs it (ctx.disable("comi.tasks") turns it off
## until the mod shuts down); a service is an implementation behind a name (ctx.provide,
## ctx.service, ctx.replace_service). The game's: see GameSystems (comi.*).

## Every system and service: [{name, kind ("system" / "service"), version, provider (who declared it),
## answering (whose implementation answers now), enabled, off_by (the mods keeping it off), doc}].
func list() -> Array: return Mods.services.list()
func systems() -> Array: return list().filter(func(e): return e.kind == "system")
func services() -> Array: return list().filter(func(e): return e.kind == "service")
func has(name: String) -> bool: return Mods.services.has(name)
func enabled(name: String) -> bool: return Mods.services.enabled(name)
## The mods that keep a system off.
func disabled_by(name: String) -> Array: return Mods.services.disabled_by(name).keys()
func version(name: String) -> String: return Mods.services.version(name)
## The mod (or "comi") whose implementation answers now.
func provider(name: String) -> String: return Mods.services.answering(name)
