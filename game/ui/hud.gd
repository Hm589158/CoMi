extends CanvasLayer
## In-match HUD rebuilt from the original GameUI_YM "HudPopPanel" (NGUI) + PausePopPanel + SniperPanel.
## Visuals come from the original layout; input is multi-touch, hit-tested against the original colliders.

var match_node
var player: Actor
var aim_target = null

# read by PlayerController
var joy := Vector2.ZERO
var fire_held := false
var _look_acc := Vector2.ZERO
var _jump := false
var _reload := false
var _switch := false
var _skill_taps: Array = []

var view: NGUIView
var pause_view: NGUIView
var sniper_view: NGUIView
var hero_view: NGUIView
var hero_status: Label
var _hero_ui_state: Array = []
var _hero_was_dead := false
var overlay: Control           # gameplay feedback drawn above the HUD
var feed: VBoxContainer
var board: PanelContainer
var _board_roster: Array = []
var _board_rows := {}
var damage_numbers: Control
var _touch := false
var _button_touches := {}      # touch index -> button key (visual feedback ownership)
var _touches := {}             # index -> role
var _joy_home := Vector2.ZERO
const JOY_SCALE := 1.15
const JOY_RADIUS := 42.0   # (188 px background - 104 px thumb) / 2
var _hit_t := 0.0
const HIT_TIME := 0.18
var _hit_head := false
## G13 hit markers: kind ("body", "head", "shield", "kill", "immune", "dodge") and how long it lasts.
## The crosshair is the original per-weapon sprite (Hola_GameUI_ForUser.UpdateCrosshair).
var _hit_kind := "body"
var _hit_len := HIT_TIME
const HIT_KIND_TIME := {"kill": 0.45, "immune": 0.35, "dodge": 0.35}
var aim_head := false         # the centre ray is on an enemy's head sphere (G16 scope cue)
var aim_team := false         # the centre ray is on a teammate (Aim_Team: green crosshair)
var _cross_sprite := ""
var _cross_shots := 0
var _cross_weapon: Weapon = null
var _cross_from := 1.0        # m_fCrosshairScaleFac: the pulse starts here and eases back to 1
var _cross_t := CROSS_RETURN
var _cross_home := Vector2.INF
var _dmg_dirs := []
var hit_fx: HitScreenFX       # the original full-screen hit effect (G20)
var _notice_t := 0.0
var _gun_id := ""

const P := {
	"timer": "Top/Label_Hud_Timer", "left_score": "TopCenterInfo/Label_Hud_LeftScore", "right_score": "TopCenterInfo/Label_Hud_RightScore",
	"score_l": "Slider_Hud_Score/Image_Hud_LeftScore", "score_r": "Slider_Hud_Score/Image_Hud_RightScore",
	"hp": "Slider_Hud_HP/Image_Hud_HP", "shield": "Slider_Hud_Shield/Image_Hud_Shield",
	"energy": "Slider_Hud_Energy/Image_Hud_Energy", "gun": "GameObject_Hud_Gun/Image_Hud_Gun",
	"ammo": "GameObject_Hud_Gun/Label_Hud_BulletCount", "cross": "GameObject_Hud_AimCenter/Image_Hud_Center",
	"countdown": "GameObject_Hud_CountDown/Label_Hud_CountDown", "notice": "Label_Hud_Achievement",
	"team": "Image_TeamFlag/Label_Hud_TeamFlag",
	"btn_pause": "Hud/Button_Hud_Pause", "btn_reload": "TopRight/Button_Hud_WeaponReload", "btn_gun": "GameObject_Hud_Gun/Button",
	"btn_jump": "BottomRight/Button_Hud_Jump", "btn_fire": "BottomRight/Button Fire",
	"joy_root": "BomttomLeft/Joystick_Move", "joy_thumb": "Joystick_Move/Joystick/Thumb",
}
var p := {}   # resolved paths
const AMMO_UNDER_BAR := 26.0   # Z5: virtual px the ammo count drops below an energy bar

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	layer = 10
	_touch = Game.is_touch()
	view = NGUIView.new()
	add_child(view)
	view.handle_input = false   # HUD buttons are hit-tested with multi-touch below
	view.load_json("res://game/ui/ngui/HudPopPanel.json", "", [])
	for k in P: p[k] = view.find_path(P[k])
	# everything the offline TDM does not use
	for hide in ["SkillStopRoot", "TopCenterInfo_Train", "TopCenterInfo_KOH", "BombBuff", "Misc",
			"settle_accounts", "Image_NetworkIndicator", "Image_Team1", "Image_Team2", "Image_Team3", "Bullet_Protoss",
			"Bullet_Arrow", "Image_Hud_Center_protoss", "Image_Hud_Coin", "Image_Hud_LeftArrow", "Image_Hud_RightArrow",
			"Circle", "PressObj", "Sprite (ZT-DIANJI)", "Slider_Hud_Energy", "Image_Hud_LackEnergy", "Guide_Block", "Image_Hud_Fade",
			"GameObject_Hud_Shield"]:
		for path in view.nodes.keys():
			if view.data[path].name == hide: view.nodes[path].visible = false
	# HUD buttons are hit-tested manually (multi-touch); stop them eating emulated mouse events
	for path in view.nodes:
		var hit = view.nodes[path].get_node_or_null("_hit")
		if hit: hit.mouse_filter = Control.MOUSE_FILTER_IGNORE
	if not _touch:
		for k in ["btn_jump", "btn_fire", "joy_root"]: view.nodes[p[k]].visible = false
	view.nodes[p.joy_root].scale *= JOY_SCALE
	_joy_home = view.nodes[p.joy_root].position
	# Halo_HudPopPanel.SetShield (the L/H corner sprites of GameObject_Hud_Shield) has no caller in the
	# original; the hit feedback is SceneHitParticleManager's full-screen effect, under the HUD
	hit_fx = HitScreenFX.new()
	add_child(hit_fx)
	move_child(hit_fx, 0)
	view.set_text(p.countdown, "")
	view.set_text(p.notice, "")
	view.set_text(p.team, "BLUE")
	sniper_view = NGUIView.new()
	sniper_view.z_base = 1500
	add_child(sniper_view)
	sniper_view.load_json("res://game/ui/ngui/SniperPanel.json")
	sniper_view.visible = false
	pause_view = NGUIView.new()
	pause_view.z_base = 3000
	add_child(pause_view)
	pause_view.load_json("res://game/ui/ngui/PausePopPanel.json")
	pause_view.visible = false
	pause_view.clicked.connect(_on_pause_click)
	_add_pause_background()
	_build_hero_select()
	_add_scope_mask()
	_refresh_pause_toggles()
	overlay = Control.new()
	overlay.layout_direction = Control.LAYOUT_DIRECTION_LTR
	overlay.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	overlay.mouse_filter = Control.MOUSE_FILTER_IGNORE
	overlay.z_index = 2000
	overlay.draw.connect(_draw_overlay)
	add_child(overlay)
	damage_numbers = preload("res://game/ui/damage_numbers.tscn").instantiate()
	add_child(damage_numbers)
	feed = VBoxContainer.new()
	feed.layout_direction = Control.LAYOUT_DIRECTION_LTR
	feed.set_anchors_and_offsets_preset(Control.PRESET_TOP_RIGHT)
	feed.position = Vector2(-430, 150)
	feed.custom_minimum_size = Vector2(410, 0)
	feed.z_index = 2001
	feed.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(feed)
	board = PanelContainer.new()
	board.layout_direction = Control.LAYOUT_DIRECTION_LTR
	var sb := StyleBoxFlat.new(); sb.bg_color = Color(0.03, 0.06, 0.1, 0.9); sb.set_corner_radius_all(8); sb.set_content_margin_all(18)
	board.add_theme_stylebox_override("panel", sb)
	board.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	board.grow_horizontal = Control.GROW_DIRECTION_BOTH; board.grow_vertical = Control.GROW_DIRECTION_BOTH
	board.visible = false
	board.z_index = 2500
	add_child(board)
	get_viewport().size_changed.connect(_layout_combat_panels)
	board.resized.connect(func(): board.pivot_offset = board.size * 0.5)
	_layout_combat_panels()

