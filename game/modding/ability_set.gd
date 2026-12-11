class_name AbilitySet
extends Node
## Abilities: active powers a fighter can be given at any time (a mod's dash, summon, shockwave...),
## beside the game's own skills and hero skills. The "abilities" registry (GameRegistries) holds the
## definitions; a fighter's abilities live in its "Abilities" node. The player gets a HUD button per
## ability (a key on desktop: the ability's "key", e.g. "G"), bots use them through their brain
## (`AbilitySet.use(actor, id)`).
##
## A definition:
##   name       shown name (the HUD button's text)
##   cooldown   seconds after a use
##   charges    uses before the cooldown applies (default 1)
##   script     path of a script: an object with `activate(actor, inst) -> bool` (true: it was used)
##              and optional `can_use(actor, inst) -> bool`, `on_granted(actor, inst)`,
##              `on_revoked(actor, inst)`, `tick(actor, inst, delta)`; inst = {id, data, charges, cooldown}
##   key        a keyboard key for the player ("G")
##   color      "#rrggbb" for its button
##   icon       an image path (res:// or a mod's file) for its button
## Hooks: ability.use (BEFORE may cancel); events: ability.used, ability.granted, ability.revoked.

const NODE_NAME := "Abilities"
static var table := {}   # the "abilities" registry's store

var actor: Node
var list := {}   # id -> {id, data, obj, charges, cooldown, button}

static func of(a: Node, create := true) -> AbilitySet:
	if not is_instance_valid(a): return null
	var n := a.get_node_or_null(NODE_NAME) as AbilitySet
	if n == null and create:
		n = AbilitySet.new()
		n.name = NODE_NAME
		n.actor = a
		a.add_child(n)
	return n

## Gives fighter `a` the ability `id`. False when it is unknown or its script does not load.
static func grant(a: Node, id: String) -> bool:
	if not table.has(id) or not is_instance_valid(a): return false
	return of(a)._grant(id)

static func revoke(a: Node, id: String) -> void:
	var n := of(a, false)
	if n: n._revoke(id)

## Uses an ability now. False when it is not ready, cannot be used or a hook cancelled it.
static func use(a: Node, id: String) -> bool:
	var n := of(a, false)
	return n._use(id) if n else false

static func has(a: Node, id: String) -> bool:
	var n := of(a, false)
	return n != null and n.list.has(id)

static func ids(a: Node) -> Array:
	var n := of(a, false)
	return n.list.keys() if n else []

## Seconds before the ability can be used again (0 = ready).
static func cooldown_left(a: Node, id: String) -> float:
	var n := of(a, false)
	if n == null or not n.list.has(id): return 0.0
	var inst: Dictionary = n.list[id]
	return 0.0 if int(inst.charges) > 0 else float(inst.cooldown)

func _grant(id: String) -> bool:
	if list.has(id): return true
	var data: Dictionary = (table[id] as Dictionary).duplicate(true)
	var obj: Object = null
	var sp := str(data.get("script", ""))
	if sp != "":
		var sc = load(sp) if ResourceLoader.exists(sp) or FileAccess.file_exists(sp) else null
		if not sc is Script or not (sc as Script).can_instantiate():
			push_warning("ability %s: its script %s does not load" % [id, sp])
			return false
		obj = (sc as Script).new()
	var inst := {"id": id, "data": data, "obj": obj, "charges": maxi(1, int(data.get("charges", 1))), "cooldown": 0.0, "button": null}
	list[id] = inst
	if obj and obj.has_method("on_granted"): obj.on_granted(actor, inst)
	if actor.get("is_player"): _make_button(inst)
	set_process(true)
	if GameMods.m().events.has_listeners("ability.granted"): GameMods.m().events.emit("ability.granted", {"actor": actor, "id": id})
	return true

func _revoke(id: String) -> void:
	if not list.has(id): return
	var inst: Dictionary = list[id]
	list.erase(id)
	if inst.obj and inst.obj.has_method("on_revoked"): inst.obj.on_revoked(actor, inst)
	if is_instance_valid(inst.button): inst.button.queue_free()
	var hud := _hud()
	if hud and "extra_roles" in hud: hud.extra_roles.erase("ability:" + id)
	_layout_buttons()
	if GameMods.m().events.has_listeners("ability.revoked"): GameMods.m().events.emit("ability.revoked", {"actor": actor, "id": id})

