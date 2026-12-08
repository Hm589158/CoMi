extends SceneTree
func _init():
	await process_frame
	var P = get_root().get_node("Profile")
	P.reset()
	P.gold = 50000; P.crystal = 200; P.level = 8
	print("buy rifle: '", P.buy("weapon_006"), "' gold=", P.gold)
	print("buy again: '", P.buy("weapon_006"), "'")
	print("upgrade lvl", P.item_level("weapon_006"), " price=", P.price("weapon_006", P.item_level("weapon_006")), " -> '", P.upgrade("weapon_006"), "' lvl=", P.item_level("weapon_006"), " bonus=", P.upgrade_bonus("weapon_006"))
	print("slot2 state=", P.slot_state(1), " unlock: '", P.unlock_slot(1), "' crystal=", P.crystal)
	P.equip_weapon("weapon_006", 1)
	print("equip=", P.equip, " loadout=", P.loadout())
	print("buy armor: '", P.buy("epuip_004"), "' -> equip"); P.equip_avatar("epuip_004"); print(" avatar=", P.avatar)
	P.level = 1
	print("locked sniper at lv1: '", P.buy("weapon_004"), "'")
	print("crystal weapon at lv1: '", P.buy("weapon_051"), "' crystal=", P.crystal)
	P.reset()
	quit()
