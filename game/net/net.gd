extends Node
## Autoload "Net": local-network (LAN) play, N1 (port addition: the original matchmaking servers are
## gone). One player hosts a room; up to three more on the same Wi-Fi find it (a UDP beacon) or type
## the host's address. The host runs the match (bots, damage, deaths, respawns, score, the end) and
## sends snapshots; every player moves his own fighter and sends it, with his aim and trigger.
## Godot high-level multiplayer (ENet). RPCs live here, on /root/Net, the same path on every peer.

signal room_changed            # players / room settings changed (the room screen redraws)
signal rooms_changed           # the list of rooms found on the network changed
signal session_ended(reason)   # the connection ended (refused, host left, failed)

const GAME_PORT := 27415
const BEACON_PORT := 27416
const PROTOCOL := 8            # a peer with another protocol is refused (different builds); 2: N2 Zombies; 3: N3 KOH, Bomb; 4: N4 heroes; 5: N6 rejoin; 6: Z9 OVERLORD; 7: mods (fingerprint); 8: mod messages
const MAX_PLAYERS := 4         # the host included
const BEACON_EVERY := 1.0
const ROOM_TTL := 3.5          # a room not heard from for this long leaves the list
const CONNECT_TIMEOUT := 8.0
const CLOSE_DELAY_MS := 400     # N5: the closed room's socket stays open this long for its goodbye
const LOAD_TIMEOUT := 45.0     # the host starts without a peer still loading after this long
const RECONNECT_FOR := 30.0    # N6: a player whose connection dropped mid-match tries to come back this long
const RETRY_EVERY := 3.0       # N6: a new attempt this often
const ZOMBIES := "Zombies"
const SQUAD_NAMES := ["Rook", "Vega", "Mako", "Juno"]   # ZombieSquad.NAMES (the game itself has no Zombies code: it is a Workshop mod)
const TAG := "comi-lan"
enum {OFF, HOST, CLIENT}

var role := OFF
var players := {}              # peer id -> info (my_info + team, in_room)
var room := {"mode": "Team Deathmatch", "map": 0, "bots": true}
var rooms := {}                # ip -> {name, mode, map, count, cap, busy, seen}
var start_data := {}           # the running match: {mode, map, roster, seed}
var in_match := false
var sync = null                # the running match's NetSync
var applying := false          # NetSync is applying the host's word: damage and deaths go through
var status := ""               # "" | "joining"
var last_reason := ""          # why the last session ended (the LAN screen shows it once)
var _beacon: PacketPeerUDP
var _closing: ENetMultiplayerPeer   # N5: the room that just closed, until its goodbye is through
var _listen: PacketPeerUDP
var _beacon_t := 0.0
var _join_t := 0.0
var _loaded := {}              # host: peers that finished loading the match
var _load_t := 0.0
var _go_sent := false
var _go_data = null            # client: the spawn table, once the host sent it
var _go_extra := {}            # N6 client: the match as it stands (a rejoin): clock, score, the mode's state
var reconnecting := false      # N6 client: the connection dropped mid-match; trying to come back
var _recon_left := 0.0
var _retry_t := 0.0
var _host_ip := ""             # client: the room's address (N6: where to come back to)
var _rejoining := {}           # N6 host: peer -> the fighter he takes back once his match is loaded
static var _uid := ""          # N6: this run of the game (a player's dropped connection is told from a new one)

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	multiplayer.peer_connected.connect(_on_peer_connected)
	multiplayer.peer_disconnected.connect(_on_peer_disconnected)
	multiplayer.connected_to_server.connect(_on_connected)
	multiplayer.connection_failed.connect(_on_failed)
	multiplayer.server_disconnected.connect(_on_server_gone)

func active() -> bool: return role != OFF
func is_host() -> bool: return role == HOST
func is_client() -> bool: return role == CLIENT
func my_id() -> int: return multiplayer.get_unique_id() if role != OFF else 1

## The modes a room can play: Team Deathmatch and Duel; N2: Zombies co-op (with the Zombies mod);
## N3: King of the Hill and Drop the Bomb.
const KOH := "King of the Hill"
const BOMB := "Drop the Bomb"
static func modes() -> Array:
	var out := ["Team Deathmatch", "Duel", KOH, BOMB]
	if GameModes.available(ZOMBIES): out.append(ZOMBIES)
	return out

