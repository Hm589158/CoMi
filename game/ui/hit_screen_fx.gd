class_name HitScreenFX
extends Control
## G20: the original full-screen hit effect (SceneHitParticleManager.CreateFullScreenHitParticle,
## Misc/FullScreenHitEffect_00/01, FullScreenHitEffectScript). Four corner quads (Plane01_3 with
## camera_blood01_02 / camera_shield01_01, shader Triniti/Particle/AB_COL_DO: tex * _Color * 2) play the
## legacy clip camera_shield, which drives _Color.a 0 -> 1 -> 0 over one second; the object lives 1 s
## (TimerDestroyScript) and a new hit replaces it, so the clip restarts.
##   BeHit_WithShield (_01, blue grid, halo_18): the shield soaked the whole hit.
##   BeHit_NoShield (_00, red splatter, halo_22): HP was hit and no shield took part.

const LIFE := 1.0
## camera_blood01_02 / camera_shield01_01 _Color (rgb; the clip owns the alpha).
const BLOOD := Color(0.30597013, 0.0, 0.0)
const SHIELD := Color(0.08197819, 0.35679126, 0.6865672)
## FullScreenHitEffectScript: 160-unit quads in a camera of Screen.height/4 half-height, i.e. 320 px,
## half the height of the 960x640 screen the game was laid out for. Port: half the screen height.
const SIDE := 0.5
const TEX := {false: preload("res://Assets/Texture2D/halo_22.png"), true: preload("res://Assets/Texture2D/halo_18.png")}

var t := LIFE          # time since the effect started; >= LIFE: nothing on screen
var shield := false    # which prefab is playing
var _corners: Array[TextureRect] = []
var _mat := ShaderMaterial.new()

func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	# AB_COL_DO: tex * _Color * 2, clamped at output (a modulate above 1 would reach the blend unclamped)
	var sh := Shader.new()
	sh.code = "shader_type canvas_item;\nuniform vec4 tint = vec4(0.0);\n" + \
		"void fragment() { COLOR = clamp(texture(TEXTURE, UV) * tint * 2.0, 0.0, 1.0); }"
	_mat.shader = sh
	# the texture's splash is in its top-left corner: mirror it into each screen corner
	for flip in [Vector2i(0, 0), Vector2i(1, 0), Vector2i(0, 1), Vector2i(1, 1)]:
		var r := TextureRect.new()
		r.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		r.stretch_mode = TextureRect.STRETCH_SCALE
		r.flip_h = flip.x == 1
		r.flip_v = flip.y == 1
		r.mouse_filter = Control.MOUSE_FILTER_IGNORE
		r.material = _mat
		add_child(r)
		_corners.append(r)
	resized.connect(_layout)
	_layout()
	visible = false

func _layout() -> void:
	var s := size.y * SIDE
	for i in _corners.size():
		var r := _corners[i]
		r.size = Vector2(s, s)
		r.position = Vector2(size.x - s if r.flip_h else 0.0, size.y - s if r.flip_v else 0.0)

func play(on_shield: bool) -> void:
	shield = on_shield
	t = 0.0
	for r in _corners: r.texture = TEX[on_shield]
	_apply()

func active() -> bool:
	return t < LIFE

## camera_shield._Color.a: Hermite keys (0, 0, slope 6), (1/6, 1, slope 2.4), (1, 0, slope -1.2).
static func clip_alpha(x: float) -> float:
	var keys := [[0.0, 0.0, 6.0000005], [0.16666666, 1.0, 2.4000003], [1.0, 0.0, -1.1999999]]
	if x <= 0.0 or x >= 1.0: return 0.0
	var k := 0 if x < keys[1][0] else 1
	var a: Array = keys[k]; var b: Array = keys[k + 1]
	var h: float = b[0] - a[0]
	var u: float = (x - a[0]) / h
	var u2 := u * u; var u3 := u2 * u
	return (2*u3 - 3*u2 + 1) * a[1] + (u3 - 2*u2 + u) * h * a[2] + (-2*u3 + 3*u2) * b[1] + (u3 - u2) * h * b[2]

func _process(delta: float) -> void:
	if not active(): return
	t += delta
	_apply()

func _apply() -> void:
	visible = active()
	if not visible: return
	var c: Color = SHIELD if shield else BLOOD
	c.a = clampf(clip_alpha(t), 0.0, 1.0)
	_mat.set_shader_parameter("tint", c)

## The tint the corners draw with now (tests).
func tint() -> Color:
	return _mat.get_shader_parameter("tint")
