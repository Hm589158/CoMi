extends SceneTree
## Renders converted Unity effects for a visual check.
##   xvfb-run -a -s '-screen 0 1280x720x24' godot --path . --rendering-driver vulkan --resolution 1280x720 \
##     --script tools/fx_view.gd -- <out_dir> <fx key>[#sub] ...  (times sampled: 0.02 0.06 0.12 0.3 s)
var out := ""
var keys: Array = []

func _init() -> void:
	var a := OS.get_cmdline_user_args()
	out = a[0]
	keys = a.slice(1)
	DirAccess.make_dir_recursive_absolute(out)
	_run.call_deferred()

func _run() -> void:
	Engine.time_scale = 0.05   # llvmpipe frames are slow; short effects need a slowed clock
	var world := Node3D.new()
	root.add_child(world)
	var env := WorldEnvironment.new()
	env.environment = Environment.new()
	env.environment.background_mode = Environment.BG_COLOR
	env.environment.background_color = Color(0.18, 0.2, 0.24)
	world.add_child(env)
	var floor_mi := MeshInstance3D.new()
	var pm := PlaneMesh.new(); pm.size = Vector2(20, 20)
	floor_mi.mesh = pm
	world.add_child(floor_mi)
	var cam := Camera3D.new()
	world.add_child(cam)
	cam.look_at_from_position(Vector3(0, 1.6, 4.5), Vector3(0, 0.8, 0))
	cam.current = true
	for key in keys:
		var parts: PackedStringArray = key.split("#")
		for t in [0.03, 0.15, 0.5]:   # effect seconds after play()
			var fx := UnityFX.create(parts[0], parts[1] if parts.size() > 1 else "")
			if fx == null:
				print("MISSING ", key); break
			fx.auto_free = false
			world.add_child(fx)
			fx.position = Vector3(0, 0.8, 0)
			fx.rotation_degrees = Vector3(0, -90, 0)   # effects that point along +Z face the right side
			fx.play()
			await create_timer(t, true, false, false).timeout
			if t == 0.01: for e in fx.find_children("*", "CPUParticles3D", true, false): print(e.get_path(), " emit=", e.emitting, " amt=", e.amount, " life=", e.lifetime, " scale=", e.scale_amount_min, " vis=", e.is_visible_in_tree())
			await RenderingServer.frame_post_draw
			var img := root.get_texture().get_image()
			img.save_png("%s/%s_%03d.png" % [out, key.replace("/", "_").replace("#", "_"), int(t * 1000)])
			fx.queue_free()
			await process_frame
	quit()