## The maps of a mode (the lobby's MiscData.RandomSelectMap lists; Zombies: the maps with a layout).
static func maps_for(mode: String) -> Array:
	if mode == ZOMBIES:
		return GameModes.maps(ZOMBIES)
	if mode == KOH: return Game.KOH_MAPS
	if mode == BOMB: return Game.BOMB_MAPS
	return Game.MAPS

## Seats for the room's mode: 4 (Team Deathmatch, the Zombies squad), 2 in a Duel.
func capacity(mode := "") -> int:
	return 2 if (mode if mode != "" else str(room.mode)) == "Duel" else MAX_PLAYERS

func _map() -> Dictionary:
	var l := maps_for(str(room.mode))
	if l.is_empty(): l = Game.MAPS
	return l[int(room.map) % l.size()]

func map_id() -> String:
	return _map().id

func map_name() -> String:
	return _map().name

func zombies() -> bool:
	return str(room.mode) == ZOMBIES

## The content mods two machines do not share: "+laser_pack@1.2.0 (host only), -x@1.0.0 (yours only)".
func mods_diff(theirs: Array) -> String:
	var mine: Array = Mods.manager.network_mods()
	var parts := []
	for m in mine:
		if not m in theirs: parts.append("%s (host only)" % m)
	for m in theirs:
		if not m in mine: parts.append("%s (yours only)" % m)
	return ", ".join(PackedStringArray(parts)).to_upper() if not parts.is_empty() else "?"

## Every player in the room can play Zombies (has the Zombies mod installed; "ext" keeps its old name).
func all_extended() -> bool:
	for id in players:
		if not players[id].get("ext", false): return false
	return true

## What this player brings into a LAN match: his soldier set, the upgrade levels of its items, his
## talents and (N3) his two common skills; N4: the hero set chosen for battle (Profile.battle_set),
## with its armour level, its weapon, its accessories and its one common skill. Zombies plays the
## soldier set.
static func my_info() -> Dictionary:
	var lo: Array = Profile.loadout()
	var ups := {}
	for id in lo + [Profile.avatar]:
		ups[id] = clampi(Profile.item_level(id) - 1, 0, 6)
	var props: Array = (Profile.prop_sets[0] as Array).filter(func(t): return Profile.props.has(t))
	var sk := []   # N3: the soldier's two common skills (Profile.skill_loadout without a hero set)
	for i in Profile.skill_slots():
		var t: String = Profile.skill_equip[i]
		if t != "" and Profile.skills.has(t): sk.append([t, Profile.skill_level(t)])
	var out := {"name": Profile.player_name, "avatar": Profile.avatar, "loadout": lo, "ups": ups, "props": props,
		"talents": Profile.talent_loadout(), "skills": sk, "level": Profile.level, "proto": PROTOCOL, "ext": GameModes.available(ZOMBIES), "mods": Mods.manager.fingerprint(), "mod_list": Mods.manager.network_mods(),
		"team": 1, "in_room": true, "uid": uid(), "champ": Profile.zombie_overlord}
	if Profile.battle_profession() != "":
		var hav := Profile.battle_avatar()
		var hlo: Array = Profile.battle_loadout()
		for id in hlo + [hav]: ups[id] = clampi(Profile.prof_item_level(id), 0, 6)   # hero items: levels 0..6
		out.hero = {"avatar": hav, "loadout": hlo, "props": Profile.battle_props(), "skills": Profile.skill_loadout(),
			"lv": clampi(Profile.prof_item_level(hav), 0, 6)}
	return out

## N6: this run of the game.
static func uid() -> String:
	if _uid == "": _uid = "%08x%08x" % [randi(), randi()]
	return _uid

## N4: the room shows (and the match plays) this set: the hero set when one is chosen.
func shown_avatar(p: Dictionary) -> String:
	return str(p.hero.avatar) if p.has("hero") and not zombies() else str(p.get("avatar", "epuip_002"))

## N4, in the room: this player changed his battle set (or came back from a match with new kit).
func refresh_info() -> void:
	if role == HOST:
		var keep: Dictionary = players[1]
		players[1] = my_info()
		players[1].team = keep.team
		players[1].in_room = keep.get("in_room", true)
		_push_room()
	elif role == CLIENT:
		_new_info.rpc_id(1, my_info())

@rpc("any_peer", "call_remote", "reliable")
func _new_info(i: Dictionary) -> void:
	var id := multiplayer.get_remote_sender_id()
	if role != HOST or not players.has(id) or in_match: return
	var keep: Dictionary = players[id]
	players[id] = _clean_info(i)
	players[id].team = keep.team
	players[id].in_room = keep.get("in_room", true)
	_push_room()

