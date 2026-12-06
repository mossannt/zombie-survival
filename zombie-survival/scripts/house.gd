extends Node3D
## Project-Zomboid-style house + attached garage.
## - Weathered siding outside, faded wallpaper + dark wainscot inside, tiled kitchen/bathroom,
##   gable roofs that fade when you are inside, porch with steps.
## - Rooms: bedroom (NW), living room (SW), kitchen (NE), hall/laundry (E), bathroom (SE), garage.
## - All furniture/doors/windows come from the Low Poly Household Items pack (house_props.gd).
## - Doors are opened by TAPPING THEM: a small menu appears next to the door with
##   Open / Close / Lock (Unlock). Locked doors cannot be opened.

const PropsScript = preload("res://scripts/house_props.gd")

const W := 17.75     # house size along x (was 12 - enlarged)
const D := 14.75     # house size along z (was 10 - enlarged)
const H := 2.6       # wall height
const T := 0.25      # wall thickness
const SKIN := 0.03   # thickness of the interior wallpaper layer
const GX0 := 8.875   # garage: x from the house east wall ...
const GX1 := 16.875  # ... to here
const GZ0 := -3.375  # garage: z range (south wall lines up with the house)
const GZ1 := 7.375
const PART_X := 2.25     # x of the wall between the west rooms and the east rooms
const KIT_Z := -1.425    # z of the kitchen | hall wall
const BATH_Z := 3.275    # z of the hall | bathroom wall
const GAR_DOOR_X := 12.875   # x of the middle of the garage door
const TAP_RADIUS := 100.0     # px: how close a tap must be to a door
const REACH := 4.5            # m: how close the player must be to use it

var main                       # set by main.gd (reads .player, .night, .CAM_YAW)

var _body: StaticBody3D
var props
var _side_mats := {}           # "n","s","e","w" -> exterior siding material
var _skin_mats := {}           # interior wallpaper layer of the exterior walls
var _gskin_mats := {}          # interior plywood layer of the garage walls
var _side_normals := {"n": Vector2(0, -1), "s": Vector2(0, 1), "e": Vector2(1, 0), "w": Vector2(-1, 0)}
var _inner_mat: StandardMaterial3D
var _roof_mat: StandardMaterial3D
var _roof: MeshInstance3D
var _roof2: MeshInstance3D
var _lamps: Array = []
var _glass: StandardMaterial3D
var _doors: Array = []
var _wins: Array = []
var player_inside := false     # read by the weather (no rain indoors)

# ---- Project-Zomboid-style room reveal: only the room you stand in (plus rooms you can see
# through an open door) is shown; rooms you have visited stay as a dim memory, others are dark.
# room: [x0, x1, z0, z1]  (house-local, inner faces of the walls)
const ROOM_RECTS := [
	[-8.75, 2.125, -7.25, -0.125],   # 0 bedroom
	[-8.75, 2.125, 0.125, 7.25],     # 1 living room
	[2.375, 8.75, -7.25, -1.55],     # 2 kitchen
	[2.375, 8.75, -1.3, 3.15],       # 3 hall / laundry
	[2.375, 8.75, 3.4, 7.25],        # 4 bathroom
	[9.0, 16.75, -3.25, 7.25],       # 5 garage
]
# door index (order of _make_doors) -> the two rooms it joins (-1 = outside)
const DOOR_LINKS := [[-1, 1], [1, 3], [3, 5], [0, 1], [2, 3], [3, 4], [5, -1]]
const FOG_HIDDEN := 0.96
const FOG_MEMORY := 0.5
const CUT_HEIGHT := 0.4      # interior walls drop to this fraction of their height inside
var _fog: Array = []           # per room: {"mat": StandardMaterial3D, "a": float}
var _visited := {}
var _cur_room := -1
var _room_nodes: Array = []    # per room: furniture nodes
var _cut_walls: Array = []     # interior wall boxes lowered as a cutaway
var _cut := 1.0

var _menu: PanelContainer
var _menu_title: Label
var _btn_open: Button
var _btn_close: Button
var _btn_lock: Button
var _menu_door := -1
var _btn_fx_a: Button
var _btn_fx_b: Button
var _fixtures: Array = []      # tappable things that are not doors: the bathtub (shower)
var _menu_fx := -1
var _fx_hover := -1
var _showering := false
const FX_REACH := 2.8
var _hover := -1               # door under the finger (white outline)
var _hover_t := 0.0
var _outline: ShaderMaterial
var _toast: Label
var _toast_t := 0.0


