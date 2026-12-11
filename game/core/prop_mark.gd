class_name PropMark
extends Node3D
## What CreateKillOtherBuff leaves on a body for 6 s:
##  death - DeathSickleScript: when its owner touches it, heal 10 % of max HP and +30 % damage for 4 s
##          (Prop_Death_Head_Absorb flies into the owner);
##  acid  - FrankensteinLiquidScript: when an enemy of its owner touches it, it bursts
##          (Prop_Frankenstein_Head_BOOM) for 20 % of max HP to every enemy within 5 m, ignoring shields;
##  angel - the Mighty wings' Archangel-Sword tombstone (TimerDestroyScript: looks only).

var kind := "death"
var owner_actor
var _t := 0.0
var _fx: UnityFX
var _done := false

func _ready() -> void:
	_fx = UnityFX.create({"death": "propseffect/Prop_Death_Head", "acid": "propseffect/Prop_Frankenstein_Head",
		"angel": "propseffect/Prop_BlackAngel"}[kind])
	if _fx:
		_fx.auto_free = false
		_fx.owner_life = -1.0
		add_child(_fx)
		_fx.play()
		for ap in _fx.find_children("*", "AnimationPlayer", true, false):   # Animation["Idle"] loops
			for an in ap.get_animation_list():
				if String(an).ends_with("Idle"):
					ap.get_animation(an).loop_mode = Animation.LOOP_LINEAR
					ap.play(an)

func _physics_process(delta: float) -> void:
	_t += delta
	if _t >= PropEffects.BUFF_TIME:
		queue_free(); return
	if _done or kind == "angel" or not is_instance_valid(owner_actor): return
	for a in get_tree().get_nodes_in_group("actors"):
		if not a.alive: continue
		if (a.global_position + Vector3.UP * 0.7).distance_to(global_position) > PropEffects.MARK_RADIUS: continue
		if kind == "death" and a == owner_actor:
			_done = true
			a.heal(a.max_hp * 0.1)
			if a.prop_fx: a.prop_fx._buff("dmg", 0.3, 4.0)
			var ab := UnityFX.spawn(a.world, "propseffect/Prop_Death_Head_Absorb", Transform3D(Basis.IDENTITY, global_position + Vector3.UP))
			if ab: ab.fly(a.global_position + Vector3.UP, 12.0)
			queue_free(); return
		if kind == "acid" and Factions.hostile(a, owner_actor):
			_done = true
			_burst()
			queue_free(); return

func _burst() -> void:
	var world := get_parent()
	for e in get_tree().get_nodes_in_group("actors"):
		if not e.alive or not Factions.hostile(e, owner_actor): continue
		if (e.global_position + Vector3.UP * 0.7).distance_to(global_position) < PropEffects.ACID_RANGE:
			e.take_damage(e.max_hp * 0.2, owner_actor, false, "prop_acid", true)
	var fx := UnityFX.spawn(world, "propseffect/Prop_Frankenstein_Head_BOOM", Transform3D(Basis.IDENTITY, global_position))
	if fx == null: FX.explosion(world, global_position, 2.0)
	Sfx.play3d(world, "Weap_explo_med", global_position, -2.0, 60.0)
