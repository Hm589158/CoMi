extends Node
## Autoload "Profile": offline player save — currencies, level/exp, owned items with upgrade
## levels, and the equip set (3 weapon slots + armour), following the original GameData rules.

signal changed

const PATH := "user://player.cfg"
const MAX_LEVEL_ITEM := 6
const STARTER_WEAPONS := ["weapon_001", "weapon_002"]
const STARTER_AVATARS := ["epuip_002"]
## G14b (port): shop weapons and armours priced by power. The shipped configs left most prices at 0
## (served online), gave every crystal item level 1 and charged the same upgrades for every gun, so a
## 99-crystal suit beat the 35000-gold one. Each item now has [unlock level, gold, crystal]:
## - the gold line is the main progression, one new item every few levels from 2 to 20, each priced
##   at about two levels of income at its level (G14a rewards);
## - crystal items are the stronger or special ones (energy, splash, event suits), placed from level 5
##   to 27 by power. As in the original, crystals buy them before their level; bots wait for it.
## Power: weapons by damage per second (splash x1.6, melee x0.7), armour by HP + shield.
## See README_AR.md (G14b) for the table.
const SHOP_PRICE := {
	# weapons: starters, gold line, crystal line
	"weapon_001": [1, 0, 0], "weapon_002": [1, 0, 0],
	"weapon_003": [2, 1500, 0],      # HW-45 shotgun        300 dps
	"weapon_006": [3, 2000, 0],      # TARGET RIFLE         390 dps (sniper)
	"weapon_007": [4, 2500, 0],      # HW-10 MACHAIRODUS    200 dps melee, +20 % speed
	"weapon_005": [6, 4000, 0],      # STINGER              193 x splash
	"weapon_008": [8, 6500, 0],      # HEAVY MACHINE GUN    350 dps, 100 rounds
	"weapon_004": [11, 16000, 0],    # BLACK MAMBA          675 dps (sniper; G16 damage 380 -> 450)
	"weapon_064": [4, 0, 40],        # Imp Handcannon       100 dps (no charge shot offline)
	"weapon_010": [5, 0, 50],        # Candy Cane           180 dps melee
	"weapon_009": [7, 0, 70],        # Ice Storm            140 x splash
	"weapon_051": [9, 0, 120],       # SENTINEL BLASTER     400 dps energy pistol
	"weapon_011": [12, 0, 160],      # Candy Shooter        200 x splash, 5 rockets
	"weapon_053": [14, 0, 220],      # COURTROOM            442 dps + time bomb
	"weapon_055": [17, 0, 300],      # MAGMA SPITTER        525 dps
	"weapon_060": [20, 0, 380],      # BEAM BAY             520 dps beam
	# armours (HP + shield): starter, gold line, crystal line
	"epuip_002": [1, 0, 0],          # COMBAT SUIT          350
	"epuip_003": [3, 1500, 0],       # RECON SUIT           350, shield-heavy
	"epuip_004": [6, 4000, 0],       # ASSAULT ARMOR        380
	"epuip_005": [9, 8500, 0],       # HEAVY BATTLESUIT     420
	"epuip_006": [11, 10000, 0],     # MARK-6 117R          410, balanced
	"epuip_009": [15, 28000, 0],     # Drillmaster          450
	"equip_017": [20, 60000, 0],     # SANTA CLAUS          550
	"equip_013": [13, 0, 160],       # SUIT OF MYSTERY      500
	"epuip_010": [16, 0, 220],       # TRAINING SUIT        550
	"epuip_018": [23, 0, 380],       # SNOW MAN             650
	"epuip_007": [27, 0, 500],       # SANGUINECHAOS        700
}
## Upgrades 1 -> 5 cost gold: 40 % of the item's value times these steps. Value = its gold price,
## crystals x CRYSTAL_GOLD (the BANK's 30 -> 9000), STARTER_VALUE for the free starters.
## G14c: the last step (5 -> 6, max level) costs obsidian instead, 10 + value / 5000.
const UPGRADE_STEPS := [0.5, 0.75, 1.0, 1.25]
const FINAL_STEP_OBSIDIAN_BASE := 10
const FINAL_STEP_OBSIDIAN_PER := 5000
const UPGRADE_SHARE := 0.4
const CRYSTAL_GOLD := 300
const STARTER_VALUE := 4000
const START_GOLD := 1000
const START_CRYSTAL := 50   # enough to unlock weapon slot 2 (49) right away
const DEVELOPER_BALANCE := 1000000000

var developer_mode := false

var gold := START_GOLD
var crystal := START_CRYSTAL
var obsidian := 0
var level := 1
var exp := 0
var weapons := {}     # id -> level (0..6)
var avatars := {}     # id -> level
var equip := ["weapon_001", "weapon_002", ""]
var avatar := "epuip_002"
var slot_unlocked := [true, false, false]
var kills := 0
var deaths := 0
var wins := 0
var matches := 0
var player_name := "Player"
var train_day := ""          # Shooting Range: rewarded runs reset each day (original "0/3")
var train_runs := 0
var train_best := {}         # difficulty -> best score
var zombie_best := 0         # G25 Zombies (the mod): the highest round reached
var zombie_overlord := false # Z9: THE OVERLORD slain (each run starts with 30000 points and every perk)
var parked := {}             # modding: items of mods that are not loaded, kept until they return (ModdedSave)
## The save's format (player.cfg [meta] save_version): 1 = before modding, 2 = mod ids and "parked".
const SAVE_VERSION := 2
const BACKUPS := 3
var _backed_up := false
## GameData.BombGuideTimes: how many more Drop the Bomb matches open with the bomb guide (BombGuidePanel).
## The original value came from the server save; offline the guide shows on the first match (assumption).
var bomb_guide_times := 1
## G11 tasks (GameData.m_PlayModeTasks): one counting task per play mode, kept across matches
## {mode: {"type": int, "count": int}}; and the daily mission's last rewarded day.
var mode_tasks := {}
var daily_day := ""
## G12 dynamic bot balance: the player's recent form, -1 (struggling) .. 1 (dominating), smoothed
## over matches by BotTier.next_form. It shifts enemy bots' aim around the level's value.
var bot_form := 0.0
const TRAIN_RUNS_PER_DAY := 3
var skills := {}             # skill type (String) -> level 0..6 (SkillConfig)
var skill_equip := ["", ""]  # two common skill slots (Skill.enSkillSlot Common_First / Common_Second)
var skill_slot2 := false     # second skill slot bought (ShopUITransaction.UnlockSkillSlot2_Crystal)
const SKILL_SLOT2_CRYSTAL := 49
const MAX_LEVEL_SKILL := 6
var talents := {}            # TALENT tree: type (String "101".."304") -> level 1..5
var evolve := {}             # EVOLVE: type ("1001".."1004") -> level 0..20 once unlocked
var bought_talent_points := 0
const TALENT_ORDER := ["101", "102", "103", "104", "201", "202", "203", "204", "301", "302", "303", "304"]
const EVOLVE_ORDER := ["1001", "1002", "1003", "1004"]
const MAX_BOUGHT_TALENT_POINTS := 8      # TalentUI "Extern Points: [n/8]"
const TALENT_RESET_CRYSTAL := 10         # ShopUITransaction.Reset_TalentPoint
const TALENT_CARD_LEVEL := 2             # Hola_ShopUI_ForUser: TALENT card unlocks at Lv 2
const EVOLVE_CARD_LEVEL := 5             # EVOLVE card unlocks at Lv 5
var professions := {}        # hero type (String) -> {"a": avatar level 0..6, "w": weapon level 0..6}
var hero_sets := [{"prof": "", "skill": ""}, {"prof": "", "skill": ""}]   # EquipSetSlot Profession_First / _Second
var hero_set2 := false       # second hero set bought (Slot3UnlockCrystal)
var battle_set := 0          # GameData.CurrentEquipSlot: 0 soldier, 1-2 hero sets
var props := {}              # owned accessories: PropsConfig type (String) -> 1 (GameData.m_Props)
var prop_sets := [[], [], []]   # equipped accessories per EquipSet (soldier, hero 1, hero 2)
## PropsConfig leaves event / gift / ranking accessories at price 0 (they were handed out online).
## Offline they are bought with crystals: a pet like the Wasp Detector (299), the ranking wings 199,
## any other head or body piece 99 (assumption). Obsidian prices are kept as obsidian (G14c).
const PROP_FALLBACK_CRYSTAL := {"pet": 299, "wing": 199}
## G14d: the ~25 event head / body pieces without a price are sold for gold, where late-game income
## piles up, instead of 99 crystals each (2475 crystals, most of a player's crystal income).
const PROP_FALLBACK_GOLD := 15000
const MAX_LEVEL_PROF := 6

