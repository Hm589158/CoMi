class_name GameSystems
extends RefCounted
## The game's own systems, as switches and services in Mods.services (ModServiceRegistry). The game
## checks a system before it runs it, so a mod switches it off with ctx.disable("comi.tasks") and
## it comes back when the mod shuts down; services can be replaced with ctx.replace_service.
## Every name here is part of the public modding API.

const SYSTEMS := {
	"comi.tasks": "Mode tasks and loop tasks during matches (TaskTracker) and their rewards.",
	"comi.bots": "The deathmatch bots the match adds (teams filled to the room size).",
	"comi.killstreak_voice": "The DOUBLE KILL ... MEGA KILL voice call-outs.",
	"comi.kill_feed": "The kill feed and kill banners of the HUD.",
	"comi.daily_missions": "Daily mission gold paid at the end of a match.",
	"comi.bot_form": "Bots adapting to the player's recent results (BotTier form).",
	"comi.match_music": "The match's background music.",
	"comi.respawn": "Bots and mod fighters coming back after they fall (off: they leave the match; the player still comes back).",
}
## name -> [version, doc, default implementation]
const SERVICES := {
	"comi.bot_brain": ["1.0.0", "The \"brains\" registry id of the brain the game gives its bots (default \"soldier\"). Replace it to change every bot.", "soldier"],
}

static func declare(services: ModServiceRegistry, game_id: String) -> void:
	for n in SYSTEMS: services.provide(game_id, n, null, "1.0.0", SYSTEMS[n], "system")
	for n in SERVICES: services.provide(game_id, n, SERVICES[n][2], SERVICES[n][0], SERVICES[n][1], "service")
