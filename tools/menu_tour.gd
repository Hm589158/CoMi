extends SceneTree
## G18 menu tour: opens every front-end screen and clicks each of its buttons with real mouse input,
## breadth first (it replays the route from the screen to come back), and saves a picture of every
## new menu state with the problems it found boxed on it. Then it plays one match per mode for the
## HUD, the pause panel and the battle report.
##   xvfb-run -a -s '-screen 0 2576x1189x24' godot --path . --rendering-driver vulkan --resolution 2576x1189 \
##     --script tools/menu_tour.gd -- ar --touch log/QA_G18/menus/ [depth=4] [max=450] [screens=lobby,shop] [nomatch]
##   ("--touch" gives the phone HUD: joystick, fire and jump buttons; without it the HUD is the desktop one)
##   (headless it still runs every check, without pictures)
## Checks on every state, over the visible widgets of every NGUI view and every native Label:
##   error     engine errors / warnings while the state opened                       (fails the run)
##   glyph     a character the label's font cannot draw (a box on screen)            (fails the run)
##   texture   an image widget with no texture                                       (fails the run)
##   blocked   a click that reached no button (something invisible sits on top)     (fails the run)
##   offscreen a text, button or small image that runs past the screen edge          (red box)
##   overflow  a text larger than the box the layout gives it                        (red box)
##   overlap   two texts of the same panel drawn over each other                     (red box)
##   small     a text under 15 screen pixels high on the phone                       (orange box)
##   covered   the click landed on another button than the one aimed at              (orange box)
##   dead      a click that changed nothing visible                                  (yellow box)
## Output: <dir>menu_tour.md / .json, NNN_<screen>.jpg per state (half size), sheet_<screen>_N.jpg
## contact sheets with the state numbers. The user's save and settings are restored at the end.

const START := ["lobby", "shop", "options", "title"]   # each start gets an equal share of the clicks
const SHOT_SCALE := 0.5
const TILE := Vector2i(644, 297)
const SHEET_COLS := 3
const SHEET_ROWS := 4
const PER_GROUP := 2      # list items of one kind clicked per state (shop rows, map cards...)
const PER_GROUP_SCREEN := 8
const EXPAND_PER_GROUP := 2   # states reached through the same kind of button that are opened further
const HARD := ["error", "glyph", "texture", "blocked"]
const COLORS := {"offscreen": Color(1, 0.1, 0.1), "overflow": Color(1, 0.1, 0.1), "overlap": Color(1, 0.1, 0.6),
	"small": Color(1, 0.55, 0.0), "covered": Color(1, 0.55, 0.0), "dead": Color(1, 0.9, 0.0),
	"glyph": Color(0.7, 0.2, 1.0), "texture": Color(0.7, 0.2, 1.0), "blocked": Color(0.7, 0.2, 1.0)}

class Capture extends Logger:
	var mutex := Mutex.new()
	var lines: Array[String] = []
	func _log_error(function: String, file: String, line: int, code: String, rationale: String, _editor: bool, error_type: int, _bt: Array[ScriptBacktrace]) -> void:
		var t := "%s %s%s (%s:%d %s)" % ["W" if error_type == ERROR_TYPE_WARNING else "E", code,
			(" | " + rationale) if rationale != "" else "", file.get_file(), line, function]
		mutex.lock(); lines.append(t); mutex.unlock()
	func _log_message(message: String, error: bool) -> void:
		if error:
			mutex.lock(); lines.append("E " + message.strip_edges()); mutex.unlock()
	func take() -> Array[String]:
		mutex.lock(); var l := lines.duplicate(); lines.clear(); mutex.unlock()
		return l

var capture := Capture.new()
var out_dir := ""
var gui := false
var max_depth := 4
var max_clicks := 450
var do_match := true
var starts: Array = START
var states := []          # {id, screen, route, label, shot, issues}
var seen := {}            # signature -> state id
var problems := {}        # dedup key -> {kind, screen, what, states}
var dead := []            # [screen, route label, button]
var covered := []
var to_match := {}        # "screen|path" -> true: the click starts a match (played in the match phase)
var clicks := 0
var group_clicks := {}    # "screen|group" -> count
var thumbs := {}          # screen -> [[id, Image]]
var _hits := []
var game
var prof

# ---------------------------------------------------------------- the current UI
func scene_key() -> String:
	var cs = current_scene
	if cs == null: return "-"
	return cs.scene_file_path.get_file().get_basename()

func views() -> Array:
	var out := []
	if current_scene == null: return out
	for n in current_scene.find_children("*", "Control", true, false):
		if n.has_method("find_path") and n.has_method("_pick"): out.append(n)
	return out

