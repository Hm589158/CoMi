class_name QuestAPI
extends RefCounted
## api.quest: the game's tasks (TASKS registry: mode tasks and loop tasks) and daily missions.
## Mods can add tasks to the registry; this API reads the player's progress.

func tasks() -> Dictionary: return DB.TASKS.duplicate(true)
## The current task of a mode ({type, count}), e.g. mode_task("Team Deathmatch").
func mode_task(mode: String) -> Dictionary: return Profile.mode_task(mode).duplicate()
func task_info(type: int) -> Dictionary: return Profile.task_info(type)
## Daily missions of today (DAILY_TASKS rows).
func daily() -> Array: return DB.DAILY_TASKS.duplicate(true)
