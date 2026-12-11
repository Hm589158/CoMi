class_name GameRegistries
extends RefCounted
## CoMI's content registries. Each is bound to the table the game already reads (DB.WEAPONS, ...),
## so the original content and mod content go through the same place and game code keeps reading
## `DB.WEAPONS[id]` with no extra cost. Original ids keep their names (`weapon_001`) and belong to
## the "comi" namespace; mod content is `<mod_id>:<local_id>`.
##
## | registry      | table                 | an entry is                                        |
## |---------------|-----------------------|----------------------------------------------------|
## | weapons       | DB.WEAPONS            | a WeaponConfig row; `"base": "weapon_005"` copies one (display name: TextName) |
## | avatars       | DB.AVATARS            | an AvatarConfig row (HP, Shield, Model, ...)       |
## | skills        | DB.SKILLS             | a SkillConfig row                                  |
## | talents       | DB.TALENTS            | a talent row                                       |
## | professions   | DB.PROFESSIONS        | a hero class                                       |
## | hero_skills   | DB.HERO_SKILLS        | a hero skill                                       |
## | props         | DB.PROPS              | an accessory / suit (PropConfig)                   |
## | explosions    | DB.EXPLOSIONS         | {damage, max_range, min_percent, full_range}       |
## | tasks         | DB.TASKS              | a task (TaskConfig)                                |
## | play_modes    | DB.PLAY_MODES         | a play mode's config row                           |
## | maps          | (built here)          | {name, modes: ["tdm"|"koh"|"bomb"], scene, art, nav, base_map} |
## | levels        | DB.LEVEL_EXP          | experience to reach a level: {"exp": int}           |
## | modes         | GameModes.table       | a play mode: {name, controller, bot_brain, layout, nav, lan, edition, bots, time_limit, kill_limit, respawn} |
## | factions      | Factions.table        | {name, team (0/1/-1), color, relations: {faction: enemy/ally/neutral}} |
## | status_effects| StatusEffects.table   | {name, duration, tick, damage, heal, stats, adds, stacks, independent, script} |
## | abilities     | AbilitySet.table      | {name, cooldown, charges, script, key, color, icon} |
## | brains        | Brains.table          | a bot brain: {name, script} (extends BotBrain) |
## | weapon_behaviors | WeaponBehaviors.table | {name, script}: named by a weapon's "behavior" |
## | entities      | Entities.table        | a world object: {name, scene} or {name, script} |
## | currencies    | Economy.table         | {name, color, start, max, icon} (gold, crystal, obsidian: the game's) |
## | tracks        | Progression.tracks    | {name, levels: [exp...] or step, max_level} |
## | achievements  | Progression.achievements | {name, desc, counter, goal, reward: {currency: n}} |
## | screens       | Screens.table         | a menu screen: {scene} or {script} (lobby, shop, ... the game's) |
## | menu_entries  | Screens.menu_entries  | a main-menu button: {label, screen, color, order} |
##
## Mod data files use them by name (see ModContext.apply_data):
##   {"registry": "weapons", "entries": {"laser": {"base": "weapon_005", "Name": "Laser"}},
##    "patches": {"weapon_001": {"AttrDamage": "40"}}}

const NAMESPACE := "comi"

## The original maps: id -> {name, modes}. Scenes are res://Assets/Scenes/CoMHalo_<id>.scn.
const BASE_MAPS := {
	"Map010_Net": {"name": "Communications", "modes": ["tdm"]},
	"Map011_Net": {"name": "Spaceport", "modes": ["tdm"]},
	"Map012_Net": {"name": "New Cassandra", "modes": ["tdm"]},
	"Map013_Net": {"name": "Sector 13", "modes": ["tdm"]},
	"Map014_Net": {"name": "Sector 14", "modes": ["tdm"]},
	"Map018_Net": {"name": "Sector 18", "modes": ["tdm"]},
	"Map010_Net_ModeKOH": {"name": "Communications", "modes": ["koh"]},
	"Map011_Net_ModeKOH": {"name": "Spaceport", "modes": ["koh"]},
	"Map013_Net_ModeKOH": {"name": "Sector 13", "modes": ["koh"]},
	# the original shows no names for the bomb arenas (assumption from their models, see Game)
	"Map015_Net_ModeBOMB": {"name": "Arena I", "modes": ["bomb"]},
	"Map016_Net_ModeBOMB": {"name": "Arena II", "modes": ["bomb"]},
	"Map017_Net_ModeBOMB": {"name": "Arena III", "modes": ["bomb"]},
}
static var maps := BASE_MAPS.duplicate(true)
static var levels := {}