func _use(id: String) -> bool:
	if not list.has(id) or not is_instance_valid(actor) or not actor.alive: return false
	var inst: Dictionary = list[id]
	if int(inst.charges) <= 0: return false
	if actor.has_method("controlled") and actor.controlled(): return false
	if inst.obj and inst.obj.has_method("can_use") and not inst.obj.can_use(actor, inst): return false
	if GameMods.m().hooks.active("ability.use"):
		if not GameMods.m().hooks.run_before("ability.use", {"actor": actor, "id": id}): return false
	var used := true
	if inst.obj and inst.obj.has_method("activate"): used = bool(inst.obj.activate(actor, inst))
	if not used: return false
	inst.charges = int(inst.charges) - 1
	if int(inst.charges) <= 0: inst.cooldown = float(inst.data.get("cooldown", 0.0))
	if float(inst.cooldown) <= 0.0: inst.charges = maxi(1, int(inst.data.get("charges", 1)))
	if GameMods.m().events.has_listeners("ability.used"): GameMods.m().events.emit("ability.used", {"actor": actor, "id": id})
	return true

func _process(delta: float) -> void:
	if list.is_empty():
		set_process(false)
		return
	for id in list:
		var inst: Dictionary = list[id]
		if float(inst.cooldown) > 0.0:
			inst.cooldown = maxf(0.0, float(inst.cooldown) - delta)
			if inst.cooldown <= 0.0: inst.charges = maxi(1, int(inst.data.get("charges", 1)))
		if inst.obj and inst.obj.has_method("tick"): inst.obj.tick(actor, inst, delta)
		var b = inst.button
		if is_instance_valid(b):
			var cd := float(inst.cooldown)
			b.text = "%s\n%d" % [str(inst.data.get("name", id)), ceili(cd)] if cd > 0.0 else str(inst.data.get("name", id))
			b.disabled = cd > 0.0 or not actor.alive

func _unhandled_input(e: InputEvent) -> void:
	if not actor or not actor.get("is_player") or not e is InputEventKey or not e.pressed or e.echo: return
	for id in list:
		var k := str(list[id].data.get("key", ""))
		if k != "" and OS.find_keycode_from_string(k) == (e as InputEventKey).physical_keycode:
			_use(id)
			get_viewport().set_input_as_handled()
			return

# ---------------------------------------------------------------- the player's buttons
func _hud() -> Node:
	var m = actor.get("world")
	return m.get("hud") if m else null

func _make_button(inst: Dictionary) -> void:
	var hud := _hud()
	if hud == null: return
	var b := Button.new()
	b.name = "Ability_" + str(inst.id).replace(":", "_")
	b.text = str(inst.data.get("name", inst.id))
	b.focus_mode = Control.FOCUS_NONE
	b.custom_minimum_size = Vector2(120, 64)
	var c := str(inst.data.get("color", "#3a6ad8"))
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color.html(c) if Color.html_is_valid(c) else Color(0.23, 0.42, 0.85)
	sb.bg_color.a = 0.75
	sb.set_corner_radius_all(10)
	b.add_theme_stylebox_override("normal", sb)
	var icon := str(inst.data.get("icon", ""))
	if icon != "":
		var tex = ModContext.load_raw(icon) if icon.begins_with("user://") else (load(icon) if ResourceLoader.exists(icon) else null)
		if tex is Texture2D:
			b.icon = tex
			b.expand_icon = true
	var id := str(inst.id)
	b.pressed.connect(func(): _use(id))
	inst.button = b
	hud.add_child(b)
	if "extra_roles" in hud: hud.extra_roles["ability:" + id] = {"node": b, "press": func(): _use(id)}
	_layout_buttons()

## The ability buttons stand in a row above the skill buttons, right side.
func _layout_buttons() -> void:
	var i := 0
	for id in list:
		var b = list[id].button
		if not is_instance_valid(b): continue
		b.set_anchors_preset(Control.PRESET_BOTTOM_RIGHT)
		b.position = Vector2(b.get_viewport_rect().size.x - 140 - i * 132, b.get_viewport_rect().size.y - 330)
		i += 1

func _exit_tree() -> void:
	var hud := _hud() if actor else null
	for id in list:
		if is_instance_valid(list[id].button): list[id].button.queue_free()
		if hud and "extra_roles" in hud: hud.extra_roles.erase("ability:" + str(id))
