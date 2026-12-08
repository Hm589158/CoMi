class_name SkillsAPI
extends RefCounted
## api.skills: common skills (SKILLS registry), talents (TALENTS) and hero classes (PROFESSIONS).

func skill_ids() -> Array: return DB.SKILLS.keys()
func skill(id: String) -> Dictionary: return DB.SKILLS.get(id, {}).duplicate(true)
## The player's level of a skill (-1 = not owned).
func skill_level(id: String) -> int: return Profile.skill_level(id)
## [[skill type, level], ...] the player takes into a match.
func loadout() -> Array: return Profile.skill_loadout()
func give_skill(id: String, lvl := 0) -> bool:
	if not DB.SKILLS.has(id): return false
	Profile.skills[id] = clampi(maxi(lvl, Profile.skill_level(id)), 0, 6)
	Profile._save_changed()
	return true
func talent_level(id: String) -> int: return Profile.talent_level(id)
func talent_points_left() -> int: return Profile.talent_points_left()
func give_talent_points(n: int) -> void:
	Profile.bought_talent_points += maxi(0, n)
	Profile._save_changed()
func professions() -> Array: return DB.PROFESSIONS.keys()