func _ready() -> void:
	load_data()

func _split(s: String) -> Array:
	var out := []
	for x in s.split(";"): out.append(int(x) if x.is_valid_int() else 0)
	while out.size() < 7: out.append(0)
	return out

# ---------------------------------------------------------------- items
## Normal shop items (heroes' own avatar and weapon are sold as a profession).
func shop_weapons() -> Array: return DB.WEAPONS.keys().filter(func(k): return not DB.WEAPONS[k].has("Profession"))
func shop_avatars() -> Array: return DB.AVATARS.keys().filter(func(k): return not DB.AVATARS[k].has("Profession"))

func item_data(id: String) -> Dictionary:
	return DB.WEAPONS[id] if DB.WEAPONS.has(id) else DB.AVATARS.get(id, {})

func is_weapon(id: String) -> bool: return DB.WEAPONS.has(id)

func owned(id: String) -> bool:
	return weapons.has(id) if is_weapon(id) else avatars.has(id)

func item_level(id: String) -> int:
	return int(weapons.get(id, avatars.get(id, 0)))

func unlock_level(id: String) -> int:
	if SHOP_PRICE.has(id): return int(SHOP_PRICE[id][0])
	var d := item_data(id)
	var u := int(d.get("UnlockLevel", 1))
	return 1 if u >= 41 else maxi(1, u)   # 41 = crystal-only items in the shipped config

## Price to buy (lvl 0) or to upgrade from level `lvl` to lvl + 1: [gold, crystal]
func price(id: String, lvl: int) -> Array:
	var p := _price(id, lvl)
	if Mods.hooks.active("shop.price"):
		var v = Mods.hooks.modify("shop.price", p.duplicate(), {"id": id, "level": lvl})
		if v is Array and v.size() >= 2: return v
	return p

func _price(id: String, lvl: int) -> Array:
	if SHOP_PRICE.has(id):
		var e: Array = SHOP_PRICE[id]
		if lvl == 0: return [int(e[1]), int(e[2])]
		if lvl >= MAX_LEVEL_ITEM: return [0, 0]
		if lvl == MAX_LEVEL_ITEM - 1:
			return [0, 0, FINAL_STEP_OBSIDIAN_BASE + roundi(float(item_value(id)) / FINAL_STEP_OBSIDIAN_PER)]
		return [roundi(item_value(id) * UPGRADE_SHARE * UPGRADE_STEPS[lvl - 1] / 100.0) * 100, 0]
	var d := item_data(id)
	return [_split(d.get("BuyMoney", ""))[lvl], _split(d.get("BuyCrystal", ""))[lvl]]

## G14b: an item's worth in gold (its price, crystals at the BANK rate, starters at STARTER_VALUE).
func item_value(id: String) -> int:
	var e: Array = SHOP_PRICE.get(id, [1, 0, 0])
	var v := int(e[1]) + int(e[2]) * CRYSTAL_GOLD
	return v if v > 0 else STARTER_VALUE

func upgrade_bonus(id: String) -> float:
	var add := _split_f(item_data(id).get("UpgradePropAddPer", ""))
	if item_data(id).has("Profession"):   # hero items: original levels 0..6, each adds UpgradePropAddPer[level]
		var lv := prof_item_level(id)
		var pb := 0.0
		for i in range(1, lv + 1): pb += add[i] if i < add.size() else 0.0
		return pb
	var b := 0.0
	# owned items start at level 1 (base stats); each upgrade L -> L+1 adds UpgradePropAddPer[L]
	for i in range(1, item_level(id)): b += add[i] if i < add.size() else 0.0
	return b

func _split_f(s: String) -> Array:
	var out := []
	for x in s.split(";"): out.append(float(x) if x.is_valid_float() else 0.0)
	return out

## G14c: a price is [gold, crystal] or [gold, crystal, obsidian].
static func price_obsidian(p: Array) -> int: return int(p[2]) if p.size() > 2 else 0
static func price_total(p: Array) -> int: return int(p[0]) + int(p[1]) + price_obsidian(p)
## The one currency a shop cell shows (ShopUI HYS / SJ / JB) and its amount.
static func price_icon(p: Array) -> String: return "HYS" if price_obsidian(p) > 0 else ("SJ" if int(p[1]) > 0 else "JB")
static func price_value(p: Array) -> int: return price_obsidian(p) if price_obsidian(p) > 0 else (int(p[1]) if int(p[1]) > 0 else int(p[0]))

func can_afford(p: Array) -> bool:
	return gold >= p[0] and crystal >= p[1] and obsidian >= price_obsidian(p)

func _pay(p: Array) -> String:
	if not can_afford(p): return "Not enough " + ("obsidian" if price_obsidian(p) > obsidian else ("crystals" if p[1] > crystal else "gold"))
	gold -= p[0]; crystal -= p[1]; obsidian -= price_obsidian(p)
	return ""

## Returns "" on success or a reason.
func buy(id: String) -> String:
	if owned(id): return "Already owned"
	if level < unlock_level(id) and price(id, 0)[1] == 0: return "Reach level %d to unlock" % unlock_level(id)
	var err := _pay(price(id, 0))
	if err != "": return err
	if is_weapon(id): weapons[id] = 1
	else: avatars[id] = 1
	_save_changed()
	return ""

func upgrade(id: String) -> String:
	if not owned(id): return "Buy it first"
	var lvl := item_level(id)
	if lvl >= MAX_LEVEL_ITEM: return "Max level"
	var p := price(id, lvl)
	if price_total(p) == 0: return "Max level"
	var err := _pay(p)
	if err != "": return err
	if is_weapon(id): weapons[id] = lvl + 1
	else: avatars[id] = lvl + 1
	_save_changed()
	return ""