func _ready() -> void:
	_body = StaticBody3D.new()
	add_child(_body)
	props = PropsScript.new()
	add_child(props)
	props.setup()

	var siding := _tex_siding()
	var paper := _tex_wallpaper()
	var ply := _tex_plywood()
	for k in _side_normals:
		_side_mats[k] = _tmat(siding, 1.0 / 2.6)
		_skin_mats[k] = _tmat(paper, 1.0 / 2.6)
		_gskin_mats[k] = _tmat(ply, 1.0 / 2.6)
	_inner_mat = _tmat(paper, 1.0 / 2.6)
	_roof_mat = _tmat(_tex_shingle(), 1.0 / 1.6)
	_glass = _mat(Color(0.55, 0.75, 0.9, 0.3), true)
	_glass.albedo_color.a = 0.3

	_make_floor()
	_make_garage_floor()

	var sk: Dictionary = _skin_mats
	var gk: Dictionary = _gskin_mats
	# ---- exterior walls: [gap start, gap end, "door" / "garage" / window variant A, B, C]
	_wall(-W / 2.0 - T / 2.0, W / 2.0 + T / 2.0, D / 2.0, true, _side_mats["s"],
		[[-4.95, -3.95, "door"], [-2.05, -0.95, "C"], [5.1, 6.2, "C"]], sk["s"], -1)
	_wall(-W / 2.0 - T / 2.0, W / 2.0 + T / 2.0, -D / 2.0, true, _side_mats["n"],
		[[4.7, 5.8, "C"]], sk["n"], 1)
	_wall(-D / 2.0 + T / 2.0, D / 2.0 - T / 2.0, W / 2.0, false, _side_mats["e"],
		[[-3.35, -2.15, "B"], [0.25, 1.25, "door"]], sk["e"], -1)
	_wall(-D / 2.0 + T / 2.0, D / 2.0 - T / 2.0, -W / 2.0, false, _side_mats["w"],
		[[-2.8, -1.7, "C"], [2.95, 4.15, "B"]], sk["w"], 1)
	# ---- interior walls (wallpaper on both sides)
	_wall(-D / 2.0 + T / 2.0, D / 2.0 - T / 2.0, PART_X, false, _inner_mat, [[0.8, 1.8, "door"]])   # living | hall + kitchen
	_wall(-W / 2.0 + T / 2.0, PART_X, 0.0, true, _inner_mat, [[-1.8, -0.8, "door"]])               # bedroom | living
	_wall(PART_X, W / 2.0 - T / 2.0, KIT_Z, true, _inner_mat, [[3.8, 4.8, "door"]])                # kitchen | hall
	_wall(PART_X, W / 2.0 - T / 2.0, BATH_Z, true, _inner_mat, [[3.8, 4.8, "door"]])               # hall | bathroom

	# ---- garage walls
	_wall(GX0, GX1 + T / 2.0, GZ1, true, _side_mats["s"], [[GAR_DOOR_X - 2.0, GAR_DOOR_X + 2.0, "garage"]], gk["s"], -1)
	_wall(GX0, GX1 + T / 2.0, GZ0, true, _side_mats["n"], [], gk["n"], 1)
	_wall(GZ0 - T / 2.0, GZ1 - T / 2.0, GX1, false, _side_mats["e"], [[2.05, 2.95, "A"]], gk["e"], -1)

	_make_windows()
	_make_roof()
	_make_porch()
	_make_outline()
	_make_doors()
	_make_menu()
	props.furnish()
	_make_fixtures()
	_make_fog()

	# one invisible light per room (no mesh, so nothing is visible): wide + flat falloff so the
	# whole room is lit, not just the spot under the lamp
	for l in [[Vector3(-3.3, 2.4, -3.7), 10.5], [Vector3(-3.3, 2.4, 3.7), 10.5], [Vector3(5.55, 2.4, -4.4), 8.5],
			[Vector3(5.55, 2.4, 0.9), 7.5], [Vector3(5.55, 2.4, 5.3), 7.5], [Vector3(12.875, 2.4, 2.0), 10.5]]:
		_lamps.append(_make_lamp(l[0], l[1]))


func _fog_tex() -> ImageTexture:
	# soft-edged square: opaque in the middle, feathered to transparent at the border
	var n := 64
	var img := Image.create(n, n, false, Image.FORMAT_RGBA8)
	for y in n:
		for x in n:
			var e := minf(minf(x, n - 1 - x), minf(y, n - 1 - y)) / 10.0
			img.set_pixel(x, y, Color(1, 1, 1, clampf(e, 0.0, 1.0)))
	return ImageTexture.create_from_image(img)


func _make_fog() -> void:
	var tex := _fog_tex()
	for r in ROOM_RECTS:
		var m := StandardMaterial3D.new()
		m.albedo_color = Color(0.02, 0.02, 0.03, 0.0)
		m.albedo_texture = tex
		m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		m.render_priority = 5
		var qm := PlaneMesh.new()
		qm.size = Vector2(r[1] - r[0] + 0.5, r[3] - r[2] + 0.5)
		qm.material = m
		var mi := MeshInstance3D.new()
		mi.mesh = qm
		mi.position = Vector3((r[0] + r[1]) * 0.5, 0.07, (r[2] + r[3]) * 0.5)
		mi.visible = false
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(mi)
		_fog.append({"mat": m, "mi": mi, "a": 0.0})
	# group the furniture by room so unseen rooms can hide their contents
	for i in ROOM_RECTS.size():
		_room_nodes.append([])
	for c in props.get_children():
		if c is Node3D:
			var ri := _room_at((c as Node3D).position)
			if ri >= 0:
				_room_nodes[ri].append(c)


func _room_at(p: Vector3) -> int:
	for i in ROOM_RECTS.size():
		var r: Array = ROOM_RECTS[i]
		if p.x >= r[0] - 0.15 and p.x <= r[1] + 0.15 and p.z >= r[2] - 0.15 and p.z <= r[3] + 0.15:
			return i
	return -1


func _update_fog(delta: float, active: bool, p: Vector3) -> void:
	var cur := _room_at(p) if active else -1
	if cur >= 0:
		_visited[cur] = true
	_cur_room = cur
	var seen := {}
	if cur >= 0:
		seen[cur] = true
		for i in _doors.size():
			var d: Dictionary = _doors[i]
			var frac: float = float(d["angle"]) / float(d["max"]) if d["kind"] == "swing" else float(d["angle"])
			if frac < 0.25:
				continue
			var l: Array = DOOR_LINKS[i]
			if l[0] == cur and l[1] >= 0:
				seen[l[1]] = true
			elif l[1] == cur and l[0] >= 0:
				seen[l[0]] = true
	var k := clampf(6.0 * delta, 0.0, 1.0)
	for i in _fog.size():
		var f: Dictionary = _fog[i]
		var target := 0.0
		if active and not seen.has(i):
			target = FOG_MEMORY if _visited.has(i) else FOG_HIDDEN
		f["a"] = lerpf(float(f["a"]), target, k)
		(f["mat"] as StandardMaterial3D).albedo_color.a = f["a"]
		(f["mi"] as MeshInstance3D).visible = float(f["a"]) > 0.01
		var show_items: bool = (not active) or seen.has(i) or _visited.has(i)
		var alive: Array = []
		for n in _room_nodes[i]:
			if not is_instance_valid(n):
				continue       # picked-up items are freed: drop them from the list
			alive.append(n)
			var nd := n as Node3D
			if nd.visible != show_items:
				nd.visible = show_items
		if alive.size() != _room_nodes[i].size():
			_room_nodes[i] = alive


func _make_lamp(pos: Vector3, rng: float) -> OmniLight3D:
	var l := OmniLight3D.new()
	l.position = pos
	l.omni_range = rng
	l.light_energy = 1.3
	l.omni_attenuation = 0.25
	l.light_color = Color(1.0, 0.82, 0.55)
	l.shadow_enabled = false
	add_child(l)
	return l


