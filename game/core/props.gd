class_name Props
## Accessories ("ITEM" in the shop, Props.cs / PropsConfig): where each prop prefab is mounted on the
## avatar (Props.MountProps) and the flat stats it gives (Player.CalcMaxHp / CalcMaxShield).
## Prop types are the PropsConfig Type numbers as strings, the keys of DB.PROPS.

const HEAD := "Bip01 Head"
const HEAD_NUB := "Bip01 HeadNub"
const SPINE1 := "Bip01 Spine1"

## Props.enPropsPartType
const PART_MISC := 0
const PART_HEAD := 1
const PART_BODY := 2
const PART_PET := 3

## Avatar models with special cases in MountProps (Avatar_010 Santa, Avatar_011 Snow Man,
## Avatar_019 Ginger soldier).
const SANTA := "Role17"
const SNOWMAN := "Role18"
const GINGER := "Role26"

const HALLOWEEN_ITEMS := ["7", "8", "9", "10", "11", "12", "13"]
const ANTLERS := ["14", "15", "16"]
const XMAS_HATS := ["17", "18", "19"]
## FunnyHat1-3, Death, Frankenstein, Diving, Ninja, SnowMan and JingJu heads.
const SUIT_HEADS := ["20", "21", "22", "24", "26", "28", "30", "44", "47"]
## Clown, Devil, Ghost, Pirate heads.
const HALLOWEEN_HEADS := ["33", "35", "37", "39"]
const SPINE_PLAIN := ["25", "27", "29", "31", "32"]   # Death, Frankenstein, Diving, Ninja wings, Black Angel
const HALLOWEEN_BAGS := {"34": -0.31, "36": -0.38, "38": -0.3, "40": -0.378}
const XMAS_BAGS := {"42": -0.463, "43": -0.49, "45": -0.473, "48": -0.3}   # Bear, Xmas tree, Yeti, JingJu
const PETS := ["23", "41", "46"]   # MechanicalEye, HalloweenPet, Christmas2014Pet

static func data(t: String) -> Dictionary: return DB.PROPS.get(t, {})

static func part(t: String) -> int: return int(data(t).get("Part", PART_MISC))

## Props.MountProps for one prop: {scene, bone ("" = avatar root), pos, rot (Unity euler), scale,
## hide_helmet}, or {} when this avatar does not show it. `shop` = PropsMountType.Shop / ShowPanel.
static func mount_info(t: String, model: String, shop := false) -> Dictionary:
	var m := {"scene": data(t).get("Model", ""), "bone": HEAD, "pos": Vector3.ZERO, "rot": Vector3.ZERO,
		"scale": Vector3.ONE, "hide_helmet": false}
	match t:
		"1":   # LieYan
			m.bone = HEAD_NUB; m.pos = Vector3(-0.21, -0.02, 0)
		"2":   # KongBuMianRong
			m.pos = Vector3(-0.38, 0.39, 0); m.rot = Vector3(270, 90, 0); m.scale = Vector3(0.169, 0.186, 0.153)
			if model == GINGER:
				m.pos = Vector3(-0.93, 0.247, 0); m.scale = Vector3(0.3, 0.4, 0.3)
		"3":   # ZiYouZhiYi
			m.bone = SPINE1; m.pos = Vector3(-0.1, -0.27, 0); m.rot = Vector3(0, -90, -180); m.scale = Vector3(1.5, 1.5, 1.5)
		"4":   # GuangHuiZuJi
			m.bone = ""; m.pos = Vector3(0, 0.12, 0)
		"5":
			m.bone = SPINE1; m.pos = Vector3(0, -0.75, 0); m.rot = Vector3(0, -90, -180)
		"6":
			m.bone = SPINE1; m.pos = Vector3(0.21, -0.36, 0); m.rot = Vector3(0, -90, -180)
		"23", "41":
			m.bone = ""; m.pos = Vector3(-1.2, 2.3, -0.52)
		"46":
			m.bone = ""; m.pos = Vector3(-0.65, 1.49, -1) if shop else Vector3(-1.2, 2.3, -0.52)
		_:
			if t in HALLOWEEN_ITEMS or t in SUIT_HEADS or t in HALLOWEEN_HEADS:
				if model == SNOWMAN: return {}
				m.hide_helmet = true
			elif t in ANTLERS:
				if model == GINGER: m.pos = Vector3(-0.333, -0.153, 0)
			elif t in XMAS_HATS:
				if model == SANTA: return {}
				if model == GINGER: m.pos = Vector3(-0.64, -0.2, 0) if t == "19" else Vector3(-0.369, -0.2, 0)
			elif t in SPINE_PLAIN:
				m.bone = SPINE1
			elif HALLOWEEN_BAGS.has(t):
				m.bone = SPINE1; m.pos = Vector3(0, HALLOWEEN_BAGS[t], 0)
			elif XMAS_BAGS.has(t):
				if model == SNOWMAN: return {}
				m.bone = SPINE1; m.pos = Vector3(0, XMAS_BAGS[t], 0)
			else:
				return {}
	return m if m.scene != "" else {}

## Unity local transform -> Godot (Unidot mirrors X: position.x negated, rotation S·R·S).
static func unity_xform(pos: Vector3, euler_deg: Vector3) -> Transform3D:
	var b := Basis.from_euler(euler_deg * (PI / 180.0), EULER_ORDER_YXZ)   # Unity: Z, then X, then Y
	var s := Basis.from_scale(Vector3(-1, 1, 1))
	return Transform3D(s * b * s, Vector3(-pos.x, pos.y, pos.z))

## Player.CalcMaxHp: every prop's HpAdd.
static func hp_add(types: Array) -> float:
	var hp := 0.0
	for t in types: hp += float(data(t).get("HpAdd", 0))
	return hp

## Player.CalcMaxShield: LieYan +100, GuangHuiZuJi +100, the full Diving suit +200.
static func shield_add(types: Array) -> float:
	var s := 0.0
	if "1" in types: s += 100.0
	if "4" in types: s += 100.0
	if "28" in types and "29" in types: s += 200.0
	return s

## Player.CalcShieldSelfRestoreSpeed: GuangHuiZuJi starts the shield regen 0.5 s sooner.
static func shield_delay_add(types: Array) -> float:
	return -0.5 if "4" in types else 0.0