func equip_weapon(id: String, slot: int) -> void:
	if not weapons.has(id) or not slot_unlocked[slot]: return
	for i in 3:
		if equip[i] == id: equip[i] = equip[slot]   # swap like the original
	equip[slot] = id
	if equip[0] == "": equip[0] = id
	_save_changed()

func equip_avatar(id: String) -> void:
	if avatars.has(id):
		avatar = id
		_save_changed()

func slot_state(slot: int) -> String:
	if slot_unlocked[slot]: return "own"
	return "unlock" if level >= DB.MISC.Slot2UnlockLevel else "lock"

func unlock_slot(slot: int) -> String:
	if slot_unlocked[slot]: return ""
	if level < DB.MISC.Slot2UnlockLevel: return "Reach level %d" % DB.MISC.Slot2UnlockLevel
	var c: int = DB.MISC.WeaponSlotUnlockCrystal
	if crystal < c: return "Not enough crystals"
	crystal -= c
	slot_unlocked[slot] = true
	_save_changed()
	return ""

func loadout() -> Array:
	var out := []
	for i in 3:
		if slot_unlocked[i] and equip[i] != "" and weapons.has(equip[i]): out.append(equip[i])
	if out.is_empty(): out.append("weapon_001")
	return out

# ---------------------------------------------------------------- skills (SkillConfig / Hola_SkillUI_ForUser)
func skill_data(t: String) -> Dictionary:
	return DB.SKILLS.get(t, {})

func has_skill(t: String) -> bool: return skills.has(t)

func skill_level(t: String) -> int: return int(skills.get(t, -1))

## STATE_LOCK while the player level is below UnlockLevel (the crystal "UNLOCK" button skips it).
func skill_locked(t: String) -> bool:
	return not skills.has(t) and level < int(skill_data(t).get("UnlockLevel", 0))

## [gold, crystal, obsidian] to buy (lvl 0) or to upgrade to `lvl` (HealingMachine costs 100 obsidian).
## G14d: buying keeps the SkillConfig price. Upgrades 1-5 cost gold, UPGRADE_SCALE of the original step
## (crystal steps counted at CRYSTAL_GOLD), and the last step (to level 6) costs obsidian like a shop
## item's max level. The original 2000 .. 50000 gold steps summed to 117000 per skill.
const SKILL_UPGRADE_SCALE := 0.3

func skill_price(t: String, lvl: int) -> Array:
	var d := skill_data(t)
	if d.is_empty() or lvl < 0 or lvl > MAX_LEVEL_SKILL: return [0, 0]
	if lvl == 0: return [int(d.BuyMoney[0]), int(d.BuyCrystal[0]), int(d.BuyObsidian[0])]
	if lvl == MAX_LEVEL_SKILL:
		var value := int(d.BuyMoney[0]) + (int(d.BuyCrystal[0]) + int(d.BuyObsidian[0])) * CRYSTAL_GOLD
		return [0, 0, FINAL_STEP_OBSIDIAN_BASE + roundi(float(value) / FINAL_STEP_OBSIDIAN_PER)]
	var g := (int(d.BuyMoney[lvl]) + int(d.BuyCrystal[lvl]) * CRYSTAL_GOLD) * SKILL_UPGRADE_SCALE
	return [roundi(g / 100.0) * 100, 0, 0]

func skill_unlock_price(t: String) -> Array:
	var d := skill_data(t)
	return [int(d.get("UnlockGold", 0)), int(d.get("UnlockCrystal", 0))]


## Early unlock with crystals: buys the skill at level 0 (Hola_SkillUI_ForUser.UpdateAfterClickUnlockButton).
func unlock_skill(t: String) -> String:
	if skills.has(t): return "Already owned"
	var err := _pay(skill_unlock_price(t))
	if err != "": return err
	skills[t] = 0
	_auto_equip_skill(t)
	_save_changed()
	return ""

func buy_skill(t: String) -> String:
	if skills.has(t): return "Already owned"
	if skill_locked(t): return "Reach level %d to unlock" % int(skill_data(t).UnlockLevel)
	var err := _pay(skill_price(t, 0))
	if err != "": return err
	skills[t] = 0
	_auto_equip_skill(t)
	_save_changed()
	return ""

func upgrade_skill(t: String) -> String:
	if not skills.has(t): return "Buy it first"
	var lvl := skill_level(t)
	if lvl >= MAX_LEVEL_SKILL: return "Max level"
	var err := _pay(skill_price(t, lvl + 1))
	if err != "": return err
	skills[t] = lvl + 1
	_save_changed()
	return ""

func _auto_equip_skill(t: String) -> void:
	for i in skill_slots():
		if skill_equip[i] == "": skill_equip[i] = t; return

func skill_slots() -> int: return 2 if skill_slot2 else 1

func equip_skill(t: String, slot: int) -> void:
	if not skills.has(t) or slot >= skill_slots(): return
	for i in 2:
		if skill_equip[i] == t: skill_equip[i] = skill_equip[slot]   # swap like the weapons
	skill_equip[slot] = t
	_save_changed()

func unlock_skill_slot2() -> String:
	if skill_slot2: return ""
	if crystal < SKILL_SLOT2_CRYSTAL: return "Not enough crystals"
	crystal -= SKILL_SLOT2_CRYSTAL
	skill_slot2 = true
	_save_changed()
	return ""

## Equipped skills for the match: [[type, level], ...] in slot order.
func skill_loadout() -> Array:
	var out := []
	if battle_profession() != "":   # hero sets carry one common skill (Content_Profession Skill1)
		var hs: String = hero_sets[battle_set - 1].skill
		if hs != "" and skills.has(hs): out.append([hs, skill_level(hs)])
		return out
	for i in skill_slots():
		var t: String = skill_equip[i]
		if t != "" and skills.has(t): out.append([t, skill_level(t)])
	return out

# ---------------------------------------------------------------- talents & evolve (TalentConfig / TalentUI)
func talent_data(t: String) -> Dictionary: return DB.TALENTS.get(t, {})

## GameData.GetTalentPointTotalCount: one point per level above 1, plus bought points.
func talent_points_total() -> int: return maxi(0, level - 1) + bought_talent_points

func talent_points_spent() -> int:
	var n := 0
	for t in talents: n += int(talents[t])
	return n

func talent_points_left() -> int: return maxi(0, talent_points_total() - talent_points_spent())

func talent_level(t: String) -> int:
	return int(evolve.get(t, -1)) if t in EVOLVE_ORDER else int(talents.get(t, 0))

## TalentDataUI.CheckUnlocked: row r of the tree (4 talents per row) needs r x 5 points spent.
func talent_row_unlocked(t: String) -> bool:
	return talent_points_spent() >= int(TALENT_ORDER.find(t) / 4) * 5

## ShopUITransaction.Upgrade_Talent (normal talents): costs one remaining point.
func learn_talent(t: String) -> String:
	if not t in TALENT_ORDER: return "Unknown talent"
	if not talent_row_unlocked(t): return "You must assign %d points to unlock." % (int(TALENT_ORDER.find(t) / 4) * 5)
	if talent_level(t) >= int(talent_data(t).MaxLevel): return "Max level"
	if talent_points_left() < 1: return "No talent points left"
	talents[t] = talent_level(t) + 1
	_save_changed()
	return ""