## Native overlays use the same NGUI pixel scale as the imported HUD on Android.
func _layout_combat_panels() -> void:
	var k := NGUIView.ui_scale(get_viewport())
	feed.custom_minimum_size.x = 410.0 * k
	# Offsets remain relative to the top-right anchor; position would move an attached
	# Control to negative parent coordinates after a resize.
	feed.offset_left = -430.0 * k
	feed.offset_right = -20.0 * k
	feed.offset_top = 150.0 * k
	feed.offset_bottom = feed.offset_top
	feed.add_theme_constant_override("separation", maxi(1, roundi(4.0 * k)))
	for row in feed.get_children():
		row.add_theme_font_size_override("font_size", maxi(1, roundi(17.0 * k)))
		row.add_theme_constant_override("outline_size", maxi(1, roundi(6.0 * k)))
	board.scale = Vector2.ONE * k

func _label(t: String, size: int) -> Label:
	var l := Label.new()
	l.layout_direction = Control.LAYOUT_DIRECTION_LTR
	l.text_direction = Control.TEXT_DIRECTION_LTR
	l.text = t
	l.add_theme_font_override("font", NGUIView.font(null))
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_outline_color", Color.BLACK)
	l.add_theme_constant_override("outline_size", 6)
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return l

# ---------------------------------------------------------------- events from Match / actors
func watch(a: Actor) -> void:
	watch_blocked(a)
	a.damaged.connect(func(amount, attacker, headshot):
		if amount <= 0.0: return
		if attacker == player and a != player:
			# The shield before the hit decides: a shot that breaks it was still soaked by it.
			_hit_marker("kill" if a.hp <= 0.0 else ("shield" if a.last_hit_had_shield else ("head" if headshot else "body")), headshot)
			damage_numbers.spawn(amount, a.global_position + Vector3.UP * (1.65 if headshot else 1.2), headshot)
			Sfx.play2d(self, "imp_amour" if a.last_hit_had_shield else "imp_bullet_body", -14.0)
		elif a == player:
			# Confirmed damage, not stat/buff changes or damage masked by same-frame healing.
			# Player.OnHitted: blue when the shield soaked the whole hit, red when HP was hit with no
			# shield in the way; a hit that breaks the shield shows neither.
			var shielded: bool = a.last_hit_had_shield and not a.last_hit_pierce
			if shielded and a.shield > 0.0: hit_fx.play(true)
			elif not shielded: hit_fx.play(false)
			if attacker != null and is_instance_valid(attacker) and attacker != player:
				var d: Vector3 = attacker.global_position - player.global_position
				_dmg_dirs.append({"yaw": atan2(-d.x, -d.z), "t": 1.2})
				if _dmg_dirs.size() > 4: _dmg_dirs.pop_front())

## Hits that landed but did nothing still answer the shooter (G13).
func watch_blocked(a: Actor) -> void:
	a.hit_blocked.connect(func(attacker, reason):
		if attacker == player and a != player: _hit_marker(reason, false))

func _hit_marker(kind: String, head: bool) -> void:
	_hit_kind = kind
	_hit_head = head
	_hit_len = HIT_KIND_TIME.get(kind, HIT_TIME)
	_hit_t = _hit_len

## N5 LAN: Hola_GameUI.ShowNetworkIndicator / SetNetworkIndicatorColor (the original's ping light,
## top left; hidden offline).
func set_net_indicator(on: bool, c := Color.GREEN) -> void:
	var path := view.find_path("Image_NetworkIndicator")
	if path == "" or not view.nodes.has(path): return
	view.nodes[path].visible = on
	view.nodes[path].modulate = c

func net_indicator_color() -> Color:
	var path := view.find_path("Image_NetworkIndicator")
	return view.nodes[path].modulate if path != "" and view.nodes.has(path) and view.nodes[path].visible else Color.TRANSPARENT

var notice := ""   # the last notice (tests)

func show_notice(t: String) -> void:
	notice = t
	view.set_text(p.notice, t)
	_notice_t = 1.8

func kill_feed(killer, victim, wid: String, headshot: bool) -> void:
	if killer == player and victim != player:
		var names := {2: "DOUBLE KILL", 3: "TRIPLE KILL", 4: "QUADRA KILL", 5: "MEGA KILL"}
		var t: String = names.get(mini(player.streak, 5), "ENEMY KILLED")
		show_notice(t + ("  HEADSHOT" if headshot else ""))
	var wname := _weapon_name(wid)
	var kname: String = killer.display_name if killer != null and is_instance_valid(killer) and killer != victim else "-"
	var l := _label("%s  [%s%s]  %s" % [kname, wname, " HS" if headshot else "", victim.display_name], 17)
	l.clip_text = true
	l.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	l.add_theme_font_size_override("font_size", maxi(1, roundi(17.0 * NGUIView.ui_scale(get_viewport()))))
	l.add_theme_constant_override("outline_size", maxi(1, roundi(6.0 * NGUIView.ui_scale(get_viewport()))))
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	if killer == player or victim == player: l.modulate = Color(1, 0.9, 0.4)
	elif killer != null and is_instance_valid(killer): l.modulate = Color(1, 0.55, 0.5) if killer.team == 0 else Color(0.55, 0.75, 1)
	feed.add_child(l)
	if feed.get_child_count() > 5:
		var old := feed.get_child(0)
		feed.remove_child(old)   # enforce the cap even before deferred deletion in burst kills
		old.queue_free()
	var tm := Timer.new()   # a child timer: a scene-tree timer would outlive the label on a scene change
	tm.one_shot = true; tm.wait_time = 6.0; tm.autostart = true
	tm.process_mode = Node.PROCESS_MODE_PAUSABLE
	tm.timeout.connect(l.queue_free)
	l.add_child(tm)

## Kill-feed name: weapon TextName, or the skill name for "skill_<type>" / bleed.
static func _weapon_name(wid: String) -> String:
	var w := wid.trim_suffix("_bleed")
	if DB.WEAPONS.has(w): return DB.WEAPONS[w].TextName
	if w == BombMode.WID: return "Bomb"
	if w.begins_with("skill_"):
		var t := w.trim_prefix("skill_")
		if DB.HERO_SKILLS.has(t): return DB.HERO_SKILLS[t].Name
		if DB.SKILLS.has(t): return DB.SKILLS[t].Name
	return wid

func show_pause(on: bool) -> void:
	# Android may swallow touch-up on focus loss. Resume must require a new gesture.
	reset_input()
	# A release-fired Sniper must not treat the discarded touch as a shot on resume.
	if on and player != null and player.weapon.charging: player.weapon.cancel()
	pause_view.visible = on
	if hero_view:
		hero_view.cancel_input()
		hero_view.visible = false
	_refresh_pause_toggles()

func reset_input() -> void:
	for key in _button_touches.values(): view.set_button_pressed(p[key], false)
	_button_touches.clear()
	_touches.clear()
	joy = Vector2.ZERO; fire_held = false; _look_acc = Vector2.ZERO
	_jump = false; _reload = false; _switch = false
	_skill_taps.clear()
	_update_joystick_visual()
	if player:
		var controller := player.get_node_or_null("Controller")
		if controller and controller.has_method("reset_fire_input"): controller.reset_fire_input()

func show_end(_won: bool) -> void:
	damage_numbers.clear()   # results are shown by the EndUI screen

