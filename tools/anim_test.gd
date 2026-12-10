extends SceneTree
## G17: the split-body animation the original Player.cs plays.
##   godot --headless --path . --fixed-fps 60 --script tools/anim_test.gd
## Clip lengths follow the keys, the halves cross-fade (no pop when the state changes), the legs move
## through the whole run cycle, a shot's clip fits the fire interval, the reload clip fits the reload
## time and a death clip plays to its last key. Every suit stands upright in the shared clips (Role13,
## SUIT OF MYSTERY, ships turned bone frames and used to lie on its side).
var failures := 0
const DT := 1.0 / 60.0
const LIMBS := ["Bip01 L Thigh", "Bip01 R Thigh", "Bip01 L Calf", "Bip01 R Calf", "Bip01 L UpperArm", "Bip01 R UpperArm", "Bip01 Spine1"]

func check(ok: bool, message: String) -> void:
	print(("PASS " if ok else "FAIL ") + message)
	if not ok: failures += 1

func _initialize() -> void:
	await process_frame
	var lib: AnimationLibrary = load("res://game/anim/player_anims.res")
	var bad := []
	for n in lib.get_animation_list():
		var a := lib.get_animation(n)
		var last := 0.0
		for t in a.get_track_count():
			if a.track_get_key_count(t) > 0: last = maxf(last, a.track_get_key_time(t, a.track_get_key_count(t) - 1))
		if absf(a.length - maxf(last, 1.0 / 30.0)) > 0.01: bad.append("%s %.2f/%.2f" % [n, a.length, last])
	check(bad.is_empty(), "every clip lasts until its last key (%d wrong %s)" % [bad.size(), bad.slice(0, 4)])
	check(absf(lib.get_animation("Run01_SubmachineGuns_LowerBody").length - 0.5) < 0.02, "Run01 is a 0.5 s stride")
	check(lib.get_animation("Fire01_SubmachineGuns_UpperBody").loop_mode == Animation.LOOP_NONE, "Fire01 plays once per shot")
	check(lib.get_animation("Idle01_SubmachineGuns_UpperBody").loop_mode != Animation.LOOP_NONE, "Idle01 loops")

	var holder := Node3D.new(); root.add_child(holder)
	var r = load("res://game/core/rig.gd").new(); holder.add_child(r)
	r.setup("Role02")
	r.set_suffix("_SubmachineGuns")
	r.tree.callback_mode_process = AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_MANUAL
	var step := func(state: String, n: int, reloading := false, reload_time := 0.0) -> float:
		# advances n frames and returns the largest per-frame limb rotation
		var worst := 0.0
		for f in n:
			var before := _pose(r)
			r.play(state, false, reloading, false, 1.0, reload_time)
			r.tree.advance(DT)
			worst = maxf(worst, _delta(before, _pose(r)))
		return worst
	# the first frame after the state changes: a hard cut jumps the whole way to the new pose
	step.call("idle", 60)
	var to_run: float = step.call("run", 1)
	var steady: float = step.call("run", 40)   # the run cycle's own motion per frame
	var to_idle: float = step.call("idle", 1)
	step.call("idle", 60)
	var pre := _pose(r)
	for h in ["lower", "upper"]: r._go(h, r._clip("Run01", "_%sBody" % h.capitalize()), 0.0, true)
	r.tree.advance(DT)
	var cut: float = _delta(pre, _pose(r))
	print("  first frame of idle->run: cut %.3f rad, cross-fade %.3f; run->idle %.3f (run cycle %.3f)" % [cut, to_run, to_idle, steady])
	check(to_run < cut * 0.35, "idle -> run cross-fades instead of popping")
	check(to_idle <= steady * 1.05, "run -> idle moves no more than the run cycle itself")
	step.call("idle", 30)
	check(r.current_clip("lower").begins_with("Idle01"), "the legs settle on Idle01")

	# legs never stand still while running (the padded 1 s clip held the last key for half a second)
	step.call("run", 30)
	var still := 0
	var thigh: int = r.skeleton.find_bone("Bip01 L Thigh")
	for f in 60:
		var q: Quaternion = r.skeleton.get_bone_pose_rotation(thigh)
		r.play("run", false, false, false, 1.0); r.tree.advance(DT)
		if r.skeleton.get_bone_pose_rotation(thigh).angle_to(q) < 0.0005: still += 1
	check(still <= 2, "the thighs move on every frame of the run cycle (%d still of 60)" % still)

	# a shot: no fade in, sped up to the interval, then back to the run / idle clip
	step.call("idle", 40)
	r.fire(0.1)
	r.play("idle"); r.tree.advance(DT)
	var c: String = r.current_clip("upper")
	check(c == "Fire01_SubmachineGuns_UpperBody", "a shot plays the weapon's Fire01 upper clip")
	var sc: float = r.tree.get("parameters/upper_%s_s/scale" % r._slot.upper)
	check(absf(sc - 0.1333 / 0.1) < 0.05, "a 0.13 s fire clip is sped up to a 0.1 s interval (x%.2f)" % sc)
	check(r.current_clip("lower").begins_with("Fire01"), "a standing shot also plays the Fire01 legs")
	step.call("idle", 12)
	check(r.current_clip("upper").begins_with("Idle01"), "after the shot the upper body fades back to Idle01")
	r.fire(1.0)
	step.call("idle", 4)
	check(r.current_clip("upper").begins_with("Fire01"), "a slow weapon keeps its fire clip at speed 1")
	step.call("idle", 6)
	check(r.current_clip("upper").begins_with("Idle01"), "...and returns once the 0.13 s clip is over")
	var sustained: float = 0.0
	for i in 30:   # automatic fire: every shot restarts the clip, holding the aim pose
		if i % 6 == 0: r.fire(0.1)
		var before := _pose(r)
		r.play("idle"); r.tree.advance(DT)
		if i > 0 and i % 6 != 0: sustained = maxf(sustained, _delta(before, _pose(r)))
	check(r.current_clip("upper").begins_with("Fire01"), "automatic fire keeps the fire clip up")

	# reload fits the reload time (PlayerReloadState: speed = clip length / reload time)
	step.call("idle", 30)
	r.play("idle", false, true, false, 1.0, 2.6); r.tree.advance(DT)
	sc = r.tree.get("parameters/upper_%s_s/scale" % r._slot.upper)
	check(r.current_clip("upper") == "Reload01_SubmachineGuns_UpperBody" and absf(sc - 1.3 / 2.6) < 0.02, "the 1.3 s reload clip fits a 2.6 s reload (x%.2f)" % sc)
	var to_reload: float = step.call("idle", 20, true, 2.6)
	check(to_reload < 0.15, "the reload clip cross-fades in (%.3f rad/frame)" % to_reload)
	step.call("idle", 160)
	check(r.current_clip("upper").begins_with("Idle01"), "the upper body returns to idle after the reload")

	# skills cross-fade in from their first key and back out
	r.play_special("Spin01_Knife")
	var into_skill: float = step.call("run", 10)
	r.stop_special()
	step.call("run", 30)
	check(r.current_clip("lower").begins_with("Run01"), "a skill hands back to the run cycle")
	print("  skill blend-in %.3f rad/frame" % into_skill)

	# death: the whole clip, including the part past 1 s that used to be cut
	r.set_suffix("_Knife2")
	r.play_death()
	check(r.anim.current_animation == "Death01_Knife2" and r.anim.current_animation_length > 1.6, "Death01_Knife2 plays its full %.2f s" % r.anim.current_animation_length)
	r.revive()
	r.tree.advance(DT)
	check(r.tree.active and r.current_clip("lower").begins_with("Idle01"), "revive snaps back to idle")

	# G18: Avatar_015 (Sarutobi, Role21) runs its legs at x0.75 (PlayerRunState), arms at full speed
	var ninja = load("res://game/core/rig.gd").new(); holder.add_child(ninja)
	ninja.setup("Role21")
	ninja.set_suffix("_Knife2")   # Shadow (weapon_015)
	ninja.tree.callback_mode_process = AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_MANUAL
	for f in 30:
		ninja.play("run", false, false, false, 1.2); ninja.tree.advance(DT)
	var lo_s: float = ninja.tree.get("parameters/lower_%s_s/scale" % ninja._slot.lower)
	var up_s: float = ninja.tree.get("parameters/upper_%s_s/scale" % ninja._slot.upper)
	check(absf(lo_s - 0.9) < 0.01 and absf(up_s - 1.2) < 0.01, "Sarutobi's legs run at x0.75 of the arms (%.2f / %.2f)" % [lo_s, up_s])
	r.play("run", false, false, false, 1.2); r.tree.advance(DT)
	check(absf(float(r.tree.get("parameters/lower_%s_s/scale" % r._slot.lower)) - 1.2) < 0.01, "other avatars run their legs at the full speed")

	# every suit is posed upright by the shared clips (AvatarMounter: the mesh rides Player.prefab's
	# bones). The skinning transform (bone pose x bind pose) of the body mesh must turn the mesh like
	# Role02's in the same idle frame; a turned skeleton laid Role13 on its side.
	var skin_turn := func(s) -> Dictionary:
		var sk: Skeleton3D = s.skeleton
		var out := {}
		for mi in sk.get_children():
			if not (mi is MeshInstance3D and mi.skin): continue
			for i in mi.skin.get_bind_count():
				var nm := String(mi.skin.get_bind_name(i))
				var bi := sk.find_bone(nm)
				if bi >= 0 and not out.has(nm): out[nm] = (sk.get_bone_global_pose(bi) * mi.skin.get_bind_pose(i)).basis.get_rotation_quaternion()
		return out
	var posed := func(model: String):
		var s = load("res://game/core/rig.gd").new(); holder.add_child(s)
		s.setup(model)
		s.set_suffix("_SubmachineGuns")
		s.tree.callback_mode_process = AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_MANUAL
		for k in 10:
			s.play("idle", false, false, false, 1.0); s.tree.advance(DT)
		return s
	var ref_rig = posed.call("Role02")
	var ref_turn: Dictionary = skin_turn.call(ref_rig)
	ref_rig.queue_free()
	var lying := []
	for f in DirAccess.get_files_at("res://Assets/Resources/avatars"):
		if not f.ends_with(".prefab.scn"): continue
		var model := f.get_slice(".prefab", 0)
		var s = posed.call(model)
		var worst := 0.0
		var turn: Dictionary = skin_turn.call(s)
		for nm in ["Bip01 Pelvis", "Bip01 Spine", "Bip01 Spine1", "Bip01 Head"]:
			if turn.has(nm) and ref_turn.has(nm): worst = maxf(worst, rad_to_deg(turn[nm].angle_to(ref_turn[nm])))
		if worst > 15.0: lying.append("%s %.0f deg" % [model, worst])
		s.queue_free()
	check(lying.is_empty(), "every suit stands upright in the idle pose %s" % [lying])

	holder.queue_free()
	await process_frame
	print("ANIM: %s (%d failures)" % ["PASS" if failures == 0 else "FAIL", failures])
	quit(1 if failures else 0)

func _pose(r) -> Array:
	var out := []
	for b in LIMBS:
		var i: int = r.skeleton.find_bone(b)
		out.append(r.skeleton.get_bone_pose_rotation(i) if i >= 0 else Quaternion.IDENTITY)
	return out

func _delta(a: Array, b: Array) -> float:
	var worst := 0.0
	for i in a.size(): worst = maxf(worst, (a[i] as Quaternion).angle_to(b[i]))
	return worst
