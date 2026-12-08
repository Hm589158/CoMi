extends SceneTree
## Workshop screen (game/ui/screens/workshop.gd) on the demo registry (workshop/registry/: the SDK's
## example mods published with `mod_cli.gd -- publish`), served on 127.0.0.1 with its links pointed
## at the local server, with a test mods folder: WORKSHOP from the Mod Manager, the list and its
## source line, search / type / tabs, details (versions, changelog, review, no ratings), INSTALL of
## an older version then UPDATE (kept copy, RESTORE), dependencies confirmed together, a code mod's
## warning then TRUST & INSTALL (trusted), FAVORITE, UNINSTALL, REPORT (the filled-in form link),
## offline (cached list), back to the Mod Manager; the layout in Arabic (RTL).
##   godot --headless --path . --script tools/workshop_ui_test.gd [-- ar]
##   xvfb-run godot --path . --script tools/workshop_ui_test.gd -- --shots=log/QA_workshop [ar]   (pictures)

const TestState = preload("res://tools/test_state.gd")
const DIR := "user://workshop_ui_test"
const REGISTRY := "res://workshop/registry"
var failures := 0
var shots := ""
var scr

func check(ok: bool, what: String) -> void:
	print(("PASS " if ok else "FAIL ") + what)
	if not ok: failures += 1