## sets a fading material's alpha; fully opaque materials leave the alpha pass, which removes
## the depth-sorting flicker between walls, windows and doors
func _set_a(m: StandardMaterial3D, a: float) -> void:
	if a >= 0.99:
		a = 1.0
	m.albedo_color.a = a
	var mode := BaseMaterial3D.TRANSPARENCY_DISABLED if a >= 1.0 else BaseMaterial3D.TRANSPARENCY_ALPHA
	if m.transparency != mode:
		m.transparency = mode


func _mat(col: Color, alpha: bool = false) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = col
	m.roughness = 0.9
	if alpha:
		m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	return m


## textured material mapped in world space (per_m = texture repeats per metre), keeps alpha fading
func _tmat(tex: Texture2D, per_m: float, alpha: bool = true) -> StandardMaterial3D:
	var m := _mat(Color.WHITE, alpha)
	m.albedo_texture = tex
	m.uv1_triplanar = true
	m.uv1_world_triplanar = true
	m.uv1_scale = Vector3(per_m, per_m, per_m)
	m.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST_WITH_MIPMAPS
	return m


# ---- procedural textures (small, pixelated, grimy) ------------------------------------------
func _noise(v: float) -> float:
	return randf_range(-v, v)


func _tex_siding() -> ImageTexture:
	# weathered horizontal clapboard, dirtier towards the ground (bottom of the image = y 0)
	var img := Image.create(64, 64, false, Image.FORMAT_RGB8)
	for y in 64:
		var board := y / 8
		var tone := 0.0 if board % 2 == 0 else -0.03
		var dirt := clampf((y - 44) / 20.0, 0.0, 1.0) * 0.18
		for x in 64:
			var base := Color(0.66, 0.64, 0.55)
			if y % 8 == 7:
				base = base.darkened(0.45)
			elif y % 8 == 0:
				base = base.lightened(0.06)
			var n := _noise(0.035)
			var c := Color(base.r + tone + n, base.g + tone + n, base.b + tone + n)
			c = c.darkened(dirt)
			if (x * 7 + board * 13) % 41 == 0:
				c = c.darkened(0.12)      # nail / stain streaks
			img.set_pixel(x, y, c)
	return ImageTexture.create_from_image(img)


func _tex_wallpaper() -> ImageTexture:
	# faded striped wallpaper above a dark wood wainscot with a rail (bottom = y 0)
	var img := Image.create(64, 64, false, Image.FORMAT_RGB8)
	for y in 64:
		for x in 64:
			var c: Color
			if y >= 58:
				c = Color(0.2, 0.15, 0.11)                          # baseboard
			elif y >= 52:
				c = Color(0.36, 0.25, 0.16) if x % 16 != 0 else Color(0.22, 0.15, 0.1)
			elif y >= 50:
				c = Color(0.42, 0.3, 0.19)                          # rail
			elif y >= 48:
				c = Color(0.25, 0.17, 0.11)
			else:
				c = Color(0.62, 0.56, 0.4) if (x / 4) % 2 == 0 else Color(0.57, 0.5, 0.36)
				var stain := clampf((y - 30) / 18.0, 0.0, 1.0) * 0.1
				c = c.darkened(stain)
			var n := _noise(0.03)
			img.set_pixel(x, y, Color(c.r + n, c.g + n, c.b + n))
	return ImageTexture.create_from_image(img)


func _tex_plywood() -> ImageTexture:
	var img := Image.create(32, 32, false, Image.FORMAT_RGB8)
	for y in 32:
		for x in 32:
			var base := Color(0.46, 0.38, 0.27)
			if x % 16 == 0 or y % 16 == 0:
				base = base.darkened(0.4)
			var n := _noise(0.04)
			img.set_pixel(x, y, Color(base.r + n, base.g + n, base.b + n))
	return ImageTexture.create_from_image(img)


func _tex_shingle() -> ImageTexture:
	var img := Image.create(32, 32, false, Image.FORMAT_RGB8)
	for y in 32:
		var row := y / 4
		for x in 32:
			var base := Color(0.3, 0.17, 0.14) if (x + row * 5) % 8 < 7 else Color(0.14, 0.09, 0.08)
			if y % 4 == 3:
				base = base.darkened(0.4)
			var n := _noise(0.04)
			img.set_pixel(x, y, Color(base.r + n, base.g + n, base.b + n))
	return ImageTexture.create_from_image(img)


func _tex_tile(a: Color, b: Color, grout: Color) -> ImageTexture:
	var img := Image.create(32, 32, false, Image.FORMAT_RGB8)
	for y in 32:
		for x in 32:
			var c := a if ((x / 16) + (y / 16)) % 2 == 0 else b
			if x % 16 == 0 or y % 16 == 0:
				c = grout
			var n := _noise(0.025)
			img.set_pixel(x, y, Color(c.r + n, c.g + n, c.b + n))
	return ImageTexture.create_from_image(img)


func _tex_concrete() -> ImageTexture:
	var img := Image.create(64, 64, false, Image.FORMAT_RGB8)
	for y in 64:
		for x in 64:
			var v := 0.46 + _noise(0.04)
			if x == 0 or y == 0:
				v -= 0.12
			img.set_pixel(x, y, Color(v, v, v * 1.02))
	return ImageTexture.create_from_image(img)


func _tex_deck() -> ImageTexture:
	var img := Image.create(32, 32, false, Image.FORMAT_RGB8)
	for y in 32:
		for x in 32:
			var base := Color(0.4, 0.33, 0.25) if (x / 8) % 2 == 0 else Color(0.36, 0.29, 0.22)
			if x % 8 == 0:
				base = base.darkened(0.45)
			var n := _noise(0.04)
			img.set_pixel(x, y, Color(base.r + n, base.g + n, base.b + n))
	return ImageTexture.create_from_image(img)


## visual box (+ collision when collide = true), positions are local to the house
func _box(center: Vector3, size: Vector3, mat: Material, collide: bool = true, mesh: bool = true) -> void:
	if mesh:
		var bm := BoxMesh.new()
		bm.size = size
		bm.material = mat
		var mi := MeshInstance3D.new()
		mi.mesh = bm
		mi.position = center
		add_child(mi)
		if mat == _inner_mat and size.y > 0.3:
			_cut_walls.append({"mi": mi, "y0": center.y - size.y * 0.5, "h": size.y})
	if collide:
		var cs := CollisionShape3D.new()
		var sh := BoxShape3D.new()
		sh.size = size
		cs.shape = sh
		cs.position = center
		_body.add_child(cs)