## The battle sets this player can take into a LAN room: 0 (soldier) and each owned hero set.
static func battle_sets() -> Array:
	var out := [0]
	for k in 2:
		if Profile.hero_set_state(k) == "own" and Profile.hero_sets[k].prof != "" and Profile.has_profession(Profile.hero_sets[k].prof):
			out.append(k + 1)
	return out

# ---------------------------------------------------------------- session
func host() -> int:
	leave()
	_finish_close()   # the port of a room just closed
	var p := ENetMultiplayerPeer.new()
	var err := p.create_server(GAME_PORT, MAX_PLAYERS - 1)
	if err != OK: return err
	multiplayer.multiplayer_peer = p
	role = HOST
	players = {1: my_info()}
	room = {"mode": room.get("mode", "Team Deathmatch"), "map": int(room.get("map", 0)), "bots": room.get("bots", true)}
	stop_search()
	_beacon = PacketPeerUDP.new()
	_beacon.set_broadcast_enabled(true)
	_beacon_t = 0.0
	room_changed.emit()
	return OK

func join(ip: String) -> int:
	leave()
	_finish_close()
	var p := ENetMultiplayerPeer.new()
	_host_ip = ip.strip_edges()
	var err := p.create_client(_host_ip, GAME_PORT)
	if err != OK: return err
	multiplayer.multiplayer_peer = p
	role = CLIENT
	status = "joining"
	_join_t = 0.0
	players = {}
	return OK

## Leave the room (the host closes it for everyone).
func leave() -> void:
	var old := multiplayer.multiplayer_peer as ENetMultiplayerPeer
	var goodbye := role == HOST and old != null and not multiplayer.get_peers().is_empty()
	if goodbye:
		for id in multiplayer.get_peers(): _closed.rpc_id(id, "THE HOST CLOSED THE ROOM")
		if old.host: old.host.flush()   # the goodbye leaves before the socket closes
	multiplayer.multiplayer_peer = OfflineMultiplayerPeer.new()
	if old:
		if goodbye: _close_later(old)
		else: old.close()
	role = OFF
	status = ""
	players = {}
	in_match = false
	start_data = {}
	sync = null
	applying = false
	_go_data = null
	_rejoining = {}
	if _beacon: _beacon.close(); _beacon = null

## N5: the room closes a moment after the goodbye: a player whose machine hears the goodbye and
## the disconnect in the same poll would lose the goodbye ("THE HOST LEFT THE GAME" instead).
func _close_later(p: ENetMultiplayerPeer) -> void:
	_finish_close()
	_closing = p
	var t0 := Time.get_ticks_msec()
	while _closing == p and Time.get_ticks_msec() - t0 < CLOSE_DELAY_MS:
		p.poll()   # resends the goodbye if it got lost
		await get_tree().process_frame
	if _closing == p: _finish_close()

func _finish_close() -> void:
	if _closing: _closing.close()
	_closing = null

func _end_session(reason: String) -> void:
	var was_match := in_match or reconnecting
	reconnecting = false
	leave()
	last_reason = reason
	session_ended.emit(reason)
	if was_match:
		var m = get_tree().current_scene
		if m and m.has_method("net_lost"): m.net_lost(reason)
		return
	var s = get_tree().current_scene
	if s and s.has_method("on_net_ended"): s.on_net_ended(reason)

func _on_peer_connected(id: int) -> void:
	if role == HOST: _tune(id)   # the peer introduces itself with _hello

## N5: ENet's own timeouts (a phone that lost the Wi-Fi or was killed is let go after 4..8 s
## instead of ENet's default 5..30 s, so a bot takes over his fighter soon).
func _tune(id: int) -> void:
	var ep := multiplayer.multiplayer_peer as ENetMultiplayerPeer
	if ep == null or not id in multiplayer.get_peers(): return
	var pp := ep.get_peer(id)
	if pp: pp.set_timeout(32, 4000, 8000)

## N5: the round trip in ms (a player: to the host; the host: the slowest player), -1 unknown.
func ping_ms() -> int:
	var ep := multiplayer.multiplayer_peer as ENetMultiplayerPeer
	if ep == null or role == OFF: return -1
	var best := -1
	for id in multiplayer.get_peers():
		var pp := ep.get_peer(id)
		if pp: best = maxi(best, int(pp.get_statistic(ENetPacketPeer.PEER_ROUND_TRIP_TIME)))
	return best

