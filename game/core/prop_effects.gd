class_name PropEffects
extends Node
## What the equipped accessories do in a match (Player.cs uses of m_Props, PropsBuffScript,
## DeathSickleScript, FrankensteinLiquidScript, MechanicalEyeScript, Christmas2014PetScript).
## One per actor that wears accessories; Actor asks it for the multipliers below.

## Player.KillOther: every kill adds +5 % damage and +1 % crit until death. The bonuses only count
## while one of these heads is worn: CalcCritProbability and the damage code use different lists.
const CRIT_HEADS := ["2", "7", "9", "12", "13", "14", "15", "16", "17", "18", "19", "20", "21", "22", "33", "35", "37", "39", "44"]
const DAMAGE_HEADS := ["2", "7", "11", "12", "13", "14", "15", "16", "17", "18", "19", "20", "21", "22", "33", "35", "37", "39", "44"]
const STACK_DAMAGE := 0.05
const STACK_CRIT := 0.01
const SET_HP_CAP := 350.0          # Devil / Bear max-HP stacks
const REVIVAL_TIME := 7.0          # m_fRevivalInvincibleTime: JingJu fires when it ends
const BUFF_TIME := 6.0             # Ghost / Pirate / dropped marks
const MARK_RADIUS := 1.5           # trigger size of the dropped Death Scythe / acid bomb (assumption)
const ACID_RANGE := 5.0
const PET_RANGE := 30.0            # MechanicalEyeScript.SenseRadius
const PET_INTERVAL := 5.0
const PET_DAMAGE := 200.0
const PET_BULLET_SPEED := 50.0
const PET_ATTACK_RANGE := 100.0
const ELF_INTERVAL := 5.0          # Christmas2014PetScript.mfTimeInterval
const ELF_HEAL := 0.15

var actor
var props: Array = []
var dmg_stack := 0.0
var crit_stack := 0.0
var hp_extra := 0.0                # Devil / Bear stacks + JingJu buff, added to actor.max_hp
var _devil_hp := 0.0               # m_Prop_Devil_MaxHpAdditive
var _bear_hp := 0.0                # m_Prop_ChristmasTree_MaxHpAdditive (Bear suit)
var _buffs := []                   # {kind: "dmg"|"avoid"|"speed"|"hp", v, t}
var ghost_t := 0.0
var pirate_t := 0.0
var _revive_t := -1.0
var _pet_t := 0.0
var _elf_t := 0.0
var clown_roll := -1               # last Clown roll (tests)

func setup(a) -> void:
	actor = a
	props = a.props
	name = "PropEffects"

func has(t: String) -> bool: return t in props
func has_set(a: String, b: String) -> bool: return a in props and b in props
func _any(list: Array) -> bool:
	for t in props: if t in list: return true
	return false

# ---------------------------------------------------------------- multipliers asked by Actor
func crit_bonus() -> float:
	var c := 0.3 if pirate_t > 0.0 else 0.0
	if _any(CRIT_HEADS): c += crit_stack
	return c

## Outgoing damage: kill stacks (with a listed head) x every damage buff (PlayerDamageBuffManager).
func damage_mul() -> float:
	var m := 1.0 + (dmg_stack if _any(DAMAGE_HEADS) else 0.0)
	for b in _buffs: if b.kind == "dmg": m *= 1.0 + b.v
	return m

## AddDamageAvoidBuff (Yeti suit): damage taken x (1 - 0.8).
func taken_mul() -> float:
	var m := 1.0
	for b in _buffs: if b.kind == "avoid": m *= clampf(1.0 - b.v, 0.0, 1.0)
	return m

func speed_mul() -> float:
	var m := 1.0
	for b in _buffs: if b.kind == "speed": m *= 1.0 + b.v
	return m

## GameData.GetPVPKillBreakTime: kills chain into a combo within 9 s, +5 s for the Flame Mask and
## +5 s for the Warrior suit.
static func kill_break_time(p: Array) -> float:
	var t := 9.0
	if "1" in p: t += 5.0
	if "30" in p and "31" in p: t += 5.0
	return t

