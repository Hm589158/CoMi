class_name ModAPI
extends RefCounted
## The public modding API of Call of Mini Infinity: what a mod receives as `ctx.api`.
##
## Versioned with Mods.API_VERSION (semantic versioning): within a major version, names and
## arguments here, the hook points and events of GameHooks and the registries of GameRegistries are
## only added to, never removed or changed. A mod states the range it supports in mod.json
## ("api_version": "^1"). The game's internal scripts (game/...) are not part of the API and may
## change in any version.
##
## ```gdscript
## func _mod_init(ctx: ModContext) -> void:
##     var api: ModAPI = ctx.api
##     api.player.reward(100)
##     ctx.on("actor.died", func(p): if p.actor == api.player.actor(): api.ui.notify("Down!"))
## ```

const VERSION := "1.0.0"

var game := GameAPI.new()            ## versions, edition, screens, settings, time
var player := PlayerAPI.new()        ## the player's profile and fighter
var combat := CombatAPI.new()        ## damage, healing, blasts
var entity := EntityAPI.new()        ## the fighters in the match
var world := WorldAPI.new()          ## the match and its map
var inventory := InventoryAPI.new()  ## weapons, armour, accessories owned and equipped
var skills := SkillsAPI.new()        ## skills, talents, hero classes
var stats := StatsAPI.new()          ## fighter and player numbers
var quest := QuestAPI.new()          ## tasks and daily missions
var ui := UIAPI.new()                ## messages, overlays, screens
var save := SaveAPI.new()            ## the game's save (a mod's own data: ctx.save)
var audio := AudioAPI.new()          ## sounds and music
var input := InputAPI.new()          ## a mod's input actions
var content := ContentAPI.new()      ## the content registries (read)

func version() -> String: return VERSION
