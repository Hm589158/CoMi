extends Node
## The mode's controller: the match adds it as a child when this mode is played and calls
## setup(match). Listeners it adds for the match are removed in _exit_tree (the mod's own hooks and
## listeners from _mod_init are removed by the game when the mod shuts down).

const MOD_ID := "{{id}}"
var match_node: Node
var ctx: ModContext
var _handles: Array[int] = []

## Return false to refuse the map (the match then plays as plain deathmatch).
func setup(m: Node) -> bool:
	match_node = m
	ctx = m.get_tree().root.get_node("Mods").manager.context_of(MOD_ID)
	_handles.append(ctx.on("actor.died", _on_died))
	return true

func _on_died(p: Dictionary) -> void:
	if p.killer == null or not p.killer.alive: return
	ctx.api.combat.heal(p.killer, float(ctx.setting("heal_on_kill")))

func _exit_tree() -> void:
	for h in _handles: ctx.off(h)
	_handles.clear()
