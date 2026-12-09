class_name Sfx
## Original sound families from Assets/AudioClip (e.g. "Weap_smg_fire" -> Weap_smg_fire_01..03.wav).

const DIR := "res://Assets/AudioClip/"
static var _families := {}

static func _index() -> void:
	if not _families.is_empty(): return
	var re := RegEx.create_from_string("^(.*?)(_[0-9]+)?\\.(wav|ogg)$")
	for f in ResourceLoader.list_directory(DIR):
		var m := re.search(f)
		if m == null: continue
		var fam := m.get_string(1)
		if not _families.has(fam): _families[fam] = []
		_families[fam].append(DIR + f)

static func stream(family: String) -> AudioStream:
	_index()
	var l: Array = _families.get(family, [])
	if l.is_empty(): return null
	return load(l[randi() % l.size()])

static func play3d(parent: Node, family: String, pos: Vector3, volume_db := 0.0, max_dist := 60.0) -> void:
	var s := stream(family)
	if s == null or parent == null or not parent.is_inside_tree(): return
	var p := AudioStreamPlayer3D.new()
	p.stream = s
	p.volume_db = volume_db
	p.max_distance = max_dist
	p.unit_size = 6.0
	p.bus = "SFX" if AudioServer.get_bus_index("SFX") != -1 else "Master"
	parent.add_child(p)
	p.global_position = pos
	p.finished.connect(p.queue_free)
	p.play()

static func play2d(parent: Node, family: String, volume_db := 0.0) -> void:
	var s := stream(family)
	if s == null or parent == null: return
	var p := AudioStreamPlayer.new()
	p.stream = s
	p.volume_db = volume_db
	p.bus = "SFX" if AudioServer.get_bus_index("SFX") != -1 else "Master"
	parent.add_child(p)
	p.finished.connect(p.queue_free)
	p.play()

const FIRE := {
	"weapon_001": "Weap_smg_fire", "weapon_002": "Weap_hg_fire", "weapon_003": "Weap_sg_fire",
	"weapon_007": "Weap_saber_woosh", "weapon_008": "Weap_mg_fire", "weapon_004": "Weap_sniper_fire",
	"weapon_006": "Weap_rifle_fire", "weapon_005": "Weap_rocket_fire", "weapon_060": "Weap_alien_ShotLaserGun01",
	"weapon_051": "Weap_alien_051_hg_fire", "weapon_053": "Weap_alien_053_Splitter_fire",
	"weapon_055": "Weap_alien_055_Plasma_fire", "weapon_009": "Weap_alien_freeze_fire",
	"weapon_010": "Weap_alien_sugerstick_fire", "weapon_011": "Weap_alien_sugergun_fire",
	"weapon_064": "Weap_alien_rockmangun_atk02",
	# hero weapons: their own clips where the original ships one, else the family of their type
	"weapon_072": "Hunter_Weapon_Fire", "weapon_073": "Sniper_Weapon_Fire", "weapon_067": "Pumpkinknight_Attack",
	"weapon_014": "Weap_saber_woosh", "weapon_015": "Weap_saber_woosh", "weapon_070": "Weap_sg_fire",
	"weapon_071": "Weap_hg_fire", "weapon_017": "Weap_sg_fire",
}
const RELOAD_BY_TYPE := {1: "Weap_hg_reload", 2: "Weap_mg_reload", 3: "Weap_sniper_reload",
	4: "Weap_smg_reload", 5: "Weap_sg_reload", 6: "Weap_rocket_equip"}
