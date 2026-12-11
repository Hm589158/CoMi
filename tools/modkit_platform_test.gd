extends SceneTree
## Modding platform core (addons/modkit), without the game: services (provide, versions, replace
## stacks, systems switched off, waiters, revert), manifest "provides" / "services" and the
## resolver's service rules (provider first, missing, wrong version, two providers, the game's own
## services, optional services, cycles through services), mod-declared hook points, events and
## registries, components, timers and signal connections owned by a mod, and a ModManager booting
## a library mod and two consumers from a temporary folder (one replaces the library's service,
## one switches a host system off), then shutting them down: everything restored.
##   godot --headless --path . --script tools/modkit_platform_test.gd

var failures := 0
const TMP := "user://modkit_platform_test"
var mgr: ModManager

func check(ok: bool, what: String) -> void:
	if ok: print("PASS ", what)
	else:
		failures += 1
		print("FAIL ", what)

func _init() -> void:
	await process_frame
	_rm(TMP)
	DirAccess.make_dir_recursive_absolute(TMP)
	services()
	manifest_and_resolver()
	await context_parts()
	await manager()
	if mgr: mgr.queue_free()
	_rm(TMP)
	print("MODKIT PLATFORM TEST: %s (%d failures)" % ["PASS" if failures == 0 else "FAIL", failures])
	quit(1 if failures else 0)

# ---------------------------------------------------------------- services
func services() -> void:
	var s := ModServiceRegistry.new()
	var changed := []
	s.changed.connect(func(n): changed.append(n))
	check(s.provide("game", "comi.factions", {"v": "game"}, "1.2.0", "factions", "system"), "services: the host provides a system")
	check(not s.provide("lib", "comi.factions", {}), "services: a taken name is refused")
	check(s.conflicts.size() == 1 and s.conflicts[0].refused == "lib", "services: the refusal is listed as a conflict")
	check(not s.provide("x", "Bad Name", {}) and not s.provide("x", "ok", {}, "one"), "services: bad names and versions refused")
	check(s.get_impl("comi.factions").v == "game" and s.get_impl("comi.factions", "^1.1") != null and s.get_impl("comi.factions", "^2") == null, "services: version ranges")
	s.replace("a", "comi.factions", {"v": "a"})
	s.replace("b", "comi.factions", {"v": "b"})
	check(s.get_impl("comi.factions").v == "b" and s.answering("comi.factions") == "b" and s.provider("comi.factions") == "game" and s.version("comi.factions") == "1.2.0", "services: replacements stack, the provider's version stays")
	s.revert_owner("b")
	check(s.get_impl("comi.factions").v == "a", "services: a replacement removed, the one below answers")
	s.set_enabled("a", "comi.factions", false, "tc")
	s.set_enabled("c", "comi.factions", false)
	check(not s.enabled("comi.factions") and s.get_impl("comi.factions") == null and s.disabled_by("comi.factions").size() == 2, "services: switched off by two mods")
	s.revert_owner("a")
	check(not s.enabled("comi.factions") and s.get_impl("comi.factions") == null, "services: still off while another mod keeps it off")
	s.set_enabled("c", "comi.factions", true)
	check(s.enabled("comi.factions") and s.get_impl("comi.factions").v == "game", "services: back on, the host's implementation again")
	check(s.enabled("never.heard"), "services: an unknown system counts as on")
	var got := []
	s.when_available("consumer", "waves", func(impl): got.append(impl), "^1")
	s.when_available("gone", "waves", func(impl): got.append("gone"))
	s.revert_owner("gone")
	check(got.is_empty(), "services: a waiter waits")
	s.provide("lib", "waves", "W", "1.3.0")
	check(got == ["W"], "services: the waiter is called when the service appears (an owner that left is not)")
	s.when_available("consumer", "waves", func(impl): got.append(impl + "2"))
	check(got == ["W", "W2"], "services: a waiter on a present service is called at once")
	s.revert_owner("lib")
	check(not s.has("waves") and "waves" in changed, "services: the provider's shutdown withdraws it")
	check(s.versions_of("game") == {"comi.factions": "1.2.0"} and s.list().size() == 1, "services: versions_of and list")

# ---------------------------------------------------------------- manifest and resolver
func _m(id: String, ver := "1.0.0", extra := {}) -> ModManifest:
	var d := {"id": id, "name": id, "version": ver, "type": "data", "game_version": "*"}
	d.merge(extra, true)
	return ModManifest.from_dict(d)