func _on_peer_disconnected(id: int) -> void:
	if role != HOST or not players.has(id): return
	var who: String = players[id].name
	var uid_of := str(players[id].get("uid", ""))
	players.erase(id)
	_loaded.erase(id)
	_rejoining.erase(id)
	if in_match and sync: sync.peer_left(id, who, uid_of)
	_push_room()
	if in_match and not _go_sent: _check_loaded()   # N5: the others no longer wait for him to load

func _on_connected() -> void:
	_tune(1)
	_hello.rpc_id(1, my_info())

func _on_failed() -> void:
	if reconnecting: leave(); return   # N6: the next attempt comes
	_end_session("COULD NOT REACH THE ROOM")

func _on_server_gone() -> void:
	if reconnecting: leave(); return
	if role == CLIENT and in_match and _go_data != null and sync and is_instance_valid(sync.m) and not sync.m.over:
		_start_reconnect()   # N6: the connection dropped mid-match: try to come back to the same fighter
		return
	_end_session("THE HOST LEFT THE GAME")

# ---------------------------------------------------------------- N6 rejoin
## A player's machine: the connection dropped mid-match. The match stays on screen (frozen, a popup)
## while this machine knocks again for RECONNECT_FOR s; the host gives him his fighter back (_rejoin).
func _start_reconnect() -> void:
	var m = sync.m
	leave()
	reconnecting = true
	_recon_left = RECONNECT_FOR
	_retry_t = 0.0
	if is_instance_valid(m) and m.has_method("net_reconnecting"): m.net_reconnecting()

## The popup's CANCEL.
func cancel_reconnect() -> void:
	reconnecting = false
	leave()

func _reconnect_tick(delta: float) -> void:
	_recon_left -= delta
	if _recon_left <= 0.0:
		_end_session("THE HOST LEFT THE GAME")
		return
	_retry_t -= delta
	if _retry_t > 0.0 or (role == CLIENT and status == "" and not players.is_empty()): return
	_retry_t = RETRY_EVERY
	join(_host_ip)

## Host: the fighter a player who knocks mid-match takes back (-1: none). His old connection may
## still be open here (it dropped on his side first): the same run of the game closes it now.
func _rejoin_slot(info: Dictionary, id: int) -> int:
	if sync == null or not _go_sent: return -1
	var u := str(info.get("uid", ""))
	if u != "":
		for pid in players.keys():
			if pid != 1 and pid != id and str(players[pid].get("uid", "")) == u:
				_on_peer_disconnected(pid)
				var ep := multiplayer.multiplayer_peer as ENetMultiplayerPeer
				if ep: ep.disconnect_peer(pid)
	return sync.rejoin_slot(str(info.get("name", "")), u)

@rpc("authority", "call_remote", "reliable")
func _rejoin(data: Dictionary) -> void:
	reconnecting = false
	status = ""
	_begin(data)

func _process(delta: float) -> void:
	if role == HOST and _beacon:   # N6: also during the match (a player who dropped finds it again)
		_beacon_t -= delta
		if _beacon_t <= 0.0:
			_beacon_t = BEACON_EVERY
			_send_beacon()
	if reconnecting: _reconnect_tick(delta)
	elif role == CLIENT and status == "joining":
		_join_t += delta
		if _join_t > CONNECT_TIMEOUT: _end_session("COULD NOT REACH THE ROOM")
	if _listen: _poll_rooms()
	if role == HOST and in_match and not _go_sent and not start_data.is_empty():
		_load_t += delta
		if _load_t > LOAD_TIMEOUT and _loaded.has(1): _send_go()

# ---------------------------------------------------------------- discovery (UDP beacon)
## The host's private IPv4 addresses (shown in the room: the others can type one to join).
static func local_ips() -> Array:
	var out := []
	for a in IP.get_local_addresses():
		if a.contains(":") or a.begins_with("127.") or a.begins_with("169.254."): continue
		if a.begins_with("10.") or a.begins_with("192.168.") or _is_172(a): out.append(a)
	return out

static func _is_172(a: String) -> bool:
	if not a.begins_with("172."): return false
	var b := int(a.split(".")[1])
	return b >= 16 and b <= 31

func _beacon_text() -> String:
	return JSON.stringify({"tag": TAG, "v": PROTOCOL, "mods": Mods.manager.fingerprint(), "name": str(players.get(1, {}).get("name", "Host")),
		"mode": room.mode, "map": map_name(), "count": players.size(), "cap": capacity(), "busy": in_match,
		"back": sync.dropped_names() if in_match and sync else []})