func _target(v, path: String) -> Dictionary:
	var c = v.nodes.get(path)
	if c == null or not is_instance_valid(c): return {}
	var b = c.get_node_or_null("_hit")
	if b == null or not b.is_visible_in_tree(): return {}
	var r: Rect2 = b.get_global_rect().abs().intersection(root.get_visible_rect())
	if r.get_area() < 4.0: return {}
	var pos := r.get_center()
	if not v._inside_clips(path, pos): return {}
	return {"pos": pos, "rect": b.get_global_rect().abs()}

## The buttons a finger could press now: visible, on screen, topmost in their view at their centre.
func clickables() -> Array:
	var out := []
	var vs := views()
	for vi in vs.size():
		var v = vs[vi]
		if not v.is_visible_in_tree() or not v.handle_input: continue
		for e in v._buttons:
			if int(e.depth) == -1000000: continue   # drag-only scroll surfaces
			var t := _target(v, e.path)
			if t.is_empty() or v._pick(t.pos) != e.path or _covered_by_view(vs, vi, t.pos): continue
			out.append({"vi": vi, "path": e.path, "name": v.data[e.path].name, "group": _group(e.path), "rect": t.rect})
	return out

## A view drawn above this one (a popup and its full-screen block) takes the touch at pos.
func _covered_by_view(vs: Array, vi: int, pos: Vector2) -> bool:
	var v = vs[vi]
	for wi in vs.size():
		var w = vs[wi]
		if wi == vi or not w.is_visible_in_tree() or not w.handle_input: continue
		var above: bool = int(w.z_base) > int(v.z_base) or int(w.z_base) == int(v.z_base) and wi > vi
		if above and w._pick(pos) != "": return true
	return false

static func _group(path: String) -> String:
	var re := RegEx.create_from_string("[0-9~]+")
	return re.sub(path, "#", true)

func signature(detail := false) -> String:
	var parts := [scene_key()]
	var vs := views()
	for vi in vs.size():
		var v = vs[vi]
		if not v.is_visible_in_tree(): continue
		var vis := []
		for p in v.nodes:
			var c = v.nodes[p]
			if not is_instance_valid(c) or not c.is_visible_in_tree(): continue
			if detail:
				var w = v.widgets.get(p)
				var extra := ""
				if w is Label: extra = w.text
				elif w is TextureRect or w is NinePatchRect: extra = str(w.texture.get_instance_id()) if w.texture else "-"
				vis.append("%s=%s%s" % [p, extra, c.modulate.to_html()])
			else: vis.append(p)
		vis.sort()
		parts.append("%d:%d" % [vi, ",".join(vis).hash()])
	if detail: parts.append("%d/%d/%s" % [prof.gold, prof.crystal, JSON.stringify(game.settings).md5_text()])
	return "|".join(parts).md5_text()

# ---------------------------------------------------------------- driving it
func settle() -> void:
	var last = current_scene
	var stable := 0
	for i in 240:
		await process_frame
		if current_scene != null and current_scene == last: stable += 1
		else: stable = 0; last = current_scene
		if stable >= 8: break
	if scene_key() == "loading": await _finish_loading()
	await create_timer(0.35, true).timeout   # fades and pop-in tweens
	await process_frame

func _finish_loading() -> void:
	for i in 120:   # the map loads on a thread: never leave the loading screen before it is done
		await create_timer(0.25, true).timeout
		if scene_key() != "loading": break
	for i in 20: await process_frame

func goto_route(route: Dictionary) -> bool:
	get_root().get_node("Game").goto(route.screen)
	await settle()
	for c in route.clicks:
		var r: Dictionary = await click(int(c[0]), String(c[1]))
		if not r.ok: return false
	return true

func _on_hit(_name: String, path: String, vi: int) -> void:
	_hits.append([vi, path])

## A real left click (motion, press, release) at the button's centre. Returns which button got it.
func click(vi: int, path: String) -> Dictionary:
	var vs := views()
	if vi >= vs.size(): return {"ok": false}
	var t := _target(vs[vi], path)
	if t.is_empty(): return {"ok": false}
	_hits.clear()
	var cbs := []
	for i in vs.size():
		var cb := _on_hit.bind(i)
		vs[i].clicked.connect(cb)
		cbs.append([vs[i], cb])
	var m := InputEventMouseMotion.new()
	m.position = t.pos; m.global_position = t.pos
	root.push_input(m, true)
	var d := InputEventMouseButton.new()
	d.button_index = MOUSE_BUTTON_LEFT; d.pressed = true; d.position = t.pos; d.global_position = t.pos
	root.push_input(d, true)
	await process_frame
	var u: InputEventMouseButton = d.duplicate()
	u.pressed = false
	root.push_input(u, true)
	for x in cbs:
		if is_instance_valid(x[0]) and x[0].clicked.is_connected(x[1]): x[0].clicked.disconnect(x[1])
	clicks += 1
	var got: Array = _hits.duplicate()
	await settle()
	return {"ok": true, "hits": got, "rect": t.rect}

func route_label(route: Dictionary) -> String:
	var s: Array = [route.screen]
	for c in route.clicks: s.append(_short(String(c[1])))
	return " › ".join(s)