func _on(mods: Dictionary) -> Dictionary:
	var e := {}
	for k in mods: e[k] = true
	return e

func manifest_and_resolver() -> void:
	var good := _m("wave_lib", "1.0.0", {"provides": {"waves": "1.4.0", "waves.spawner": "1.0.0"}, "optional_services": {"nemesis": "^1"}})
	check(good.is_valid() and good.provides.size() == 2, "manifest: provides / optional_services parse (%s)" % ", ".join(good.errors))
	check(ModManifest.from_dict(good.to_dict()).to_dict() == good.to_dict(), "manifest: services round trip")
	var bad := _m("bb", "1.0.0", {"provides": {"Bad": "1.0.0", "ok": "x"}, "services": {"ok2": ">>"}})
	check(bad.errors.size() == 3, "manifest: bad service names, versions and ranges (%s)" % ", ".join(bad.errors))
	var host := {"game_id": "comi", "game_version": "0.19.0", "services": {"comi.factions": "1.0.0"}}
	var mods := {"td": _m("td", "1.0.0", {"services": {"waves": "^1"}}), "wave_lib": _m("wave_lib", "1.0.0", {"provides": {"waves": "1.4.0"}}),
		"z": _m("z", "1.0.0", {"priority": 9})}
	var r := ModResolver.resolve(mods, _on(mods), ["td"], host)
	check(r.blocked.is_empty() and r.order.find("wave_lib") < r.order.find("td"), "resolver: a service provider loads before its consumer %s" % str(r.order))
	var m2 := {"td": _m("td", "1.0.0", {"services": {"waves": "^2"}}), "wave_lib": _m("wave_lib", "1.0.0", {"provides": {"waves": "1.4.0"}})}
	r = ModResolver.resolve(m2, _on(m2), [], host)
	check(r.blocked.has("td") and str(r.blocked.td).contains("another version"), "resolver: a service out of range blocks: %s" % str(r.blocked.get("td")))
	r = ModResolver.resolve(m2, {"td": true}, [], host)
	check(r.blocked.has("td") and str(r.blocked.td).contains("not active"), "resolver: a provider turned off blocks: %s" % str(r.blocked.get("td")))
	var m3 := {"td": _m("td", "1.0.0", {"services": {"ghost": "*"}})}
	r = ModResolver.resolve(m3, _on(m3), [], host)
	check(str(r.blocked.get("td")).contains("no installed mod provides"), "resolver: a missing service blocks")
	var m4 := {"a": _m("a", "1.0.0", {"provides": {"waves": "1.0.0"}}), "b": _m("b", "1.0.0", {"provides": {"waves": "1.0.0"}})}
	r = ModResolver.resolve(m4, _on(m4), ["a"], host)
	check(r.blocked.has("b") and str(r.blocked.b).contains("service waves") and not r.blocked.has("a"), "resolver: two providers of a service conflict: %s" % str(r.blocked))
	var m5 := {"c": _m("c", "1.0.0", {"services": {"comi.factions": "^1"}}), "d": _m("d", "1.0.0", {"services": {"comi.factions": "^2"}}), "e": _m("e", "1.0.0", {"provides": {"comi.factions": "1.0.0"}})}
	r = ModResolver.resolve(m5, _on(m5), [], host)
	check(not r.blocked.has("c") and r.blocked.has("d") and r.blocked.has("e"), "resolver: the game's own services (range checked; no mod may provide one): %s" % str(r.blocked))
	var m6 := {"p": _m("p", "1.0.0", {"services": {"qs": "*"}, "provides": {"ps": "1.0.0"}}), "q": _m("q", "1.0.0", {"services": {"ps": "*"}, "provides": {"qs": "1.0.0"}})}
	r = ModResolver.resolve(m6, _on(m6), [], host)
	check(r.blocked.has("p") and r.blocked.has("q") and str(r.blocked.p).contains("circular"), "resolver: a cycle through services blocks both")
	var m7 := {"o": _m("o", "1.0.0", {"optional_services": {"nem": "^1"}}), "n": _m("n", "1.0.0", {"provides": {"nem": "1.1.0"}})}
	r = ModResolver.resolve(m7, _on(m7), ["o"], host)
	check(r.order == ["n", "o"], "resolver: an optional service's provider loads first %s" % str(r.order))
	r = ModResolver.resolve(m7, {"o": true}, [], host)
	check(r.order == ["o"] and r.blocked.is_empty(), "resolver: an optional service missing is fine")

