extends Node3D
## Project-Zomboid-style forest: upright camera-facing tree sprites (from the PZ asset pack)
## with a trunk collider and a soft ground shadow. Seasons: summer / autumn / winter.

const SPECIES := {
	# name: [height in metres, trunk radius]
	"linden": [7.0, 0.35], "silverbell": [6.5, 0.3], "hawthorn": [5.0, 0.3],
	"dogwood": [4.6, 0.25], "redbud": [4.6, 0.25], "pine": [9.0, 0.32],
	"birch": [8.0, 0.25], "yellowwood": [6.0, 0.28], "maple": [7.5, 0.38],
}
const SEASONS := {"summer": [0, 5], "autumn": [1, 2], "winter": [3, 4]}
const TREE_COUNT := 85
const HALF := 54.0
const FADE_NEAR := 1.8      # m: trees this close are at minimum opacity
const FADE_FAR := 4.8       # m: trees farther than this are fully opaque
const FADE_MIN := 0.28

var main
var season := "summer"
var _trees: Array = []          # {sprite, species, pick}
var _cache := {}
var _shadow_tex: Texture2D


func _ready() -> void:
	_shadow_tex = _make_shadow_tex()
	var rng := RandomNumberGenerator.new()
	rng.seed = 20260606
	var names: Array = SPECIES.keys()
	var placed: Array = []
	var tries := 0
	while placed.size() < TREE_COUNT and tries < 2000:
		tries += 1
		var p := Vector2(rng.randf_range(-HALF, HALF), rng.randf_range(-HALF, HALF))
		if p.length() < 11.0:
			continue                                    # keep the start area open
		if main != null and p.x > main.HOUSE_POS.x - 12.0 and p.x < main.HOUSE_POS.x + 19.0 and absf(p.y - (main.HOUSE_POS.z + 1.0)) < 12.0:
			continue                                    # the house yard
		var ok := true
		for q in placed:
			if p.distance_to(q) < 3.6:
				ok = false
				break
		if ok and main != null:
			for c in main.get_children():
				if c is StaticBody3D and c.position.y > 0.2 and Vector2(c.position.x, c.position.z).distance_to(p) < 3.2:
					ok = false
					break
		if not ok:
			continue
		placed.append(p)
		# conifers and birches cluster a bit more often than the rest
		var sp: String = names[rng.randi() % names.size()]
		_add_tree(sp, p, rng.randi() % 2)
	set_season("summer")


func _add_tree(sp: String, p: Vector2, pick: int) -> void:
	var h: float = SPECIES[sp][0]
	var r: float = SPECIES[sp][1]
	var root := Node3D.new()
	root.position = Vector3(p.x, 0.0, p.y)
	add_child(root)

	var spr := Sprite3D.new()
	spr.billboard = BaseMaterial3D.BILLBOARD_FIXED_Y
	spr.alpha_cut = SpriteBase3D.ALPHA_CUT_DISCARD      # no depth pre-pass: much cheaper
	spr.shaded = false                                  # tinted by day/night in _process instead
	spr.double_sided = false
	spr.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	spr.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	root.add_child(spr)

	var sh := MeshInstance3D.new()
	var q := QuadMesh.new()
	q.size = Vector2(h * 0.55, h * 0.55)
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.albedo_texture = _shadow_tex
	m.albedo_color = Color(1, 1, 1, 0.55)
	q.material = m
	sh.mesh = q
	sh.rotation.x = -PI / 2.0
	sh.position = Vector3(0.5, 0.03, 0.4)
	sh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	root.add_child(sh)

	var body := StaticBody3D.new()
	var cs := CollisionShape3D.new()
	var cyl := CylinderShape3D.new()
	cyl.radius = r
	cyl.height = 3.0
	cs.shape = cyl
	cs.position = Vector3(0, 1.5, 0)
	body.add_child(cs)
	root.add_child(body)

	_trees.append({"sprite": spr, "root": root, "a": 1.0, "species": sp, "pick": pick, "h": h})


var _tint := 1.0


func _process(delta: float) -> void:
	if main == null or main.player == null:
		return
	var b := 0.4 if main.night else 1.0
	if main.weather != null:
		b *= 1.0 - 0.6 * main.weather._dark_a
	_tint = lerpf(_tint, b, clampf(4.0 * delta, 0.0, 1.0))
	var pp: Vector3 = main.player.global_position
	if main.driving and main.car != null:
		pp = main.car.global_position
	var k := clampf(8.0 * delta, 0.0, 1.0)
	for t in _trees:
		var r: Node3D = t["root"]
		var d := Vector2(r.global_position.x - pp.x, r.global_position.z - pp.z).length()
		var target := 1.0
		if d < FADE_FAR:
			target = lerpf(FADE_MIN, 1.0, clampf((d - FADE_NEAR) / (FADE_FAR - FADE_NEAR), 0.0, 1.0))
		var a: float = lerpf(float(t["a"]), target, k)
		if absf(a - target) < 0.01:
			a = target
		t["a"] = a
		var spr: Sprite3D = t["sprite"]
		spr.modulate = Color(_tint, _tint, minf(_tint * 1.08, 1.0), a)
		# faded trees need real blending; fully visible ones keep the cheap alpha-cut
		var cut := SpriteBase3D.ALPHA_CUT_DISCARD if a >= 0.99 else SpriteBase3D.ALPHA_CUT_DISABLED
		if spr.alpha_cut != cut:
			spr.alpha_cut = cut


func _tex(sp: String, frame: int) -> Texture2D:
	var key := "%s_%d" % [sp, frame]
	if not _cache.has(key):
		_cache[key] = load("res://assets/trees/%s.png" % key)
	return _cache[key]


func set_season(s: String) -> bool:
	if not SEASONS.has(s):
		return false
	season = s
	if main != null:
		main.set_ground_season(s)
	var frames: Array = SEASONS[s]
	for t in _trees:
		var sp: String = t["species"]
		var frame: int = frames[t["pick"]]
		var tex: Texture2D = _tex(sp, frame)
		var spr: Sprite3D = t["sprite"]
		if tex == null:
			continue
		spr.texture = tex
		spr.pixel_size = float(t["h"]) / float(tex.get_height())
		spr.position = Vector3(0, float(t["h"]) * 0.5, 0)
	return true


func _make_shadow_tex() -> Texture2D:
	var img := Image.create(64, 64, false, Image.FORMAT_RGBA8)
	for y in 64:
		for x in 64:
			var d := Vector2(x - 31.5, y - 31.5).length() / 32.0
			var a := clampf(1.0 - d, 0.0, 1.0)
			a = a * a * 0.8
			img.set_pixel(x, y, Color(0, 0, 0, a))
	return ImageTexture.create_from_image(img)