## Ghost suit: the owner heals by the damage it deals for 6 s. HandleHitInfo heals before it applies
## the PlayerDamageBuffManager buffs, so those are taken back out of the outgoing amount.
func on_dealt(amount: float) -> void:
	if ghost_t <= 0.0: return
	var buffs := 1.0
	for b in _buffs: if b.kind == "dmg": buffs *= 1.0 + b.v
	actor.heal(amount / buffs)

# ---------------------------------------------------------------- events
func _buff(kind: String, v: float, t: float) -> void:
	if kind == "hp": v = _add_hp(v, false)   # stored scaled, so expiry removes what was added
	_buffs.append({"kind": kind, "v": v, "t": t})

## Adds `v` base HP to max HP, scaled like CalcMaxHp; returns the scaled amount.
func _add_hp(v: float, heal: bool) -> float:
	v *= actor.max_hp_scale()
	hp_extra += v
	actor.max_hp += v
	if heal: actor.hp = minf(actor.max_hp, actor.hp + v)
	actor.hp = minf(actor.hp, actor.max_hp)
	return v

func on_spawn() -> void:
	_revive_t = 0.0
	_pet_t = 0.0
	_elf_t = 0.0

## Player.Dead resets the stacks and the Devil / Bear max HP.
func on_death() -> void:
	dmg_stack = 0.0; crit_stack = 0.0
	for b in _buffs: if b.kind == "hp": hp_extra -= b.v; actor.max_hp -= b.v
	_buffs.clear()
	actor.max_hp -= _devil_hp + _bear_hp; hp_extra -= _devil_hp + _bear_hp
	_devil_hp = 0.0; _bear_hp = 0.0
	ghost_t = 0.0; pirate_t = 0.0
	_revive_t = -1.0

## Player.KillOther + CreateKillOtherBuff + CreatePropsBuff.
func on_kill(victim) -> void:
	dmg_stack += STACK_DAMAGE
	crit_stack += STACK_CRIT
	var a = actor
	var buff_fx := ""
	if has_set("33", "34"):   # Clown: one of heal 20 % / damage +50 % 5 s / speed +50 % 5 s
		clown_roll = randi() % 3
		if clown_roll == 0: a.heal(0.2 * a.max_hp)
		elif clown_roll == 1: _buff("dmg", 0.5, 5.0)
		else: _buff("speed", 0.5, 5.0)
		buff_fx = "propseffect/Prop_Clown_Head_%d" % clown_roll
	if has_set("35", "36"):   # Devil: +70 max HP (up to 350) and heal 70
		var add := minf(70.0, SET_HP_CAP - _devil_hp / a.max_hp_scale())
		_devil_hp += _add_hp(add, false)
		a.heal(70.0)
		if buff_fx == "": buff_fx = "propseffect/Prop_Devil_Head"
	if has_set("37", "38"):
		ghost_t = BUFF_TIME
		if buff_fx == "": buff_fx = "propseffect/Prop_Ghost_Head"
	if has_set("39", "40"):
		pirate_t = BUFF_TIME
		if buff_fx == "": buff_fx = "propseffect/Prop_Pirate_Head"
	if has_set("22", "43"):
		_buff("dmg", 0.3, 6.0)
		if buff_fx == "": buff_fx = "propseffect/Prop_ChristmasTree"
	if has_set("20", "42"):   # Bear: +50 max HP (up to 350) and heal 50
		var add2 := minf(50.0, SET_HP_CAP - _bear_hp / a.max_hp_scale())
		_bear_hp += _add_hp(add2, false)
		a.heal(50.0)
	if has_set("44", "45"):
		_buff("avoid", 0.8, 5.0)
	if buff_fx != "" and a.world:
		UnityFX.spawn(a.world, buff_fx, Transform3D(Basis.IDENTITY, a.global_position + Vector3.UP))
	# CreateKillOtherBuff: Death Scythe / acid bomb / Archangel tombstone on the body
	if victim != null and is_instance_valid(victim) and a.world:
		var kind := ""
		if has_set("24", "25"): kind = "death"
		elif has_set("26", "27"): kind = "acid"
		elif has("32"): kind = "angel"
		if kind != "":
			var mark := PropMark.new()
			mark.kind = kind
			mark.owner_actor = a
			a.world.add_child(mark)
			mark.global_position = victim.global_position + Vector3.UP * 1.2

