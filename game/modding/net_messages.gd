class_name NetMessages
extends RefCounted
## Mod messages between the machines of a LAN room (api.net). A mod sends on its own channels
## ("<mod_id>.<name>") and listens on any mod's; a message carries plain data only (numbers,
## strings, arrays, dictionaries, vectors: no objects), at most MAX_BYTES once encoded. A machine
## hands a message to listeners only when the channel's mod is active on it and is not a "client"
## (cosmetic, local) mod; the room already makes sure every machine runs the same "content" mods.

const MAX_BYTES := 16384

static var handlers := {}   # channel -> [{owner, cb}]
static var sent := 0
static var received := 0
static var refused := 0

static func listen(owner: String, channel: String, cb: Callable) -> void:
	(handlers.get_or_add(channel, []) as Array).append({"owner": owner, "cb": cb})

static func revert_owner(owner: String) -> void:
	for ch in handlers.keys():
		handlers[ch] = (handlers[ch] as Array).filter(func(h): return h.owner != owner)
		if (handlers[ch] as Array).is_empty(): handlers.erase(ch)

## Whether `v` is plain data a message may carry.
static func plain(v: Variant, depth := 0) -> bool:
	if depth > 16: return false
	match typeof(v):
		TYPE_OBJECT, TYPE_CALLABLE, TYPE_SIGNAL, TYPE_RID: return false
		TYPE_ARRAY:
			for x in v:
				if not plain(x, depth + 1): return false
		TYPE_DICTIONARY:
			for k in v:
				if not plain(k, depth + 1) or not plain(v[k], depth + 1): return false
	return true

## Why a message cannot go ("" when it can).
static func problem(owner: String, channel: String, data: Variant) -> String:
	if not channel.begins_with(owner + "."): return "a mod sends on its own channels (%s.<name>)" % owner
	if not plain(data): return "a message carries plain data only (no objects)"
	if var_to_bytes(data).size() > MAX_BYTES: return "a message is limited to %d bytes" % MAX_BYTES
	return ""

## Sends to every other machine of the room (`peer` 0) or to one. False outside a room.
static func send(owner: String, channel: String, data: Variant, peer := 0) -> bool:
	var why := problem(owner, channel, data)
	if why != "":
		push_warning("api.net: " + why)
		return false
	var net := _net()
	if net == null or not net.active(): return false
	sent += 1
	return net.send_mod(channel, data, peer)

## A message came in (Net._mod_msg): checked, then handed to the channel's listeners.
static func receive(channel: String, data: Variant, from_peer: int) -> void:
	var owner := channel.get_slice(".", 0)
	var mgr = GameMods.m().manager
	var e = mgr.registry.get_entry(owner) if mgr else null
	if e == null or not e.is_active() or e.manifest.network == "client" or not plain(data) or var_to_bytes(data).size() > MAX_BYTES:
		refused += 1
		return
	received += 1
	for h in handlers.get(channel, []):
		if (h.cb as Callable).is_valid(): h.cb.call(data, from_peer)

static func _net() -> Node:
	var t := Engine.get_main_loop() as SceneTree
	return t.root.get_node_or_null("Net") if t else null
