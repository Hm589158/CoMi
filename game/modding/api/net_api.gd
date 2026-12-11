class_name NetAPI
extends RefCounted
## api.net: LAN rooms. The host is the authority: it decides damage, deaths, scores; a mod that
## changes the match should act on the host (or offline) and tell the others with send(). A message
## travels on the mod's own channel ("<mod_id>.<name>"), carries plain data (no objects, at most
## 16 KiB) and reaches the listeners on machines where that mod is active.

## Whether a LAN session (room or match) is on.
func active() -> bool: return Net.active()
func is_host() -> bool: return Net.is_host()
func is_client() -> bool: return Net.is_client()
## Whether this machine decides the match (host, or offline).
func is_authority() -> bool: return not Net.is_client()
func my_id() -> int: return Net.my_id()
## The peers in the room: [peer id].
func peers() -> Array: return Net.players.keys()
## A copy of a peer's info (name, team, ...).
func peer_info(peer: int) -> Dictionary: return (Net.players.get(peer, {}) as Dictionary).duplicate(true)

## Sends `data` on `ctx`'s channel `name` to `peer` (0 = everyone else). False when it cannot go.
func send(ctx: ModContext, name: String, data: Variant, peer := 0) -> bool:
	return NetMessages.send(ctx.id, ctx.id + "." + name, data, peer)

## Calls `cb(data, from_peer)` for each message on `channel` ("<mod_id>.<name>": this mod's or
## another's). Stops when `ctx`'s mod shuts down.
func listen(ctx: ModContext, channel: String, cb: Callable) -> void:
	if not "." in channel: channel = ctx.id + "." + channel
	NetMessages.listen(ctx.id, channel, cb)
	FactionsAPI._cleanup_once(ctx, "net", func(): NetMessages.revert_owner(ctx.id))

## Why a message cannot go ("" when it can).
func problem(ctx: ModContext, name: String, data: Variant) -> String:
	return NetMessages.problem(ctx.id, ctx.id + "." + name, data)