func _send_beacon() -> void:
	var pkt := _beacon_text().to_utf8_buffer()
	var targets := ["255.255.255.255", "127.0.0.1"]
	for ip in local_ips():   # subnet broadcast too: a phone hotspot may drop the global one (assumes /24)
		var p: PackedStringArray = ip.split(".")
		targets.append("%s.%s.%s.255" % [p[0], p[1], p[2]])
	for t in targets:
		_beacon.set_dest_address(t, BEACON_PORT)
		_beacon.put_packet(pkt)

func start_search() -> void:
	if _listen: return
	_listen = PacketPeerUDP.new()
	_listen.set_broadcast_enabled(true)   # Android: takes the Wi-Fi multicast lock, or broadcasts never arrive
	if _listen.bind(BEACON_PORT, "*") != OK:
		_listen = null
		return
	rooms = {}

func stop_search() -> void:
	if _listen: _listen.close()
	_listen = null

func searching() -> bool: return _listen != null

func _poll_rooms() -> void:
	var now := Time.get_ticks_msec() / 1000.0
	var changed := false
	while _listen.get_available_packet_count() > 0:
		var pkt := _listen.get_packet()
		var ip := _listen.get_packet_ip()
		var d = JSON.parse_string(pkt.get_string_from_utf8())
		if not (d is Dictionary) or d.get("tag", "") != TAG: continue
		if ip == "127.0.0.1" and _has_lan_twin(d): continue
		d.seen = now
		if not rooms.has(ip) or rooms[ip].count != d.count or rooms[ip].busy != d.busy or rooms[ip].mode != d.mode: changed = true
		rooms[ip] = d
	for ip in rooms.keys():
		if now - float(rooms[ip].seen) > ROOM_TTL:
			rooms.erase(ip); changed = true
	if changed: rooms_changed.emit()

## A host on this device is heard on its LAN address and on 127.0.0.1: list it once.
func _has_lan_twin(d: Dictionary) -> bool:
	for ip in rooms:
		if ip != "127.0.0.1" and rooms[ip].name == d.name and ip in local_ips(): return true
	return false

# ---------------------------------------------------------------- room
@rpc("any_peer", "call_remote", "reliable")
func _hello(info: Dictionary) -> void:
	if role != HOST: return
	var id := multiplayer.get_remote_sender_id()
	var why := ""
	if int(info.get("proto", 0)) != PROTOCOL: why = "THE HOST RUNS ANOTHER VERSION OF THE GAME"
	elif in_match:
		var slot := _rejoin_slot(info, id)
		if slot >= 0:   # N6: he comes back to his fighter (the bot playing it gives it back)
			info = _clean_info(info)
			info.team = int(sync.actors[slot].team)
			info.in_room = false
			players[id] = info
			_rejoining[id] = slot
			var data: Dictionary = start_data.duplicate(true)
			data.roster[slot].peer = id
			data.rejoin = true
			_rejoin.rpc_id(id, data)
			_push_room()
			return
		why = "THE MATCH HAS ALREADY STARTED"
	elif players.size() >= capacity(): why = "THE ROOM IS FULL"
	elif str(info.get("mods", "none")) != Mods.manager.fingerprint():   # modding: same content mods (id@version) on every machine
		why = "YOUR MODS DIFFER FROM THE HOST'S: " + mods_diff(info.get("mod_list", []))
	elif zombies() and not info.get("ext", false): why = "ZOMBIES NEEDS THE EXTENDED EDITION OR THE ZOMBIES MOD"
	if why != "":
		_refuse.rpc_id(id, why)
		get_tree().create_timer(0.5).timeout.connect(func():
			if multiplayer.multiplayer_peer and id in multiplayer.get_peers(): multiplayer.multiplayer_peer.disconnect_peer(id))
		return
	info = _clean_info(info)
	info.team = _open_team()
	info.in_room = true
	players[id] = info
	_push_room()

