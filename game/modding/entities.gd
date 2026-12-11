class_name Entities
extends RefCounted
## Things a mod places in the world that are not fighters: towers, pickups, portals, beacons. The
## "entities" registry holds {name, scene: path of a PackedScene} or {script: path of a Node3D
## script}; api.world.spawn_entity(ctx, id, position) makes one in the match, owned by the mod (freed
## when it shuts down or the match ends). An entity script may have `setup(match, params)`.

static var table := {}

static func make(id: String) -> Node3D:
	var e: Dictionary = table.get(id, {})
	var sc := str(e.get("scene", ""))
	if sc != "":
		var ps = load(sc) if ResourceLoader.exists(sc) else ModContext.load_raw(sc)
		if ps is PackedScene: return (ps as PackedScene).instantiate() as Node3D
	var sp := str(e.get("script", ""))
	if sp != "" and (ResourceLoader.exists(sp) or FileAccess.file_exists(sp)):
		var s = load(sp)
		if s is Script and (s as Script).can_instantiate():
			var n = (s as Script).new()
			if n is Node3D: return n
			if n is Node: n.free()
	return null
