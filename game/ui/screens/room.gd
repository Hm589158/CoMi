extends Screen
## Original RoomUI (RoomUIMain + RoomUI + RoomPlayerDataItem): the room between the mode popup and the
## loading screen. Blue row on top, red row below; each seat shows avatar, flag, name and "LV n".
## Offline the bots "join" one by one while the start countdown runs (owner: 10 s; the original
## network room waited for a full room, then showed "Start in N seconds" from 3).

const ROOM_SECONDS := 10.0
const BACK_LOCK := 2.0          # RoomUIMain: the back button is disabled for the first 2 s
const SEATS := 4                # RoomUIMain.COUNTPERROWINROOM (1 in Duel)
const FLAGS := ["global", "AE", "AU", "CA", "CN", "DE", "ES", "FR", "GB", "IN", "IT", "JA", "KO",
	"MX", "NL", "PL", "RU", "SA", "TR", "US"]
## RoomPlayerDataItem colours (self / other, per team). Port: the "other" colours are lifted toward
## white (OTHER_LIFT) so the bots' names and levels stay readable on the dark L2/H2 frames.
const NAME_COL := {"self_blue": Color8(101, 174, 253), "blue": Color8(43, 74, 84),
	"self_red": Color8(191, 1, 1), "red": Color8(103, 3, 3)}
const DESC_COL := {"self_blue": Color8(0, 33, 48), "blue": Color8(43, 74, 84),
	"self_red": Color(0.2, 0, 0), "red": Color8(103, 3, 3)}
const OTHER_LIFT := 0.45
static var seconds := ROOM_SECONDS   # tests shorten the wait

var _left := ROOM_SECONDS
var _clock := 0.0
var _started := false
var _seats := []   # {row, item, entry, join_at, joined}

func _ready() -> void:
	open_view("res://game/ui/ngui/RoomUI.json", "UI Root", ["Panel - MacOSLoading", "CommonPopPanel"])
	_left = seconds
	view.set_text(view.find_path("Label - PlayModeName"), String(Game.settings.mode).to_upper())
	var roster := make_roster()
	Game.set_meta("roster", roster)
	var per_row := 1 if Game.settings.mode == "Duel" else SEATS
	var rows := {1: "Blue Team", 0: "Red Team"}   # the player's team (1) is the top row
	for team in rows:
		var people: Array = roster.filter(func(r): return r.team == team)
		if team == 1: people.push_front({"team": 1, "name": Profile.player_name, "avatar": Profile.battle_avatar(),
			"level": Profile.level, "flag": "global", "self": true})
		# RoomUI fills the seats in arrival order: the earliest join takes the first free seat, so a
		# row never shows a bot in seat 4 next to three "Waiting..." seats
		var joins := []
		for i in people.size(): joins.append(randf_range(0.3, maxf(0.5, seconds - 3.0)))
		joins.sort()
		for i in SEATS:
			var item := view.find_path("%s/Item %d/RoomDataItem" % [rows[team], i + 1])
			if item == "": continue
			var e: Dictionary = people[i] if i < people.size() and i < per_row else {}
			var join_at: float = 0.0 if e.get("self", false) else joins[i] if i < joins.size() else 0.0
			_seats.append({"team": team, "item": item, "entry": e, "join_at": join_at, "joined": false})
			_show_seat(_seats[-1], i < per_row)
	_tick(0.0)

## The bots this room fills with; the match spawns exactly these (Game meta "roster").
static func make_roster() -> Array:
	var n := clampi(int(Game.settings.bots_per_team), 1, 6)
	var names: Array = preload("res://game/match.gd").BOT_NAMES.duplicate(); names.shuffle()
	var weapons := BotTier.weapons(Profile.level)
	var avatars := BotTier.avatars(Profile.level)
	var out := []
	var k := 0
	for team in 2:
		for i in (n - 1 if team == 1 else n):
			var w: String = weapons[randi() % weapons.size()]
			out.append({"team": team, "name": names[k % names.size()], "avatar": avatars[randi() % avatars.size()],
				"weapon": w, "secondary": "weapon_002" if DB.WEAPONS[w].Type > 1 else "",
				"level": Profile.level, "flag": FLAGS[randi() % FLAGS.size()]})
			k += 1
	return out

func _show_seat(s: Dictionary, used: bool) -> void:
	var it: String = s.item
	var blue: bool = s.team == 1
	var e: Dictionary = s.entry
	var me: bool = e.get("self", false)
	var bg := "huisekuang"                          # RoomPlayerDataItem.SetEmpty
	if used: bg = ("L1" if blue else "H1") if me else ("L2" if blue else "H2")
	view.set_sprite(it + "/BgStatus", "RoomUI", bg)
	var here: bool = used and s.joined and not e.is_empty()
	for w in ["Icon", "CountryIcon", "Label - name", "Label - desc"]: view.show_node(it + "/" + w, here)
	view.show_node(it + "/Label - status", used and not here)
	view.show_node(it + "/Button", false)
	view.set_text(it + "/Label - status", "Waiting...")
	if not here: return
	view.set_sprite(it + "/Icon", "Equipments", DB.AVATARS[e.avatar].IconName)
	view.set_sprite(it + "/CountryIcon", "Country", e.flag)
	view.set_text(it + "/Label - name", e.name)
	view.set_text(it + "/Label - desc", "LV %d" % int(e.level))
	var team := "blue" if blue else "red"
	var key := ("self_" if me else "") + team
	var lift := 0.0 if me else OTHER_LIFT
	_tint(it + "/Label - name", NAME_COL[key].lerp(Color.WHITE, lift))
	_tint(it + "/Label - desc", DESC_COL[key].lerp(Color.WHITE, lift))

func _tint(path: String, c: Color) -> void:
	var w = view.widgets.get(path)
	if w: w.self_modulate = c

func _process(delta: float) -> void:
	_tick(delta)

func _tick(delta: float) -> void:
	if _started: return
	_clock += delta
	_left = maxf(0.0, seconds - _clock)
	for s in _seats:
		if not s.joined and not s.entry.is_empty() and _clock >= s.join_at:
			s.joined = true
			_show_seat(s, true)
	view.set_text(view.find_path("Label - Wait"), "Start in %d seconds" % ceili(_left))
	if _left <= 0.0:
		_started = true
		Game.start_match()

func joined_count() -> int:
	return _seats.filter(func(s): return s.joined).size()

func _on_click(name: String, path: String) -> void:
	if name == "Button" and Screen.owner_name(path) == "Button_Top_Back": on_back()
	elif name == "Button" and Screen.owner_name(path) == "Button_Top_Option": pass   # not during matchmaking

func on_back() -> void:
	if _started or _clock < BACK_LOCK: return
	Game.remove_meta("roster")
	Game.set_meta("open_submap", true)
	Game.goto("lobby")