func _init() -> void:
	await process_frame
	var ar := OS.get_cmdline_user_args().has("ar")
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--shots="): shots = a.substr(8)
	var locale0 := TranslationServer.get_locale()
	if ar: TranslationServer.set_locale("ar")
	if shots != "":
		root.size = Vector2i(2576, 1189)
		DirAccess.make_dir_recursive_absolute(shots)
	var state := TestState.new(self)
	state.reset_fixture()
	var mods = root.get_node("Mods")
	var game = root.get_node("Game")
	var mgr: ModManager = mods.manager
	var user0 := mgr.user_dir
	var data0 := mgr.data_dir
	var ws0: WorkshopService = mods.workshop
	_rm(DIR)
	# the demo registry, served locally with its links rewritten (as `mod_cli.gd -- serve` does)
	var srv := WorkshopDevServer.new()
	srv.root = ProjectSettings.globalize_path(REGISTRY)
	root.add_child(srv)
	check(srv.start() > 0, "a local server for the demo registry")
	var ix = JSON.parse_string(FileAccess.get_file_as_string(REGISTRY + "/index.json"))
	for m in ix.mods:
		for v in m.versions: v.url = srv.url("packages/" + str(v.url).get_file())
		if m.has("icon"): m.icon = srv.url("icons/" + str(m.icon).get_file())
	srv.override["index.json"] = JSON.stringify(ix).to_utf8_buffer()
	await _reboot(mgr, DIR + "/mods", DIR + "/data")
	var ws := WorkshopService.new()
	ws.setup(mgr, [{"kind": "url", "url": srv.url("index.json"), "id": "dev", "title": "Demo registry", "local": true}], DIR + "/ws")
	root.add_child(ws)
	mods.workshop = ws
	# ---- the Mod Manager has WORKSHOP
	change_scene_to_file("res://game/ui/screens/mods.tscn")
	for i in 6: await process_frame
	var wb: Button = current_scene.find_child("WorkshopButton", true, false)
	check(wb != null and wb.is_visible_in_tree(), "the Mod Manager has a WORKSHOP button")
	if wb: wb.pressed.emit()
	for i in 6: await process_frame
	scr = current_scene
	check(scr.scene_file_path.ends_with("workshop.tscn"), "WORKSHOP opens the Workshop")
	await _until(func(): return not ws.refreshing and not ws.items().is_empty())
	check(_rows().size() == 4 and scr._status.text.contains("4 mods"), "the demo registry is listed: %s (%s)" % [str(_rows()), scr._status.text])
	await _shot("1_browse")
	# ---- search and filters
	scr._search.text = "hello"
	scr._search.text_changed.emit("hello")
	check(_rows() == ["workshop_hello"], "search finds Workshop Hello (%s)" % str(_rows()))
	scr._search.text = ""
	scr._search.text_changed.emit("")
	scr._type.select(6)
	scr._type.item_selected.emit(6)
	check(_rows() == ["streak_hud"], "TYPE: RUNS CODE (%s)" % str(_rows()))
	scr._type.select(0)
	scr._type.item_selected.emit(0)
	# ---- details
	_select("workshop_hello")
	check(scr._primary.text == "INSTALL", "an uninstalled mod offers INSTALL (%s)" % scr._primary.text)
	check(scr._versions.find_child("V_1_1_0", false, false) != null and scr._versions.find_child("V_1_0_0", false, false) != null, "VERSIONS lists 1.1.0 and 1.0.0")
	check(_texts(scr._versions).contains("damage 44 to 48"), "...with the changelog")
	check(_chips().has("NO CODE") and scr._info.get_parsed_text().contains("No ratings or download counts"), "data mod marked NO CODE; no invented ratings")
	# ---- install the older version from VERSIONS, then UPDATE
	var older: Button = _button_in(scr._versions.find_child("V_1_0_0", false, false), "INSTALL")
	check(older != null, "an older version can be installed")
	older.pressed.emit()
	await process_frame
	check(scr._progress_box.visible and scr._primary.text == "DOWNLOADING...", "the download shows its progress")
	await _until(func(): return not ws.downloader.busy())
	await _shot("2_installed_older")
	check(ws.have_version("workshop_hello") == "1.0.0" and DirAccess.dir_exists_absolute(DIR + "/mods/workshop_hello") or FileAccess.file_exists(DIR + "/mods/workshop_hello.zip"), "1.0.0 installed through the mod manager")
	await process_frame
	_dismiss()   # the restart offer
	_select("workshop_hello")
	check(scr._primary.text == "UPDATE TO 1.1.0" and (scr._tabs.updates as Button).text == "UPDATES (1)", "then UPDATE TO 1.1.0, and the UPDATES tab counts it (%s)" % scr._primary.text)
	scr._primary.pressed.emit()
	await _until(func(): return not ws.downloader.busy())
	await process_frame
	_dismiss()
	_select("workshop_hello")
	check(ws.have_version("workshop_hello") == "1.1.0" and scr._primary.text == "DISABLE", "updated to 1.1.0; it is on (%s)" % scr._primary.text)
	var kept = scr._versions.find_child("Kept_1_0_0", false, false)
	check(kept != null and _button_in(kept, "RESTORE") != null, "the old version is kept, with RESTORE")
	# ---- a dependency: both confirmed together
	_select("neon_arsenal_plus")
	scr._primary.pressed.emit()
	await process_frame
	var pop = _popup()
	check(pop != null and _texts(pop).contains("Neon Arsenal 1.0.0"), "installing Neon Arsenal Plus lists its dependency first")
	await _shot("3_dependencies")
	if pop: pop._on_btn("Button_Yes", "")
	await _until(func(): return not ws.downloader.busy())
	await process_frame
	_dismiss()
	check(ws.have_version("neon_arsenal") == "1.0.0" and ws.have_version("neon_arsenal_plus") == "1.0.0", "both installed")
	# ---- a code mod: the warning, then TRUST & INSTALL
	_select("streak_hud")
	check(scr._notice.get_parsed_text().contains("Nobody has reviewed") and _chips().has("RUNS CODE, NOT REVIEWED"), "a script mod says it runs code and is not reviewed")
	scr._primary.pressed.emit()
	await process_frame
	pop = _popup()
	check(pop != null and _texts(pop).contains("not sandboxed") and _texts(pop).contains("TRUST & INSTALL"), "INSTALL asks first, with the honest warning")
	await _shot("4_code_warning")
	if pop: pop._on_btn("Button_Yes", "")
	await _until(func(): return not ws.downloader.busy())
	await process_frame
	_dismiss()
	check(ws.have_version("streak_hud") == "1.0.0" and mgr.config.trust.has("streak_hud"), "installed and trusted after the warning")
	# ---- tabs, favourites
	scr._set_tab("installed")
	check(_rows().size() == 4, "INSTALLED lists the four (%s)" % str(_rows()))
	scr._set_tab("browse")
	_select("workshop_hello")
	_button_in(scr._actions, "FAVORITE").pressed.emit()
	await process_frame
	scr._set_tab("favorites")
	check(_rows() == ["workshop_hello"], "FAVORITES (%s)" % str(_rows()))
	scr._set_tab("updates")
	check(_rows().is_empty() and _texts(scr._list).contains("up to date"), "UPDATES: nothing left")
	scr._set_tab("browse")
	# ---- uninstall
	_select("neon_arsenal_plus")
	_button_in(scr._actions, "UNINSTALL").pressed.emit()
	await process_frame
	pop = _popup()
	if pop: pop._on_btn("Button_Yes", "")
	await process_frame
	_select("neon_arsenal_plus")
	check(ws.have_version("neon_arsenal_plus") == "" and scr._primary.text == "INSTALL", "UNINSTALL removes it (to the trash)")
	# ---- report
	_select("workshop_hello")
	_button_in(scr._actions, "REPORT").pressed.emit()
	await process_frame
	check(scr._overlay != null and _texts(scr._overlay).contains("MALICIOUS OR HARMFUL CODE"), "REPORT offers the reasons")
	await _shot("5_report")
	var url: String = scr.report_url(ws, ws.item("workshop_hello"), "Crashes or breaks the game")
	check(url.begins_with("https://github.com/Hm589158/CoMI-Mod-Registry/issues/new?template=report-mod.yml") and url.contains("mod-id=workshop_hello") and url.contains("mod-version=1.1.0"), "...and opens the registry's report form, filled in (%s)" % url)
	scr._close_overlay()
	# ---- RESTORE the kept copy
	_select("workshop_hello")
	_button_in(scr._versions.find_child("Kept_1_0_0", false, false), "RESTORE").pressed.emit()
	await process_frame
	pop = _popup()
	if pop: pop._on_btn("Button_Yes", "")
	await process_frame
	await process_frame
	_dismiss()
	_select("workshop_hello")
	check(ws.have_version("workshop_hello") == "1.0.0" and scr._primary.text == "UPDATE TO 1.1.0", "RESTORE puts 1.0.0 back without a download")
	# ---- layout (also in Arabic: nothing mirrored off its place)
	var vr: Rect2 = scr.get_viewport_rect()
	var pr: Rect2 = scr._primary.get_global_rect()
	check(vr.encloses(pr) and pr.position.x > (scr._list.get_global_rect() as Rect2).end.x, "the main button is on screen, right of the list (%s)" % pr)
	check((scr._tabs.browse as Button).get_global_rect().position.x < (scr._tabs.favorites as Button).get_global_rect().position.x and scr._search.get_global_rect().position.x < scr._sort.get_global_rect().position.x, "tabs and filters run left to right")
	await _shot("6_detail")
	# ---- offline: the cached list stays
	srv.stop()
	ws.net.timeout = 3.0
	scr._on_refresh()
	await _until(func(): return not ws.refreshing)
	scr._refresh()
	check(_rows().size() == 4 and scr._status.text.contains("offline copy"), "offline: the last list stays, and it says so (%s)" % scr._status.text)
	# ---- back
	scr.on_back()
	for i in 6: await process_frame
	check(current_scene.scene_file_path.ends_with("mods.tscn"), "BACK returns to the Mod Manager")
	# ---- clean up
	mods.workshop = ws0
	ws.queue_free()
	srv.queue_free()
	await _reboot(mgr, user0, data0)
	game.refresh_maps()
	state.restore()
	TranslationServer.set_locale(locale0)
	_rm(DIR)
	print("WORKSHOP UI TEST: %s (%d failures)" % ["PASS" if failures == 0 else "FAIL", failures])
	Edition.force(-1)
	quit(1 if failures else 0)