# ---------------------------------------------------------------- per frame
func _process(delta: float) -> void:
	if player == null or match_node == null or get_tree().paused: return
	if match_node.over and (not _button_touches.is_empty() or not _touches.is_empty()): reset_input()
	var t := int(ceil(match_node.time_left))
	view.set_text(p.timer, "%02d:%02d" % [t / 60, t % 60])
	if match_node.get("is_training"):
		_update_training()
	_update_skills()
	if koh: _update_koh(delta)
	if bomb: _update_bomb(delta)
	var mine: int = match_node.score[player.team]
	var theirs: int = match_node.score[1 - player.team]
	view.set_text(p.left_score, str(mine))
	view.set_text(p.right_score, str(theirs))
	var lim := float(maxi(1, match_node.kill_limit))
	view.set_bar(p.score_l, mine / lim)
	view.set_bar(p.score_r, theirs / lim, true)
	view.set_bar(p.hp, player.hp / maxf(1.0, player.max_hp))
	view.set_bar(p.shield, player.shield / maxf(1.0, player.max_shield))
	var w := player.weapon
	if p.get("ammo_bar", "") == "":
		for path in view.nodes:
			if path.contains("Slider_Hud_Bullet/") and view.data[path].has("widget") and int(view.data[path].widget.get("stype", 0)) == 3:
				p["ammo_bar"] = path
	# Hola_GameUI_ForUser.Update / Halo_HudPopPanel.SetBullet*: mutually exclusive
	# count, energy bar, charge cells, or nothing for knives. Hero guns 070/071/073
	# are original categories 017/018/020, so they still use the count display.
	var cells := "Bullet_Protoss" if w.protoss else ("Bullet_Arrow" if w.id == "weapon_072" else "")
	var mode := "none" if w.type == Weapon.KNIFE else ("cells" if cells != "" else ("bar" if w.energy else "text"))
	# G25 Zombies (Z5): an energy gun runs on a limited charge reserve there; its count shows too
	var counted: bool = mode == "text" or (mode == "bar" and w.reserve_max >= 0)
	if p.get("ammo_mode", "") != mode or p.get("ammo_cells", null) != cells or p.get("ammo_counted", false) != counted:
		p["ammo_mode"] = mode
		p["ammo_cells"] = cells
		p["ammo_counted"] = counted
		view.show_node(view.find_path("GameObject_Hud_Gun/Bullet_Protoss"), cells == "Bullet_Protoss")
		view.show_node(view.find_path("GameObject_Hud_Gun/Bullet_Arrow"), cells == "Bullet_Arrow")
		view.show_node(view.find_path("GameObject_Hud_Gun/Slider_Hud_Bullet"), mode == "bar")
		view.show_node(p.ammo, counted)
		# Z5: under the energy bar, the count sits one line lower (it shares the bar's place)
		var lab: Control = view.nodes.get(p.ammo)
		if lab:
			if not p.has("ammo_pos"): p["ammo_pos"] = lab.position
			lab.position = p.ammo_pos + (Vector2(0, AMMO_UNDER_BAR) if mode == "bar" else Vector2.ZERO)
		view.show_node(view.find_path("GameObject_Hud_Gun/Image_Hud_Bullet"), mode == "text")
	if mode == "cells":
		for i in w.mag:
			var cp := view.find_path("%s/Bullet%d" % [cells, i + 1])
			if cp != "": view.show_node(cp, i < w.ammo)
	elif mode == "bar":
		if p.get("ammo_bar", "") != "":
			view.set_bar(p.ammo_bar, float(w.ammo) / maxf(1.0, w.mag))
		if counted: view.set_text(p.ammo, "EMPTY" if w.reserve == 0 and w.ammo == 0 else "%02d/%02d" % [w.ammo, w.reserve])
	elif mode == "text":
		var count := "RELOAD" if w.reloading else "%02d/%02d" % [w.ammo, w.mag if w.reserve < 0 else w.reserve]
		view.set_text(p.ammo, "EMPTY" if w.reserve == 0 and w.ammo == 0 else count)
	else:
		view.set_text(p.ammo, "")
	if _gun_id != player.weapon_id:
		_gun_id = player.weapon_id
		view.set_sprite(p.gun, "Equipments", "g_" + DB.WEAPONS[_gun_id].IconName)
	_update_crosshair(w, delta)
	sniper_view.visible = player.zoomed and player.alive
	_update_scope(delta)
	_update_hero_select()
	# respawn countdown
	if not player.alive and not match_node.over and not hero_view.visible and not match_node.is_zombies:   # Zombies (Z4): downed, no respawn
		view.set_text(p.countdown, "RESPAWN IN %d" % ceili(match_node.respawn_in(player)))
	else:
		view.set_text(p.countdown, "")
	_notice_t -= delta
	view.nodes[view.find_path(P.notice)].modulate.a = clampf(_notice_t * 2.0, 0.0, 1.0)
	_hit_t = maxf(0.0, _hit_t - delta)
	for d in _dmg_dirs: d.t -= delta
	_dmg_dirs = _dmg_dirs.filter(func(d): return d.t > 0.0)
	_update_board()
	if _touch: _update_joystick_visual()
	overlay.queue_redraw()

func _update_board() -> void:
	var want: bool = Input.is_action_pressed("scoreboard") and not match_node.over
	board.visible = want
	if not want: return
	var roster: Array = match_node.roster()
	if roster != _board_roster or _board_rows.is_empty():
		for c in board.get_children():
			board.remove_child(c); c.queue_free()
		_board_roster = roster.duplicate()
		_board_rows.clear()
		var g := GridContainer.new()
		g.layout_direction = Control.LAYOUT_DIRECTION_LTR
		g.columns = 4
		g.add_theme_constant_override("h_separation", 28)
		board.add_child(g)
		for h in ["NAME", "TEAM", "K", "D"]: g.add_child(_label(h, 20))
		for a in roster:
			var c := Color(1, 0.45, 0.4) if a.team == 0 else Color(0.45, 0.7, 1)
			var row := []
			for i in 4:
				var l := _label("", 20); l.modulate = c; g.add_child(l)
				row.append(l)
			_board_rows[a] = row
	for a in roster:
		var texts := [a.display_name, match_node.TEAM_NAMES[a.team], str(a.kills), str(a.deaths)]
		for i in 4:
			var l: Label = _board_rows[a][i]
			if l.text != texts[i]: l.text = texts[i]

func _draw_overlay() -> void:
	if player == null or not player.alive or match_node.over: return
	var c := overlay.size * 0.5
	var k := overlay.size.y / NGUIView.active_height(get_viewport())   # one NGUI pixel (UIRoot PixelPerfect)
	if _hit_t > 0.0: _draw_hit_marker(c, k)
	var r := minf(overlay.size.x, overlay.size.y) * 0.28
	for d in _dmg_dirs:
		var rel: float = angle_difference(player.aim_yaw, d.yaw)
		var ang := -PI * 0.5 - rel
		overlay.draw_arc(c, r, ang - 0.25, ang + 0.25, 16, Color(1, 0.15, 0.1, clampf(d.t, 0.0, 1.0) * 0.8), 7.0 * k)

# ---------------------------------------------------------------- touch input
func _btn_rect(key: String) -> Rect2:
	var n: Control = view.nodes.get(p.get(key, ""), null)
	if n == null or not n.is_visible_in_tree(): return Rect2()
	var hit = n.get_node_or_null("_hit")
	return hit.get_global_rect().grow(8) if hit else Rect2()

## Mode buttons added over the HUD (G25 Zombies BUY): role -> {node: Control, press: Callable}.
var extra_roles := {}