## GetCurrentBuyTalentPointPrice: 10 + 10 x bought (crystals), at most 8 bought points.
func talent_point_price() -> int: return 10 + bought_talent_points * 10

func buy_talent_point() -> String:
	if bought_talent_points >= MAX_BOUGHT_TALENT_POINTS: return "No more points can be bought"
	var c := talent_point_price()
	if crystal < c: return "Not enough crystals"
	crystal -= c
	bought_talent_points += 1
	_save_changed()
	return ""

func reset_talents() -> String:
	if crystal < TALENT_RESET_CRYSTAL: return "Not enough crystals"
	crystal -= TALENT_RESET_CRYSTAL
	talents = {}
	_save_changed()
	return ""

## EVOLVE items unlock for free at their UnlockLevel (GetValidTalentList) or early for UnlockCrystal.
func evolve_unlocked(t: String) -> bool:
	if evolve.has(t): return true
	if level >= int(talent_data(t).get("UnlockLevel", 0)):
		evolve[t] = 0
		return true
	return false

func unlock_evolve(t: String) -> String:
	if evolve_unlocked(t): return ""
	var c := int(talent_data(t).UnlockCrystal)
	if crystal < c: return "Not enough crystals"
	crystal -= c
	evolve[t] = 0
	_save_changed()
	return ""

## G14d: EVOLVE levels cost EVOLVE_PRICE_SCALE of the TalentConfig UpgradePrice (727000 gold per talent
## in the original, ~109000 now), so all four can be reached with late-game income.
const EVOLVE_PRICE_SCALE := 0.15

func evolve_price(t: String) -> int:
	var lvl := talent_level(t)
	var pr: Array = talent_data(t).get("UpgradePrice", [])
	return roundi(int(pr[lvl + 1]) * EVOLVE_PRICE_SCALE / 100.0) * 100 if lvl + 1 < pr.size() else 0

func upgrade_evolve(t: String) -> String:
	if not evolve_unlocked(t): return "Locked"
	if talent_level(t) >= int(talent_data(t).MaxLevel): return "Max level"
	var g := evolve_price(t)
	if gold < g: return "Not enough gold"
	gold -= g
	evolve[t] = talent_level(t) + 1
	_save_changed()
	return ""

## Talent levels the player brings into a match: {type: level} for every learned entry.
func talent_loadout() -> Dictionary:
	var out := {}
	for t in talents:
		if int(talents[t]) > 0: out[t] = int(talents[t])
	for t in evolve:
		if int(evolve[t]) > 0: out[t] = int(evolve[t])
	return out

# ---------------------------------------------------------------- heroes (ProfessionConfig / ShopUITransaction)
func prof_data(t: String) -> Dictionary: return DB.PROFESSIONS.get(t, {})

func has_profession(t: String) -> bool: return professions.has(t)

## Level 0..6 of a hero's avatar ("prof_N") or weapon (its Name); -1 when not owned.
func prof_item_level(id: String) -> int:
	var d := item_data(id)
	if not d.has("Profession"): return -1
	var t := str(d.Profession)
	if not professions.has(t): return -1
	return int(professions[t].a if DB.AVATARS.has(id) else professions[t].w)

## Buy_Profession: the avatar's level-0 price, with its IsDiscount / Discount. Sarutobi and Engi
## whisperer cost 500 obsidian (BuyObsidian; the port showed them free until G14c).
func prof_price(t: String) -> Array:
	var a: Dictionary = DB.AVATARS[prof_data(t).avatar]
	var g: int = _split(a.BuyMoney)[0]
	var c: int = _split(a.BuyCrystal)[0]
	var o: int = _split(a.get("BuyObsidian", ""))[0]
	if a.get("IsDiscount", false):
		g = roundi(g * float(a.Discount)); c = roundi(c * float(a.Discount)); o = roundi(o * float(a.Discount))
	return [g, c, o]

func prof_locked(t: String) -> bool:
	return not professions.has(t) and level < int(prof_data(t).get("UnlockLevel", 0))

func buy_profession(t: String) -> String:
	if professions.has(t): return "Already owned"
	if prof_locked(t): return "Reach level %d to unlock" % int(prof_data(t).UnlockLevel)
	var err := _pay(prof_price(t))
	if err != "": return err
	professions[t] = {"a": 0, "w": 0}
	_save_changed()
	return ""

## Upgrade_Profession_Avatar / _Weapon: price of the next level from that item's own lists.
func prof_upgrade_price(t: String, part: String) -> Array:
	if not professions.has(t): return [0, 0]
	var lvl := int(professions[t][part]) + 1
	if lvl > MAX_LEVEL_PROF: return [0, 0]
	var d: Dictionary = DB.AVATARS[prof_data(t).avatar] if part == "a" else DB.WEAPONS[prof_data(t).weapon]
	# G14d: gold steps at PROF_UPGRADE_SCALE; the 49 / 99 crystal steps become obsidian (a third)
	var g := roundi(_split(d.BuyMoney)[lvl] * PROF_UPGRADE_SCALE / 100.0) * 100
	return [g, 0, roundi(_split(d.BuyCrystal)[lvl] / 3.0)]

## G14d: a hero's two parts cost 150000 gold + 296 crystals to max in the original; now ~90000 gold +
## ~98 obsidian, and the crystals stay for buying heroes.
const PROF_UPGRADE_SCALE := 0.6

func upgrade_profession(t: String, part: String) -> String:
	if not professions.has(t): return "Buy it first"
	if int(professions[t][part]) >= MAX_LEVEL_PROF: return "Max level"
	var err := _pay(prof_upgrade_price(t, part))
	if err != "": return err
	professions[t][part] = int(professions[t][part]) + 1
	_save_changed()
	return ""

## CheckEquipSlotState: hero set 1 opens at Slot2UnlockLevel, set 2 also costs Slot3UnlockCrystal.
func hero_set_state(i: int) -> String:
	if i == 0: return "own" if level >= int(DB.MISC.Slot2UnlockLevel) else "lock"
	if hero_set2: return "own"
	return "unlock" if level >= int(DB.MISC.Slot3UnlockLevel) else "lock"

func unlock_hero_set2() -> String:
	if hero_set_state(1) != "unlock": return "" if hero_set2 else "Reach level %d" % int(DB.MISC.Slot3UnlockLevel)
	var c := int(DB.MISC.Slot3UnlockCrystal)
	if crystal < c: return "Not enough crystals"
	crystal -= c
	hero_set2 = true
	_save_changed()
	return ""

func equip_profession(t: String, set_i: int) -> void:
	if not professions.has(t) or hero_set_state(set_i) != "own": return
	var other: Dictionary = hero_sets[1 - set_i]
	if other.prof == t: other.prof = ""   # a hero fights in one set only
	hero_sets[set_i].prof = t
	_save_changed()

func equip_hero_skill(t: String, set_i: int) -> void:
	if not skills.has(t) or hero_set_state(set_i) != "own": return
	hero_sets[set_i].skill = t
	_save_changed()