# ---------------------------------------------------------------- context parts
func _ctx(id: String, ev: ModEventBus, hk: ModHookBus, sv: ModServiceRegistry, regs: Dictionary) -> ModContext:
	var c := ModContext.new()
	c.id = id
	c.manifest = _m(id)
	c.logger = ModLogger.new(id, "")
	c.events = ev
	c.hooks = hk
	c.services = sv
	c.registries = regs
	return c

func context_parts() -> void:
	var ev := ModEventBus.new()
	var hk := ModHookBus.new()
	var sv := ModServiceRegistry.new()
	var regs := {}
	var lib := _ctx("lib", ev, hk, sv, regs)
	var app := _ctx("app", ev, hk, sv, regs)
	# a mod's own hook point, used by another mod
	var hp := lib.declare_hook("wave_size", true, "size of a wave", {"wave": "int"}, "int")
	check(hp == "lib.wave_size" and hk.is_declared(hp), "context: a mod declares its own hook point")
	app.modify(hp, func(v, a): return v + a.wave)
	check(hk.modify(hp, 10, {"wave": 3}) == 13, "context: another mod takes part in it")
	var en := lib.declare_event("wave_started", "a wave began", {"wave": "int"})
	var heard := []
	app.on(en, func(p): heard.append(p.wave))
	lib.emit(en, {"wave": 2})
	check(heard == [2] and ev.declared.has("lib.wave_started"), "context: a mod's own event, declared and heard")
	# a mod's own registry
	var reg := lib.create_registry("towers", {"required": ["damage"]})
	check(regs.has("lib.towers") and reg.name == "lib.towers", "context: a mod creates a registry")
	check(app.register("lib.towers", "laser", {"damage": 5}) == "app:laser" and app.register("lib.towers", "bad", {}) == "", "context: another mod registers in it (schema checked)")
	app.cleanup()
	check(not reg.has("app:laser") and not hk.active(hp) and not ev.has_listeners(en), "context: a consumer's cleanup undoes its entries, hooks and listeners")
	# services through the context
	check(lib.provide("waves", {"n": 1}) and app.service("waves").n == 1 and app.service("waves", "^2") == null, "context: provide / service with a range")
	app.replace_service("waves", {"n": 2})
	app.disable("comi.tasks")
	check(app.service("waves").n == 2 and not app.is_enabled("comi.tasks"), "context: replace_service and disable")
	# components, timers, connections (need a tree)
	var host_node := Node3D.new()
	root.add_child(host_node)
	var comp := ModComponent.new()
	app.manager = null
	var attached = app.attach(host_node, comp, "glow")
	check(attached == comp and comp.host == host_node and comp.component_id == "app:glow" and ModComponent.find(host_node, "app:glow") == comp and app.component(host_node, "glow") == comp, "context: a component attached and found")
	check(ModComponent.ids_on(host_node) == ["app:glow"] and ModComponent.hosts_with(self, "app:glow") == [host_node], "context: components listed by node and by id")
	var second := Node.new()
	app.attach(host_node, second, "glow")
	await process_frame
	check(ModComponent.find(host_node, "app:glow") == second and not is_instance_valid(comp), "context: attaching the same id replaces the old component")
	var ticks := [0]
	var holder := Node.new()
	root.add_child(holder)
	var t := Timer.new()
	holder.add_child(t)
	t.wait_time = 0.02
	t.timeout.connect(func(): ticks[0] += 1)
	app.connect_to(host_node.renamed, func(): ticks[0] += 100)
	host_node.name = "Renamed"
	check(ticks[0] == 100, "context: connect_to connects")
	app.cleanup()
	await process_frame
	host_node.name = "Again"
	check(ticks[0] == 100 and ModComponent.find(host_node, "app:glow") == null, "context: cleanup disconnects and detaches components")
	check(app.service("waves").n == 1 and app.is_enabled("comi.tasks"), "context: cleanup undoes the replacement and the switch")
	lib.cleanup()
	check(not regs.has("lib.towers") and not hk.is_declared(hp) and not ev.declared.has(en) and app.service("waves") == null, "context: the library's cleanup removes its registry, hook point, event and service")
	host_node.queue_free()
	holder.queue_free()

# ---------------------------------------------------------------- manager
func _write(p: String, text: String) -> void:
	DirAccess.make_dir_recursive_absolute(p.get_base_dir())
	var f := FileAccess.open(p, FileAccess.WRITE)
	f.store_string(text)
	f.close()

