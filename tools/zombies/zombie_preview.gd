extends SceneTree
## G25: contact sheet of the zombie animations on a zombie-skinned avatar (Vulkan):
##   xvfb-run -a -s '-screen 0 2576x1189x24' godot --path . --rendering-driver vulkan --resolution 2576x1189 \
##     --script tools/zombies/zombie_preview.gd -- out.png [Role02]
const ANIMS := ["ZWalk", "ZRun", "ZAttack", "ZRise", "ZHit", "ZDeath", "ZIdle"]
const SAMPLES := [0.0, 0.25, 0.5, 0.75]

func _init() -> void:
	await process_frame
	var args := OS.get_cmdline_user_args()
	var model: String = args[1] if args.size() > 1 else "Role02"
	var lib: AnimationLibrary = load("res://mods/comi_zombies/anims/zombie_anims.res")
	var skin = load("res://mods/comi_zombies/zombie_skin.gd")
	for r in ANIMS.size():
		for c in SAMPLES.size():
			var n: Node3D = load("res://Assets/Resources/avatars/%s.prefab.scn" % model).instantiate()
			root.add_child(n)
			skin.apply(n, model)
			n.position = Vector3(c * 2.6 - 3.0, -r * 2.75, 0)
			n.rotation.y = deg_to_rad(55)
			var ap := AnimationPlayer.new()
			n.add_child(ap)
			ap.root_node = NodePath("..")
			ap.add_animation_library("z", lib)
			ap.play("z/" + ANIMS[r])
			ap.seek(lib.get_animation(ANIMS[r]).length * SAMPLES[c], true)
			ap.pause()
		var l := Label3D.new(); l.text = ANIMS[r]; l.font_size = 64; l.pixel_size = 0.01; root.add_child(l)
		l.position = Vector3(-6.2, 1.0 - r * 2.75, 0)
	var cam := Camera3D.new(); root.add_child(cam)
	cam.projection = Camera3D.PROJECTION_ORTHOGONAL; cam.size = 20.0
	cam.position = Vector3(1.0, -7.4, 20.0)
	var we := WorldEnvironment.new(); var env := Environment.new()
	env.background_mode = Environment.BG_COLOR; env.background_color = Color(0.25, 0.3, 0.35)
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR; env.ambient_light_color = Color.WHITE
	we.environment = env; root.add_child(we)
	for i in 6: await process_frame
	root.get_texture().get_image().save_png(args[0])
	quit()