static func _short(path: String) -> String:
	var parts := path.split("/")
	var n := parts[parts.size() - 1]
	if n in ["Button", "Background", "Label"] and parts.size() > 1: n = parts[parts.size() - 2] + "/" + n
	return n

# ---------------------------------------------------------------- checks
func _alpha(n: Node) -> float:
	var a := 1.0
	var x = n
	while x != null:
		if x is CanvasItem:
			a *= x.modulate.a
			if x == n: a *= x.self_modulate.a
		x = x.get_parent()
	return a

func _in_scroll(n: Node) -> bool:
	return _scroll_clip(n) != null

## The clip window of the scroll list holding n (the parent of its "_content"), or null.
func _scroll_clip(n: Node):
	var x = n.get_parent()
	while x != null:
		if x.name == "_content": return x.get_parent()
		x = x.get_parent()
	return null

func _ui_scale() -> float:
	return root.get_visible_rect().size.y / 720.0 * (float(root.size.y) / root.get_visible_rect().size.y)

func _has_glyph(f: Font, c: int) -> bool:
	if f.has_char(c): return true
	for fb in f.fallbacks:
		if fb != null and _has_glyph(fb, c): return true
	return false

## The text's own box (global), from its font, alignment and wrap.
func text_rect(l: Label) -> Rect2:
	var f := l.get_theme_font("font")
	var fs := l.get_theme_font_size("font_size")
	var wrap := l.size.x if l.autowrap_mode != TextServer.AUTOWRAP_OFF else -1.0
	var ts := f.get_multiline_string_size(l.text, HORIZONTAL_ALIGNMENT_LEFT, wrap, fs)
	var x := 0.0
	var y := 0.0
	if l.horizontal_alignment == HORIZONTAL_ALIGNMENT_CENTER: x = (l.size.x - ts.x) * 0.5
	elif l.horizontal_alignment == HORIZONTAL_ALIGNMENT_RIGHT: x = l.size.x - ts.x
	if l.vertical_alignment == VERTICAL_ALIGNMENT_CENTER: y = (l.size.y - ts.y) * 0.5
	elif l.vertical_alignment == VERTICAL_ALIGNMENT_BOTTOM: y = l.size.y - ts.y
	var xf := l.get_global_transform()
	return Rect2(xf * Vector2(x, y), ts * xf.get_scale()).abs()

func _panel_of(views_list: Array) -> Dictionary:
	var out := {}
	for vi in views_list.size():
		for o in views_list[vi]._order: out[o[3]] = "%d:%d" % [vi, int(o[0]) + int(views_list[vi].z_base) * 1000]
	return out