## Never trust a peer's numbers further than the shop allows.
func _clean_info(i: Dictionary) -> Dictionary:
	var lo: Array = (i.get("loadout", []) as Array).filter(func(w): return DB.WEAPONS.has(str(w))).slice(0, 3)
	if lo.is_empty(): lo = ["weapon_001"]
	var av := str(i.get("avatar", "epuip_002"))
	if not DB.AVATARS.has(av) or DB.AVATARS[av].has("Profession"): av = "epuip_002"
	var ups := {}
	for k in (i.get("ups", {}) as Dictionary): ups[str(k)] = clampi(int(i.ups[k]), 0, 6)
	var tal := {}
	for k in (i.get("talents", {}) as Dictionary):
		if DB.TALENTS.has(str(k)): tal[str(k)] = clampi(int(i.talents[k]), 0, 10)
	var sk := []
	for e in (i.get("skills", []) as Array).slice(0, 2):
		if e is Array and e.size() == 2 and DB.SKILLS.has(str(e[0])): sk.append([str(e[0]), clampi(int(e[1]), 0, 6)])
	var out := {"name": str(i.get("name", "Player")).substr(0, 16), "avatar": av, "loadout": lo, "ups": ups,
		"props": (i.get("props", []) as Array).slice(0, 4), "talents": tal, "skills": sk, "level": clampi(int(i.get("level", 1)), 1, 99),
		"proto": PROTOCOL, "ext": bool(i.get("ext", false)), "uid": str(i.get("uid", "")).substr(0, 16),
		"champ": bool(i.get("champ", false))}
	var h = i.get("hero")
	if h is Dictionary:   # N4: a hero avatar, its own weapon, at most one common skill
		var hav := str(h.get("avatar", ""))
		var hlo: Array = (h.get("loadout", []) as Array).filter(func(w): return DB.WEAPONS.has(str(w))).slice(0, 1)
		if DB.AVATARS.has(hav) and DB.AVATARS[hav].has("Profession") and not hlo.is_empty():
			var hsk := []
			for e in (h.get("skills", []) as Array).slice(0, 1):
				if e is Array and e.size() == 2 and DB.SKILLS.has(str(e[0])): hsk.append([str(e[0]), clampi(int(e[1]), 0, 6)])
			out.hero = {"avatar": hav, "loadout": hlo, "props": (h.get("props", []) as Array).slice(0, 4), "skills": hsk,
				"lv": clampi(int(h.get("lv", 0)), 0, 6)}
	return out

func _open_team() -> int:
	var n := [0, 0]
	for id in players: n[int(players[id].team)] += 1
	return 0 if n[0] < n[1] else 1

@rpc("authority", "call_remote", "reliable")
func _refuse(reason: String) -> void:
	_end_session(reason)

@rpc("authority", "call_remote", "reliable")
func _closed(reason: String) -> void:
	_end_session(reason)

func _push_room() -> void:
	if role != HOST: return
	if in_match == false: _fix_teams()
	for id in multiplayer.get_peers(): _room_state.rpc_id(id, players, room)
	room_changed.emit()

## A Duel seats one per team; the Zombies squad is all on one side.
func _fix_teams() -> void:
	if zombies():
		for id in players: players[id].team = 1
		return
	if room.mode != "Duel": return
	var used := {}
	for id in players.keys():
		var t := int(players[id].team)
		if used.has(t): t = 1 - t
		players[id].team = t
		used[t] = true

@rpc("authority", "call_remote", "reliable")
func _room_state(p: Dictionary, r: Dictionary) -> void:
	status = ""
	players = p
	room = r
	if reconnecting and not in_match:   # N6: the match ended meanwhile: he is back in the room
		reconnecting = false
		last_reason = "THE MATCH IS OVER"
		Game.goto("lan")
	room_changed.emit()

## The room screen: change team (any player), mode / map / bots (the host).
func switch_team() -> void:
	if zombies(): return
	if role == HOST: _set_team(1, 1 - int(players[1].team))
	elif role == CLIENT: _ask_team.rpc_id(1)

@rpc("any_peer", "call_remote", "reliable")
func _ask_team() -> void:
	var id := multiplayer.get_remote_sender_id()
	if role == HOST and players.has(id) and not in_match: _set_team(id, 1 - int(players[id].team))

func _set_team(id: int, t: int) -> void:
	if room.mode == "Duel":
		for o in players:   # the Duel swaps both
			if o != id: players[o].team = 1 - t
	players[id].team = t
	_push_room()

func set_room(key: String, value) -> void:
	if role != HOST or in_match: return
	if key == "mode" and value == "Duel" and players.size() > 2: return
	if key == "mode" and value == ZOMBIES and not all_extended(): return
	if key == "mode" and value != room.mode: room.map = 0   # each mode has its own maps
	room[key] = value
	_push_room()

## The room screen tells the host whether this player is in the room (or still on the results).
func set_in_room(on: bool) -> void:
	if role == HOST: players[1].in_room = on; _push_room()
	elif role == CLIENT: _in_room.rpc_id(1, on)