## a wall piece spanning s0..s1 along the wall axis and y0..y1 in height.
## skin != null adds a thin interior layer on the side given by inward (-1 / +1).
func _piece(s0: float, s1: float, y0: float, y1: float, fixed: float, along_x: bool,
		mat: Material, collide: bool = true, thick: float = T, mesh: bool = true,
		skin: Material = null, inward: int = 0) -> void:
	if s1 - s0 < 0.01 or y1 - y0 < 0.01:
		return
	var mid := (s0 + s1) * 0.5
	var ym := (y0 + y1) * 0.5
	var c := Vector3(mid, ym, fixed) if along_x else Vector3(fixed, ym, mid)
	var sz := Vector3(s1 - s0, y1 - y0, thick) if along_x else Vector3(thick, y1 - y0, s1 - s0)
	_box(c, sz, mat, collide, mesh)
	if skin != null and mesh and inward != 0:
		var off := float(inward) * (thick * 0.5 + SKIN * 0.5)
		var c2 := Vector3(mid, ym, fixed + off) if along_x else Vector3(fixed + off, ym, mid)
		var sz2 := Vector3(s1 - s0, y1 - y0, SKIN) if along_x else Vector3(SKIN, y1 - y0, s1 - s0)
		_box(c2, sz2, skin, false)


func _wall(a0: float, a1: float, fixed: float, along_x: bool, mat: Material, gaps: Array,
		skin: Material = null, inward: int = 0) -> void:
	var cur := a0
	for g in gaps:
		_piece(cur, g[0], 0.0, H, fixed, along_x, mat, true, T, true, skin, inward)
		if g[2] == "door":
			_piece(g[0], g[1], 2.1, H, fixed, along_x, mat, true, T, true, skin, inward)      # lintel only
		elif g[2] == "garage":
			_piece(g[0], g[1], 2.4, H, fixed, along_x, mat, true, T, true, skin, inward)      # lintel above the big door
		else:
			var y0 := 0.9
			var y1 := 2.0
			if g[2] == "A" or g[2] == "B":
				y0 = 0.7
				y1 = 2.1
			_piece(g[0], g[1], 0.0, y0, fixed, along_x, mat, true, T, true, skin, inward)     # sill
			_piece(g[0], g[1], y1, H, fixed, along_x, mat, true, T, true, skin, inward)       # header
			if props.has_models() and g[2] != "window":
				_piece(g[0], g[1], y0, y1, fixed, along_x, mat, true, T, false)               # blocks movement
				_wins.append({"g0": g[0], "g1": g[1], "y0": y0, "y1": y1, "fixed": fixed,
					"x": along_x, "v": g[2], "mat": mat})
			else:
				_piece(g[0], g[1], y0, y1, fixed, along_x, _glass, false, T * 0.25)           # glass
				_piece(g[0], g[1], y0, y1, fixed, along_x, mat, true, T, false)
		cur = g[1]
	_piece(cur, a1, 0.0, H, fixed, along_x, mat, true, T, true, skin, inward)


func _make_windows() -> void:
	for w in _wins:
		var g0: float = w["g0"]
		var g1: float = w["g1"]
		var y0: float = w["y0"]
		var y1: float = w["y1"]
		var fixed: float = w["fixed"]
		var along_x: bool = w["x"]
		var mid := (g0 + g1) * 0.5
		var ym := (y0 + y1) * 0.5
		var size := Vector3(g1 - g0, y1 - y0, 0.14) if along_x else Vector3(0.14, y1 - y0, g1 - g0)
		var center := Vector3(mid, ym, fixed) if along_x else Vector3(fixed, ym, mid)
		var n: Node3D = props.fit_box("window_" + String(w["v"]).to_lower(), size, center, not along_x, w["mat"])
		if n != null:
			add_child(n)


func _make_doors() -> void:
	var wood := _mat(Color(0.34, 0.21, 0.11), true)
	# front door (south wall): hinge on the west edge of the opening, swings inward (-z)
	_add_door("swing", "Front door", Vector3(-4.95, 0.0, D / 2.0), Vector3(1.0, 2.1, 0.1), Vector3(0.5, 1.05, 0.0),
		90.0, _side_mats["s"], Vector3(-4.45, 1.0, D / 2.0), wood, "door_a")
	_add_door("swing", "Door", Vector3(PART_X, 0.0, 0.8), Vector3(0.1, 2.1, 1.0), Vector3(0.0, 1.05, 0.5),
		-90.0, _inner_mat, Vector3(PART_X, 1.0, 1.3), wood, "door_b")
	_add_door("swing", "Garage entrance", Vector3(W / 2.0, 0.0, 0.25), Vector3(0.1, 2.1, 1.0), Vector3(0.0, 1.05, 0.5),
		-90.0, _inner_mat, Vector3(W / 2.0, 1.0, 0.75), wood, "door_c")
	_add_door("swing", "Bedroom door", Vector3(-1.8, 0.0, 0.0), Vector3(1.0, 2.1, 0.1), Vector3(0.5, 1.05, 0.0),
		90.0, _inner_mat, Vector3(-1.3, 1.0, 0.0), wood, "door_b")
	_add_door("swing", "Kitchen door", Vector3(3.8, 0.0, KIT_Z), Vector3(1.0, 2.1, 0.1), Vector3(0.5, 1.05, 0.0),
		90.0, _inner_mat, Vector3(4.3, 1.0, KIT_Z), wood, "door_c")
	_add_door("swing", "Bathroom door", Vector3(3.8, 0.0, BATH_Z), Vector3(1.0, 2.1, 0.1), Vector3(0.5, 1.05, 0.0),
		-90.0, _inner_mat, Vector3(4.3, 1.0, BATH_Z), wood, "door_a")
	var metal := _mat(Color(0.74, 0.76, 0.8), true)
	var img := Image.create(8, 32, false, Image.FORMAT_RGB8)
	for y in 32:
		for x in 8:
			var c := Color(0.82, 0.84, 0.86) if y % 4 != 0 else Color(0.5, 0.52, 0.56)
			img.set_pixel(x, y, c)
	metal.albedo_texture = ImageTexture.create_from_image(img)
	metal.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST
	_add_door("roll", "Garage door", Vector3(GAR_DOOR_X, 2.4, GZ1), Vector3(4.0, 2.4, 0.1), Vector3(0.0, -1.2, 0.0),
		0.0, _side_mats["s"], Vector3(GAR_DOOR_X, 1.2, GZ1), metal)