func _role_at(pos: Vector2) -> String:
	for r in extra_roles:
		var n: Control = extra_roles[r].node
		if is_instance_valid(n) and n.is_visible_in_tree() and n.get_global_rect().grow(8).has_point(pos): return r
	for k in ["btn_pause", "btn_reload", "btn_gun", "btn_jump", "btn_fire", "btn_skill1", "btn_skill2", "btn_skill3", "btn_stop1", "btn_stop2"]:
		if _btn_rect(k).has_point(pos): return k
	var pad: Control = view.nodes[p.joy_root]
	# DynJoystick: bounded left half; HUD buttons retain priority.
	if pad.is_visible_in_tree() and Rect2(Vector2.ZERO, Vector2(overlay.size.x * 0.5, overlay.size.y)).has_point(pos): return "joy"
	return "look"

func _input(e: InputEvent) -> void:
	if not _touch or player == null or (hero_view and hero_view.visible) or bomb_guide_open(): return
	if e is InputEventScreenTouch:
		if e.pressed:
			if match_node.over: return
			var role := _role_at(e.position)
			if match_node.halted() and role != "btn_pause": return
			if extra_roles.has(role):
				extra_roles[role].press.call()
				return
			if role.begins_with("btn_") and role != "btn_pause":
				_button_touches[e.index] = role
				view.set_button_pressed(p[role], true)
			match role:
				"btn_pause": match_node.toggle_pause()
				"btn_reload": _reload = true
				"btn_gun": _switch = true
				"btn_skill1": _skill_taps.append(0)
				"btn_skill2": _skill_taps.append(1)
				"btn_skill3": _skill_taps.append(2)
				"btn_stop1": _skill_taps.append(1)   # Actor routes buttons 2/3 to the stop buttons
				"btn_stop2": _skill_taps.append(2)
				"btn_jump": _jump = true
				"btn_fire":
					_touches[e.index] = "fire"; fire_held = true
				"joy":
					if "joy" in _touches.values(): return   # one movement finger; fire stays independent
					_touches[e.index] = "joy"
					view.nodes[p.joy_root].global_position = e.position
					_set_joy(e.position)
				_:
					_touches[e.index] = "look"
		else:
			var button: String = _button_touches.get(e.index, "")
			_button_touches.erase(e.index)
			if button != "" and button not in _button_touches.values(): view.set_button_pressed(p[button], false)
			var role = _touches.get(e.index, "")
			_touches.erase(e.index)
			if role == "joy":
				joy = Vector2.ZERO
				_update_joystick_visual()
			if role == "fire": fire_held = "fire" in _touches.values()
	elif e is InputEventScreenDrag:
		if match_node.halted() or match_node.over: return
		var role = _touches.get(e.index, "")
		if role == "joy":
			_set_joy(e.position)
		elif role == "look" or role == "fire":
			_look_acc += e.relative * 0.005

## DynJoystick.OnPress: relocate to the owning finger; release restores the home position.
func _set_joy(pos: Vector2) -> void:
	var pad: Control = view.nodes[p.joy_root]
	var offset := pad.get_global_transform().affine_inverse() * pos
	joy = offset.limit_length(JOY_RADIUS) / JOY_RADIUS

func _update_joystick_visual() -> void:
	if "joy" not in _touches.values(): view.nodes[p.joy_root].position = _joy_home
	view.nodes[p.joy_thumb].position = joy * JOY_RADIUS

func take_look() -> Vector2:
	var v := _look_acc; _look_acc = Vector2.ZERO; return v
func take_jump() -> bool:
	var v := _jump; _jump = false; return v
func take_reload() -> bool:
	var v := _reload; _reload = false; return v
func take_switch() -> bool:
	var v := _switch; _switch = false; return v
func take_skills() -> Array:
	var v := _skill_taps; _skill_taps = []; return v

# ---------------------------------------------------------------- pause panel (original PausePopPanel)
func _refresh_pause_toggles() -> void:
	if pause_view == null: return
	pause_view.set_sprite(pause_view.find_path("Button_Pause_Sound/Background2"), "GameUI", "O" if Game.settings.get("sound", true) else "X")
	pause_view.set_sprite(pause_view.find_path("Button_Pause_Music/Background2"), "GameUI", "O" if Game.settings.get("music", true) else "X")
	pause_view.set_text(pause_view.find_path("Image_Pause_SensitivityObj/Label_Title"), "SENSITIVITY %.1f" % Game.settings.sensitivity)

func _on_pause_click(name: String, path: String) -> void:
	match name:
		"Button_Pause_Resume": match_node.toggle_pause()
		"Button_Pause_Quit": match_node.quit_match()
		"Button_Pause_Sound":
			Game.settings.sound = not Game.settings.get("sound", true); Game.apply_audio(); _refresh_pause_toggles()
		"Button_Pause_Music":
			Game.settings.music = not Game.settings.get("music", true); Game.apply_audio(); _refresh_pause_toggles()
		"Slider":
			# left half = less sensitive, right half = more (original slider range)
			var hit: Control = pause_view.nodes[path].get_node("_hit")
			var x := (hit.get_global_mouse_position().x - hit.global_position.x) / maxf(1.0, hit.size.x * hit.get_global_transform().get_scale().x)
			Game.settings.sensitivity = snappedf(clampf(0.3 + x * 1.7, 0.3, 2.0), 0.1)
			Game.save_profile()
			_refresh_pause_toggles()

## Original CommonBG for the pause screen (op-bg-x, loaded by Hola_CommonBGUI at runtime in Unity).
func _add_pause_background() -> void:
	var holder := pause_view.find_path("CommonBG_Option")
	if holder == "": return
	var tr := TextureRect.new()
	tr.layout_direction = Control.LAYOUT_DIRECTION_LTR
	tr.texture = load("res://game/ui/textures/op-bg-x.png")
	tr.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	tr.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	tr.size = Vector2(1600, 768); tr.position = -tr.size * 0.5
	tr.mouse_filter = Control.MOUSE_FILTER_IGNORE
	tr.z_as_relative = false
	tr.z_index = pause_view.z_base   # under every pause widget
	pause_view.nodes[holder].add_child(tr)

## Scope: the Unity mask texture and the 130x130 `zhunxin-1` reticle were assigned from code and are
## not in the export, so both are drawn here (G16: a full reticle replaces the bare ring).
## Duplex reticle: heavy posts from the rim, thin lines with mil-dots inside, an open centre with a
## dot and four ticks. The centre takes the aim state: white, red on an enemy, gold on a head, green
## on a teammate, with a soft halo, so a stationary target never needs the small weapon sprite.
const SCOPE_RADIUS := 0.44
const SCOPE_IDLE := Color(1, 1, 1, 0.9)
const SCOPE_ENEMY := Color(1.0, 0.18, 0.12, 1)
const SCOPE_HEAD := Color(1.0, 0.78, 0.15, 1)
const SCOPE_TEAM := Color(0.3, 1.0, 0.4, 1)
var _scope_mat: ShaderMaterial
var _scope_col := SCOPE_IDLE