func audit() -> Array:
	var out := []
	var vr := root.get_visible_rect()
	var vs := views()
	var panel := _panel_of(vs)
	var names := {}   # widget Control -> its NGUI path
	for v in vs:
		for p in v.widgets: names[v.widgets[p]] = p
	var labels := []
	var px := float(root.size.y) / vr.size.y   # screen pixels per canvas unit
	var all: Array = current_scene.find_children("*", "Control", true, false)
	for n in all:
		if not n.is_visible_in_tree() or _alpha(n) < 0.05: continue
		var where: String = names.get(n, String(current_scene.get_path_to(n)))
		if n is Label:
			if n.text.strip_edges() == "": continue
			var f: Font = n.get_theme_font("font")
			var bad := ""
			for i in n.text.length():
				var ch: int = n.text.unicode_at(i)
				if ch > 32 and not _has_glyph(f, ch) and not bad.contains(n.text[i]): bad += n.text[i]
			var tr := text_rect(n)
			var clip = _scroll_clip(n)
			if clip != null:
				tr = tr.intersection(clip.get_global_rect().abs())
				if tr.get_area() <= 0.0: continue   # scrolled out of its list
			if bad != "": out.append({"kind": "glyph", "what": "%s: no glyph for '%s' in \"%s\"" % [_short(where), bad, n.text.left(40)], "rect": tr})
			var ng: Dictionary = n.get_meta("ngui", {})
			if not ng.is_empty() and int(ng.get("overflow", 0)) in [0, 1]:
				var req: Vector2 = n.get_meta("req_size", Vector2(ng.w, ng.h))
				var fs: int = n.get_theme_font_size("font_size")
				var wrap: float = req.x if n.autowrap_mode != TextServer.AUTOWRAP_OFF else -1.0
				var ts := f.get_multiline_string_size(n.text, HORIZONTAL_ALIGNMENT_LEFT, wrap, fs)
				if ts.x > req.x * 1.06 + 3.0 or ts.y > req.y + fs * 0.6:
					out.append({"kind": "overflow", "what": "%s: \"%s\" needs %dx%d, box %dx%d" % [_short(where), n.text.left(40).replace("\n", " "), ts.x, ts.y, req.x, req.y], "rect": tr})
			var screen_h: float = float(n.get_theme_font_size("font_size")) * n.get_global_transform().get_scale().y * px
			if gui and screen_h < 15.0 and not where.contains("BuildVersion"):
				out.append({"kind": "small", "what": "%s: \"%s\" %.0f px high" % [_short(where), n.text.left(30).replace("\n", " "), screen_h], "rect": tr})
			if not _in_scroll(n) and not vr.grow(3.0).encloses(tr):
				out.append({"kind": "offscreen", "what": "%s: \"%s\" past the screen edge" % [_short(where), n.text.left(30).replace("\n", " ")], "rect": tr})
			labels.append({"n": n, "rect": tr, "panel": panel.get(n, "native"), "where": where})
		elif n is TextureRect or n is NinePatchRect or n is TextureProgressBar:
			var tex = n.texture_progress if n is TextureProgressBar else n.texture
			var r: Rect2 = n.get_global_rect().abs()
			if tex == null and n.get_parent() and n.get_parent().get("name") != "_clip":
				if n.has_meta("tour_ok_empty") == false and r.get_area() > 16.0 and (n is NinePatchRect or n is TextureProgressBar or n.get_class() == "TextureRect"):
					out.append({"kind": "texture", "what": "%s: no texture" % _short(where), "rect": r})
			# the frame strips (BG-TL, BG-LeftTop...) hang over the screen edges by design
			if tex != null and not _in_scroll(n) and not where.get_file().begins_with("BG") and r.size.x < vr.size.x * 0.6 and r.size.y < vr.size.y * 0.6:
				var inside := r.intersection(vr).get_area()
				if r.get_area() > 64.0 and inside < r.get_area() * 0.9:
					out.append({"kind": "offscreen", "what": "%s: image %d%% off screen" % [_short(where), int(100.0 - inside * 100.0 / r.get_area())], "rect": r})
	# buttons whose touch area leaves the screen
	for c in clickables():
		var r: Rect2 = c.rect
		if r.size.x >= vr.size.x * 0.9 or r.size.y >= vr.size.y * 0.9: continue   # full-screen blockers
		var inside := r.intersection(vr).get_area()
		if inside < r.get_area() * 0.75:
			out.append({"kind": "offscreen", "what": "%s: button %d%% off screen" % [_short(c.path), int(100.0 - inside * 100.0 / r.get_area())], "rect": r})
	# port-made panels (developer / graphics options...) drawn over an original button's art
	var natives := []
	for n in all:
		if (n is PanelContainer or n is Panel) and n.is_visible_in_tree() and _alpha(n) > 0.05 and not n.has_meta("ngui"):
			natives.append(n)
	if not natives.is_empty():
		for c in clickables():
			var v = vs[int(c.vi)]
			var art := Rect2()
			for p in v.widgets:
				if (p == c.path or p.begins_with(c.path + "/")) and v.widgets[p].is_visible_in_tree() and _alpha(v.widgets[p]) > 0.05:
					var wr: Rect2 = _opaque_rect(v.widgets[p])
					if wr.get_area() > 0.0: art = wr if art.size == Vector2.ZERO else art.merge(wr)
			if art.get_area() <= 0.0 or art.size.x >= vr.size.x * 0.9: continue
			for n in natives:
				if n.is_ancestor_of(v) or v.is_ancestor_of(n) and _in_button(n, v, c.path): continue
				var ov: float = art.intersection(n.get_global_rect().abs()).get_area()
				if ov > art.get_area() * 0.02:
					out.append({"kind": "overlap", "what": "panel %s over the button %s (%d%%)" % [n.name, _short(c.path), int(ov * 100.0 / art.get_area())],
						"rect": art.intersection(n.get_global_rect().abs())})
	# texts drawn over each other (same view and panel: a higher panel covering a lower one is fine)
	for i in labels.size():
		for j in range(i + 1, labels.size()):
			var a: Dictionary = labels[i]
			var b: Dictionary = labels[j]
			if a.panel != b.panel: continue
			if a.n.is_ancestor_of(b.n) or b.n.is_ancestor_of(a.n): continue
			# the glyph band: the line box carries the font's empty ascent/descent above and below
			var ra: Rect2 = a.rect.grow_individual(0, -a.rect.size.y * 0.15, 0, -a.rect.size.y * 0.15)
			var rb: Rect2 = b.rect.grow_individual(0, -b.rect.size.y * 0.15, 0, -b.rect.size.y * 0.15)
			var ia: Rect2 = ra.intersection(rb)
			var small := minf(ra.get_area(), rb.get_area())
			if small < 30.0 or ia.get_area() < small * 0.2: continue
			if a.n.text == b.n.text and a.rect.get_center().distance_to(b.rect.get_center()) < 6.0: continue   # stacked glow copies
			out.append({"kind": "overlap", "what": "\"%s\" (%s) over \"%s\" (%s)" % [a.n.text.left(24).replace("\n", " "), _short(a.where),
				b.n.text.left(24).replace("\n", " "), _short(b.where)], "rect": a.rect.merge(b.rect)})
	return out

