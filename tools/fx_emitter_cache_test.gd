extends SceneTree
## C3 guard: a cached emitter list must belong to its own clone, even with a primed template.
var failures := 0
func check(ok: bool, message: String) -> void:
	print(("PASS " if ok else "FAIL ") + message)
	if not ok: failures += 1
func _init() -> void:
	await process_frame
	var before := 1 + root.find_children("*","",true,false).size()
	var fx_script = load("res://game/core/unity_fx.gd")
	var key := "weaponbullethitparticles/Weapon_001_BulletHitParticle"
	var first = fx_script.create(key)
	# Prime the out-of-tree template before making the tested instances. Node.duplicate
	# can copy script members; no cloned list may retain the template's child nodes.
	var template = fx_script._templates[fx_script.template_key(key)]
	var template_emitters: Array = template._emitters()
	first.free()
	var left = fx_script.create(key); var right = fx_script.create(key)
	left.auto_free = false; right.auto_free = false
	root.add_child(left); root.add_child(right)
	var ls: Array = left._emitters(); var rs: Array = right._emitters()
	check(not ls.is_empty() and ls.size() == rs.size() and ls.size() == template_emitters.size(), "both instances contain the original emitter roster")
	check(ls.all(func(e): return left.is_ancestor_of(e)) and rs.all(func(e): return right.is_ancestor_of(e)), "emitter references belong to each clone")
	check(ls.all(func(e): return e not in rs and e not in template_emitters), "clones share no emitter node with each other or the template")
	# Keep emission continuous for this isolation assertion; real one-shot timing
	# remains covered by unity_fx_test and the full weapon FX render tests.
	for e in ls + rs:
		e.one_shot = false
		e.emitting = true
	left.stop()
	check(ls.all(func(e): return not e.emitting) and rs.all(func(e): return e.emitting), "stopping one effect leaves the other effect emitting")
	var empty = fx_script.new(); root.add_child(empty)
	empty.play(); empty.stop()
	check(empty._emitters().is_empty(), "an effect without particles still plays and stops")
	left.queue_free(); right.queue_free(); empty.queue_free()
	for i in 15: await process_frame
	check(1 + root.find_children("*","",true,false).size() == before, "freeing the effects returns the tree to its initial node count")
	print("FX EMITTER CACHE: %s (%d failures)" % ["PASS" if failures == 0 else "FAIL", failures])
	quit(1 if failures else 0)