func _add_scope_mask() -> void:
	for n in ["Sprite - zhunxin 01", "Sprite - zhunxin 02"]:
		var path := sniper_view.find_path(n)
		if path != "": sniper_view.show_node(path, false)
	var mask := ColorRect.new()
	mask.layout_direction = Control.LAYOUT_DIRECTION_LTR
	mask.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var sh := Shader.new()
	sh.code = """shader_type canvas_item;
uniform float radius = 0.44;
uniform vec4 state : source_color = vec4(1.0);
uniform float halo = 0.0;
float band(float d, float w, float aa) { return 1.0 - smoothstep(w - aa, w + aa, d); }
void fragment() {
	vec2 res = 1.0 / SCREEN_PIXEL_SIZE;
	vec2 q = (UV * res - res * 0.5) / res.y;          // centre-relative, screen heights
	float aa = 1.0 / res.y;
	float r = length(q);
	vec2 a = abs(q);
	// outside the lens: black, with a thin dark-teal rim
	float outside = smoothstep(radius - aa * 2.0, radius + aa, r);
	float rim = band(abs(r - radius), 0.0035, aa);
	// lens: darker towards the edge, a faint cool tint
	float vig = smoothstep(radius * 0.55, radius, r) * 0.45;
	vec3 col = vec3(0.0, 0.02, 0.04);
	float alpha = vig;
	// reticle lines on the two axes (distance to the axis, and position along it)
	float along = max(a.x, a.y);
	float across = min(a.x, a.y);
	float post_from = radius * 0.42;
	float post = band(across, 0.0042, aa) * step(post_from, along) * step(along, radius);
	float thin = band(across, 0.0012, aa) * step(0.022, along) * step(along, post_from);
	// mil-dots along the thin lines
	float sp = radius * 0.075;
	float k = round(along / sp);
	float dots = 0.0;
	if (k >= 1.0 && k * sp < post_from - sp * 0.4) {
		vec2 dp = a.x > a.y ? vec2(a.x - k * sp, a.y) : vec2(a.x, a.y - k * sp);
		dots = band(length(dp), 0.0032, aa);
	}
	float ret = max(max(post, thin), dots);
	// a light outline around the dark lines keeps them readable on dark corners and bright sky alike
	float o = aa * 2.2;
	float post_o = band(across, 0.0042 + o, aa) * step(post_from - o, along) * step(along, radius);
	float thin_o = band(across, 0.0012 + o, aa) * step(0.022 - o, along) * step(along, post_from);
	float dots_o = 0.0;
	if (k >= 1.0 && k * sp < post_from - sp * 0.4) {
		vec2 dp = a.x > a.y ? vec2(a.x - k * sp, a.y) : vec2(a.x, a.y - k * sp);
		dots_o = band(length(dp), 0.0032 + o, aa);
	}
	float edge = max(max(post_o, thin_o), dots_o);
	col = mix(col, vec3(0.78, 0.9, 0.92), edge);
	alpha = max(alpha, edge * 0.55);
	col = mix(col, vec3(0.02), ret);
	alpha = max(alpha, ret * 0.95);
	// centre: dot, four short ticks and a halo in the aim-state colour
	float c_dot = band(r, 0.0028, aa);
	float tick = band(across, 0.0011, aa) * step(0.008, along) * step(along, 0.016);
	float h = halo * exp(-r * r / 0.0009) * 0.55;
	float centre = max(c_dot, tick);
	col = mix(col, state.rgb, max(centre, h));
	alpha = max(alpha, max(centre * state.a, h));
	col = mix(col, vec3(0.0), outside);
	alpha = max(alpha, outside);
	col = mix(col, vec3(0.06, 0.25, 0.32), rim * 0.9);
	alpha = max(alpha, rim * 0.95);
	COLOR = vec4(col, alpha);
}"""
	_scope_mat = ShaderMaterial.new(); _scope_mat.shader = sh
	_scope_mat.set_shader_parameter("radius", SCOPE_RADIUS)
	mask.material = _scope_mat
	mask.z_as_relative = false
	mask.z_index = -1   # below every HUD widget, above the 3D view
	sniper_view.add_child(mask)
	sniper_view.move_child(mask, 0)
	var fit := func():
		mask.position = Vector2.ZERO
		mask.size = get_viewport().get_visible_rect().size
	fit.call()
	get_viewport().size_changed.connect(fit)

## The scope centre takes the aim state; the colour eases so a flicker of the ray does not strobe.
func _update_scope(delta: float) -> void:
	if _scope_mat == null or not sniper_view.visible: return
	var enemy: bool = aim_target != null and is_instance_valid(aim_target) and aim_target.team != player.team and aim_target.alive
	var want := SCOPE_TEAM if aim_team else (SCOPE_HEAD if enemy and aim_head else (SCOPE_ENEMY if enemy else SCOPE_IDLE))
	_scope_col = _scope_col.lerp(want, 1.0 - exp(-20.0 * delta))
	_scope_mat.set_shader_parameter("state", _scope_col)
	_scope_mat.set_shader_parameter("halo", 1.0 if (enemy or aim_team) else 0.0)

# ---------------------------------------------------------------- Shooting Range (original TopCenterInfo_Train)
var _train_ui := false
func _update_training() -> void:
	var tr = match_node.training
	if tr == null: return
	if not _train_ui:
		_train_ui = true
		for path in view.nodes:
			var nm: String = view.data[path].name
			if nm == "TopCenterInfo_Train": view.nodes[path].visible = true
			elif nm == "TopCenterInfo" or nm == "Image_TeamFlag": view.nodes[path].visible = false
	view.set_text(view.find_path("TopCenterInfo_Train/Label_Hud_TrainScoreLevel"), "X%d" % tr.level)
	view.set_text(view.find_path("TopCenterInfo_Train/Label_Hud_TrainTotalScore"), str(int(tr.total)))
	view.set_bar(view.find_path("TopCenterInfo_Train/Slider_Hud_Score/Image_Hud_LeftScore"), tr.energy_fraction())

# ---------------------------------------------------------------- G25 Zombies (Extended edition)
## The zombies mode brings its own HUD layer (round, points, buy prompt) in place of the team score.
## `zm` is the mode controller under res://mods/comi_zombies/ (duck-typed: Classic never names it).
func setup_zombies(zm) -> void:
	for path in view.nodes.keys():
		var nm: String = view.data[path].name
		if nm == "TopCenterInfo" or nm == "Image_TeamFlag": view.nodes[path].visible = false
	var zh = zm.hud_node
	zh.hud = self
	add_child(zh)
	extra_roles["zbuy"] = {"node": zh.buy_btn, "press": zm.try_buy}

# ---------------------------------------------------------------- King of the Hill (original TopCenterInfo_KOH)
var koh: KOHMode = null
var _koh_moved_t := 0.0
var _koh_paths := {}

func setup_koh(k: KOHMode) -> void:
	koh = k
	for path in view.nodes:
		var nm: String = view.data[path].name
		if nm == "TopCenterInfo_KOH": view.nodes[path].visible = true
		elif nm == "TopCenterInfo": view.nodes[path].visible = false
	_find_koh_paths()
	for key in ["settle_accounts", "Label_Hud_HillMoved"]: _koh_paths[key] = view.find_path(key)
	k.scored.connect(_on_koh_scored)
	k.hill_moved.connect(_on_koh_moved)
	k.bag_picked.connect(func(a, kind, amount):
		if a == player: show_notice("+%d %s" % [amount, "CRYSTAL" if kind == "Crystal" else "GOLD"]))
	_update_koh(0.0)

func _update_koh(delta: float) -> void:
	view.set_text(_koh_paths.Label_Hud_BlueScore, str(koh.points[1]))
	view.set_text(_koh_paths.Label_Hud_RedScore, str(koh.points[0]))
	view.set_bar(_koh_paths["Slider_Hud_Score_Blue/Image_Hud_LeftScore"], float(koh.points[1]) / KOHMode.TOTAL)
	view.set_bar(_koh_paths["Slider_Hud_Score_Red/Image_Hud_LeftScore"], float(koh.points[0]) / KOHMode.TOTAL)
	view.show_node(_koh_paths.Image_Blue_Coin, koh.last_status < 0)
	view.show_node(_koh_paths.Image_Red_Coin, koh.last_status > 0)
	# HideKOH after kohTimer (1 s)
	if _koh_moved_t > 0.0:
		_koh_moved_t -= delta
		if _koh_moved_t <= 0.0: view.show_node(_koh_paths.settle_accounts, false)

