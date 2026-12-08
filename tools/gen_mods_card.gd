extends SceneTree
## Draws the MODS card of the main map (game/ui/textures/mods_card.png) from the game's own MapUI /
## CommonUI sprites, so it matches the other cards: the blue card frame (MapUI "zudui_icon"), its
## picture darkened and tinted, the menus' gear (CommonUI "option") large with a glow, and three
## mod "tiles" plugged around it.
##   godot --headless --path . --script tools/gen_mods_card.gd

const OUT := "res://game/ui/textures/mods_card.png"
const PIC := Rect2i(12, 10, 152, 157)   # the picture inside the frame (179 x 198 card)

func _init() -> void:
	var card := _img("MapUI", "zudui_icon")
	var other := _img("MapUI", "danren_icon")   # same frame, another picture: where they differ is the picture
	var gear := _img("CommonUI", "option")
	var c := Vector2(PIC.position) + Vector2(PIC.size) * Vector2(0.5, 0.45)
	# the picture: darker, cooler, with a soft cyan glow behind the gear
	for y in range(PIC.position.y, PIC.end.y):
		for x in range(PIC.position.x, PIC.end.x):
			var p := card.get_pixel(x, y)
			var q := other.get_pixel(x, y)
			if absf(p.r - q.r) + absf(p.g - q.g) + absf(p.b - q.b) < 0.02 and not _inside(x, y) and p.b > p.r + 0.08: continue   # frame (blue) pixels stay
			var g := p.r * 0.3 + p.g * 0.59 + p.b * 0.11
			var base := Color(g * 0.22, g * 0.38, g * 0.55)
			var d := Vector2(x, y).distance_to(c) / 70.0
			var glow := clampf(1.0 - d, 0.0, 1.0)
			base = base.lerp(Color(0.1, 0.75, 1.0), glow * glow * 0.55)
			# a faint hex-like grid, as on the menus' panels
			if _hex_edge(x, y): base = base.lightened(0.05)
			card.set_pixel(x, y, Color(base.r, base.g, base.b, 1.0))
	# three mod tiles plugged around the gear
	_tile(card, Rect2i(28, 32, 30, 30), Color(1.0, 0.62, 0.12))
	_tile(card, Rect2i(118, 36, 28, 28), Color(0.35, 0.95, 0.45))
	_tile(card, Rect2i(112, 108, 32, 32), Color(0.2, 0.85, 1.0))
	# the gear, enlarged, shaded top-light to cyan, on a soft shadow
	gear.resize(112, 112, Image.INTERPOLATE_LANCZOS)
	var shadow := gear.duplicate() as Image
	for y in 112:
		for x in 112:
			var a := gear.get_pixel(x, y).a
			shadow.set_pixel(x, y, Color(0, 0.02, 0.06, a * 0.6))
			gear.set_pixel(x, y, Color(1, 1, 1).lerp(Color(0.55, 0.9, 1.0), float(y) / 112.0) * Color(1, 1, 1, a))
	var at := Vector2i(c) - Vector2i(56, 56)
	card.blend_rect(shadow, Rect2i(0, 0, 112, 112), at + Vector2i(3, 5))
	card.blend_rect(gear, Rect2i(0, 0, 112, 112), at)
	card.save_png(OUT)
	print("wrote ", OUT, " ", card.get_size())
	quit()

## Pixels deep inside the picture that happen to match in both cards.
func _inside(x: int, y: int) -> bool:
	return x > PIC.position.x + 6 and x < PIC.end.x - 8 and y > PIC.position.y + 6 and y < PIC.end.y - 20

## Edges of a small hexagon grid (rows offset by half a cell).
func _hex_edge(x: int, y: int) -> bool:
	var row := y / 12
	var lx := (x + (6 if row % 2 == 1 else 0)) % 14
	var ly := y % 12
	return ly == 0 and lx > 3 and lx < 11 or (lx == 3 or lx == 10) and ly < 6

func _img(atlas: String, sprite: String) -> Image:
	var t: AtlasTexture = NGUIView.sprite_tex(atlas, sprite)
	var im := t.get_image()
	im.convert(Image.FORMAT_RGBA8)
	return im

## A small rounded tile with a light edge and a darker plug notch.
func _tile(im: Image, r: Rect2i, col: Color) -> void:
	for y in range(r.position.y, r.end.y):
		for x in range(r.position.x, r.end.x):
			var lx := x - r.position.x
			var ly := y - r.position.y
			var corner := mini(mini(lx, r.size.x - 1 - lx), mini(ly, r.size.y - 1 - ly))
			if corner < 0: continue
			var rounded := (lx < 4 or lx > r.size.x - 5) and (ly < 4 or ly > r.size.y - 5) and Vector2(clampf(lx, 4, r.size.x - 5), clampf(ly, 4, r.size.y - 5)).distance_to(Vector2(lx, ly)) > 4.0
			if rounded: continue
			var c := col.darkened(0.25 * float(ly) / r.size.y)
			if corner < 1: c = col.darkened(0.55)
			elif corner < 3: c = col.lightened(0.4)
			if ly > r.size.y * 0.38 and ly < r.size.y * 0.62 and lx > r.size.x * 0.38 and lx < r.size.x * 0.62: c = col.darkened(0.6)
			im.set_pixel(x, y, im.get_pixel(x, y).lerp(c, 0.92))
