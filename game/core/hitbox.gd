class_name Hitbox
extends Area3D
## G13: an actor's shot target, as in the original Player prefab: a box on Bip01 (body, physics layer
## 19) and a sphere on Bip01 HeadNub (head, layer 18). Bound to the bone, it follows the animation.
## Weapon.cast() turns a hit on it into {collider: actor, head: bool}; the movement capsule is no
## longer a shot target.

var actor: Actor
var head := false

static func make(owner_actor: Actor, is_head: bool, shape: Shape3D) -> Hitbox:
	var h := Hitbox.new()
	h.name = "HeadHitbox" if is_head else "BodyHitbox"
	h.actor = owner_actor
	h.head = is_head
	h.collision_layer = Actor.HITBOX_LAYER
	h.collision_mask = 0
	h.monitoring = false
	h.monitorable = false
	var cs := CollisionShape3D.new()
	cs.shape = shape
	h.add_child(cs)
	return h