## TopCenterInfo_KOH (shared by Drop the Bomb): each team's score, bar and coin (the coin sits on its bar).
func _find_koh_paths() -> void:
	for key in ["Label_Hud_BlueScore", "Label_Hud_RedScore", "Slider_Hud_Score_Blue/Image_Hud_LeftScore",
			"Slider_Hud_Score_Red/Image_Hud_LeftScore"]:
		_koh_paths[key] = view.find_path("TopCenterInfo_KOH/" + key)
	_koh_paths.Image_Blue_Coin = view.find_path("TopCenterInfo_KOH/Slider_Hud_Score_Blue/Image_Blue_Coin")
	_koh_paths.Image_Red_Coin = view.find_path("TopCenterInfo_KOH/Slider_Hud_Score_Red/Image_Red_Coin")

## Hola_GameUI.AddScoreKOHMessage: "+ N" for the player's own team.
func _on_koh_scored(team: int, amount: int) -> void:
	if player == null or team != player.team: return
	var l := _label("+ %d" % amount, 34)
	l.modulate = Color(1.0, 0.86, 0.25)
	var k := overlay.size.y / NGUIView.active_height(get_viewport())   # one NGUI pixel (UIRoot PixelPerfect)
	l.position = Vector2(overlay.size.x * 0.5 - 40 * k, 92 * k)
	l.add_theme_font_size_override("font_size", int(34 * k))
	l.z_index = 2002
	add_child(l)
	var tw := create_tween()
	tw.tween_property(l, "position:y", l.position.y + 40 * k, 1.2)
	tw.parallel().tween_property(l, "modulate:a", 0.0, 1.2).set_delay(0.5)
	tw.tween_callback(l.queue_free)

## Halo_HudPopPanel.ShowKOH: "Hill has been moved" for one second.
func _on_koh_moved() -> void:
	view.show_node(_koh_paths.settle_accounts, true)
	view.show_node(_koh_paths.Label_Hud_HillMoved, true)
	_koh_moved_t = 1.0

# ---------------------------------------------------------------- tasks (G11)
var task_view: NGUIView
var _task_msg_y := 0.0
var _task_msg_t := -99.0
var task_rows := {}                # NGUI y -> the yellow label living in that row
var _task_queue := []
var _task_busy := false

## Hola_GameUI_ForUser.CompleteTask: a finished mode task opens FinishTaskPopPanel
## (Halo_GetAchivementPopPanel: scale in, 1 s, then it moves away); a repeating task prints its
## description in yellow (Hola_GameUI.SetAchievementText -> SetDamageData_LoopTask), 200 NGUI px
## above the centre, each new one 40 px lower while they keep coming within 2.5 s.
func show_task(t: Dictionary) -> void:
	if t.loop: _loop_task_text(t.desc)
	else:
		_task_queue.append(t)
		if not _task_busy: _next_task_pop()

func _loop_task_text(text: String) -> void:
	var now := Time.get_ticks_msec() / 1000.0
	_task_msg_y = _task_msg_y - 40.0 if now - _task_msg_t < 2.5 else 200.0
	if _task_msg_y < 40.0: _task_msg_y = 200.0   # port: a burst wraps to the top instead of covering the crosshair
	_task_msg_t = now
	# port: a row holds one text; a wrapped burst replaces the old one there instead of overlapping it
	var old = task_rows.get(_task_msg_y)
	if old != null and is_instance_valid(old): old.queue_free()
	var k := overlay.size.y / NGUIView.active_height(get_viewport())
	var l := _label(text, 26)
	l.add_theme_font_size_override("font_size", int(26 * k))
	l.modulate = Color(1.0, 0.86, 0.25)
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	l.size = Vector2(600 * k, 40 * k)
	l.position = Vector2(overlay.size.x * 0.5 - 300 * k, overlay.size.y * 0.5 - _task_msg_y * k)
	l.z_index = 2002
	add_child(l)
	task_rows[_task_msg_y] = l
	var tw := l.create_tween()
	tw.tween_property(l, "position:y", l.position.y - 30 * k, 1.5)
	tw.parallel().tween_property(l, "modulate:a", 0.0, 0.6).set_delay(0.9)
	tw.tween_callback(l.queue_free)

func _next_task_pop() -> void:
	if _task_queue.is_empty():
		_task_busy = false
		return
	_task_busy = true
	var t: Dictionary = _task_queue.pop_front()
	if task_view == null:
		task_view = NGUIView.new()
		task_view.z_base = 1750
		add_child(task_view)
		task_view.load_json("res://game/ui/ngui/GameUI_YM.json", "FinishTaskPopPanel")
	task_view.show_node("FinishTaskPopPanel", true)
	task_view.set_text(task_view.find_path("Label_Achievement_Desc"), t.desc)
	task_view.visible = true
	task_view.modulate.a = 1.0
	var tw := create_tween()
	task_view.scale = Vector2(0.6, 0.6)
	task_view.pivot_offset = task_view.size * 0.5
	tw.tween_property(task_view, "scale", Vector2.ONE, 0.2).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	tw.tween_interval(1.0)
	tw.tween_property(task_view, "position:y", -task_view.size.y * 0.25, 0.5)
	tw.parallel().tween_property(task_view, "modulate:a", 0.0, 0.5)
	tw.tween_callback(func():
		task_view.visible = false
		task_view.position.y = 0.0
		_next_task_pop())
	Sfx.play2d(self, "UI_click", -6.0)

# ---------------------------------------------------------------- Drop the Bomb (Halo_HudPopPanel.SetScore_Bomb*)
var bomb: BombMode = null
var bomb_wait_view: NGUIView
var bomb_guide_view: NGUIView
var _bomb_guide_t := 0.0

## SetScore_Bomb reuses TopCenterInfo_KOH (scores out of 3); SetScore_BombState puts "zhadan_icon"
## on the side whose team carries the bomb. BombWaittingTimerPanel counts the shield down and
## BombGuidePanel opens the first matches (its OK button appears after 2 s).
func setup_bomb(b: BombMode) -> void:
	bomb = b
	for path in view.nodes:
		var nm: String = view.data[path].name
		if nm == "TopCenterInfo_KOH": view.nodes[path].visible = true
		elif nm == "TopCenterInfo": view.nodes[path].visible = false
	_find_koh_paths()
	for key in ["Image_Blue_Coin", "Image_Red_Coin"]:
		view.set_sprite(_koh_paths[key], "GameUI", "zhadan_icon")
	bomb_wait_view = NGUIView.new()
	bomb_wait_view.z_base = 1700
	add_child(bomb_wait_view)
	bomb_wait_view.load_json("res://game/ui/ngui/GameUI_YM.json", "BombWaittingTimerPanel")
	bomb_wait_view.show_node("BombWaittingTimerPanel", true)
	bomb_wait_view.visible = false
	b.scored.connect(_on_bomb_scored)
	if Profile.bomb_guide_times > 0: _open_bomb_guide()
	_update_bomb(0.0)

func _update_bomb(delta: float) -> void:
	view.set_text(_koh_paths.Label_Hud_BlueScore, str(bomb.points[1]))
	view.set_text(_koh_paths.Label_Hud_RedScore, str(bomb.points[0]))
	view.set_bar(_koh_paths["Slider_Hud_Score_Blue/Image_Hud_LeftScore"], float(bomb.points[1]) / BombMode.VICTORY_SCORE)
	view.set_bar(_koh_paths["Slider_Hud_Score_Red/Image_Hud_LeftScore"], float(bomb.points[0]) / BombMode.VICTORY_SCORE)
	view.show_node(_koh_paths.Image_Blue_Coin, bomb.carrier_team() == 1)
	view.show_node(_koh_paths.Image_Red_Coin, bomb.carrier_team() == 0)
	var waiting: bool = bomb.state == BombMode.IDLE and bomb.wait_left > 0.0
	bomb_wait_view.visible = waiting
	if waiting:
		for p in bomb_wait_view.nodes:
			var l = bomb_wait_view.widgets.get(p)
			if l is Label and bomb_wait_view.data[p].widget.get("size", 0) == 35:
				bomb_wait_view.set_text(p, str(ceili(bomb.wait_left)))
	if bomb_guide_view and bomb_guide_view.visible and _bomb_guide_t > 0.0:
		_bomb_guide_t -= delta
		if _bomb_guide_t <= 0.0: bomb_guide_view.show_node(bomb_guide_view.find_path("Image Button"), true)

