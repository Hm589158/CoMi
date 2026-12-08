extends RefCounted
## Vampire Deathmatch: registers the play mode. A mode without a "layout" is a rules mode: it plays
## on the deathmatch maps with the deathmatch flow, and its controller (mode.gd) changes the rules
## only while this mode is played. The lobby offers it on the "Fight for Cash" card.

func _mod_init(c: ModContext) -> void:
	c.register("modes", "vampire", {
		"name": "Vampire Deathmatch",
		"controller": c.path("mode.gd"),
		"desc": "Every kill heals the killer; every hit drains part of its damage back to the shooter.",
		"lan": false,
	})