func _physics_process(delta: float) -> void:
	if actor == null or not is_instance_valid(actor): return
	ghost_t = maxf(0.0, ghost_t - delta)
	pirate_t = maxf(0.0, pirate_t - delta)
	for b in _buffs.duplicate():
		b.t -= delta
		if b.t <= 0.0:
			_buffs.erase(b)
			if b.kind == "hp":
				hp_extra -= b.v; actor.max_hp -= b.v
				actor.hp = minf(actor.hp, actor.max_hp)
	if not actor.alive: return
	if _revive_t >= 0.0:
		_revive_t += delta
		if _revive_t >= REVIVAL_TIME:
			_revive_t = -1.0
			if has_set("47", "48"):   # JingJu: damage +100 % and max HP +300 for 5 s
				_buff("dmg", 1.0, 5.0)
				_buff("hp", 300.0, 5.0)
	if has("23") or has("41"): _pet_tick(delta)
	if has("46"): _elf_tick(delta)

# ---------------------------------------------------------------- pets
## MechanicalEyeIdleState: every 5 s shoot the nearest enemy within 30 m for 200 damage.
## (The original pets only fight online; offline they fight too — assumption.)
func _pet_tick(delta: float) -> void:
	_pet_t += delta
	if _pet_t < PET_INTERVAL: return
	var t := "23" if has("23") else "41"
	var pet: Node3D = actor.rig.props.get(t)
	if pet == null or not is_instance_valid(pet): return
	var best = null
	var bd := PET_RANGE
	for e in actor.get_tree().get_nodes_in_group("actors"):
		if not e.alive or not Factions.hostile(e, actor): continue
		var d: float = pet.global_position.distance_to(e.global_position)
		if d < bd: bd = d; best = e
	if best == null: return
	_pet_t = 0.0
	var from: Vector3 = pet.global_position
	var dir: Vector3 = (best.global_position + Vector3.UP - from).normalized()
	var p := Projectile.new()
	p.shooter = actor
	p.weapon_id = "prop_pet"
	p.damage = PET_DAMAGE
	p.flat = true
	p.no_head = true
	p.no_light = true
	p.speed = PET_BULLET_SPEED
	p.life = PET_ATTACK_RANGE / PET_BULLET_SPEED
	p.fx_key = "weaponbullets/" + ("MechEye_Bullet" if t == "23" else "Helloween_012_pet_Bullet")
	actor.world.add_child(p)
	p.launch(from, dir)
	_play(pet, "Attack")

## Christmas2014PetScript: the elf heals 15 % of max HP every 5 s.
func _elf_tick(delta: float) -> void:
	_elf_t += delta
	if _elf_t < ELF_INTERVAL: return
	_elf_t = 0.0
	actor.heal(actor.max_hp * ELF_HEAL)
	var elf: Node3D = actor.rig.props.get("46")
	if elf: _play(elf, "Skill")

func _play(n: Node, clip: String) -> void:
	if LegacyAnim.play(n, clip): return   # G18: the pets' rebuilt legacy players
	for ap in n.find_children("*", "AnimationPlayer", true, false):
		for lib in ap.get_animation_library_list():
			for an in ap.get_animation_library(lib).get_animation_list():
				if String(an).get_file() == clip or String(an).ends_with(clip):
					ap.play((lib + "/" if lib != "" else "") + an); return