## Lobby Select_Equip: a hero set can fight only with a hero in it.
func set_battle_set(i: int) -> bool:
	if i > 0 and (hero_set_state(i - 1) != "own" or hero_sets[i - 1].prof == "" or not professions.has(hero_sets[i - 1].prof)):
		return false
	battle_set = i
	_save_changed()
	return true

## Avatar id and weapon loadout of the selected battle set.
func battle_avatar() -> String:
	var t := battle_profession()
	return prof_data(t).avatar if t != "" else avatar

func battle_loadout() -> Array:
	var t := battle_profession()
	return [prof_data(t).weapon] if t != "" else loadout()

## The hero fighting in the selected set, or "" for the soldier set.
func battle_profession() -> String:
	if battle_set <= 0 or battle_set > 2: return ""
	var t: String = hero_sets[battle_set - 1].prof
	return t if t != "" and professions.has(t) else ""

# ---------------------------------------------------------------- accessories (PropsConfig / ItemUI)
func prop_data(t: String) -> Dictionary: return DB.PROPS.get(t, {})

func has_prop(t: String) -> bool: return props.has(t)

## ShopUITransaction.GetValidPropsList: every accessory of these parts (all 48 are listed offline:
## the time-limited ones have no server clock to expire against).
func shop_props(parts: Array) -> Array:
	return DB.PROPS.keys().filter(func(k): return int(DB.PROPS[k].Part) in parts)

## [gold, crystal, obsidian] (Buy_Item): the Death, Franken, Diving and Warrior sets cost obsidian as
## in the original (G14c); the missing gift prices are crystals.
func prop_price(t: String) -> Array:
	var d := prop_data(t)
	if d.is_empty(): return [0, 0]
	var g := int(d.BuyGold)
	var c := int(d.BuyCrystal)
	var o := int(d.BuyObsidian)
	if g == 0 and c == 0 and o == 0:
		if int(d.Part) == Props.PART_PET: c = PROP_FALLBACK_CRYSTAL.pet
		elif t in ["5", "6"]: c = PROP_FALLBACK_CRYSTAL.wing
		else: g = PROP_FALLBACK_GOLD
	return [g, c, o]

func buy_prop(t: String) -> String:
	if prop_data(t).is_empty(): return "Unknown item"
	if props.has(t): return "Already owned"
	var err := _pay(prop_price(t))
	if err != "": return err
	props[t] = 1
	_save_changed()
	return ""

## EquipSet.EquipProps: one head, one body and one pet per set (equipping replaces the one worn);
## misc accessories (Part 0) stack.
func equip_prop(t: String, set_i: int) -> void:
	if not props.has(t) or set_i < 0 or set_i > 2: return
	var lst: Array = prop_sets[set_i]
	var p := Props.part(t)
	if p != Props.PART_MISC:
		for o in lst.duplicate():
			if o != t and Props.part(o) == p: lst.erase(o); break
	if not t in lst: lst.append(t)
	_save_changed()

func unequip_prop(t: String, set_i: int) -> void:
	if set_i < 0 or set_i > 2: return
	(prop_sets[set_i] as Array).erase(t)
	_save_changed()

func prop_equipped(t: String, set_i: int) -> bool:
	return set_i >= 0 and set_i <= 2 and t in prop_sets[set_i]

## Accessories worn by the selected battle set.
func battle_props() -> Array:
	var i := battle_set if battle_set >= 0 and battle_set <= 2 and (battle_set == 0 or battle_profession() != "") else 0
	return (prop_sets[i] as Array).filter(func(t): return props.has(t))

# ---------------------------------------------------------------- progression
## G14 (port): the original LevelExp climbs from 25000 (level 20) to 800000 (level 31), about 10000
## matches offline. Levels past 20 cost what level 20 does, so the last level is ~1600 matches away.
const LEVEL_EXP_CAP := 25000

func exp_to_next() -> int:
	var n := int(DB.LEVEL_EXP.get(str(level + 1), 0))
	return mini(n, LEVEL_EXP_CAP) if n > 0 else 0

func max_player_level() -> int:
	var highest := 1
	for key in DB.LEVEL_EXP:
		highest = maxi(highest, int(key))
	return highest

func set_developer_mode(enabled: bool) -> void:
	developer_mode = enabled
	_save_changed()

func _apply_developer_mode() -> void:
	if not developer_mode: return
	gold = maxi(gold, DEVELOPER_BALANCE)
	crystal = maxi(crystal, DEVELOPER_BALANCE)
	obsidian = maxi(obsidian, DEVELOPER_BALANCE)   # G14c: obsidian prices too
	level = max_player_level()
	exp = 0

func exp_fraction() -> float:
	var n := exp_to_next()
	return 1.0 if n <= 0 else clampf(float(exp) / n, 0.0, 1.0)

## EndUIMain.UpdateEndData for a finished battle: gold = base + mode bonus + kills * KillOneGoldBase,
## exp = 200 + kills * KillOneExpBase, crystal 3 for the winners and 1 for the losers. Per mode:
## Team Deathmatch (ShaLu) base 200, +150 to the winners; Duel (DouNiu) base 100, +50 per enemy head
## taken (max 5), crystal 1 / 0; King of the Hill / Drop the Bomb base 200 (their bags and scorer
## gold are paid during the match). Returns rewards and the levels gained.
static func match_reward(mode: String, k: int, won: bool, my_score := 0) -> Dictionary:
	var base := 100 if mode == "Duel" else 200
	var bonus := 0
	match mode:
		"Team Deathmatch": bonus = 150 if won else 0
		"Duel": bonus = mini(my_score, 5) * 50
	var c := (1 if won else 0) if mode == "Duel" else (3 if won else 1)
	return {"gold": base + bonus + k * int(DB.MISC.KillOneGoldBase), "exp": 200 + k * int(DB.MISC.KillOneExpBase), "crystal": c}

func apply_match(k: int, d: int, won: bool, mode := "Team Deathmatch", my_score := 0) -> Dictionary:
	var r := match_reward(mode, k, won, my_score)
	if Mods.hooks.active("match.rewards"):
		var v = Mods.hooks.modify("match.rewards", r.duplicate(), {"mode": mode, "kills": k, "deaths": d, "won": won, "score": my_score})
		if v is Dictionary: r.merge(v, true)
	r.exp = exp_gain("match", int(r.exp))
	var g: int = r.gold
	var e: int = r.exp
	var c: int = r.crystal
	gold += g; crystal += c; exp += e
	kills += k; deaths += d; matches += 1
	if won: wins += 1
	var ups := 0
	while exp_to_next() > 0 and exp >= exp_to_next():
		exp -= exp_to_next(); level += 1; ups += 1
	_save_changed()
	return {"gold": g, "exp": e, "crystal": c, "levels": ups}

## EndUIMain: each level gained in a battle pays 500 gold and 5 crystals.
const LEVEL_UP_GOLD := 500
const LEVEL_UP_CRYSTAL := 5

func pay_level_ups(n: int) -> Dictionary:
	if n <= 0: return {"gold": 0, "crystal": 0}
	gold += n * LEVEL_UP_GOLD; crystal += n * LEVEL_UP_CRYSTAL
	_save_changed()
	return {"gold": n * LEVEL_UP_GOLD, "crystal": n * LEVEL_UP_CRYSTAL}