func _add_door(kind: String, title: String, pivot: Vector3, size: Vector3, offset: Vector3, open_deg: float,
		alpha_src: StandardMaterial3D, center: Vector3, mat: StandardMaterial3D, model: String = "") -> void:
	var body := StaticBody3D.new()
	body.position = pivot
	add_child(body)
	var bm := BoxMesh.new()
	bm.size = size
	bm.material = mat
	var mi := MeshInstance3D.new()
	mi.mesh = bm
	mi.position = offset
	body.add_child(mi)
	var has_model := false
	if kind == "swing" and model != "" and props.has_models():
		var rot := size.z > size.x
		var fs := Vector3(size.x, size.y, 0.12) if not rot else Vector3(0.12, size.y, size.z)
		var interior: bool = alpha_src == _inner_mat
		var dm: Node3D = props.fit_box(model, fs, offset, rot, null if interior else alpha_src)
		if dm != null:
			body.add_child(dm)
			if interior:
				_brighten(dm)
			mi.visible = false
			has_model = true
	if kind == "swing" and not has_model:
		var knob := MeshInstance3D.new()
		var km := SphereMesh.new()
		km.radius = 0.07
		km.height = 0.14
		km.material = _mat(Color(0.8, 0.65, 0.2))
		knob.mesh = km
		knob.position = offset + Vector3(size.x * 0.4 if size.x > size.z else 0.0, -0.05,
			size.z * 0.4 if size.z > size.x else 0.0)
		body.add_child(knob)
	var cs := CollisionShape3D.new()
	var sh := BoxShape3D.new()
	sh.size = size
	cs.shape = sh
	cs.position = offset
	body.add_child(cs)
	var meshes: Array = []
	_collect_meshes(body, meshes)
	var frame := _make_frame(size, offset)
	body.add_child(frame)
	_doors.append({"frame": frame, "meshes": meshes, "interior": alpha_src == _inner_mat, "kind": kind, "title": title, "body": body, "vis": mi, "cs": cs, "open": false, "locked": false,
		"angle": 0.0, "max": deg_to_rad(open_deg), "alpha_src": alpha_src, "mat": mat, "center": center,
		"off_y": offset.y})


# ---- door highlight ---------------------------------------------------------------------
func _brighten(n: Node) -> void:
	if n is MeshInstance3D and (n as MeshInstance3D).mesh != null:
		var mi := n as MeshInstance3D
		for i in mi.mesh.get_surface_count():
			var base := mi.mesh.surface_get_material(i)
			if base is StandardMaterial3D:
				var d: StandardMaterial3D = (base as StandardMaterial3D).duplicate()
				d.albedo_color = Color(0.8, 0.55, 0.32, 1.0)
				mi.set_surface_override_material(i, d)
	for c in n.get_children():
		_brighten(c)


func _collect_meshes(n: Node, acc: Array) -> void:
	if n is MeshInstance3D:
		acc.append(n)
	for c in n.get_children():
		_collect_meshes(c, acc)


func _make_outline() -> void:
	_outline = ShaderMaterial.new()    # kept only so older references stay valid


## clean white rectangular frame around the door (4 thin bars), hidden until hovered
func _make_frame(size: Vector3, offset: Vector3) -> Node3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = Color.WHITE
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.render_priority = 4
	var root := Node3D.new()
	root.position = offset
	root.visible = false
	var along_x: bool = size.x > size.z
	var w := size.x if along_x else size.z       # door width
	var h := size.y
	var t := 0.05                                 # bar thickness
	var dp := 0.18                                # depth: pokes out of both faces
	var bars := [
		[Vector2(0.0, h * 0.5 + t * 0.5), Vector2(w + t * 2.0, t)],     # top
		[Vector2(0.0, -h * 0.5 - t * 0.5), Vector2(w + t * 2.0, t)],    # bottom
		[Vector2(-w * 0.5 - t * 0.5, 0.0), Vector2(t, h)],              # left
		[Vector2(w * 0.5 + t * 0.5, 0.0), Vector2(t, h)],               # right
	]
	for bdef in bars:
		var bm := BoxMesh.new()
		bm.size = Vector3(bdef[1].x, bdef[1].y, dp) if along_x else Vector3(dp, bdef[1].y, bdef[1].x)
		bm.material = m
		var mi := MeshInstance3D.new()
		mi.mesh = bm
		mi.position = Vector3(bdef[0].x, bdef[0].y, 0.0) if along_x else Vector3(0.0, bdef[0].y, bdef[0].x)
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		root.add_child(mi)
	return root


func _set_hover(i: int) -> void:
	if i == _hover:
		return
	if _hover >= 0:
		(_doors[_hover]["frame"] as Node3D).visible = false
	_hover = i
	if i >= 0:
		(_doors[i]["frame"] as Node3D).visible = true


func _door_at(pos: Vector2, radius: float) -> int:
	var cam := get_viewport().get_camera_3d()
	if cam == null:
		return -1
	var best := -1
	var bd := radius
	for i in _doors.size():
		var c: Vector3 = to_global(_doors[i]["center"])
		if cam.is_position_behind(c):
			continue
		var d := cam.unproject_position(c).distance_to(pos)
		if d < bd:
			bd = d
			best = i
	return best


# ---- door state ------------------------------------------------------------------------
func door_open(i: int) -> bool:
	if _doors[i]["locked"]:
		_say("%s is locked" % _doors[i]["title"])
		return false
	_doors[i]["open"] = true
	return true


func door_close(i: int) -> void:
	_doors[i]["open"] = false


func door_toggle_lock(i: int) -> void:
	var d: Dictionary = _doors[i]
	if d["locked"]:
		d["locked"] = false
		_say("%s unlocked" % d["title"])
	else:
		d["open"] = false          # a door has to be shut to be locked
		d["locked"] = true
		_say("%s locked" % d["title"])


