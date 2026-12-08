class_name InventoryAPI
extends RefCounted
## api.inventory: the player's weapons, armour and accessories (ids from the weapons, avatars and
## props registries; mod items are "<mod_id>:<item>"). Granting an item a mod added is how a mod
## hands out its content; the shop also lists mod items that have a price.

func owns(id: String) -> bool: return Profile.owned(id) or Profile.has_prop(id)
func level(id: String) -> int: return Profile.item_level(id)
func weapons() -> Dictionary: return Profile.weapons.duplicate()
func avatars() -> Dictionary: return Profile.avatars.duplicate()
func props() -> Array: return Profile.props.keys()
## [primary, secondary, third] weapon ids equipped ("" = empty slot).
func equipped() -> Array: return Profile.equip.duplicate()
func avatar() -> String: return Profile.avatar

## Gives an item (weapon, avatar or accessory) at level `lvl` (1 = bought). False if the id is unknown.
func give(id: String, lvl := 1) -> bool:
	if DB.WEAPONS.has(id): Profile.weapons[id] = maxi(int(Profile.weapons.get(id, 0)), lvl)
	elif DB.AVATARS.has(id): Profile.avatars[id] = maxi(int(Profile.avatars.get(id, 0)), lvl)
	elif DB.PROPS.has(id): Profile.props[id] = 1
	else: return false
	Profile._save_changed()
	return true

func equip_weapon(id: String, slot: int) -> bool:
	if not Profile.owned(id) or not DB.WEAPONS.has(id): return false
	Profile.equip_weapon(id, slot)
	return true

func equip_avatar(id: String) -> bool:
	if not Profile.owned(id) or not DB.AVATARS.has(id): return false
	Profile.equip_avatar(id)
	return true
