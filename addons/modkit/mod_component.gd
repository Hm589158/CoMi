class_name ModComponent
extends Node
## A component: behaviour a mod attaches to any node of the game (a fighter, a map object, a screen)
## without changing its script. The host node keeps working as before; the component lives as a
## child named "C_<id>", is found by id, and is removed when its mod shuts down.
##
## ```gdscript
## # a mod's component script (extends ModComponent, or any Node)
## extends ModComponent
## func _attached() -> void: host.died.connect(_on_died)     # `host` is the node it is attached to
## func _detached() -> void: pass                              # the host is still there
##
## # attaching it
## ctx.attach(actor, preload("glow.gd").new(), "glow")
## ModComponent.find(actor, "my_mod:glow")
## ```
##
## Ids are namespaced like content: `ctx.attach` turns "glow" into "<mod_id>:glow". A node holds at
## most one component of an id; attaching another replaces it. Any Node can be a component; a
## ModComponent also gets `host`, `ctx` (its mod's ModContext) and `component_id`, and the virtual
## `_attached()` / `_detached()`.

const GROUP := "mod_components"
const META := "mod_component"

var host: Node
var ctx                 # ModContext of the mod that attached it (null for the host's own)
var component_id := ""

## Called once it is in the tree under its host.
func _attached() -> void: pass
## Called when it is detached or its mod shuts down (the host may be leaving the tree too).
func _detached() -> void: pass

static func node_name(comp_id: String) -> String:
	return "C_" + comp_id.replace(":", "__").replace(".", "_")

## Attaches `comp` to `host_node` under `comp_id` (replacing one with the same id). Returns comp.
static func attach(host_node: Node, comp: Node, comp_id: String, owner_ctx = null) -> Node:
	if not is_instance_valid(host_node) or comp == null: return null
	detach(host_node, comp_id)
	comp.name = node_name(comp_id)
	comp.set_meta(META, comp_id)
	if comp is ModComponent:
		comp.host = host_node
		comp.ctx = owner_ctx
		comp.component_id = comp_id
	host_node.add_child(comp)
	comp.add_to_group(GROUP)
	if comp.has_method("_attached"): comp.call("_attached")
	return comp

## The component of `comp_id` on `host_node`, or null.
static func find(host_node: Node, comp_id: String) -> Node:
	if not is_instance_valid(host_node): return null
	var n := host_node.get_node_or_null(NodePath(node_name(comp_id)))
	return n if n and not n.is_queued_for_deletion() else null

static func has_component(host_node: Node, comp_id: String) -> bool:
	return find(host_node, comp_id) != null

## Detaches and frees a component. False when there was none.
static func detach(host_node: Node, comp_id: String) -> bool:
	var c := find(host_node, comp_id)
	if c == null: return false
	free_component(c)
	return true

## Calls `_detached()` and frees `c` (used by detach and by a mod's cleanup).
static func free_component(c: Node) -> void:
	if not is_instance_valid(c) or c.is_queued_for_deletion(): return
	if c.has_method("_detached"): c.call("_detached")
	if c.get_parent(): c.get_parent().remove_child(c)
	c.queue_free()

## The ids of the components on a node.
static func ids_on(host_node: Node) -> Array:
	var out := []
	if not is_instance_valid(host_node): return out
	for c in host_node.get_children():
		if c.has_meta(META) and not c.is_queued_for_deletion(): out.append(str(c.get_meta(META)))
	return out

## Every node in the tree that carries `comp_id`.
static func hosts_with(tree: SceneTree, comp_id: String) -> Array:
	var out := []
	for c in tree.get_nodes_in_group(GROUP):
		if str(c.get_meta(META, "")) == comp_id and not c.is_queued_for_deletion() and c.get_parent(): out.append(c.get_parent())
	return out