@rpc("any_peer", "call_remote", "reliable")
func _in_room(on: bool) -> void:
	var id := multiplayer.get_remote_sender_id()
	if role == HOST and players.has(id): players[id].in_room = on; _push_room()

func all_in_room() -> bool:
	for id in players:
		if not players[id].get("in_room", false): return false
	return true

# ---------------------------------------------------------------- start
## The fighters of the match: the players, then bots up to four a side (one in a Duel). With bots
## off, a side without players still gets its full bot team (co-op against bots).
func make_roster() -> Array:
	if zombies(): return _squad_roster()
	var per := 1 if room.mode == "Duel" else 4
	var out := []
	var ids := players.keys(); ids.sort()
	var n := [0, 0]
	for id in ids:
		var p: Dictionary = players[id]
		var e := {"peer": id, "team": int(p.team), "name": p.name, "avatar": p.avatar, "loadout": p.loadout,
			"ups": p.ups, "props": p.props, "talents": p.talents, "skills": p.get("skills", []), "level": int(p.level)}
		if p.has("hero"):   # N4: he fights as his hero
			for k in ["avatar", "loadout", "props", "skills"]: e[k] = p.hero[k]
			e.hero_lv = int(p.hero.lv)
		out.append(e)
		n[int(p.team)] += 1
	var lv := 0
	for id in ids: lv += int(players[id].level)
	lv = maxi(1, roundi(float(lv) / maxf(1.0, ids.size())))
	var names: Array = preload("res://game/match.gd").BOT_NAMES.duplicate(); names.shuffle()
	var weapons := BotTier.weapons(lv)
	var avatars := BotTier.avatars(lv)
	var k := 0
	for team in 2:
		var want: int = per if (room.bots or n[team] == 0) else n[team]
		for i in maxi(0, want - n[team]):
			var w: String = weapons[randi() % weapons.size()]
			var bt: Array = preload("res://game/match.gd").BOT_SKILL_TYPES   # one random common skill, as offline
			out.append({"peer": 0, "team": team, "name": names[k % names.size()], "avatar": avatars[randi() % avatars.size()],
				"loadout": [w, "weapon_002"] if DB.WEAPONS[w].Type > 1 else [w], "level": lv,
				"skills": [[bt[randi() % bt.size()], BotTier.upgrades(lv)]]})
			k += 1
	return out

## N2 Zombies: the players and, with bots on, squad bots up to four, all on one side.
func _squad_roster() -> Array:
	var out := []
	var ids := players.keys(); ids.sort()
	var lv := 0
	for id in ids:
		var p: Dictionary = players[id]
		out.append({"peer": id, "team": 1, "name": p.name, "avatar": p.avatar, "loadout": p.loadout,
			"ups": p.ups, "props": p.props, "talents": p.talents, "skills": p.get("skills", []), "level": int(p.level),
			"champ": bool(p.get("champ", false))})   # Z9: an OVERLORD slayer
		lv += int(p.level)
	lv = maxi(1, roundi(float(lv) / maxf(1.0, ids.size())))
	var avatars := BotTier.avatars(lv)
	if room.bots:
		for i in MAX_PLAYERS - ids.size():
			out.append({"peer": 0, "team": 1, "name": SQUAD_NAMES[i % SQUAD_NAMES.size()], "avatar": avatars[randi() % avatars.size()],
				"loadout": ["weapon_002"], "level": lv})
	return out

func can_start() -> bool:
	return role == HOST and not in_match and all_in_room() and not (room.mode == "Duel" and players.size() > 2) \
		and not (zombies() and not all_extended())

func start() -> void:
	if not can_start(): return
	var data := {"mode": room.mode, "map": map_id(), "roster": make_roster(), "seed": randi()}
	if zombies():   # the zombie pool, the same size on every machine (the host's phone decides)
		data.zmax = load(GameModes.path(ZOMBIES, "controller")).pool_size(data.roster.size(), Perf.mode == "low")
	for id in multiplayer.get_peers(): _start.rpc_id(id, data)
	_begin(data)

@rpc("authority", "call_remote", "reliable")
func _start(data: Dictionary) -> void:
	_begin(data)

func _begin(data: Dictionary) -> void:
	start_data = data
	in_match = true
	_loaded = {}
	_load_t = 0.0
	_go_sent = false
	_go_data = null
	_go_extra = {}
	stop_search()
	var s: Dictionary = Game.settings
	s.mode = data.mode
	s.map = data.map
	s.bots_per_team = 1 if data.mode == "Duel" else 4
	s.kill_limit = 30
	s.time_limit = 300
	s.player_name = Profile.player_name
	Game.start_match()

