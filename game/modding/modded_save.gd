class_name ModdedSave
extends RefCounted
## The player's save (Profile, user://player.cfg) and mod content.
##
## Policy (docs/modding/ARCHITECTURE.md §3.5):
## - Owned and equipped content of a mod is kept by its id ("laser_pack:laser").
## - When that mod is missing (removed, disabled, failed, safe mode) its ids are PARKED: moved out of
##   the live lists into Profile.parked, so no game code meets an id it cannot look up, and equipped
##   slots fall back to the original starter items. Nothing is deleted.
## - When the content is back, parked ids return to where they were (owned items, equipped slots
##   if the slot still holds the fallback).
## - Original content (ids without a namespace) is never parked.

const FALLBACK_EQUIP := ["weapon_001", "weapon_002", ""]
const FALLBACK_AVATAR := "epuip_002"
## owned-item dictionaries of Profile -> the table their ids live in
const OWNED := {"weapons": "WEAPONS", "avatars": "AVATARS", "props": "PROPS", "skills": "SKILLS",
	"professions": "PROFESSIONS", "talents": "TALENTS"}

static func _exists(table: String, id: String) -> bool:
	match table:
		"WEAPONS": return DB.WEAPONS.has(id)
		"AVATARS": return DB.AVATARS.has(id)
		"PROPS": return DB.PROPS.has(id)
		"SKILLS": return DB.SKILLS.has(id)
		"PROFESSIONS": return DB.PROFESSIONS.has(id)
		"TALENTS": return DB.TALENTS.has(id)
	return false

static func _modded(id: Variant) -> bool:
	return id is String and (id as String).contains(":")

## Parks every modded id whose content is missing. Returns {namespace: count} of what was parked now.
static func park(p: Node) -> Dictionary:
	var out := {}
	var parked: Dictionary = p.parked
	for key in OWNED:
		var d: Dictionary = p.get(key)
		for id in d.keys():
			if _modded(id) and not _exists(OWNED[key], id):
				parked.get_or_add(key, {})[id] = d[id]
				d.erase(id)
				_count(out, id)
	var equip: Array = p.equip
	for i in equip.size():
		if _modded(equip[i]) and not DB.WEAPONS.has(equip[i]):
			parked.get_or_add("equip", {})[str(i)] = equip[i]
			_count(out, equip[i])
			equip[i] = FALLBACK_EQUIP[i] if i < FALLBACK_EQUIP.size() else ""
	if _modded(p.avatar) and not DB.AVATARS.has(p.avatar):
		parked["avatar"] = p.avatar
		_count(out, p.avatar)
		p.avatar = FALLBACK_AVATAR
	var se: Array = p.skill_equip
	for i in se.size():
		if _modded(se[i]) and not DB.SKILLS.has(se[i]):
			parked.get_or_add("skill_equip", {})[str(i)] = se[i]
			_count(out, se[i])
			se[i] = ""
	var sets: Array = p.prop_sets
	for i in sets.size():
		for t in (sets[i] as Array).duplicate():
			if _modded(t) and not DB.PROPS.has(t):
				parked.get_or_add("prop_sets", {}).get_or_add(str(i), []).append(t)
				(sets[i] as Array).erase(t)
				_count(out, t)
	return out

## Brings back parked ids whose content exists again. Returns how many came back.
static func unpark(p: Node) -> int:
	var parked: Dictionary = p.parked
	var n := 0
	for key in OWNED:
		var d: Dictionary = parked.get(key, {})
		for id in d.keys():
			if _exists(OWNED[key], id):
				(p.get(key) as Dictionary)[id] = d[id]
				d.erase(id)
				n += 1
	var eq: Dictionary = parked.get("equip", {})
	for i in eq.keys():
		var slot := int(i)
		if DB.WEAPONS.has(eq[i]) and slot < p.equip.size():
			if p.equip[slot] == (FALLBACK_EQUIP[slot] if slot < FALLBACK_EQUIP.size() else ""): p.equip[slot] = eq[i]
			eq.erase(i)
			n += 1
	if parked.has("avatar") and DB.AVATARS.has(parked.avatar):
		if p.avatar == FALLBACK_AVATAR: p.avatar = parked.avatar
		parked.erase("avatar")
		n += 1
	var se: Dictionary = parked.get("skill_equip", {})
	for i in se.keys():
		if DB.SKILLS.has(se[i]) and int(i) < p.skill_equip.size():
			if p.skill_equip[int(i)] == "": p.skill_equip[int(i)] = se[i]
			se.erase(i)
			n += 1
	var ps: Dictionary = parked.get("prop_sets", {})
	for i in ps.keys():
		for t in (ps[i] as Array).duplicate():
			if DB.PROPS.has(t) and int(i) < p.prop_sets.size():
				if not t in p.prop_sets[int(i)]: p.prop_sets[int(i)].append(t)
				ps[i].erase(t)
				n += 1
	for key in parked.keys():   # drop emptied groups
		if parked[key] is Dictionary and (parked[key] as Dictionary).values().all(func(v): return v is Array and v.is_empty()): parked.erase(key)
	return n

## Mods the save refers to that are not loaded: {mod id: number of parked items}.
static func missing_mods(p: Node) -> Dictionary:
	var out := {}
	for key in p.parked:
		var v = p.parked[key]
		if v is String: _count(out, v)
		elif v is Dictionary:
			for k in v:
				var x = v[k]
				if x is Array:
					for t in x: _count(out, t)
				elif key in OWNED: _count(out, k)
				else: _count(out, x)
	return out

static func _count(out: Dictionary, id: String) -> void:
	var ns := id.get_slice(":", 0)
	out[ns] = int(out.get(ns, 0)) + 1
