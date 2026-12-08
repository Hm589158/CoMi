class_name SkillShield
extends SkillItem
## EM Force Field (original AdvancingShieldScript): a wall placed 2 m in front of its owner, facing
## the way the owner looks. Blocks enemy bullets and movement until its HP is gone; each hit has a
## DamageAvoidPercent = 5 % x skill level chance to do nothing. Allied shots pass through.

func build(p_owner: Actor, p_hp: float, level: int) -> void:
	var body: Node3D = (load("res://Assets/Resources/skilleffect/AdvancingShield.prefab.scn") as PackedScene).instantiate()
	add_child(body)
	SkillItem.prep_prefab(body)
	for n in ["AdvancingShieldBuilding", "AdvancingShieldDestroy"]:
		var x := body.get_node_or_null(n)
		if x: x.visible = false
	setup_item(p_owner, p_hp)
	avoid_chance = 0.05 * level
	for b in find_children("*", "CollisionObject3D", true, false):
		b.collision_layer = 1      # stops bullets (weapon mask 1|2) and actors
	Sfx.play3d(self, "skills_shield_active", global_position, -2.0)

func _on_die() -> void:
	Sfx.play3d(get_parent(), "skills_shield_broken", global_position, 0.0)