func set_all_doors(open: bool) -> void:
	for d in _doors:
		if open:
			d["locked"] = false
		d["open"] = open


func _update_doors(delta: float) -> void:
	var k := clampf(7.0 * delta, 0.0, 1.0)
	for d in _doors:
		var target: float = 1.0 if d["open"] else 0.0
		if d["kind"] == "swing":
			var tgt: float = d["max"] if d["open"] else 0.0
			d["angle"] = lerpf(d["angle"], tgt, k)
			(d["body"] as Node3D).rotation.y = d["angle"]
		else:
			d["angle"] = lerpf(d["angle"], target, k * 0.6)      # rolls up slower
			var sy: float = lerpf(1.0, 0.04, d["angle"])
			var vis: Node3D = d["vis"]
			vis.scale.y = sy
			vis.position.y = float(d["off_y"]) * sy
			(d["cs"] as CollisionShape3D).disabled = d["angle"] > 0.25
		var a: float = 1.0 if d["interior"] else (d["alpha_src"] as StandardMaterial3D).albedo_color.a
		(d["mat"] as StandardMaterial3D).albedo_color.a = a


# ---- tap menu ---------------------------------------------------------------------------
func _make_menu() -> void:
	var layer := CanvasLayer.new()
	layer.layer = 6
	add_child(layer)
	_menu = PanelContainer.new()
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.1, 0.1, 0.1, 0.94)
	sb.set_corner_radius_all(0)
	sb.set_content_margin_all(3)
	sb.set_border_width_all(1)
	sb.border_color = Color(0.32, 0.32, 0.32, 1.0)
	_menu.add_theme_stylebox_override("panel", sb)
	_menu.visible = false
	layer.add_child(_menu)
	var vb := VBoxContainer.new()
	vb.add_theme_constant_override("separation", 0)
	_menu.add_child(vb)
	_menu_title = Label.new()
	_menu_title.add_theme_font_size_override("font_size", 22)
	_menu_title.visible = false          # the Zomboid menu has no title row
	vb.add_child(_menu_title)
	_btn_open = _menu_button("Open", vb)
	_btn_close = _menu_button("Close", vb)
	_btn_lock = _menu_button("Lock", vb)
	_btn_open.pressed.connect(func(): _menu_do(0))
	_btn_close.pressed.connect(func(): _menu_do(1))
	_btn_lock.pressed.connect(func(): _menu_do(2))
	_btn_fx_a = _menu_button("Take a Shower", vb)
	_btn_fx_b = _menu_button("Drink Water", vb)
	_btn_fx_a.visible = false
	_btn_fx_b.visible = false
	_btn_fx_a.pressed.connect(func(): _menu_do(3))
	_btn_fx_b.pressed.connect(func(): _menu_do(4))

	_toast = Label.new()
	_toast.add_theme_font_size_override("font_size", 28)
	_toast.add_theme_color_override("font_outline_color", Color(0, 0, 0))
	_toast.add_theme_constant_override("outline_size", 8)
	_toast.set_anchors_preset(Control.PRESET_CENTER_TOP)
	_toast.offset_left = -300.0
	_toast.offset_right = 300.0
	_toast.offset_top = 90.0
	_toast.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_toast.visible = false
	layer.add_child(_toast)


func _menu_button(text: String, parent: Node) -> Button:
	var b := Button.new()
	b.text = text
	b.alignment = HORIZONTAL_ALIGNMENT_LEFT
	b.focus_mode = Control.FOCUS_NONE
	b.custom_minimum_size = Vector2(300, 54)
	b.add_theme_font_size_override("font_size", 24)
	var none := StyleBoxFlat.new()
	none.bg_color = Color(0, 0, 0, 0)
	none.set_content_margin_all(0)
	none.content_margin_left = 14.0
	none.content_margin_right = 14.0
	var hi := none.duplicate() as StyleBoxFlat
	hi.bg_color = Color(0.42, 0.42, 0.42, 0.95)         # grey highlight row
	b.add_theme_stylebox_override("normal", none)
	b.add_theme_stylebox_override("disabled", none)
	b.add_theme_stylebox_override("focus", none)
	b.add_theme_stylebox_override("hover", hi)
	b.add_theme_stylebox_override("pressed", hi)
	b.add_theme_color_override("font_color", Color(0.82, 0.82, 0.82))
	b.add_theme_color_override("font_hover_color", Color.WHITE)
	b.add_theme_color_override("font_pressed_color", Color.WHITE)
	b.add_theme_color_override("font_disabled_color", Color(0.42, 0.42, 0.42))
	parent.add_child(b)
	return b


func _say(t: String) -> void:
	_toast.text = t
	_toast.visible = true
	_toast_t = 1.8


func _menu_do(action: int) -> void:
	if action >= 3:
		_fx_do(action)
		return
	var i := _menu_door
	if i < 0:
		return
	match action:
		0:
			if door_open(i):
				_say("%s opened" % _doors[i]["title"])
		1:
			door_close(i)
			_say("%s closed" % _doors[i]["title"])
		2:
			door_toggle_lock(i)
	_menu.visible = false
	_menu_door = -1


func _show_menu(i: int, at: Vector2) -> void:
	_menu_door = i
	_menu_fx = -1
	for b in [_btn_open, _btn_close, _btn_lock]:
		b.visible = true
	_btn_fx_a.visible = false
	_btn_fx_b.visible = false
	var d: Dictionary = _doors[i]
	_menu_title.text = "%s%s" % [d["title"], "  (locked)" if d["locked"] else ""]
	var noun := "Garage Door" if d["kind"] == "roll" else "Door"
	_btn_open.text = "Open " + noun
	_btn_close.text = "Close " + noun
	_btn_open.disabled = d["open"] or d["locked"]
	_btn_close.disabled = not d["open"]
	_btn_lock.text = ("Unlock " if d["locked"] else "Lock ") + noun
	_menu.visible = true
	var sz := _menu.get_combined_minimum_size()
	var vp := get_viewport().get_visible_rect().size
	_menu.position = Vector2(clampf(at.x + 30.0, 10.0, vp.x - sz.x - 10.0), clampf(at.y - sz.y * 0.5, 10.0, vp.y - sz.y - 10.0))


