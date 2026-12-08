class_name TaskTracker
extends Node
## G11: turns the player's combat events into the original task messages (GameSetup kill report,
## GameScene.HandleHitResult, Player.ShieldOn, Hola_GameUI_ForUser kill bookkeeping) and hands them
## to Profile.task_message. Completed tasks are paid there; this node only tells the HUD.

const SECKILL_DAMAGE := 1000.0     # Player: m_bSeckill = weaponHitInfo.damage > 1000
const LOW_HP := 0.25               # GameSetup: hP / maxHp < 0.25 -> TaskMessage_KillOnceBeyond25PerHp
const REVENGE_TIME := 25.0         # Hola_GameUI_ForUser: killer of mine killed within 25 s
## PVPBattleDataRecord.GetKillType: kills inside the combo window -> multi-kill messages
const MULTI := {2: "double_kill", 3: "triple_kill", 4: "quadra_kill", 5: "mega_kill"}

var match_node
var mode := ""
var completed := []                # tasks completed in this match (GetCurrentMapCompletedTask)
var _last_killed = null            # m_MyLastKilledPlayerId
var _last_killer = null            # m_MyLastKillerPlayerId
var _last_killer_t := -999.0
var _t := 0.0

signal task_completed(task: Dictionary)

func setup(p_match) -> void:
	match_node = p_match
	mode = String(Game.settings.get("mode", ""))
	Profile.mode_task(mode)   # GetPlayModeTask: the lobby and the end screen show it

func watch(a: Actor) -> void:
	a.damaged.connect(_on_damaged.bind(a))
	if a.is_player: a.shield_restored.connect(func(): _send("shield_restore"))

func _process(delta: float) -> void:
	_t += delta

func _send(message: String) -> void:
	if match_node == null or match_node.over: return
	for t in Profile.task_message(mode, message):
		if not t.loop: completed.append(t)
		task_completed.emit(t)

## GameScene.HandleHitResult: every headshot hit, and hits on a cloaked enemy.
func _on_damaged(amount: float, attacker, headshot: bool, victim: Actor) -> void:
	if attacker == null or not is_instance_valid(attacker) or not attacker.is_player or victim == attacker: return
	if amount <= 0.0: return
	if headshot: _send("headshot")
	if victim.cloaked: _send("hit_invisible")

## Match._on_died, called before the kill feed.
func on_died(victim: Actor, killer, wid: String, headshot: bool) -> void:
	var player: Actor = match_node.player
	if victim == player and killer != null and is_instance_valid(killer) and killer != player:
		_last_killer = killer; _last_killer_t = _t
		return
	if killer != player or victim == player: return
	if player.hp > 0.0 and player.hp / player.max_hp < LOW_HP: _send("low_hp_kill")
	var w := wid.trim_suffix("_bleed")
	if DB.WEAPONS.has(w) and int(DB.WEAPONS[w].Type) == Weapon.KNIFE: _send("knife_kill")
	if victim.last_hit_raw > SECKILL_DAMAGE: _send("seckill")
	if headshot: _send("headshot_kill")
	if victim.shield > 0.0: _send("kill_on_shield")
	var streak: int = player.streak
	if streak >= 6: _send("mega_kill_again")
	elif MULTI.has(streak): _send(MULTI[streak])
	_send("kill")
	if _last_killed == victim: _send("kill_one_twice")
	if _last_killer == victim and _t - _last_killer_t < REVENGE_TIME: _send("revenge")
	_last_killed = victim
