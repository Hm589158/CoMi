class_name BotTier
extends RefCounted
## G12 (port addition): offline bots grow with the player and keep matches balanced.
## The online original matched players of similar level; offline the bots take the player's level:
##  1. Gear by level: the weapons and armour a player of that level could own, upgraded the same way
##     (UpgradePropAddPer), and common skills at the same upgrade level (0 at Lv 1 .. 6 at Lv 31).
##  2. Aim by level: from the old Easy row at Lv 1 to the old Hard row at the last level.
##  3. Dynamic balance, enemy bots only: the player's form over recent matches (K/D and result,
##     smoothed) and the live kill balance in this match shift their aim a bounded step around the
##     level's value, so a player who dominates meets sharper bots and one who struggles gets air.
##     Gear never moves with form: it stays the level's, as a fair same-level opponent.

## Aim and reaction at the first and the last level (the former Easy and Hard rows).
const SKILL_FIRST := {"reaction": 0.75, "err": 7.0, "turn": 5.0, "view": 45.0}
const SKILL_LAST := {"reaction": 0.25, "err": 2.2, "turn": 12.0, "view": 75.0}
const MAX_UPGRADE := 6       # Profile.MAX_LEVEL_ITEM / MAX_LEVEL_SKILL
const POOL_SIZE := 4         # bots draw from the newest items open at their level

static func max_level() -> int:
	return Profile.max_player_level()

## 0 at level 1, 1 at the last level.
static func progress(level: int) -> float:
	return clampf(float(level - 1) / maxf(1.0, float(max_level() - 1)), 0.0, 1.0)

## Form (Profile.bot_form, -1 .. 1) moves enemy aim up to this much progress either way.
const FORM_RANGE := 0.2
const FORM_SMOOTHING := 0.35        # weight of the newest match in the running form
## Live balance: each kill the player is ahead (kills - deaths) adds this much, capped.
const LIVE_STEP := 0.025
const LIVE_CAP := 0.12

static func skill(level: int) -> Dictionary:
	return skill_at(progress(level))

static func skill_at(f: float) -> Dictionary:
	f = clampf(f, 0.0, 1.0)
	var s := {}
	for k in SKILL_FIRST: s[k] = lerpf(SKILL_FIRST[k], SKILL_LAST[k], f)
	return s

## Upgrade level of the bots' weapons, armour and common skill: 0 (stock) .. 6 (max).
static func upgrades(level: int) -> int:
	return roundi(progress(level) * MAX_UPGRADE)

## The level from which bots may carry an item: its shop level (G14b gives every item one, crystal
## items included, placed by power).
static func unlock(id: String) -> int:
	return Profile.unlock_level(id)

## Items open at `level`, newest first, cut to the POOL_SIZE newest (ties keep the whole level).
static func pool(ids: Array, level: int) -> Array:
	var open := ids.filter(func(id): return unlock(id) <= level)
	open.sort_custom(func(x, y): return unlock(x) > unlock(y) or (unlock(x) == unlock(y) and x < y))
	if open.size() <= POOL_SIZE: return open
	var cut: int = unlock(open[POOL_SIZE - 1])
	return open.filter(func(id): return unlock(id) >= cut)

## Primary weapons only: the bot AI fights at range, so melee items (Type 0) would make a level's
## bots weaker, not stronger. They keep their handgun as the secondary.
static func weapons(level: int) -> Array:
	return pool(Profile.shop_weapons().filter(func(id): return int(DB.WEAPONS[id].Type) != Weapon.KNIFE), level)
static func avatars(level: int) -> Array: return pool(Profile.shop_avatars(), level)

## UpgradePropAddPer bonus after `ups` upgrades (as a player's item at level ups + 1).
static func upgrade_bonus(id: String, ups: int) -> float:
	var add: Array = Profile._split_f(Profile.item_data(id).get("UpgradePropAddPer", ""))
	var b := 0.0
	for i in range(1, ups + 1): b += add[i] if i < add.size() else 0.0
	return b

# ---------------------------------------------------------------- dynamic balance
## How one finished match reads: -1 (crushed) .. 1 (dominated). K/D 1 and a draw read 0.
static func match_performance(kills: int, deaths: int, won: bool, draw := false) -> float:
	var kd := float(kills + 1) / float(deaths + 1)          # +1: a 0/0 match is even, not undefined
	var p := clampf(log(kd) / log(3.0), -1.0, 1.0) * 0.7    # K/D 3 (or 1/3) is a full swing
	if not draw: p += 0.3 if won else -0.3
	return clampf(p, -1.0, 1.0)

## Profile.bot_form after a match: an exponential average, so one lucky match moves it a little.
static func next_form(form: float, kills: int, deaths: int, won: bool, draw := false) -> float:
	return clampf(lerpf(form, match_performance(kills, deaths, won, draw), FORM_SMOOTHING), -1.0, 1.0)

static func live_bias(player_kills: int, player_deaths: int) -> float:
	return clampf((player_kills - player_deaths) * LIVE_STEP, -LIVE_CAP, LIVE_CAP)

## Aim progress for one bot: the level's, plus form and live balance when it fights the player.
## Form and live balance together never move it more than FORM_RANGE either way.
static func aim_progress(level: int, form: float, enemy_of_player: bool, live := 0.0) -> float:
	var f := progress(level)
	if enemy_of_player: f += clampf(form * FORM_RANGE + live, -FORM_RANGE, FORM_RANGE)
	return clampf(f, 0.0, 1.0)

## Short label for the HUD / end screen: how the balance currently leans.
static func trend(form: float) -> int:
	return 1 if form > 0.15 else (-1 if form < -0.15 else 0)

# ---------------------------------------------------------------- talents (G12b)
## Talents a bot of `level` brings, spent like a player's: level - 1 points on the TALENT tree,
## row r open after r x 5 points (TalentDataUI.CheckUnlocked), 5 levels each; EVOLVE entries
## open at their UnlockLevel and grow with the levels since (max 20 at the last level).
## Enhanced Reflexes (1004, dodge) is left out: a dodged bullet reads as a hit that did nothing.
## Shields Up stops at level 1: its level 2 reads 0.8 (+80 %) in the shipped config (README_AR).
const BOT_NO_TALENT := ["1004"]

static func talents(level: int) -> Dictionary:
	var out := {}
	var order: Array = Profile.TALENT_ORDER
	var spent := 0
	for i in maxi(0, level - 1):
		var open := order.filter(func(t): return spent >= int(order.find(t) / 4) * 5 and int(out.get(t, 0)) < int(DB.TALENTS[t].MaxLevel) and not t in BOT_NO_TALENT and not (t == "101" and int(out.get(t, 0)) == 1))
		if open.is_empty(): break
		var t: String = open[randi() % open.size()]
		out[t] = int(out.get(t, 0)) + 1
		spent += 1
	var top := max_level()
	for t in Profile.EVOLVE_ORDER:
		if t in BOT_NO_TALENT: continue
		var ul := int(DB.TALENTS[t].get("UnlockLevel", 0))
		if level < ul: continue
		var f := clampf(float(level - ul) / maxf(1.0, float(top - ul)), 0.0, 1.0)
		var lv := roundi(f * int(DB.TALENTS[t].MaxLevel))
		if lv > 0: out[t] = lv
	return out
