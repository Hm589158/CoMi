extends Screen
## N1 LAN room (port addition: the original SearchRoomUI / RoomUI talked to Triniti's servers).
## Built on the original RoomUI frame and seats. Not in a room: the rooms heard on this Wi-Fi, HOST A
## ROOM and JOIN BY IP. In a room: blue row on top, red below (the players; bots fill the rest), the
## host's address, and the host's MODE / MAP / BOTS / START; anyone can change team or leave.

const SEATS := 4
const ROWS := {1: "Blue Team", 0: "Red Team"}
const NAME_COL := {"self_blue": Color8(101, 174, 253), "blue": Color8(150, 190, 220),
	"self_red": Color8(255, 90, 80), "red": Color8(230, 150, 145)}
const ROOM_ROWS := 5
const C := Vector2(480, 320)   # the overlay is the 960 x 640 frame; positions below are from its centre
# Every widget is made left-to-right BEFORE it is placed: a Control outside the tree follows the
# locale, and in Arabic its x would be mirrored against a parent it does not have yet.

var _ui: Control          # the overlay, centred on the room frame
var _browse: Control
var _room: Control
var _list: VBoxContainer
var _hint: Label
var _status: Label
var _bar: HBoxContainer
var _ip_box: Control
var _ip_edit: LineEdit
var _shown := ""          # "browse" | "room" | "joining"

func _ready() -> void:
	open_view("res://game/ui/ngui/RoomUI.json", "UI Root", ["Panel - MacOSLoading", "CommonPopPanel"])
	view.show_node(view.find_path("Label - Wait"), false)
	_build()
	Net.room_changed.connect(_refresh)
	Net.rooms_changed.connect(_refresh)
	if Net.active():
		Net.refresh_info()   # N4: back from a match, maybe with new kit
		Net.set_in_room(true)
	else:
		Net.start_search()
	_refresh()
	if Net.last_reason != "":
		msg("LAN GAME", Net.last_reason)
		Net.last_reason = ""

func _exit_tree() -> void:
	if not Net.active(): Net.stop_search()

# ---------------------------------------------------------------- widgets
func _build() -> void:
	var mid := view.node(view.find_path("Panel - Middle_Room"))
	_ui = Control.new()
	_ui.name = "LanUI"
	_ui.layout_direction = Control.LAYOUT_DIRECTION_LTR   # the original frame is left-to-right in every language
	_ui.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_ui.z_as_relative = false
	_ui.z_index = 1500   # over the room art (absolute NGUI z), under pop-ups (3000)
	_ui.position = -C
	_ui.size = C * 2.0
	mid.add_child(_ui)
	_status = _label("", 19, Vector2(150, -244), Vector2(300, 28), HORIZONTAL_ALIGNMENT_RIGHT)
	_ui.add_child(_status)
	# not in a room
	_browse = Control.new()
	_browse.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_ui.add_child(_browse)
	_hint = _label("", 21, Vector2(-330, -205), Vector2(660, 30), HORIZONTAL_ALIGNMENT_CENTER)
	_browse.add_child(_hint)
	_list = VBoxContainer.new()
	_list.layout_direction = Control.LAYOUT_DIRECTION_LTR
	_list.position = C + Vector2(-330, -165)
	_list.size = Vector2(660, 5 * 66)
	_list.add_theme_constant_override("separation", 8)
	_list.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_browse.add_child(_list)
	var tip := _label("Same Wi-Fi (or the host's hotspot) for everyone. Up to 4 players.", 15,
		Vector2(-400, 176), Vector2(800, 24), HORIZONTAL_ALIGNMENT_CENTER)
	tip.modulate = Color(0.75, 0.75, 0.75)
	_browse.add_child(tip)
	var bb := _row(Vector2(0, 236))
	bb.add_child(_button("HOST A ROOM", 220, _on_host))
	bb.add_child(_button("JOIN BY IP", 220, _on_join_ip))
	_browse.add_child(bb)
	# in a room
	_room = Control.new()
	_room.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_ui.add_child(_room)
	_bar = _row(Vector2(0, 262))
	_room.add_child(_bar)
	_build_ip_box()

func _row(center: Vector2) -> HBoxContainer:
	var r := HBoxContainer.new()
	r.layout_direction = Control.LAYOUT_DIRECTION_LTR
	r.alignment = BoxContainer.ALIGNMENT_CENTER
	r.add_theme_constant_override("separation", 10)
	r.position = C + center - Vector2(450, 28)
	r.size = Vector2(900, 56)
	r.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return r