var _used := {}   # texture id -> its opaque part as a fraction of the texture
## The drawn part of a widget (sprites often carry transparent margins: glow frames).
func _opaque_rect(w: Control) -> Rect2:
	var r: Rect2 = w.get_global_rect().abs()
	var tex = w.get("texture")
	if not (w is TextureRect) or tex == null: return r if w is NinePatchRect or w is Label else Rect2()
	var id: int = tex.get_instance_id()
	if not _used.has(id):
		var img: Image = tex.get_image()
		var f := Rect2(0, 0, 1, 1)
		if img != null and img.get_width() > 0:
			if img.is_compressed(): img.decompress()
			var u := img.get_used_rect()
			f = Rect2(Vector2(u.position) / Vector2(img.get_size()), Vector2(u.size) / Vector2(img.get_size()))
		_used[id] = f
	var fr: Rect2 = _used[id]
	if w.flip_h: fr.position.x = 1.0 - fr.end.x
	if w.flip_v: fr.position.y = 1.0 - fr.end.y
	return Rect2(r.position + fr.position * r.size, fr.size * r.size)

## A native panel built inside the button itself (part of its art) is not an overlap.
func _in_button(n: Node, v, path: String) -> bool:
	var c = v.nodes.get(path)
	return c != null and c.is_ancestor_of(n)

func note(kind: String, what: String, sid: int) -> void:
	var key := "%s|%s|%s" % [kind, states[sid].screen if sid >= 0 else "-", what]
	if not problems.has(key): problems[key] = {"kind": kind, "screen": states[sid].screen if sid >= 0 else "-", "what": what, "states": []}
	if sid >= 0 and not sid in problems[key].states and problems[key].states.size() < 12: problems[key].states.append(sid)

# ---------------------------------------------------------------- recording
func record(route: Dictionary, sig: String, extra := []) -> int:
	var sid := states.size()
	var st := {"id": sid, "screen": scene_key(), "route": route.duplicate(true), "label": route_label(route), "shot": "", "issues": []}
	states.append(st)
	seen[sig] = sid
	var issues: Array = audit()
	issues.append_array(extra)
	for e in capture.take():
		if e.contains("Lambda capture") and e.contains("was freed"): continue
		issues.append({"kind": "error", "what": e.substr(0, 200), "rect": Rect2()})
	for x in issues:
		st.issues.append({"kind": x.kind, "what": x.what})
		note(x.kind, x.what, sid)
	print("#%03d %-8s %s  (%d problems)" % [sid, st.screen, st.label, issues.size()])
	if gui and out_dir != "":
		await RenderingServer.frame_post_draw
		var img: Image = root.get_texture().get_image()
		var k := float(img.get_width()) / root.get_visible_rect().size.x
		for x in issues:
			if x.rect.get_area() > 0.0: _box(img, Rect2(x.rect.position * k, x.rect.size * k), COLORS.get(x.kind, Color.WHITE))
		img.resize(int(img.get_width() * SHOT_SCALE), int(img.get_height() * SHOT_SCALE), Image.INTERPOLATE_BILINEAR)
		st.shot = "%03d_%s.jpg" % [sid, st.screen]
		img.save_jpg(out_dir + st.shot, 0.82)
		var th: Image = img.duplicate()
		th.resize(TILE.x, TILE.y, Image.INTERPOLATE_BILINEAR)
		th.convert(Image.FORMAT_RGB8)
		if not thumbs.has(st.screen): thumbs[st.screen] = []
		thumbs[st.screen].append([sid, th])
	return sid

static func _box(img: Image, r: Rect2, c: Color) -> void:
	var w := img.get_width()
	var h := img.get_height()
	var x0 := clampi(int(r.position.x) - 2, 0, w - 1)
	var y0 := clampi(int(r.position.y) - 2, 0, h - 1)
	var x1 := clampi(int(r.end.x) + 2, 0, w - 1)
	var y1 := clampi(int(r.end.y) + 2, 0, h - 1)
	for t in 3:
		img.fill_rect(Rect2i(x0, clampi(y0 + t, 0, h - 1), x1 - x0 + 1, 1), c)
		img.fill_rect(Rect2i(x0, clampi(y1 - t, 0, h - 1), x1 - x0 + 1, 1), c)
		img.fill_rect(Rect2i(clampi(x0 + t, 0, w - 1), y0, 1, y1 - y0 + 1), c)
		img.fill_rect(Rect2i(clampi(x1 - t, 0, w - 1), y0, 1, y1 - y0 + 1), c)

const DIGITS := ["111101101101111", "010110010010111", "111001111100111", "111001111001111", "101101111001001",
	"111100111001111", "111100111101111", "111001001001001", "111101111101111", "111101111001111"]

