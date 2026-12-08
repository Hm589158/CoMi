extends SceneTree
## Z9: THE OVERLORD's look, for the owner to approve: the rig (mods/comi_zombies/overlord_rig.gd) next to
## the Engi hero it was made from (Z10: x2.5), hovering (JumpIdle01_Protoss), from four sides.
##   xvfb-run -a -s '-screen 0 2576x1189x24' godot --path . --rendering-driver vulkan --resolution 2576x1189 \
##     --script tools/overlord_preview.gd -- log/QA_zombies_z9/
var out := "log/QA_zombies_z9/"

func _init() -> void:
	await process_frame
	var args := OS.get_cmdline_user_args()
	if args.size() > 0: out = args[0]
	DirAccess.make_dir_recursive_absolute(out)
	var world := Node3D.new()
	root.add_child(world)
	var env := WorldEnvironment.new()
	var e := Environment.new()
	e.background_mode = Environment.BG_COLOR
	e.background_color = Color(0.12, 0.1, 0.12)
	e.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	e.ambient_light_color = Color(0.6, 0.6, 0.6)
	env.environment = e
	world.add_child(env)
	var floor := MeshInstance3D.new()
	var pm := PlaneMesh.new(); pm.size = Vector2(30, 30)
	floor.mesh = pm
	var fm := StandardMaterial3D.new(); fm.albedo_color = Color(0.22, 0.2, 0.22); fm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	floor.material_override = fm
	world.add_child(floor)
	var ov = load("res://mods/comi_zombies/overlord_rig.gd").new()
	world.add_child(ov)
	ov.setup("Role20")
	ov.scale = Vector3.ONE * 2.5
	ov.position = Vector3(0, 1.2, 0)
	ov.set_clip("JumpIdle01_Protoss", 1.0, true, 0.0)
	var engi = load("res://game/core/rig.gd").new()
	world.add_child(engi)
	engi.setup("Role20")
	engi.set_suffix("_Protoss")
	engi.position = Vector3(2.6, 0, 0.4)
	var cam := Camera3D.new()
	cam.fov = 40.0
	world.add_child(cam)
	for i in 40: await physics_frame
	# (the rigs face -Z)
	var views := [["1_front", Vector3(1.3, 3.4, -15.5), Vector3(1.3, 3.2, 0)],
		["2_three_quarter", Vector3(9.5, 4.0, -11.5), Vector3(0.9, 3.2, 0)],
		["3_side", Vector3(14.5, 3.4, -0.5), Vector3(0.5, 3.2, 0)],
		["4_face", Vector3(-1.6, 6.0, -7.0), Vector3(0.0, 5.6, 0)]]
	for v in views:
		cam.look_at_from_position(v[1], v[2])
		engi.visible = v[0] != "4_face"
		for i in 4: await RenderingServer.frame_post_draw
		root.get_texture().get_image().save_png(out + "overlord_" + v[0] + ".png")
		print("SHOT ", out + "overlord_" + v[0] + ".png")
	quit()
