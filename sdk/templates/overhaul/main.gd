extends RefCounted
## {{name}}: registers a play mode. The lobby offers mod modes on the "Fight for Cash" card; a mode
## without a "layout" plays on the deathmatch maps with the deathmatch flow, and its controller
## (mode.gd) changes the rules. See docs/api/registries.md ("modes").

func _mod_init(c: ModContext) -> void:
	c.register("modes", "mode", {
		"name": "{{name}}",
		"controller": c.path("mode.gd"),
		"desc": "Deathmatch where every kill heals the killer. First team to the kill limit wins.",
		"lan": false,
	})