static func create_all(mgr: ModManager) -> void:
	_add(mgr, "weapons", DB.WEAPONS, "weapon_001", {"required": ["Name", "Type", "Model"]})
	_add(mgr, "avatars", DB.AVATARS, "epuip_002", {"required": ["HP", "Shield", "Model"]})
	_add(mgr, "skills", DB.SKILLS)
	_add(mgr, "talents", DB.TALENTS)
	_add(mgr, "professions", DB.PROFESSIONS)
	_add(mgr, "hero_skills", DB.HERO_SKILLS)
	_add(mgr, "props", DB.PROPS)
	_add(mgr, "explosions", DB.EXPLOSIONS, "", {"required": ["damage", "max_range"], "defaults": {"min_percent": 0.4, "full_range": 0.0}})
	_add(mgr, "tasks", DB.TASKS)
	_add(mgr, "play_modes", DB.PLAY_MODES)
	GameModes.table.clear()
	GameModes.table.merge(GameModes.BASE.duplicate(true))
	_add(mgr, "modes", GameModes.table, "", {"required": ["name"]})
	maps.clear()
	for id in BASE_MAPS: maps[id] = (BASE_MAPS[id] as Dictionary).duplicate(true)
	_add(mgr, "maps", maps, "", {"required": ["name", "modes", "scene"], "types": {"modes": TYPE_ARRAY, "scene": TYPE_STRING}})
	levels.clear()
	for lv in DB.LEVEL_EXP: levels[lv] = {"exp": int(DB.LEVEL_EXP[lv])}
	var lr := _add(mgr, "levels", levels, "", {"required": ["exp"]})
	lr.changed.connect(_sync_levels)
	# the platform's registries: the game's own entries go through them like a mod's
	Factions.table.clear()
	Factions.table.merge(Factions.BASE.duplicate(true))
	Factions.overrides.clear()
	var fr := _add(mgr, "factions", Factions.table, "", {"required": ["name"]})
	fr.allow_remove_base = false
	fr.changed.connect(func(_id): Factions.rebuild())
	Factions.rebuild()
	_fill(StatusEffects.table, StatusEffects.BASE)
	_add(mgr, "status_effects", StatusEffects.table, "", {"required": ["name"]})
	_fill(AbilitySet.table, {})
	_add(mgr, "abilities", AbilitySet.table, "", {"required": ["name", "script"]})
	_fill(Brains.table, Brains.BASE)
	_add(mgr, "brains", Brains.table, "", {"required": ["script"]}).allow_remove_base = false
	_fill(WeaponBehaviors.table, {})
	_add(mgr, "weapon_behaviors", WeaponBehaviors.table, "", {"required": ["script"]})
	_fill(Entities.table, {})
	_add(mgr, "entities", Entities.table, "", {"required": ["name"]})
	_fill(Economy.table, Economy.BASE)
	var cr := _add(mgr, "currencies", Economy.table, "", {"required": ["name"]})
	cr.allow_remove_base = false
	cr.allow_override_base = false
	_fill(Progression.tracks, {})
	_add(mgr, "tracks", Progression.tracks, "", {"required": ["name"]})
	_fill(Progression.achievements, {})
	_add(mgr, "achievements", Progression.achievements, "", {"required": ["name"]})
	_fill(Screens.table, Screens.base())
	_add(mgr, "screens", Screens.table).allow_remove_base = false
	_fill(Screens.menu_entries, {})
	_add(mgr, "menu_entries", Screens.menu_entries, "", {"required": ["label", "screen"]})

static func _fill(table: Dictionary, base: Dictionary) -> void:
	table.clear()
	table.merge(base.duplicate(true))

static func _add(mgr: ModManager, reg_name: String, table: Dictionary, base := "", schema := {}) -> ModContentRegistry:
	var r := ModContentRegistry.new(reg_name, table, NAMESPACE)
	r.schema = schema
	if base != "":
		r.inherit_field = "base"
		r.default_base = base
	if reg_name == "weapons": r.id_field = "Name"   # weapon rows carry their own id in Name
	return mgr.add_registry(r)

## The levels registry holds {exp}; the game reads DB.LEVEL_EXP[level] = int.
static func _sync_levels(id: String) -> void:
	if levels.has(id): DB.LEVEL_EXP[id] = int(levels[id].exp)
	else: DB.LEVEL_EXP.erase(id)

## Maps of one mode kind ("tdm", "koh", "bomb"), originals first, as [{id, name}].
static func map_list(kind: String) -> Array:
	var out := []
	for id in maps:
		if kind in maps[id].get("modes", []): out.append({"id": id, "name": str(maps[id].name)})
	return out

## The scene file of a map (a mod's map names its own scene).
static func map_scene(id: String) -> String:
	var e: Dictionary = maps.get(id, {})
	return str(e.scene) if e.has("scene") else "res://Assets/Scenes/CoMHalo_%s.scn" % id

## The navigation mesh bots walk on (a mod map's "nav", else the base map's baked one).
static func map_nav(id: String) -> String:
	var e: Dictionary = maps.get(id, {})
	return str(e.nav) if e.has("nav") else "res://game/maps/%s_nav.res" % map_data_id(id)

## The original map whose per-map data (invisible walls, decor fixes, animated textures) applies:
## a mod map's "base_map" (when it reuses an original layout), else the map itself.
static func map_data_id(id: String) -> String:
	return str(maps.get(id, {}).get("base_map", id))

## A map's loading-screen picture: a LoadingUI sprite name, or a mod's image path.
static func map_art(id: String) -> String:
	return str(maps.get(id, {}).get("art", ""))