## The original BANK (IapConfig Type 1): tCrystals for gold, 30 -> 9000 and 300 -> 150000; G14c adds
## the guild's crystal price for obsidian (GuildTaskUI: 100 crystals -> 5 obsidian).
const BANK := [[30, 9000, "gold"], [300, 150000, "gold"], [100, 5, "obsidian"]]

func bank_exchange(i: int) -> bool:
	var pack: Array = BANK[i]
	if crystal < int(pack[0]): return false
	crystal -= int(pack[0])
	if pack[2] == "obsidian": obsidian += int(pack[1])
	else: gold += int(pack[1])
	_save_changed()
	return true

## G14c Daily Challenge, the offline guild challenge (GuildConfig ObsidianCount 2..20 by guild level):
## the first CHALLENGE_WINS wins each day pay obsidian, 2 at levels 1-3 rising by 2 every three
## levels to 20 from level 28.
const CHALLENGE_WINS := 5
var challenge_day := ""
var challenge_wins := 0

func challenge_reward() -> int:
	return mini(20, 2 * (1 + (level - 1) / 3))

func challenge_left() -> int:
	if challenge_day != Time.get_date_string_from_system(): return CHALLENGE_WINS
	return maxi(0, CHALLENGE_WINS - challenge_wins)

## Called for a won match; returns the obsidian paid (0 once today's challenge wins are used).
func pay_challenge() -> int:
	var today := Time.get_date_string_from_system()
	if challenge_day != today:
		challenge_day = today; challenge_wins = 0
	if challenge_wins >= CHALLENGE_WINS: return 0
	challenge_wins += 1
	var o := challenge_reward()
	obsidian += o
	_save_changed()
	return o

## Gold and EXP paid during a match (tasks): GameData.AddGold / AddExp, with level-ups.
func add_reward(g: int, e: int) -> int:
	e = exp_gain("task", e)
	gold += g; exp += e
	var ups := 0
	while exp_to_next() > 0 and exp >= exp_to_next():
		exp -= exp_to_next(); level += 1; ups += 1
	_save_changed()
	return ups

# ---------------------------------------------------------------- tasks (Task / TaskFactory / GameData)
## Counting tasks 1-12 (Task_*): total and the TaskMessage that advances them.
const TASK_RULES := {1: [10, "kill"], 2: [20, "kill"], 3: [40, "kill"], 4: [50, "headshot"], 5: [100, "headshot"],
	6: [150, "headshot"], 7: [9, "shield_restore"], 8: [6, "knife_kill"], 9: [9, "knife_kill"],
	10: [3, "double_kill"], 11: [9, "double_kill"], 12: [3, "triple_kill"]}
## Repeating tasks 1001-1012 (LoopTask): one message completes them, they renew at once.
const LOOP_TASKS := {"headshot_kill": 1001, "seckill": 1002, "low_hp_kill": 1003, "hit_invisible": 1004,
	"kill_on_shield": 1005, "kill_one_twice": 1006, "revenge": 1007, "double_kill": 1008, "triple_kill": 1009,
	"quadra_kill": 1010, "mega_kill": 1011, "mega_kill_again": 1012}
const TASK_MODES := ["Team Deathmatch", "Duel", "King of the Hill", "Drop the Bomb"]

## GetPlayModeTask: the mode's task, created at random (Random.Range(1, 13)) the first time.
func mode_task(mode: String) -> Dictionary:
	if not mode in TASK_MODES: return {}
	if not mode_tasks.has(mode) or not TASK_RULES.has(int(mode_tasks[mode].get("type", 0))):
		mode_tasks[mode] = {"type": randi_range(1, 12), "count": 0}
	return mode_tasks[mode]

func task_total(type: int) -> int:
	return int(TASK_RULES.get(type, [0])[0])

func task_info(type: int) -> Dictionary:
	return DB.TASKS.get(str(type), {"Gold": 0, "Exp": 0, "Desc": ""})

## GameData.HandleTaskMessage: advance the mode task and complete the matching loop task.
## Completed tasks pay their Gold / Exp at once (Hola_GameUI_ForUser.CompleteTask) and are returned
## as [{type, desc, gold, exp, loop}] for the HUD.
func task_message(mode: String, message: String) -> Array:
	var done := []
	var t := mode_task(mode)
	if not t.is_empty() and TASK_RULES[int(t.type)][1] == message:
		t.count = int(t.count) + 1
		if int(t.count) >= task_total(int(t.type)):
			done.append(_complete_task(int(t.type), false))
			mode_tasks[mode] = {"type": randi_range(1, 12), "count": 0}
	if LOOP_TASKS.has(message) and mode in TASK_MODES:
		done.append(_complete_task(LOOP_TASKS[message], true))
	if not done.is_empty() or not t.is_empty(): save_data()
	return done

func _complete_task(type: int, loop: bool) -> Dictionary:
	var info := task_info(type)
	add_reward(int(info.Gold), int(info.Exp))
	return {"type": type, "desc": info.Desc, "gold": int(info.Gold), "exp": int(info.Exp), "loop": loop}

## Daily mission (DailyTaskConfig Type 1, "Finish a game in any mode to get reward"): the original
## server dated one per day and the player claimed it in DailyTaskUI; offline it is paid once per
## calendar day at the end of the first finished match (assumption). Returns the gold paid (0 if not).
func daily_finish_reward() -> int:
	var today := Time.get_date_string_from_system()
	if daily_day == today: return 0
	var d: Dictionary = DB.DAILY_TASKS[0] if not DB.DAILY_TASKS.is_empty() else {}
	if d.get("Stage1RewardType", "") != "1": return 0   # StageRewardType_Gold
	daily_day = today
	add_reward(int(d.Stage1RewardCount), 0)
	return int(d.Stage1RewardCount)

## In-match pickups (KOH bags): paid at once like the original GameData.AddGold / AddCrystal.
func add_pickup(kind: String, amount: int) -> void:
	match kind:
		"gold": gold += amount
		"crystal": crystal += amount
	_save_changed()

## Shooting Range: rewarded runs left today.
func train_runs_left() -> int:
	var today := Time.get_date_string_from_system()
	if train_day != today:
		train_day = today; train_runs = 0
	return maxi(0, TRAIN_RUNS_PER_DAY - train_runs)

## Original Hola_EndUI_ForUser (local mode): gold = (finished ? 150 : 0) + ceil(score / 75), exp = finished ? 200 : 0.
## Only TRAIN_RUNS_PER_DAY runs per day give rewards.
func apply_train(score: int, finished: bool, difficulty: String) -> Dictionary:
	var rewarded := train_runs_left() > 0
	var g := 0; var e := 0
	if rewarded:
		g = (150 if finished else 0) + ceili(score / 75.0)
		e = exp_gain("train", 200 if finished else 0)
		train_runs += 1
	gold += g; exp += e; matches += 1
	var best := int(train_best.get(difficulty, 0))
	var new_best := score > best
	if new_best: train_best[difficulty] = score
	var ups := 0
	while exp_to_next() > 0 and exp >= exp_to_next():
		exp -= exp_to_next(); level += 1; ups += 1
	_save_changed()
	return {"gold": g, "exp": e, "crystal": 0, "levels": ups, "rewarded": rewarded, "best": new_best}