static func _number(img: Image, at: Vector2i, n: int, px := 5) -> void:
	var s := str(n)
	img.fill_rect(Rect2i(at.x, at.y, s.length() * 4 * px + px, 7 * px), Color(0, 0, 0, 0.85))
	for i in s.length():
		var d: String = DIGITS[int(s[i])]
		for k in 15:
			if d[k] == "1":
				img.fill_rect(Rect2i(at.x + px + i * 4 * px + (k % 3) * px, at.y + px + (k / 3) * px, px, px), Color(1, 0.9, 0.2))

func contact_sheets() -> Array:
	var made := []
	for scr in thumbs:
		var list: Array = thumbs[scr]
		var per := SHEET_COLS * SHEET_ROWS
		for page in ceili(list.size() / float(per)):
			var part := list.slice(page * per, (page + 1) * per)
			var rows := ceili(part.size() / float(SHEET_COLS))
			var sheet := Image.create_empty(SHEET_COLS * (TILE.x + 6) + 6, rows * (TILE.y + 6) + 6, false, Image.FORMAT_RGB8)
			sheet.fill(Color(0.12, 0.12, 0.12))
			for i in part.size():
				var at := Vector2i(6 + (i % SHEET_COLS) * (TILE.x + 6), 6 + (i / SHEET_COLS) * (TILE.y + 6))
				sheet.blit_rect(part[i][1], Rect2i(Vector2i.ZERO, TILE), at)
				_number(sheet, at + Vector2i(4, 4), int(part[i][0]))
			var name := "sheet_%s_%d.jpg" % [scr, page + 1]
			sheet.save_jpg(out_dir + name, 0.8)
			made.append(name)
	return made

# ---------------------------------------------------------------- front-end tour
func tour_screens() -> void:
	for i in starts.size():
		await _tour_from(starts[i], clicks + (max_clicks - clicks) / (starts.size() - i))

func _tour_from(start: String, budget: int) -> void:
	var queue := [{"screen": start, "clicks": []}]
	var expanded := {}   # "screen|last button group" -> states opened further
	while not queue.is_empty() and clicks < budget:
		var route: Dictionary = queue.pop_front()
		if not await goto_route(route):
			print("   route no longer reachable: ", route_label(route))
			continue
		var sig := signature()
		var sid: int = seen.get(sig, -1)
		if sid < 0: sid = await record(route, sig)
		elif not route.clicks.is_empty() and states[sid].route != route: continue   # opened from its own route
		if route.clicks.size() >= max_depth: continue
		if scene_key() != start and scene_key() in starts: continue   # that screen has its own start
		if not route.clicks.is_empty():
			var ek := "%s|%s" % [scene_key(), _group(String(route.clicks[-1][1]))]
			expanded[ek] = int(expanded.get(ek, 0)) + 1
			if expanded[ek] > EXPAND_PER_GROUP: continue
		var here := scene_key()
		var dirty := false
		var per_group := {}
		for c in clickables():
			if clicks >= budget: break
			var key := "%s|%s" % [here, c.path]
			if to_match.has(key): continue
			if _unsafe(c): continue
			if String(c.name).ends_with("Block"): continue   # a popup's backdrop: it only swallows touches
			var g := "%s|%s" % [here, c.group]
			per_group[c.group] = int(per_group.get(c.group, 0)) + 1
			if per_group[c.group] > PER_GROUP or int(group_clicks.get(g, 0)) >= PER_GROUP_SCREEN and c.group != c.path: continue
			group_clicks[g] = int(group_clicks.get(g, 0)) + 1
			if dirty:
				if not await goto_route(route) or signature() != sig:
					print("   could not come back to #%d for %s" % [sid, c.path]); break
				dirty = false
			var before := signature(true)
			capture.take()
			var r: Dictionary = await click(int(c.vi), String(c.path))
			if not r.ok: continue
			var next := route.duplicate(true)
			next.clicks.append([c.vi, c.path])
			var hit_ok := false
			for h in r.hits: if int(h[0]) == int(c.vi) and String(h[1]) == String(c.path): hit_ok = true
			if r.hits.is_empty():
				note("blocked", "%s: the click reached no button" % _short(c.path), sid)
			elif not hit_ok:
				covered.append([here, route_label(route), _short(c.path), _short(String(r.hits[0][1]))])
				note("covered", "%s: the click went to %s" % [_short(c.path), _short(String(r.hits[0][1]))], sid)
			if scene_key() in ["match", "loading"]:
				to_match[key] = true
				print("   %s starts a match (played in the match phase)" % route_label(next))
				dirty = true
				continue
			var now := signature()
			if now == sig:
				if signature(true) == before and not r.hits.is_empty():
					dead.append([here, route_label(route), _short(c.path)])
					note("dead", "%s: no visible reaction" % _short(c.path), sid)
				elif signature(true) != before: dirty = true
				continue
			dirty = true
			if not seen.has(now):
				await record(next, now)
				queue.append(next)