func _label(t: String, fs: int, pos: Vector2, sz: Vector2, align := HORIZONTAL_ALIGNMENT_LEFT) -> Label:
	var l := Label.new()
	l.layout_direction = Control.LAYOUT_DIRECTION_LTR
	l.clip_text = true   # first: a label never grows past its box (it would spill off the frame)
	l.text = t
	l.position = C + pos; l.size = sz
	l.horizontal_alignment = align
	l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	l.add_theme_font_override("font", NGUIView.font(null))
	l.add_theme_font_size_override("font_size", fs)
	l.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.9))
	l.add_theme_constant_override("outline_size", 5)
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	l.clip_text = true
	return l

## A CommonUI button (PUTONG, pressed PUTONG-1) with the menus' font.
func _button(t: String, w: float, cb: Callable, h := 52.0) -> Button:
	var b := Button.new()
	b.text = t
	b.custom_minimum_size = Vector2(w, h)
	b.focus_mode = Control.FOCUS_NONE
	b.clip_text = true
	for st in ["normal", "hover", "pressed", "disabled", "focus"]:
		var sb := StyleBoxTexture.new()
		sb.texture = NGUIView.sprite_tex("CommonUI", "PUTONG-1" if st == "pressed" else "PUTONG")
		for side in [SIDE_LEFT, SIDE_RIGHT, SIDE_TOP, SIDE_BOTTOM]: sb.set_texture_margin(side, 15)
		sb.content_margin_left = 10; sb.content_margin_right = 10
		if st == "disabled": sb.modulate_color = Color(0.5, 0.5, 0.5)
		b.add_theme_stylebox_override(st, sb)
	b.add_theme_font_override("font", NGUIView.font(null))
	b.add_theme_font_size_override("font_size", 19)
	for c in ["font_color", "font_hover_color", "font_pressed_color", "font_focus_color"]:
		b.add_theme_color_override(c, Color.WHITE)
	b.add_theme_color_override("font_disabled_color", Color(0.6, 0.6, 0.6))
	b.add_theme_color_override("font_outline_color", Color(0.05, 0.1, 0.2))
	b.add_theme_constant_override("outline_size", 4)
	b.pressed.connect(func():
		Sfx.play2d(self, "UI_click", -6.0)
		cb.call())
	return b

## JOIN BY IP: the original SearchRoomUI box (MONEYKUANG, c_wenbenkuang field) asks for the address.
func _build_ip_box() -> void:
	_ip_box = Control.new()
	_ip_box.layout_direction = Control.LAYOUT_DIRECTION_LTR
	_ip_box.visible = false
	_ip_box.position = C + Vector2(-221, -140)
	_ip_box.size = Vector2(442, 231)
	_ui.add_child(_ip_box)
	var bg := TextureRect.new()
	bg.layout_direction = Control.LAYOUT_DIRECTION_LTR
	bg.texture = NGUIView.sprite_tex("CommonUI", "MONEYKUANG")
	bg.size = Vector2(442, 231)
	_ip_box.add_child(bg)
	_ip_box.add_child(_label("HOST ADDRESS", 22, Vector2(20, 14) - C, Vector2(402, 30), HORIZONTAL_ALIGNMENT_CENTER))
	_ip_edit = LineEdit.new()
	_ip_edit.layout_direction = Control.LAYOUT_DIRECTION_LTR
	_ip_edit.position = Vector2(60, 64); _ip_edit.size = Vector2(322, 54)
	_ip_edit.placeholder_text = "192.168.1.5"
	_ip_edit.alignment = HORIZONTAL_ALIGNMENT_CENTER
	_ip_edit.virtual_keyboard_type = LineEdit.KEYBOARD_TYPE_NUMBER_DECIMAL
	_ip_edit.add_theme_font_override("font", NGUIView.font(null))
	_ip_edit.add_theme_font_size_override("font_size", 24)
	var sb := StyleBoxTexture.new()
	sb.texture = NGUIView.sprite_tex("CommonUI", "c_wenbenkuang")
	for side in [SIDE_LEFT, SIDE_RIGHT, SIDE_TOP, SIDE_BOTTOM]: sb.set_texture_margin(side, 10)
	_ip_edit.add_theme_stylebox_override("normal", sb)
	_ip_edit.add_theme_stylebox_override("focus", sb)
	_ip_edit.text = str(Game.settings.get("lan_ip", ""))
	_ip_edit.text_submitted.connect(func(_t): _join_typed())
	_ip_box.add_child(_ip_edit)
	var r := HBoxContainer.new()
	r.layout_direction = Control.LAYOUT_DIRECTION_LTR
	r.alignment = BoxContainer.ALIGNMENT_CENTER
	r.add_theme_constant_override("separation", 30)
	r.position = Vector2(0, 150); r.size = Vector2(442, 56)
	r.add_child(_button("CANCEL", 134, func(): _ip_box.visible = false))
	r.add_child(_button("JOIN", 134, _join_typed))
	_ip_box.add_child(r)

