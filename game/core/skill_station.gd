class_name SkillStation
extends SkillItem
## HealingMachine (original MedicalStationScript): lives `life` seconds; every second it heals each
## living team-mate within 6.5 m by AddHpPerSec x max HP (2 %..8 % by level). HP only, not shield.

const BUFF_RADIUS := 6.5

var life := 10.0
var heal_per_sec := 0.02
var _t := 0.0
var _tick := 0.0

func build(p_owner: Actor, p_hp: float, p_life: float, p_heal: float) -> void:
	var body: Node3D = (load("res://Assets/Resources/skilleffect/Skill_MedicalStation_%s.prefab.scn" % ("Blue" if p_owner.team == 1 else "Red")) as PackedScene).instantiate()
	add_child(body)
	SkillItem.prep_prefab(body)
	setup_item(p_owner, p_hp)
	life = p_life
	heal_per_sec = p_heal
	Sfx.play3d(self, "skill_turrent_active", global_position, -4.0)

func _process(delta: float) -> void:
	if dead: return
	_t += delta
	if _t > life:
		die(); return
	_tick += delta
	if _tick < 1.0: return
	_tick -= 1.0
	var now := Time.get_ticks_msec() / 1000.0
	for a in get_tree().get_nodes_in_group("actors"):
		if a.alive and a.team == team and a.global_position.distance_to(global_position) < BUFF_RADIUS:
			# original: only the player's BestMedicalStationEntered heals, so overlapping stations do not stack
			if now - float(a.get_meta("station_heal_t", -9.0)) < 0.9: continue
			a.set_meta("station_heal_t", now)
			a.heal(roundf(a.max_hp * heal_per_sec))

func _on_die() -> void:
	Sfx.play3d(get_parent(), "skill_turrent_explo", global_position, -4.0)