## Hola_GameUI: a scored bomb; the scorer's MakeBonus shows its gold.
func _on_bomb_scored(team: int, scorer) -> void:
	if scorer == player:
		show_notice("BOMB SCORED  +%d GOLD" % (BombMode.REWARD_GOLD + BombMode.REWARD_VOUCHERS * BombMode.VOUCHER_GOLD))
	elif player != null:
		show_notice("YOUR TEAM SCORED" if team == player.team else "ENEMY SCORED")

func _open_bomb_guide() -> void:
	bomb_guide_view = NGUIView.new()
	bomb_guide_view.z_base = 2100
	add_child(bomb_guide_view)
	bomb_guide_view.load_json("res://game/ui/ngui/GameUI_YM.json", "BombGuide")
	bomb_guide_view.show_node("BombGuide", true)
	# the UITexture lost its material texture in the export: zhadan_jiaoxue (Material zhadan_jiaoxue)
	var tex_path := bomb_guide_view.find_path("Panel/Texture")
	if tex_path != "":
		var tr := TextureRect.new()
		tr.texture = load("res://game/ui/textures/zhadan_jiaoxue.png")
		tr.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		tr.stretch_mode = TextureRect.STRETCH_SCALE
		tr.size = Vector2(728, 468)
		tr.position = -tr.size * 0.5
		tr.mouse_filter = Control.MOUSE_FILTER_IGNORE
		bomb_guide_view.nodes[tex_path].add_child(tr)
		# NGUIView orders its widgets with absolute z: put the picture on the guide's own layer,
		# just under its OK button, so it covers the HUD and the scope
		var btn_bg = bomb_guide_view.widgets.get(bomb_guide_view.find_path("Image Button/Background"))
		tr.z_as_relative = false
		tr.z_index = (btn_bg.z_index - 1) if btn_bg else bomb_guide_view.z_base + 1
	bomb_guide_view.show_node(bomb_guide_view.find_path("Image Button"), false)
	bomb_guide_view.clicked.connect(_on_bomb_guide_click)
	_bomb_guide_t = 2.0
	reset_input()
	if not Game.is_touch(): Input.mouse_mode = Input.MOUSE_MODE_VISIBLE

## BombGuidePanel.OnClick: one guide used up.
func _on_bomb_guide_click(name: String, _path: String) -> void:
	if name != "Image Button": return
	Profile.bomb_guide_times = maxi(0, Profile.bomb_guide_times - 1)
	Profile.save_data()
	bomb_guide_view.cancel_input()
	bomb_guide_view.visible = false
	if not Game.is_touch() and not match_node.halted(): Input.mouse_mode = Input.MOUSE_MODE_CAPTURED

func bomb_guide_open() -> bool:
	return bomb_guide_view != null and bomb_guide_view.visible

# ---------------------------------------------------------------- skills (original SkillMainRoot)
## Halo_HudPopPanel.SetSkillButton / UpdateSkillCD: icon "<IconName>_03", radial "Disable" sector
## that shrinks as the cooldown runs out. Soldier: buttons 1-2 = common skills. Hero: button 1 = the
## set's common skill, 2-3 = the hero's own skills (Player.GetSkillSlot / Actor.skill_button).
var _skill_ui := ""
func _update_skills() -> void:
	_update_stop_root()
	var sig := ""
	var btns := []
	for i in 3:
		var sb: Array = player.skill_button(i)
		btns.append(sb)
		sig += ("%s:%d;" % [sb[0].info(sb[1]).IconName, sb[1]]) if not sb.is_empty() else "-;"
	if _skill_ui != sig:
		_skill_ui = sig
		for i in 3:
			var b := view.find_path("SkillMainRoot/Button_Hud_Skill_%d" % (i + 1))
			if b == "": continue
			var sb: Array = btns[i]
			view.show_node(b, not sb.is_empty())
			p["btn_skill%d" % (i + 1)] = b
			if not sb.is_empty():
				view.set_sprite(view.find_path("Button_Hud_Skill_%d/Image_Hud_Skill" % (i + 1)), "Equipments", sb[0].info(sb[1]).IconName + "_03")
	for i in 3:
		var sb: Array = btns[i]
		if sb.is_empty(): continue
		var f: float = sb[0].cd_factor(sb[1])
		var sector := view.find_path("Button_Hud_Skill_%d/Sector_Hud_Skill" % (i + 1))
		view.show_node(sector, f < 1.0)
		view.set_bar(sector, 1.0 - f)
		var icon: Control = view.nodes[view.find_path("Button_Hud_Skill_%d/Image_Hud_Skill" % (i + 1))]
		icon.modulate = Color.WHITE if sb[0].can_use(sb[1]) or f < 1.0 else Color(0.55, 0.55, 0.55)

## SkillStopRoot (Hola_GameUI_ForUser): while a ManualStop hero skill runs (Precision Bombing, the
## Mecha smith's units) its stop buttons replace the skill buttons; empty icons hide their button.
var _stop_sig := "-"
func _update_stop_root() -> void:
	var icons: Array = player.hero.manual_icons() if player.hero else []
	var sig := ",".join(icons)
	if sig == _stop_sig: return
	_stop_sig = sig
	var on := not icons.is_empty()
	view.show_node(view.find_path("BottomRight/SkillMainRoot"), not on)
	view.show_node(view.find_path("BottomRight/SkillStopRoot"), on)
	for k in 2:
		var b := view.find_path("SkillStopRoot/Button_Skill_Stop_%d" % (k + 1))
		if b == "": continue
		p["btn_stop%d" % (k + 1)] = b
		var ic: String = icons[k] if k < icons.size() else ""
		view.show_node(b, on and ic != "")
		if ic == "": continue
		if NGUIView.sprite_tex("Equipments", ic) == null:   # "Precision Bombing" is not in the atlas: the skill's own icon
			ic = DB.HERO_SKILLS[player.hero.manual_type].IconName + "_03"
		view.set_sprite(b + "/Image_Hud_Skill", "Equipments", ic)

# ---------------------------------------------------------------- original revive equipment selector
func _build_hero_select() -> void:
	hero_view = NGUIView.new()
	hero_view.z_base = 1800
	add_child(hero_view)
	hero_view.load_json("res://game/ui/ngui/GameUI_YM.json", "RevivePopPanel", ["Image_Revive_Gun", "Label_Revive_Name"])
	hero_view.show_node("RevivePopPanel", true)
	hero_view.visible = false
	hero_view.clicked.connect(_on_hero_click)
	hero_status = _label("", 22)
	hero_status.position = Vector2(-400, 125); hero_status.size = Vector2(800, 40)
	hero_status.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	hero_status.z_as_relative = false; hero_status.z_index = 1940
	hero_view.canvas.add_child(hero_status)

func _on_hero_click(name: String, _path: String) -> void:
	if name.begins_with("Select_Equip"):
		if match_node.select_battle_set(int(name.trim_prefix("Select_Equip")) - 1):
			_refresh_hero_select()