# ---------------------------------------------------------------- state
func _refresh() -> void:
	if not is_inside_tree(): return
	var state := "browse"
	if Net.active(): state = "joining" if Net.status == "joining" else "room"
	_shown = state
	_browse.visible = state == "browse"
	_room.visible = state == "room"
	for t in ROWS: view.show_node(view.find_path("Panel - Middle_Room/" + ROWS[t]), state == "room")
	if state == "browse": _show_rooms()
	elif state == "joining":
		view.set_text(view.find_path("Label - PlayModeName"), "LAN GAME")
		_status.text = "JOINING..."
	else: _show_room()

func _show_rooms() -> void:
	view.set_text(view.find_path("Label - PlayModeName"), "LAN GAME")
	_status.text = ""
	_hint.text = "ROOMS ON YOUR NETWORK" if not Net.rooms.is_empty() else ("SEARCHING FOR ROOMS..." if Net.searching() else "HOST A ROOM OR JOIN BY IP")
	for c in _list.get_children(): c.queue_free()
	var ips := Net.rooms.keys(); ips.sort()
	for ip in ips.slice(0, ROOM_ROWS):
		var r: Dictionary = Net.rooms[ip]
		var t := "%s   %s  %s   %d/%d" % [str(r.name).to_upper(), short_mode(str(r.mode)), str(r.map).to_upper(), int(r.count), int(r.cap)]
		var other := int(r.get("v", 0)) != Net.PROTOCOL   # N5: a room from another version of the game
		var other_mods := not other and str(r.get("mods", "none")) != Mods.manager.fingerprint()   # modding: other content mods
		var back: bool = r.busy and Profile.player_name in (r.get("back", []) as Array)   # N6: his fighter waits for him
		if other: t += "   OTHER VERSION"
		elif other_mods: t += "   OTHER MODS"
		elif back: t += "   REJOIN"
		elif r.busy: t += "   PLAYING"
		var b := _button(t, 660, _join.bind(ip), 58)
		b.disabled = other or other_mods or (r.busy and not back) or (int(r.count) >= int(r.cap) and not back)
		_list.add_child(b)

func _show_room() -> void:
	var mode: String = Net.room.mode
	view.set_text(view.find_path("Label - PlayModeName"), "LAN  " + mode.to_upper())
	var ips := Net.local_ips()
	if Net.is_host(): _status.text = ("ROOM IP  " + ips[0]) if not ips.is_empty() else "NO WI-FI ADDRESS"
	else: _status.text = "WAITING FOR THE HOST" if Net.all_in_room() else "PLAYERS ON THE RESULTS..."
	_show_seats(mode)
	for c in _bar.get_children(): c.queue_free()
	var teams := not Net.zombies()   # N2: the Zombies squad is one side
	if Net.is_host():
		_bar.add_child(_button(short_mode(mode), 220, _next_mode))
		_bar.add_child(_button(Net.map_name().to_upper(), 160, _next_map))
		_bar.add_child(_button("BOTS ON" if Net.room.bots else "BOTS OFF", 120, func(): Net.set_room("bots", not Net.room.bots)))
		if teams: _bar.add_child(_button("TEAM", 90, Net.switch_team))
		if teams: _bar.add_child(_button(battle_set_label(), 150, _next_set))
		var go := _button("START", 110, Net.start)
		go.disabled = not Net.can_start()
		_bar.add_child(go)
	else:
		if teams: _bar.add_child(_button("TEAM", 140, Net.switch_team))
		if teams: _bar.add_child(_button(battle_set_label(), 190, _next_set))
		_bar.add_child(_button("LEAVE", 140, _leave))

## N4: the battle set this player takes into the match (the soldier, or a hero set he owns).
static func battle_set_label() -> String:
	var t := Profile.battle_profession()
	if t == "": return "SOLDIER"
	return str(DB.AVATARS[Profile.prof_data(t).avatar].get("TextName", "HERO")).to_upper()

func _next_set() -> void:
	var l := Net.battle_sets()
	var i := l.find(Profile.battle_set if Profile.battle_profession() != "" else 0)
	Profile.set_battle_set(l[(i + 1) % l.size()])
	Net.refresh_info()
	_refresh()

static func short_mode(mode: String) -> String:
	return "DEATHMATCH" if mode == "Team Deathmatch" else mode.to_upper()