func _make_fixtures() -> void:
	var b: Node3D = props.bath_node
	if b == null:
		return
	var sz: Vector3 = b.get_meta("size")
	var wsz := Vector3(sz.z, sz.y, sz.x) if absf(sin(b.rotation.y)) > 0.7 else sz
	var center := to_local(b.global_position) + Vector3(0.0, sz.y * 0.5, 0.0)
	var fr := _make_frame(wsz, center)
	add_child(fr)
	_fixtures.append({"title": "Bathtub", "center": center, "frame": fr, "kind": "shower"})


func _set_fx_hover(i: int) -> void:
	if i == _fx_hover:
		return
	if _fx_hover >= 0:
		(_fixtures[_fx_hover]["frame"] as Node3D).visible = false
	_fx_hover = i
	if i >= 0:
		(_fixtures[i]["frame"] as Node3D).visible = true


## closest door or fixture to a screen position -> [is_fixture, index] (index -1 = nothing)
func _pick(pos: Vector2, radius: float) -> Array:
	var cam := get_viewport().get_camera_3d()
	var best: Array = [false, -1]
	if cam == null:
		return best
	var bd := radius
	for i in _doors.size():
		var c: Vector3 = to_global(_doors[i]["center"])
		if cam.is_position_behind(c):
			continue
		var d := cam.unproject_position(c).distance_to(pos)
		if d < bd:
			bd = d
			best = [false, i]
	for i in _fixtures.size():
		var c: Vector3 = to_global(_fixtures[i]["center"])
		if cam.is_position_behind(c):
			continue
		var d := cam.unproject_position(c).distance_to(pos)
		if d < bd:
			bd = d
			best = [true, i]
	return best


func _show_fx_menu(i: int, at: Vector2) -> void:
	_menu_fx = i
	_menu_door = -1
	for b in [_btn_open, _btn_close, _btn_lock]:
		b.visible = false
	_btn_fx_a.visible = true
	_btn_fx_b.visible = true
	_btn_fx_b.disabled = main.player.thirst >= 99.0
	_menu.visible = true
	var sz := _menu.get_combined_minimum_size()
	var vp := get_viewport().get_visible_rect().size
	_menu.position = Vector2(clampf(at.x + 30.0, 10.0, vp.x - sz.x - 10.0), clampf(at.y - sz.y * 0.5, 10.0, vp.y - sz.y - 10.0))


func _fx_do(action: int) -> void:
	if main != null and main.player != null and _menu_fx >= 0:
		if action == 3:
			main.player.start_shower(5.0)
			_showering = true
			_say("Taking a shower... (move to stop)")
		else:
			main.player.drink(25.0)
			_say("You drink some water")
	_menu.visible = false
	_menu_fx = -1


## tap on a door (screen position closest to a door's centre) -> open the menu next to it
func _input(event: InputEvent) -> void:
	if main != null and main.inventory != null and (event is InputEventScreenTouch or event is InputEventScreenDrag) \
			and main.inventory.pickup_at(event.position) >= 0:
		_set_hover(-1)     # an item is under the finger, not a door
		_set_fx_hover(-1)
		return
	if main != null and main.player != null and not main.driving:
		if event is InputEventScreenDrag or event is InputEventMouseMotion \
				or (event is InputEventScreenTouch and event.pressed):
			var hk := _pick(event.position, TAP_RADIUS * 0.8)
			_set_hover(-1 if hk[0] else hk[1])
			_set_fx_hover(hk[1] if hk[0] else -1)
			_hover_t = 0.6
		elif event is InputEventScreenTouch and not event.pressed:
			_hover_t = 0.35      # keep the outline a moment after the finger lifts
	if not (event is InputEventScreenTouch and event.pressed):
		return
	if main == null or main.player == null or main.driving or main.player.dead:
		return
	var pos: Vector2 = event.position
	if _menu.visible:
		if _menu.get_global_rect().has_point(pos):
			return
		_menu.visible = false
		_menu_door = -1
		_menu_fx = -1
	var pk := _pick(pos, TAP_RADIUS)
	if pk[1] < 0:
		return
	var pp: Vector3 = main.player.global_position
	if pk[0]:
		var fc: Vector3 = to_global(_fixtures[pk[1]]["center"])
		if Vector2(fc.x - pp.x, fc.z - pp.z).length() > FX_REACH:
			_say("Get closer to the bathtub")
			return
		_show_fx_menu(pk[1], pos)
		return
	var best: int = pk[1]
	var pc: Vector3 = to_global(_doors[best]["center"])
	if Vector2(pc.x - pp.x, pc.z - pp.z).length() > REACH:
		_say("Get closer to the door")
		return
	_show_menu(best, pos)


func _make_floor() -> void:
	var img := Image.create(64, 64, false, Image.FORMAT_RGB8)
	for y in 64:
		for x in 64:
			var plank := (y / 8) % 2
			var base := Color(0.4, 0.27, 0.16) if plank == 0 else Color(0.35, 0.23, 0.14)
			if y % 8 == 0 or (x + plank * 16) % 32 == 0:
				base = base.darkened(0.4)
			var n := randf_range(-0.035, 0.035)
			img.set_pixel(x, y, Color(base.r + n, base.g + n, base.b + n))
	var m := StandardMaterial3D.new()
	m.albedo_texture = ImageTexture.create_from_image(img)
	m.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST_WITH_MIPMAPS
	m.uv1_scale = Vector3(W / 2.0, D / 2.0, 1.0)
	m.roughness = 0.85
	_box(Vector3(0, 0.02, 0), Vector3(W, 0.04, D), m, false)
	# kitchen: cream/green tiles, hall: yellowed lino, bathroom: white/blue tiles
	var kt := _tmat(_tex_tile(Color(0.72, 0.7, 0.58), Color(0.5, 0.58, 0.46), Color(0.28, 0.28, 0.24)), 1.5, false)
	var ht := _tmat(_tex_tile(Color(0.55, 0.45, 0.3), Color(0.47, 0.38, 0.25), Color(0.3, 0.24, 0.16)), 1.5, false)
	var bt := _tmat(_tex_tile(Color(0.75, 0.78, 0.78), Color(0.55, 0.64, 0.7), Color(0.4, 0.42, 0.42)), 1.5, false)
	_box(Vector3(5.5625, 0.03, -4.4), Vector3(6.375, 0.04, 5.7), kt, false)
	_box(Vector3(5.5625, 0.03, 0.925), Vector3(6.375, 0.04, 4.45), ht, false)
	_box(Vector3(5.5625, 0.03, 5.325), Vector3(6.375, 0.04, 3.85), bt, false)