func _refresh_hero_select() -> void:
	var state: Array = [Profile.battle_set, player.alive, get_tree().paused, ceili(match_node.respawn_in(player))]
	if state == _hero_ui_state: return
	_hero_ui_state = state
	for i in 3:
		var path := hero_view.find_path("Select_Equip%d" % (i + 1))
		var available: bool = (i == 0 or (Profile.hero_set_state(i - 1) == "own" and Profile.has_profession(Profile.hero_sets[i - 1].prof))) \
			and (not match_node.net_match or i == match_node._active_battle_set)   # N4: LAN keeps the room's set
		var icon: String = DB.AVATARS[Profile.avatar].IconName if i == 0 else (Profile.prof_data(Profile.hero_sets[i - 1].prof).get("IconName", "") if available else "")
		hero_view.show_node(path + "/Lock", not available)
		hero_view.show_node(path + "/IconImage", available)
		hero_view.show_node(path + "/Press", Profile.battle_set == i and available)
		if icon != "": hero_view.set_sprite(path + "/IconImage", "Equipments", icon)
		var hit: Control = hero_view.nodes[path].get_node("_hit")
		hit.visible = available and (player.alive or match_node.respawn_in(player) > 1.0)
	var chosen := "Soldier" if Profile.battle_set == 0 else "Hero %d" % Profile.battle_set
	hero_status.text = "NEXT SPAWN: " + chosen
	for suffix in ["Image_Revive_CountDown1", "Image_Revive_CountDown2"]:
		hero_view.show_node(hero_view.find_path(suffix), not player.alive)
	if not player.alive:
		var left := ceili(match_node.respawn_in(player))
		hero_view.set_sprite(hero_view.find_path("Image_Revive_CountDown1"), "GameUI", str(left % 10))
		hero_view.show_node(hero_view.find_path("Image_Revive_CountDown2"), left >= 10)
		if left >= 10: hero_view.set_sprite(hero_view.find_path("Image_Revive_CountDown2"), "GameUI", str(left / 10))
		hero_view.nodes[hero_view.find_path("Image_Revive_CountDown1")].position.x = 50.0 if left >= 10 else 0.0

func _update_hero_select() -> void:
	var dead: bool = not player.alive and not match_node.over and not match_node.is_zombies   # Z4: no hero pick while downed
	if dead and not _hero_was_dead:
		reset_input()
		hero_view.visible = true
		if not Game.is_touch(): Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	elif not dead and _hero_was_dead:
		hero_view.cancel_input()
		hero_view.visible = false
		if not Game.is_touch(): Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	_hero_was_dead = dead
	hero_view.visible = dead
	if hero_view.visible: _refresh_hero_select()

# ---------------------------------------------------------------- crosshair (original)
## Hola_GameUI_ForUser.UpdateCrosshair / Halo_HudPopPanel.SetAimCenter: the weapon's Crosshair sprite
## at its native size, "-0" white, "-1" red on an enemy, "-2" green on a teammate (WeaponBase.
## UpdateAimTargetInfo, every weapon including snipers; the scope does not hide it). Each shot pulses it:
## 1.06 on the first, +0.06 per shot while the pulse runs (max 1.8), back to 1 in 0.5 s (easeOutExpo).
## The per-weapon CrosshairScale* fields exist in the config but the original never reads them.
const CROSS_ADD := 0.06
const CROSS_MAX := 1.8
const CROSS_RETURN := 0.5

func _update_crosshair(w: Weapon, delta: float) -> void:
	var path: String = p.cross
	var cross: Control = view.nodes[path]
	var frame: Control = view.nodes[view.find_path("Image_Hud_Center_protoss")]
	var base: String = DB.WEAPONS[player.weapon_id].get("Crosshair", "")
	var enemy: bool = aim_target != null and is_instance_valid(aim_target) and aim_target.team != player.team and aim_target.alive
	var show: bool = player.alive and not match_node.over and base != "" and w != null
	frame.visible = show and base == "ProtossZhunXin"
	var sfx := "-2" if aim_team else ("-1" if enemy else "-0")
	var sprite := base + sfx
	if base == "BAOYUJIPAO": sprite = base + "-A" + ("" if sfx == "-0" else sfx)
	# WeaponEnemyProtoss.UpdateAimTargetInfo: the mark sits on the locked enemy the shots will follow
	var lock = w.lock_target if w != null and is_instance_valid(w.lock_target) and w.lock_target.alive else null
	if base == "ProtossZhunXin":
		sprite = "ProtossZhunXin-2"
		show = show and lock != null
	cross.visible = show and not player.zoomed   # G16: the scope reticle takes over while scoped
	if not show: return
	if sprite != _cross_sprite:
		_cross_sprite = sprite
		view.set_sprite_pixel_perfect(path, "GameUI", sprite)
	if _cross_home == Vector2.INF: _cross_home = cross.position
	cross.position = _cross_home
	if base == "ProtossZhunXin":   # SetAimTargetPos: the mark follows the aimed enemy on screen
		var cam := get_viewport().get_camera_3d()
		if cam: cross.global_position = cam.unproject_position(lock.get_global_transform_interpolated().origin + Vector3.UP)
	# shot pulse (a newly drawn weapon starts from its own count, without a pulse)
	if w != _cross_weapon:
		_cross_weapon = w
		_cross_shots = w.shots
	if w.shots != _cross_shots:
		_cross_from = minf(_cross_from + CROSS_ADD, CROSS_MAX) if _cross_t < CROSS_RETURN else 1.0 + CROSS_ADD
		_cross_t = 0.0
		_cross_shots = w.shots
	_cross_t = minf(_cross_t + delta, CROSS_RETURN)
	if _cross_t >= CROSS_RETURN: _cross_from = 1.0
	var e := 1.0 - pow(2.0, -10.0 * _cross_t / CROSS_RETURN)   # easeOutExpo
	cross.scale = Vector2.ONE * lerpf(_cross_from, 1.0, e)
	# above the scope overlay while sniping, as in the original
	cross.z_as_relative = not player.zoomed
	cross.z_index = 1700 if player.zoomed else 0

## Hit markers: white X on the body, orange and larger on the head, cyan when the shield took it,
## a big red X with a ring on the kill, grey with a word when the hit was blocked.
const HIT_STYLE := {
	"body": [Color(1, 1, 1), 9.0, 19.0, 3.0], "head": [Color(1, 0.5, 0.12), 10.0, 24.0, 3.6],
	"shield": [Color(0.45, 0.85, 1.0), 9.0, 19.0, 3.0], "kill": [Color(1, 0.16, 0.12), 11.0, 30.0, 4.6],
	"immune": [Color(0.72, 0.72, 0.72), 9.0, 16.0, 2.4], "dodge": [Color(0.72, 0.72, 0.72), 9.0, 16.0, 2.4]}

func _draw_hit_marker(c: Vector2, k: float) -> void:
	var st: Array = HIT_STYLE.get(_hit_kind, HIT_STYLE.body)
	if _hit_kind == "body" and _hit_head: st = HIT_STYLE.head
	var f := clampf(_hit_t / _hit_len, 0.0, 1.0)
	var pop := 1.0 + 0.35 * clampf((f - 0.7) / 0.3, 0.0, 1.0)   # a quick pop, then it settles and fades
	var col: Color = st[0]; col.a = f
	var shade := Color(0, 0, 0, 0.6 * f)
	var r1: float = st[1] * k * pop; var r2: float = st[2] * k * pop
	for d in [Vector2(1, 1), Vector2(-1, 1), Vector2(1, -1), Vector2(-1, -1)]:
		var u: Vector2 = d.normalized()
		overlay.draw_line(c + u * r1, c + u * r2, shade, (st[3] + 2.0) * k)
		overlay.draw_line(c + u * r1, c + u * r2, col, st[3] * k)
	if _hit_kind == "kill": overlay.draw_arc(c, r2 + 5.0 * k, 0, TAU, 40, col, 2.0 * k)
	if _hit_kind == "immune" or _hit_kind == "dodge":
		var fnt := NGUIView.font(null)
		var t := _hit_kind.to_upper()
		var fs := int(16 * k)
		var tw := fnt.get_string_size(t, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
		# just above the crosshair, clear of the hit marker
		overlay.draw_string_outline(fnt, c + Vector2(-tw * 0.5, -30 * k), t, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, 4, shade)
		overlay.draw_string(fnt, c + Vector2(-tw * 0.5, -30 * k), t, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, col)