func _show_seats(mode: String) -> void:
	var per := 1 if mode == "Duel" else SEATS
	var ids := Net.players.keys(); ids.sort()
	if mode == Net.ZOMBIES: view.show_node(view.find_path("Panel - Middle_Room/" + ROWS[0]), false)   # one squad
	for team in ROWS:
		var people: Array = ids.filter(func(id): return int(Net.players[id].team) == team)
		var bots: bool = Net.room.bots or people.is_empty()
		for i in SEATS:
			var it := view.find_path("%s/Item %d/RoomDataItem" % [ROWS[team], i + 1])
			if it == "": continue
			var used := i < per
			var id = people[i] if i < people.size() and used else null
			_seat(it, team, used, id, bots)

func _seat(it: String, team: int, used: bool, id, bots: bool) -> void:
	var blue := team == 1
	var me: bool = id != null and int(id) == Net.my_id()
	var bg := "huisekuang"
	if used and id != null: bg = ("L1" if blue else "H1") if me else ("L2" if blue else "H2")
	view.set_sprite(it + "/BgStatus", "RoomUI", bg)
	var here: bool = used and id != null
	for w in ["Icon", "Label - name", "Label - desc"]: view.show_node(it + "/" + w, here)
	view.show_node(it + "/CountryIcon", false)
	view.show_node(it + "/Label - status", used and not here)
	view.show_node(it + "/Button", false)
	view.set_text(it + "/Label - status", "BOT" if bots else "OPEN")
	if not here: return
	var p: Dictionary = Net.players[id]
	view.set_sprite(it + "/Icon", "Equipments", DB.AVATARS.get(Net.shown_avatar(p), DB.AVATARS["epuip_002"]).IconName)
	view.set_text(it + "/Label - name", str(p.name))
	var desc := "LV %d" % int(p.level)
	if int(id) == 1: desc += "  HOST"
	elif not p.get("in_room", true): desc += "  RESULTS"
	view.set_text(it + "/Label - desc", desc)
	var key := ("self_" if me else "") + ("blue" if blue else "red")
	for w in ["Label - name", "Label - desc"]:
		var l = view.widgets.get(it + "/" + w)
		if l: l.self_modulate = NAME_COL[key]

# ---------------------------------------------------------------- actions
func _on_host() -> void:
	var err := Net.host()
	if err != OK:
		msg("LAN GAME", "Could not open a room on this device (port %d is busy?)." % Net.GAME_PORT)
		return
	_refresh()

func _on_join_ip() -> void:
	_ip_box.visible = true
	_ip_edit.grab_focus()

func _join_typed() -> void:
	var ip := _ip_edit.text.strip_edges()
	if not ip.is_valid_ip_address():
		msg("LAN GAME", "Type the address shown in the host's room, like 192.168.1.5.")
		return
	_ip_box.visible = false
	Game.settings["lan_ip"] = ip
	_join(ip)

func _join(ip: String) -> void:
	if Net.join(ip) != OK:
		msg("LAN GAME", "Could not reach " + ip + ".")
		return
	_refresh()

## The next mode the room can play (a Duel needs two players at most, Zombies the Extended edition
## on every machine): the ones it cannot are skipped.
func _next_mode() -> void:
	var l := Net.modes()
	var i := l.find(Net.room.mode)
	for k in range(1, l.size()):
		var next: String = l[(i + k) % l.size()]
		Net.set_room("mode", next)
		if Net.room.mode == next: return

func _next_map() -> void:
	var n := maxi(1, Net.maps_for(str(Net.room.mode)).size())
	Net.set_room("map", (int(Net.room.map) + 1) % n)

func _leave() -> void:
	Net.leave()
	Net.start_search()
	_refresh()

## Net: the session ended while this screen is up (refused, the host left).
func on_net_ended(reason: String) -> void:
	Net.last_reason = ""
	Net.start_search()
	_refresh()
	msg("LAN GAME", reason)

func _on_click(name: String, path: String) -> void:
	if name == "Button" and Screen.owner_name(path) == "Button_Top_Back": on_back()

func on_back() -> void:
	if _ip_box.visible:
		_ip_box.visible = false; return
	if Net.active():
		confirm("LEAVE ROOM", "Close the room for everyone?" if Net.is_host() else "Leave this room?", _leave_to_lobby, "LEAVE", "STAY")
		return
	_leave_to_lobby()

func _leave_to_lobby() -> void:
	Net.leave()
	Net.stop_search()
	Game.set_meta("open_submap", true)
	Game.goto("lobby")
