extends SceneTree
## G18 legacy Unity Animation clips (LegacyAnim): real clip lengths, the pets' Idle / Move / Attack,
## the Warrior Flag's run speed, the BEAM BAY beam's texture scroll and second material, and the
## map iUVAnim scrolling (Map013 light beams, Map014 shields).
##   godot --headless --path . --script tools/legacy_anim_test.gd
var fails := 0

func expect(c: bool, w: String) -> void:
	print(("PASS " if c else "FAIL ") + w)
	if not c: fails += 1

func step(p, secs: float) -> void:
	var t := 0.0
	while t < secs - 0.0001:
		p.advance(0.05); t += 0.05

func player_with(n: Node, clip: String):
	for p in n.find_children("Animation", "AnimationPlayer", true, false):
		if p.has_animation(clip): return p
	return null

func _init() -> void:
	await process_frame
	var LA = load("res://game/core/legacy_anim.gd")
	var FXC = load("res://game/core/unity_fx.gd")
	var holder := Node3D.new()
	root.add_child(holder)

	# ---- real clip lengths (Unidot leaves 1 s)
	expect(absf(LA.clip("Down_Up").length - 3.0) < 0.01, "Down_Up is 3 s (KOH tower change)")
	expect(absf(LA.clip("Idle_4").length - 5.0) < 0.01, "Idle_4 is 5 s (KOH tower idle)")
	expect(absf(LA.clip("Open_idle").length - 4.0) < 0.01, "Open_idle is 4 s (bomb)")
	expect(absf(LA.clip("weapon_060_a").length - 1.0) < 0.01, "weapon_060_a (material curves only) is 1 s")

	# ---- pets: Move in a match, Idle in the shop, Attack then back to Move
	var rig = load("res://game/core/rig.gd").new()
	holder.add_child(rig)
	rig.setup("Role02")
	rig.mount_props(["41"])
	var pet = rig.props.get("41")
	expect(pet != null, "Halloween pet mounted")
	var pp = player_with(pet, "Move") if pet else null
	expect(pp != null and pp.current_animation == "Move", "Halloween pet loops Move in a match (MechanicalEyeIdleState)")
	if pp:
		expect(pp.get_animation("Move").loop_mode == Animation.LOOP_LINEAR, "Move loops")
		expect(absf(pp.get_animation("Move").length - 10.6667) < 0.01, "Move keeps its 10.7 s length")
		var bone_tracks := 0
		var mv: Animation = pp.get_animation("Move")
		for i in mv.get_track_count():
			if String(mv.track_get_path(i)).contains(":Bip01"): bone_tracks += 1
		expect(bone_tracks > 50, "Move drives the pet's bones (%d tracks)" % bone_tracks)
		var sk := pet.find_child("Skeleton3D", true, false) as Skeleton3D
		var b := sk.find_bone("Bip01 Pelvis") if sk else -1
		var before: Quaternion = sk.get_bone_pose_rotation(b) if b >= 0 else Quaternion()
		step(pp, 0.6)
		var after: Quaternion = sk.get_bone_pose_rotation(b) if b >= 0 else Quaternion()
		expect(b >= 0 and not before.is_equal_approx(after), "the pet's pelvis moves")
	rig.mount_props(["23"])
	var eye = rig.props.get("23")
	var ep = player_with(eye, "Attack") if eye else null
	expect(ep != null, "Mechanical Eye has Attack")
	if ep:
		var pe = load("res://game/core/prop_effects.gd").new()
		pe._play(eye, "Attack")
		expect(ep.current_animation == "Attack", "prop_effects plays the eye's Attack")
		step(ep, ep.get_animation("Attack").length + 0.4)
		expect(ep.current_animation == "Move", "after Attack the eye is back on Move")
		pe.free()
	rig.mount_props(["46"], true)
	var elf = rig.props.get("46")
	var lp = player_with(elf, "Idle") if elf else null
	expect(lp != null and lp.current_animation == "Idle", "Christmas pet idles in the shop")
	if lp:
		expect(LA.play(elf, "Skill"), "the elf has Skill")
		step(lp, lp.get_animation("Skill").length + 0.4)
		expect(lp.current_animation == "Idle", "after Skill the shop elf is back on Idle")

	# ---- Warrior Flag: role_021_flag_idle at speed 2 while running
	rig.mount_props(["31"])
	var flag = rig.props.get("31")
	var fp = player_with(flag, "role_021_flag_idle") if flag else null
	expect(fp != null and fp.current_animation == "role_021_flag_idle", "Warrior Flag waves")
	if fp:
		expect(fp.get_animation("role_021_flag_idle").loop_mode == Animation.LOOP_LINEAR, "the flag loops")
		rig.play("run", false, false, false, 1.0)
		expect(is_equal_approx(fp.speed_scale, 2.0), "running: flag at speed 2 (PlayerRunState)")
		rig.play("idle")
		expect(is_equal_approx(fp.speed_scale, 1.0), "standing: flag back at speed 1")

	# ---- BEAM BAY beam: weapon_060_02 drawn over the mesh, the texture scrolls once per shot
	var beam = FXC.create("weapons/Weapon_060", "FireEffect")
	expect(beam != null, "Weapon_060 FireEffect built")
	if beam:
		var mi := beam.find_child("MeshRenderer", true, false) as MeshInstance3D
		expect(mi != null and mi.material_overlay != null and mi.material_overlay.resource_path.ends_with("weapon_060_02.material"),
			"beam carries its second material weapon_060_02 as overlay")
		var shared: Material = mi.get_surface_override_material(0) if mi else null
		var st0 = shared.get_shader_parameter("main_st") if shared else null
		beam.auto_free = false
		holder.add_child(beam)
		beam.play()
		var bp = player_with(beam, "weapon_060_a")
		expect(bp != null and bp.current_animation == "weapon_060_a", "beam plays weapon_060_a on play()")
		if bp and mi:
			step(bp, 0.5)
			var own: ShaderMaterial = mi.get_surface_override_material(0)
			expect(own != shared, "the playing beam scrolls its own material copy")
			expect(mi.get_node_or_null("LegacyMatRelease") != null, "the copy is dropped before its renderer is freed")
			var st: Vector4 = own.get_shader_parameter("main_st")
			# Unity offset.y 0 -> -2 over 1 s; Godot w = 1 - 1.5 - y -> -0.5 .. 1.5
			expect(absf(st.w - 0.5) < 0.05, "beam V offset half way (%.3f, want 0.5)" % st.w)
			var ov: Vector4 = mi.material_overlay.get_shader_parameter("main_st")
			expect(absf(ov.w - 0.0) < 0.05, "overlay V offset half way (%.3f, want 0.0)" % ov.w)
			expect(shared.get_shader_parameter("main_st") == st0, "the shared material is untouched")
		beam.queue_free()

	# ---- bomb shield: Energy_shield_02 overlay
	var sh = FXC.create("misc/Energy_shield")
	var smi := sh.find_child("MeshRenderer", true, false) as MeshInstance3D if sh else null
	expect(smi != null and smi.material_overlay != null and smi.material_overlay.resource_path.ends_with("Energy_shield_02.material"),
		"bomb shield draws Energy_shield_02 over Energy_shield_01")
	if sh: sh.free()

	# ---- maps: iUVAnim
	for m in [["Map013_Net", "x"], ["Map014_Net", "y"]]:
		var scene = load("res://Assets/Scenes/CoMHalo_%s.scn" % m[0]).instantiate()
		holder.add_child(scene)
		var rows: Array = LA.data().uv_maps[m[0]]
		var go = scene.find_child(rows[0][0], true, false)
		var mi = LA._mesh_of(go) if go else null
		var m0 = mi.get_active_material(0) if mi else null
		var before = m0.get_shader_parameter("main_st") if m0 else null
		var players: Array = LA.map_uv(scene, m[0])
		expect(players.size() > 0, "%s: %d iUVAnim player(s)" % [m[0], players.size()])
		var tracks := 0
		for p in players: tracks += p.get_animation("uv").get_track_count()
		var rdr := 0
		for r in rows:
			var g = scene.find_child(r[0], true, false)
			var gm = LA._mesh_of(g) if g else null
			if gm and gm.get_active_material(0) != gm.mesh.surface_get_material(0) and gm.get_active_material(0).resource_path == "": rdr += 1
		expect(tracks > 0 and rdr == rows.size(), "%s: %d renderers scroll through %d material track(s)" % [m[0], rdr, tracks])
		for p in players: step(p, 0.5)
		var m1 = mi.get_active_material(0) if mi else null
		var after = m1.get_shader_parameter("main_st") if m1 else null
		expect(m1 != m0 and before is Vector4 and after is Vector4 and not (after as Vector4).is_equal_approx(before),
			"%s: %s scrolls (%s -> %s)" % [m[0], rows[0][0], before, after])
		expect(m0.get_shader_parameter("main_st") == before, "%s: the shared material is untouched" % m[0])
		scene.queue_free()

	holder.queue_free()
	await process_frame
	print("LEGACY ANIM TEST: %s (%d failures)" % ["PASS" if fails == 0 else "FAIL", fails])
	quit(1 if fails else 0)