## G25 Zombies (the comi_zombies mod, a port addition): pay for a run by the rounds survived and the
## kills, in line with a Team Deathmatch (a 5-minute TDM pays ~550 gold; a run to round 8 ~1,200).
## Assumption, recorded in README_AR G25.
static func zombies_reward(survived: int, k: int) -> Dictionary:
	return {"gold": 100 + 80 * survived + 5 * k, "exp": 150 + 60 * survived + 3 * k, "crystal": survived / 5}

func apply_zombies(survived: int, k: int, reached: int) -> Dictionary:
	var r := zombies_reward(survived, k)
	r.exp = exp_gain("zombies", int(r.exp))
	gold += int(r.gold); crystal += int(r.crystal); exp += int(r.exp)
	kills += k; deaths += 1; matches += 1
	var best := reached > zombie_best
	if best: zombie_best = reached
	var ups := 0
	while exp_to_next() > 0 and exp >= exp_to_next():
		exp -= exp_to_next(); level += 1; ups += 1
	_save_changed()
	return {"gold": int(r.gold), "exp": int(r.exp), "crystal": int(r.crystal), "levels": ups, "best": best}

# ---------------------------------------------------------------- G23 lucky wheel (port addition)
## A daily prize wheel the owner asked for. The original's prize draws were seasonal stocking
## lotteries (HalloweenGiftUI / ChristmasGiftUI, LotteryCfg normal + IsRare, 30 crystals a draw, the
## UI_bonus_spin_lp roulette sound); this one is a wheel with one free spin a day, then
## WHEEL_SPIN_CRYSTAL crystals a spin.
## Eight slots in five tiers (WHEEL_LAYOUT); a slot's chance is its tier weight over the total, so
## common 25.9 % each, uncommon 15.5 %, rare 6.9 %, epic 2.6 %, legendary 0.9 %.
## Item tiers rank shop items by their worth in gold (item_value, prop_value): rare up to
## WHEEL_RARE_MAX, epic up to WHEEL_EPIC_MAX, legendary above it and every hero. The slots are drawn
## once a day (seeded by the date); an item the player owns leaves the wheel for another unowned
## item of its tier, or for the tier's currency prize once the tier is all owned.
## Economy: with every item owned a paid spin returns about 1340 gold of currency for 1500 (5
## crystals at the BANK rate), 1.25 crystals of it, so spinning never farms the bank (wheel_test).
const WHEEL_SPIN_CRYSTAL := 5
const WHEEL_TIERS := ["legendary", "epic", "rare", "uncommon", "common"]
const WHEEL_WEIGHT := {"common": 30, "uncommon": 18, "rare": 8, "epic": 3, "legendary": 1}
const WHEEL_LAYOUT := ["common", "rare", "uncommon", "epic", "common", "rare", "uncommon", "legendary"]
const WHEEL_CURRENCY := {
	"common": [["gold", 300], ["gold", 500], ["gold", 800]],
	"uncommon": [["gold", 1500], ["crystal", 3]],
	"rare": [["gold", 2500], ["crystal", 6]],
	"epic": [["crystal", 15], ["obsidian", 2]],
	"legendary": [["crystal", 40], ["obsidian", 5]],
}
const WHEEL_ITEM_TIERS := ["rare", "epic", "legendary"]
const WHEEL_RARE_MAX := 10000
const WHEEL_EPIC_MAX := 50000
const OBSIDIAN_GOLD := 6000   # BANK: 100 crystals -> 5 obsidian, 20 crystals x CRYSTAL_GOLD
var wheel_day := ""           # the day today's slots were drawn for
var wheel_slots := []         # [{tier, kind: weapon|avatar|prop|hero|gold|crystal|obsidian, id, amount}]
var wheel_free_day := ""      # the day the free spin was used
var wheel_spins := 0
var wheel_date_override := ""   # tests: pretend today is this date

func wheel_date() -> String:
	return wheel_date_override if wheel_date_override != "" else Time.get_date_string_from_system()

## An accessory's worth in gold (its price; crystals and obsidian at the BANK rates).
func prop_value(t: String) -> int:
	var p := prop_price(t)
	return int(p[0]) + int(p[1]) * CRYSTAL_GOLD + price_obsidian(p) * OBSIDIAN_GOLD

static func wheel_tier_of(value: int) -> String:
	if value <= WHEEL_RARE_MAX: return "rare"
	return "epic" if value <= WHEEL_EPIC_MAX else "legendary"

func wheel_slot_owned(s: Dictionary) -> bool:
	match str(s.get("kind", "")):
		"weapon": return weapons.has(s.id)
		"avatar": return avatars.has(s.id)
		"prop": return props.has(s.id)
		"hero": return professions.has(s.id)
	return false

## Unowned items of an item tier: [{kind, id}] in the configs' order (stable for the daily seed).
func wheel_pool(tier: String) -> Array:
	var out := []
	if not tier in WHEEL_ITEM_TIERS: return out
	for id in shop_weapons():
		if not weapons.has(id) and wheel_tier_of(item_value(id)) == tier: out.append({"kind": "weapon", "id": id})
	for id in shop_avatars():
		if not avatars.has(id) and wheel_tier_of(item_value(id)) == tier: out.append({"kind": "avatar", "id": id})
	for t in DB.PROPS:
		if not props.has(t) and wheel_tier_of(prop_value(t)) == tier: out.append({"kind": "prop", "id": t})
	if tier == "legendary":
		for t in DB.PROFESSIONS:
			if not professions.has(t): out.append({"kind": "hero", "id": t})
	return out

func wheel_chance(i: int) -> float:
	var total := 0
	for t in WHEEL_LAYOUT: total += int(WHEEL_WEIGHT[t])
	return float(WHEEL_WEIGHT[WHEEL_LAYOUT[i]]) / total

## Today's slots: drawn on the first look each day, owned items swapped out.
func wheel_today() -> Array:
	var today := wheel_date()
	var dirty := false
	if wheel_day != today or wheel_slots.size() != WHEEL_LAYOUT.size():
		wheel_day = today
		wheel_slots = []
		wheel_slots.resize(WHEEL_LAYOUT.size())
		dirty = true
	for i in WHEEL_LAYOUT.size():
		var s = wheel_slots[i]
		if not s is Dictionary or s.is_empty() or wheel_slot_owned(s):
			wheel_slots[i] = _wheel_draw(i)
			dirty = true
	if dirty: save_data()
	return wheel_slots

func _wheel_draw(i: int) -> Dictionary:
	var tier: String = WHEEL_LAYOUT[i]
	var rng := RandomNumberGenerator.new()
	rng.seed = hash("%s|%d|%d" % [wheel_day, i, wheel_spins])
	var pool := wheel_pool(tier).filter(func(e):
		for s in wheel_slots:
			if s is Dictionary and s.get("kind", "") == e.kind and s.get("id", "") == e.id: return false
		return true)
	if not pool.is_empty():
		var e: Dictionary = pool[rng.randi_range(0, pool.size() - 1)]
		return {"tier": tier, "kind": e.kind, "id": e.id, "amount": 1}
	var c: Array = WHEEL_CURRENCY[tier][rng.randi_range(0, WHEEL_CURRENCY[tier].size() - 1)]
	return {"tier": tier, "kind": c[0], "id": "", "amount": int(c[1])}