func _make_garage_floor() -> void:
	var m := _tmat(_tex_concrete(), 0.5, false)
	_box(Vector3((GX0 + GX1) / 2.0, 0.02, (GZ0 + GZ1) / 2.0), Vector3(GX1 - GX0, 0.04, GZ1 - GZ0), m, false)


func _make_roof() -> void:
	# main house: ridge along x, slopes to the north / south
	var pm := PrismMesh.new()
	pm.size = Vector3(D + 1.2, 3.2, W + 1.2)
	pm.material = _roof_mat
	_roof = MeshInstance3D.new()
	_roof.mesh = pm
	_roof.rotation_degrees.y = 90.0
	_roof.position = Vector3(0.0, H + 1.6 - 0.02, 0.0)
	add_child(_roof)
	# garage: ridge along z
	var pm2 := PrismMesh.new()
	pm2.size = Vector3(GX1 - GX0 + 1.0, 2.2, GZ1 - GZ0 + 1.0)
	pm2.material = _roof_mat
	_roof2 = MeshInstance3D.new()
	_roof2.mesh = pm2
	_roof2.position = Vector3((GX0 + GX1) / 2.0 + 0.2, H + 1.1 - 0.02, (GZ0 + GZ1) / 2.0)
	add_child(_roof2)


func _make_porch() -> void:
	var deck := _tmat(_tex_deck(), 1.0, false)
	var pz := D / 2.0 + 0.9
	var cx := -4.45
	_box(Vector3(cx, 0.04, pz), Vector3(4.4, 0.08, 1.5), deck, false)            # porch floor (walkable)
	_box(Vector3(cx, 0.025, pz + 0.95), Vector3(1.6, 0.05, 0.45), deck, false)   # step (walkable)
	var post := _mat(Color(0.3, 0.24, 0.18))
	for x in [cx - 2.2, cx + 2.2]:
		_box(Vector3(x, 0.8, pz + 0.65), Vector3(0.12, 1.1, 0.12), post, false)      # railing posts
	_box(Vector3(cx - 1.0, 1.05, pz + 0.65), Vector3(2.4, 0.08, 0.08), post, false)   # rails, gap at the steps
	_box(Vector3(cx + 1.1, 1.05, pz + 0.65), Vector3(2.2, 0.08, 0.08), post, false)


func _process(delta: float) -> void:
	if main == null or main.player == null:
		return
	if _toast_t > 0.0:
		_toast_t -= delta
		if _toast_t <= 0.0:
			_toast.visible = false
	if _showering and main.player.shower_t <= 0.0:
		_showering = false
		_say("You feel clean" if main.player.rig.blood < 0.05 else "Shower stopped")
	var p: Vector3 = to_local(main.player.global_position)
	if Vector2(p.x - 4.0, p.z).length() > 40.0:
		player_inside = false
		for l in _lamps:
			(l as OmniLight3D).visible = false
		_menu.visible = false
		_update_fog(delta, false, p)
		return
	var in_house: bool = absf(p.x) < W / 2.0 - 0.2 and absf(p.z) < D / 2.0 - 0.2
	var in_garage: bool = p.x > GX0 + 0.2 and p.x < GX1 - 0.2 and p.z > GZ0 + 0.2 and p.z < GZ1 - 0.2
	var inside: bool = in_house or in_garage
	player_inside = inside
	_update_doors(delta)
	if _hover >= 0 and not (_menu.visible and _menu_door == _hover):
		_hover_t -= delta
		if _hover_t <= 0.0:
			_set_hover(-1)
	if _fx_hover >= 0 and not (_menu.visible and _menu_fx == _fx_hover):
		_hover_t -= delta
		if _hover_t <= 0.0:
			_set_fx_hover(-1)
	_update_fog(delta, inside, p)
	_cut = lerpf(_cut, CUT_HEIGHT if inside else 1.0, clampf(8.0 * delta, 0.0, 1.0))
	for w in _cut_walls:
		var hh: float = w["h"] * _cut
		var wm: MeshInstance3D = w["mi"]
		wm.scale.y = _cut
		wm.position.y = float(w["y0"]) + hh * 0.5
	if _menu.visible and _menu_door >= 0:
		var pc: Vector3 = to_global(_doors[_menu_door]["center"])
		var pp: Vector3 = main.player.global_position
		if Vector2(pc.x - pp.x, pc.z - pp.z).length() > REACH + 2.0 or main.driving:
			_menu.visible = false
	var yaw: float = main.CAM_YAW
	var cam := Vector2(sin(yaw), cos(yaw))
	var k := clampf(8.0 * delta, 0.0, 1.0)
	for key in _side_mats:
		var m: StandardMaterial3D = _side_mats[key]
		var facing: bool = _side_normals[key].dot(cam) > 0.1
		var target := 0.12 if (inside and facing) else 1.0
		var na := lerpf(m.albedo_color.a, target, k)
		_set_a(m, na)
		_set_a(_skin_mats[key] as StandardMaterial3D, m.albedo_color.a)
		_set_a(_gskin_mats[key] as StandardMaterial3D, m.albedo_color.a)
	_set_a(_inner_mat, lerpf(_inner_mat.albedo_color.a, 0.45 if inside else 1.0, k))
	_set_a(_roof_mat, lerpf(_roof_mat.albedo_color.a, 0.0 if inside else 1.0, k))
	var rv: bool = _roof_mat.albedo_color.a > 0.02
	_roof.visible = rv
	_roof2.visible = rv
	props.update_fades()
	# lights are on whenever you are near the house: strong at night, softer by day
	var le: float = 1.6 if main.night else 0.7
	for i in _lamps.size():
		var lamp := _lamps[i] as OmniLight3D
		lamp.light_energy = lerpf(lamp.light_energy, le, k)
		lamp.visible = true