## Never press: quitting the game (title EXIT -> YES).
func _unsafe(c: Dictionary) -> bool:
	if c.name != "Button_Yes" and c.name != "Button_OK": return false
	var v = views()[int(c.vi)]
	var t: String = v.find_path("Label_Title")
	return t != "" and v.widgets.get(t) is Label and v.widgets[t].text.to_upper().contains("EXIT")

# ---------------------------------------------------------------- matches
func _modes() -> Array:
	var gd = get_root().get_node("Game")
	return [["Team Deathmatch", gd.MAPS[0].id], ["King of the Hill", gd.KOH_MAPS[0].id],
		["Drop the Bomb", gd.BOMB_MAPS[0].id], ["Shooting Range", "Map_Train"]]

func touch(pos: Vector2, down: bool) -> void:
	var t := InputEventScreenTouch.new()
	t.index = 0; t.position = pos; t.pressed = down
	root.push_input(t, true)

func tour_match(mode: String, map_id: String) -> void:
	game.settings.mode = mode
	game.settings.map = map_id
	game.settings.bots_per_team = 4
	var lo: Array = prof.battle_loadout()
	game.settings.weapon = lo[0]
	game.settings.secondary = lo[1] if lo.size() > 1 else ""
	game.settings.loadout = lo
	game.settings.avatar = prof.battle_avatar()
	game.settings.player_name = prof.player_name
	game.start_match()
	await settle()
	await create_timer(0.5, true).timeout
	var route := {"screen": "loading", "clicks": []}
	for i in 240:
		if scene_key() == "match": break
		await create_timer(0.25, true).timeout
	if scene_key() != "match":
		note("error", "%s: the match did not start" % mode, -1); return
	await create_timer(2.5, false).timeout
	var m = current_scene
	route = {"screen": "match", "clicks": [[0, mode]]}
	await record(route, "match|%s|hud" % mode)
	await _close_guides(m, mode)
	# pause with a real touch on the pause button (the HUD reads touches itself)
	var hud = m.hud
	var pr: Rect2 = hud._btn_rect("btn_pause")
	if pr.get_area() > 0.0 and hud._touch:
		touch(pr.get_center(), true); await process_frame; touch(pr.get_center(), false)
	await settle()
	if not paused:
		note("dead", "Button_Hud_Pause: the touch did not pause (%s)" % mode, -1)
		m.toggle_pause(); await settle()
	var pause_route := {"screen": "match", "clicks": [[0, mode], [0, "Hud/Button_Hud_Pause"]]}
	var psid := await record(pause_route, "match|%s|pause" % mode)
	# every pause button but Quit and Resume: sound, music, sensitivity
	var pv = hud.pause_view
	for e in pv._buttons:
		var nm: String = pv.data[e.path].name
		# Slider: the sensitivity bar is dragged, a tap on its centre keeps the value
		if nm in ["Button_Pause_Quit", "Button_Pause_Resume", "Slider"] or nm.ends_with("Block"): continue
		var t := _target(pv, e.path)
		if t.is_empty() or pv._pick(t.pos) != e.path: continue
		var before := signature(true) + str(pv.find_children("*", "TextureRect", true, false).map(func(x): return x.texture.get_instance_id() if x.texture else 0).hash())
		var vi := views().find(pv)
		var r: Dictionary = await click(vi, e.path)
		var after := signature(true) + str(pv.find_children("*", "TextureRect", true, false).map(func(x): return x.texture.get_instance_id() if x.texture else 0).hash())
		if r.ok and before == after: note("dead", "%s: no visible reaction (pause, %s)" % [nm, mode], psid)
		if r.ok and r.hits.is_empty(): note("blocked", "%s: the click reached no button (pause)" % nm, psid)
	var res: String = pv.find_path("Button_Pause_Resume")
	if res != "": await click(views().find(pv), res)
	await settle()
	if paused:
		note("dead", "Button_Pause_Resume: still paused (%s)" % mode, psid)
		m.toggle_pause(); await settle()
	# the battle report
	if mode == "Shooting Range": m.end_training(true)
	else: m._end()
	for i in 80:
		await create_timer(0.25, true).timeout
		if scene_key() == "end": break
	await settle()
	if scene_key() == "end":
		await record({"screen": "end", "clicks": [[0, mode]]}, "end|%s" % mode)
	else:
		note("error", "%s: no battle report after the match" % mode, -1)

## BombGuidePanel opens the first bomb matches and holds the HUD until its OK (shown after 2 s).
func _close_guides(m, mode: String) -> void:
	var gv = m.hud.get("bomb_guide_view")
	if gv == null or not gv.is_visible_in_tree(): return
	await create_timer(2.3, false).timeout
	var ok: String = gv.find_path("Image Button")
	var vi := views().find(gv)
	var r: Dictionary = await click(vi, ok) if ok != "" and vi >= 0 else {"ok": false, "hits": []}
	await settle()
	if gv.is_visible_in_tree():
		note("dead", "BombGuidePanel OK: the guide stays open (%s)" % mode, -1)
	elif r.get("hits", []).is_empty():
		note("blocked", "BombGuidePanel OK: the click reached no button (%s)" % mode, -1)