## Loading_NGUI, once the match is built and warmed up: wait until every player is ready, then all
## start together (the host sends where everyone stands).
func sync_start(m: Node) -> void:
	if role == OFF or not in_match: return
	if role == HOST:
		_loaded[1] = true
		_check_loaded()
		while not _go_sent and in_match: await get_tree().process_frame
		return
	_loaded_msg.rpc_id(1)
	var t := 0.0
	while _go_data == null and in_match and t < LOAD_TIMEOUT + 10.0:
		await get_tree().process_frame
		t += get_process_delta_time()
	if _go_data != null and is_instance_valid(m) and m.get("net"): m.net.apply_go(_go_data, _go_extra)

## Modding (api.net, NetMessages): a mod's message to the room (`peer` 0) or to one machine.
func send_mod(channel: String, data: Variant, peer := 0) -> bool:
	if role == OFF: return false
	if peer == 0: _mod_msg.rpc(channel, data)
	elif peer != my_id(): _mod_msg.rpc_id(peer, channel, data)
	return true

@rpc("any_peer", "call_remote", "reliable")
func _mod_msg(channel: String, data: Variant) -> void:
	NetMessages.receive(channel, data, multiplayer.get_remote_sender_id())

@rpc("any_peer", "call_remote", "reliable")
func _loaded_msg() -> void:
	if role != HOST: return
	var id := multiplayer.get_remote_sender_id()
	if _go_sent and _rejoining.has(id):   # N6: his match is built: his fighter, and the match as it stands
		var slot: int = _rejoining[id]
		_rejoining.erase(id)
		if sync and players.has(id):
			sync.rejoin(id, slot, str(players[id].name))
			_go.rpc_id(id, sync.go_table(true), sync.catchup())
		return
	_loaded[id] = true
	_check_loaded()

func _check_loaded() -> void:
	if _go_sent or not _loaded.has(1): return
	for id in players:
		if not _loaded.has(id): return
	_send_go()

func _send_go() -> void:
	_go_sent = true
	var m = sync
	var table: Array = m.go_table() if m else []
	for id in multiplayer.get_peers():
		if not _rejoining.has(id): _go.rpc_id(id, table, {})

@rpc("authority", "call_remote", "reliable")
func _go(table: Array, extra: Dictionary) -> void:
	_go_extra = extra
	_go_data = table

## The match is over (the results screen): back to the room.
func match_over() -> void:
	if role == HOST:   # N6: one still loading to come back: the match he was coming back to is over
		for id in _rejoining:
			if id in multiplayer.get_peers(): _rejoin_over.rpc_id(id)
	in_match = false
	_rejoining = {}
	sync = null
	applying = false
	if role == HOST:
		for id in players: players[id].in_room = false   # each comes back from the results screen
		_push_room()

## N6: a player still loading to come back: the match ended meanwhile (the loading screen takes him
## back to the room).
@rpc("authority", "call_remote", "reliable")
func _rejoin_over() -> void:
	if not in_match or _go_data != null: return
	in_match = false
	sync = null
	applying = false
	last_reason = "THE MATCH IS OVER"

# ---------------------------------------------------------------- match traffic (NetSync)
@rpc("any_peer", "call_remote", "unreliable_ordered", 1)
func _net_input(arr: Array) -> void:
	if role == HOST and sync: sync.on_input(multiplayer.get_remote_sender_id(), arr)

@rpc("authority", "call_remote", "unreliable_ordered", 1)
func _snap(arr: Array) -> void:
	if role == CLIENT and sync: sync.on_snap(arr)

@rpc("authority", "call_remote", "reliable")
func _ev(kind: String, arr: Array) -> void:
	if role == CLIENT and sync: sync.on_event(kind, arr)

func send_input(arr: Array) -> void:
	if role == CLIENT: _net_input.rpc_id(1, arr)

func send_snap(arr: Array) -> void:
	if role == HOST: _snap.rpc(arr)

func send_event(kind: String, arr: Array) -> void:
	if role == HOST: _ev.rpc(kind, arr)

## A player asks the host for something only the host may do (N2: buy at a station, take from the box).
@rpc("any_peer", "call_remote", "reliable")
func _req(kind: String, arr: Array) -> void:
	if role == HOST and sync: sync.on_request(multiplayer.get_remote_sender_id(), kind, arr)

func send_request(kind: String, arr: Array) -> void:
	if role == CLIENT: _req.rpc_id(1, kind, arr)
