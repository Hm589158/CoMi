extends Node
## The controller of Vampire Deathmatch: the match adds it as a child and calls setup(match). Its
## listeners live as long as the match (removed in _exit_tree), so other modes are not touched.

const MOD_ID := "vampire_rules"
var match_node: Node
var ctx: ModContext
var healed := 0.0          # health given back this match (read by the example test)
var _handles: Array[int] = []

func setup(m: Node) -> bool:
	match_node = m
	ctx = m.get_tree().root.get_node("Mods").manager.context_of(MOD_ID)
	_handles.append(ctx.on("actor.died", _on_died))
	_handles.append(ctx.on("actor.damaged", _on_damaged))
	ctx.api.ui.notify("VAMPIRE DEATHMATCH: kills heal, hits drain")
	return true

func _on_died(p: Dictionary) -> void:
	var k = p.killer
	if k == null or k == p.actor or not k.alive: return
	_heal(k, float(ctx.setting("heal_on_kill")))

func _on_damaged(p: Dictionary) -> void:
	var a = p.attacker
	if a == null or a == p.actor or not a.alive: return
	_heal(a, float(p.amount) * float(ctx.setting("lifesteal")))

func _heal(a, amount: float) -> void:
	var before: float = a.hp
	ctx.api.combat.heal(a, amount)
	healed += a.hp - before

func _exit_tree() -> void:
	for h in _handles: ctx.off(h)
	_handles.clear()