# ---------------------------------------------------------------- report
func report() -> int:
	var hard := 0
	var md: Array[String] = []
	md.append("# Menu tour %s — %s, %dx%d, locale %s, %s" % [Time.get_datetime_string_from_system(), RenderingServer.get_current_rendering_driver_name(),
		root.size.x, root.size.y, TranslationServer.get_locale(), "touch" if game.is_touch() else "mouse"])
	var by_kind := {}
	for k in problems:
		var p: Dictionary = problems[k]
		by_kind[p.kind] = int(by_kind.get(p.kind, 0)) + 1
		if p.kind in HARD: hard += 1
	md.append("")
	md.append("%d menu states, %d clicks, problems by kind: %s" % [states.size(), clicks, JSON.stringify(by_kind)])
	md.append("Boxes on the pictures: red = off screen / overflow, pink = overlap, orange = small text / covered, purple = glyph / texture.")
	md.append("")
	md.append("## Problems (deduplicated; #N = state number)")
	var keys := problems.keys()
	keys.sort_custom(func(a, b):
		var pa: Dictionary = problems[a]; var pb: Dictionary = problems[b]
		var ha := 0 if pa.kind in HARD else 1; var hb := 0 if pb.kind in HARD else 1
		if ha != hb: return ha < hb
		if pa.kind != pb.kind: return pa.kind < pb.kind
		return pa.screen + pa.what < pb.screen + pb.what)
	for k in keys:
		var p: Dictionary = problems[k]
		md.append("- **%s** [%s] %s  (%s)" % [p.kind, p.screen, p.what, ", ".join(p.states.map(func(x): return "#%d" % x))])
	md.append("")
	md.append("## States")
	for st in states:
		md.append("- #%d `%s` %s — %d problems%s" % [st.id, st.label, ("[%s](%s)" % [st.shot, st.shot]) if st.shot != "" else "", st.issues.size(),
			(": " + "; ".join(st.issues.slice(0, 4).map(func(x): return x.kind + " " + x.what.left(60)))) if not st.issues.is_empty() else ""])
	if not to_match.is_empty():
		md.append("")
		md.append("Clicks that start a match (the match phase plays each mode): " + ", ".join(to_match.keys()))
	if out_dir != "":
		if gui:
			var sheets := contact_sheets()
			md.append("")
			md.append("Contact sheets: " + ", ".join(sheets))
	md.append("")
	md.append("MENU TOUR: %s (%d hard problems, %d layout warnings, %d states)" % ["PASS" if hard == 0 else "FAIL", hard, problems.size() - hard, states.size()])
	print(md[-1])
	if out_dir != "":
		var f := FileAccess.open(out_dir + "menu_tour.md", FileAccess.WRITE)
		f.store_string("\n".join(md) + "\n")
		var js := FileAccess.open(out_dir + "menu_tour.json", FileAccess.WRITE)
		js.store_string(JSON.stringify({"states": states, "problems": problems.values(), "dead": dead, "covered": covered}, "\t"))
	return hard

func _initialize() -> void:
	OS.add_logger(capture)
	var args := OS.get_cmdline_user_args()
	for a in args:
		if a.ends_with("/"): out_dir = a
		elif a.begins_with("depth="): max_depth = int(a.get_slice("=", 1))
		elif a.begins_with("max="): max_clicks = int(a.get_slice("=", 1))
		elif a.begins_with("screens="): starts = Array(a.get_slice("=", 1).split(",", false))
		elif a == "nomatch": do_match = false
	gui = DisplayServer.get_name() != "headless"
	if out_dir != "": DirAccess.make_dir_recursive_absolute(out_dir)
	if args.has("ar"):
		TranslationServer.set_locale("ar")
		root.set_layout_direction(Window.LAYOUT_DIRECTION_RTL)
	await process_frame
	game = root.get_node("Game"); prof = root.get_node("Profile")
	var state = load("res://tools/test_state.gd").new(self)
	state.reset_fixture()
	prof.level = 24; prof.gold = 60000; prof.crystal = 600   # modes unlocked, the shop can sell
	var room_script = load("res://game/ui/screens/room.gd")
	var room_wait = room_script.seconds
	room_script.seconds = 600.0   # the room would start a match by itself while being looked at
	capture.take()
	await tour_screens()
	if do_match:
		for mm in _modes(): await tour_match(mm[0], mm[1])
	room_script.seconds = room_wait
	var hard := report()
	game.goto("title")
	await settle()
	state.restore()
	unload_current_scene()   # free the screen and its renderer data before the engine shuts down
	for i in 4: await process_frame
	quit(1 if hard else 0)