func _rows() -> Array:
	return scr._list.get_children().filter(func(c): return c.name.begins_with("Row_") and not c.is_queued_for_deletion()).map(func(c): return str(c.name).substr(4))

func _select(id: String) -> void:
	scr._selected = id
	scr._refresh()

func _chips() -> Array:
	var out := []
	for c in scr._head_chips.get_children():
		if c.is_queued_for_deletion(): continue
		for l in c.get_children(): if l is Label: out.append(l.text)
	return out

func _texts(n: Node) -> String:
	var out := []
	for c in n.find_children("*", "", true, false):
		if c.is_queued_for_deletion(): continue
		if c is Label or c is Button: out.append(c.text)
		elif c is RichTextLabel: out.append(c.get_parsed_text())
	return "\n".join(PackedStringArray(out))

func _button_in(n: Node, text: String) -> Button:
	if n == null: return null
	for c in n.find_children("*", "Button", true, false):
		if c.text == text and not c.is_queued_for_deletion(): return c
	return null

func _popup() -> Node:
	for c in scr.get_children():
		if c is NPopup and not c.is_queued_for_deletion(): return c
	return null

## Closes the restart offer (LATER).
func _dismiss() -> void:
	var p = _popup()
	if p: p._on_btn("Button_No", "")

func _until(cond: Callable, frames := 1800) -> void:
	for i in frames:
		if cond.call(): return
		await process_frame

func _shot(name: String) -> void:
	if shots == "": return
	for i in 6: await process_frame
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png(shots.path_join("workshop_%s.png" % name))

func _reboot(mgr: ModManager, user_dir: String, data_dir: String) -> void:
	mgr.shutdown_all()
	mgr.user_dir = user_dir
	mgr.data_dir = data_dir
	mgr.boot(PackedStringArray())
	await process_frame
	await process_frame

func _rm(p: String) -> void:
	var d := DirAccess.open(p)
	if d == null: return
	d.include_hidden = true
	for f in d.get_files(): d.remove(f)
	for s in d.get_directories(): _rm(p.path_join(s))
	DirAccess.remove_absolute(p)