func _mt(id: String, type := "script", extra := {}) -> String:
	var d := {"id": id, "name": id, "version": "1.0.0", "type": type, "game_version": ">=0.1", "api_version": "^1", "entry": "main.gd"}
	d.merge(extra, true)
	return JSON.stringify(d)

func _boot(users: String) -> void:
	if mgr:
		mgr.shutdown_all()
		mgr.queue_free()
		await process_frame
	mgr = ModManager.new()
	mgr.setup({"game_id": "comi", "game_version": "0.19.0", "api_version": "1.0.0", "builtin_dir": TMP + "/none", "user_dir": users, "data_dir": TMP + "/mdata"})
	mgr.services.provide("comi", "comi.tasks", null, "1.0.0", "tasks", "system")
	mgr.services.provide("comi", "comi.bot_brain", "soldier", "1.0.0", "default bot brain", "system")
	root.add_child(mgr)
	mgr.boot(PackedStringArray())
	await process_frame
	await process_frame

func manager() -> void:
	var users := TMP + "/mods"
	# consumers first by name and by the player's order: only "services" puts the library first
	_write(users + "/a_consumer/mod.json", _mt("a_consumer", "script", {"services": {"counter": "^1"}}))
	_write(users + "/a_consumer/main.gd", "extends RefCounted\nvar n := -1\nfunc _mod_init(c):\n\tn = c.service(\"counter\").next()\n\tc.disable(\"comi.tasks\")\n\tc.replace_service(\"comi.bot_brain\", \"a_consumer:brain\")\n")
	_write(users + "/b_override/mod.json", _mt("b_override", "script", {"services": {"counter": "^1"}}))
	_write(users + "/b_override/main.gd", "extends RefCounted\nfunc _mod_init(c):\n\tc.service(\"counter\").step = 10\n")
	_write(users + "/z_lib/mod.json", _mt("z_lib", "script", {"provides": {"counter": "1.2.0"}}))
	_write(users + "/z_lib/counter.gd", "extends RefCounted\nvar v := 0\nvar step := 1\nfunc next() -> int:\n\tv += step\n\treturn v\n")
	_write(users + "/z_lib/main.gd", "extends RefCounted\nfunc _mod_init(c):\n\tc.provide(\"counter\", load(c.path(\"counter.gd\")).new())\n")
	_write(users + "/wants_ghost/mod.json", _mt("wants_ghost", "script", {"services": {"ghost.api": "*"}}))
	_write(users + "/wants_ghost/main.gd", "extends RefCounted\n")
	await _boot(users)
	for id in ["a_consumer", "b_override", "z_lib", "wants_ghost"]: mgr.set_trusted(id, true)
	mgr.config.order = ["a_consumer", "b_override", "wants_ghost", "z_lib"]
	mgr.config.save_file()
	await _boot(users)
	var order := mgr.load_order
	check(order.find("z_lib") < order.find("a_consumer") and order.find("z_lib") < order.find("b_override"), "manager: the library loads before its consumers despite the player's order %s" % str(order))
	check(mgr.registry.get_entry("wants_ghost").state_name() == "blocked" and "\n".join(mgr.registry.get_entry("wants_ghost").errors).contains("ghost.api"), "manager: a mod needing a missing service is blocked")
	var a = mgr.registry.get_entry("a_consumer").instance
	check(a != null and a.n == 1, "manager: the consumer used the library's service in its init")
	check(mgr.services.get_impl("counter").next() == 11, "manager: the second consumer configured the same service object")
	check(not mgr.services.enabled("comi.tasks") and mgr.services.get_impl("comi.bot_brain") == "a_consumer:brain", "manager: a mod switched a host system off and replaced another")
	check(mgr.diagnostics().contains("OFF by a_consumer") and mgr.diagnostics().contains("answering a_consumer"), "manager: diagnostics show switched and replaced systems")
	mgr.shutdown_all()
	check(mgr.services.enabled("comi.tasks") and mgr.services.get_impl("comi.bot_brain") == "soldier" and not mgr.services.has("counter"), "manager: shutting down restores the host's systems and withdraws mod services")

func _rm(p: String) -> void:
	var d := DirAccess.open(p)
	if d == null: return
	d.include_hidden = true
	for f in d.get_files(): d.remove(f)
	for s in d.get_directories(): _rm(p.path_join(s))
	DirAccess.remove_absolute(p)