func wheel_free() -> bool:
	return wheel_free_day != wheel_date()

func wheel_can_spin() -> bool:
	return wheel_free() or crystal >= WHEEL_SPIN_CRYSTAL

## Spins the wheel: the free spin of the day first, then WHEEL_SPIN_CRYSTAL crystals. `pick` forces
## the slot (tests). Returns {index, prize, slots (as they stood for the spin), free} or {error}.
func wheel_spin(pick := -1) -> Dictionary:
	var slots: Array = wheel_today().duplicate(true)
	var free := wheel_free()
	if not free and crystal < WHEEL_SPIN_CRYSTAL: return {"error": "Not enough crystals"}
	if free: wheel_free_day = wheel_date()
	else: crystal -= WHEEL_SPIN_CRYSTAL
	var i := pick if pick >= 0 and pick < slots.size() else _wheel_roll()
	var prize: Dictionary = slots[i]
	_wheel_grant(prize)
	wheel_spins += 1
	_save_changed()
	return {"index": i, "prize": prize, "slots": slots, "free": free}

func _wheel_roll() -> int:
	var total := 0
	for t in WHEEL_LAYOUT: total += int(WHEEL_WEIGHT[t])
	var r := randi_range(1, total)
	for i in WHEEL_LAYOUT.size():
		r -= int(WHEEL_WEIGHT[WHEEL_LAYOUT[i]])
		if r <= 0: return i
	return 0

func _wheel_grant(s: Dictionary) -> void:
	match str(s.kind):
		"weapon": weapons[s.id] = 1
		"avatar": avatars[s.id] = 1
		"prop": props[s.id] = 1
		"hero": professions[s.id] = {"a": 0, "w": 0}
		"gold": gold += int(s.amount)
		"crystal": crystal += int(s.amount)
		"obsidian": obsidian += int(s.amount)

func kd() -> String:
	return "%.2f" % (float(kills) / maxi(1, deaths))

# ---------------------------------------------------------------- save
func _save_changed() -> void:
	_apply_developer_mode()
	save_data()
	changed.emit()
	if level > _level_seen and Mods.events.has_listeners("player.level_up"):
		Mods.events.emit("player.level_up", {"level": level, "gained": level - _level_seen})
	_level_seen = level
	if Mods.events.has_listeners("profile.changed"): Mods.events.emit("profile.changed", {})

var _level_seen := 1   # the level last reported (player.level_up)

## Experience about to be paid; mods may change it (hook "progression.exp_gain").
func exp_gain(source: String, amount: int) -> int:
	if not Mods.hooks.active("progression.exp_gain"): return amount
	return maxi(0, int(Mods.hooks.modify("progression.exp_gain", amount, {"source": source, "amount": amount})))

func save_data() -> void:
	if Engine.has_meta("no_save"): return   # a second test process (tools/net_peer.gd) never writes the profile
	_backup_once()
	var cf := ConfigFile.new()
	cf.set_value("meta", "save_version", SAVE_VERSION)
	for k in ["gold", "crystal", "obsidian", "level", "exp", "weapons", "avatars", "equip", "avatar",
			"slot_unlocked", "kills", "deaths", "wins", "matches", "player_name", "developer_mode",
			"train_day", "train_runs", "train_best", "skills", "skill_equip", "skill_slot2", "talents", "evolve", "bought_talent_points", "professions", "hero_sets", "hero_set2", "battle_set", "props", "prop_sets", "bomb_guide_times", "mode_tasks", "daily_day", "bot_form", "challenge_day", "challenge_wins",
			"wheel_day", "wheel_slots", "wheel_free_day", "wheel_spins", "zombie_best", "zombie_overlord", "parked"]:
		cf.set_value("p", k, get(k))
	cf.save(PATH)

## Before the first write of a run, the save so far is kept as player.cfg.bak1 (older: .bak2, .bak3).
func _backup_once() -> void:
	if _backed_up or not FileAccess.file_exists(PATH): return
	_backed_up = true
	for i in range(BACKUPS - 1, 0, -1):
		if FileAccess.file_exists(PATH + ".bak%d" % i): DirAccess.copy_absolute(PATH + ".bak%d" % i, PATH + ".bak%d" % (i + 1))
	DirAccess.copy_absolute(PATH, PATH + ".bak1")

func load_data() -> void:
	for w in STARTER_WEAPONS: weapons[w] = 1
	for a in STARTER_AVATARS: avatars[a] = 1
	var cf := ConfigFile.new()
	if cf.load(PATH) != OK: return
	for k in ["gold", "crystal", "obsidian", "level", "exp", "weapons", "avatars", "equip", "avatar",
			"slot_unlocked", "kills", "deaths", "wins", "matches", "player_name", "developer_mode",
			"train_day", "train_runs", "train_best", "skills", "skill_equip", "skill_slot2", "talents", "evolve", "bought_talent_points", "professions", "hero_sets", "hero_set2", "battle_set", "props", "prop_sets", "bomb_guide_times", "mode_tasks", "daily_day", "bot_form", "challenge_day", "challenge_wins",
			"wheel_day", "wheel_slots", "wheel_free_day", "wheel_spins", "zombie_best", "zombie_overlord", "parked"]:
		set(k, cf.get_value("p", k, get(k)))
	_level_seen = level
	var from_version := int(cf.get_value("meta", "save_version", 1))
	if from_version > SAVE_VERSION: push_warning("player.cfg was saved by a newer version of the game (%d)" % from_version)
	# modding: content of mods that are not loaded is parked (kept), parked content that is back returns
	var back := ModdedSave.unpark(self)
	var gone := ModdedSave.park(self)
	if back > 0 or not gone.is_empty(): print("[save] mod content: %d item(s) back, parked: %s" % [back, gone])
	_apply_developer_mode()

func reset() -> void:
	DirAccess.remove_absolute(ProjectSettings.globalize_path(PATH))
	gold = START_GOLD; crystal = START_CRYSTAL; level = 1; exp = 0
	developer_mode = false
	weapons = {}; avatars = {}; equip = ["weapon_001", "weapon_002", ""]; avatar = "epuip_002"
	slot_unlocked = [true, false, false]
	train_day = ""; train_runs = 0; train_best = {}; zombie_best = 0; zombie_overlord = false
	parked = {}
	bomb_guide_times = 1
	mode_tasks = {}; daily_day = ""; bot_form = 0.0; obsidian = 0; challenge_day = ""; challenge_wins = 0
	skills = {}; skill_equip = ["", ""]; skill_slot2 = false
	talents = {}; evolve = {}; bought_talent_points = 0
	professions = {}; hero_sets = [{"prof": "", "skill": ""}, {"prof": "", "skill": ""}]; hero_set2 = false; battle_set = 0
	props = {}; prop_sets = [[], [], []]
	wheel_day = ""; wheel_slots = []; wheel_free_day = ""; wheel_spins = 0
	load_data()
	changed.emit()
