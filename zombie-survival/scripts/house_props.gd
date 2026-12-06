extends Node3D
## Furniture + decoration for the house, built from the Low Poly Household Items pack
## (res://assets/furniture/*.fbx). Every model of the pack is used somewhere.
##
## All coordinates are local to the house. Models are scaled with one common factor
## (calibrated from the door model so a door is ~2.05 m tall), centred on x/z and put on
## the floor. If a model ends up facing the wrong way in your build, change FRONT_YAW to 180.

const DIR := "res://assets/furniture/"
const H := 2.6
const FRONT_YAW := 0.0

# inner wall faces
const WN := -4.875
const WS := 4.875
const WW := -5.875
const WE := 5.875
const PWE := 1.375     # east face of the west zone (x)
const PEW := 1.625     # west face of the east zone (x)
const MN := -0.125     # bedroom south face (z)
const MS := 0.125      # living-room north face (z)
const KF := -1.125     # kitchen south face (z)
const HN := -0.875     # hall north face (z)
const HS := 2.075      # hall south face (z)
const BN := 2.325      # bathroom north face (z)
const GWX := 6.125     # garage west face (x)
const GEX := 11.875    # garage east face (x)
const GN := -2.875     # garage north face (z)

# height of the main usable surface of some pieces (metres, at the reference scale 0.2)
const TOP := {
	"desk": 0.86, "table_a": 0.8, "rounded_table_a": 0.71, "rounded_table_b": 0.72,
	"rounded_table_c": 0.83, "table_b": 0.36, "table_c": 0.36, "table_d": 0.53,
	"cupboard_a": 0.87, "cupboard_b": 0.88, "cupboard_c": 0.9, "cupboard_d": 0.9,
	"cupboard_e": 0.9, "cupboard_f": 0.9, "cupboard_sink": 0.89, "dishwasher": 0.88,
	"oven": 0.89, "washing_machine": 0.87, "drawer_a": 0.75, "drawer_b": 0.71,
	"fridge_b": 2.0, "shelf_b": 2.14, "shelf_e": 1.58,
}

# ---- enlarged house: the furnishing below is still written in the ORIGINAL (small) house
# coordinates. Every piece is mapped into the matching bigger room, so the furniture keeps its
# size but gets far more space. Pieces standing on/around a table, sofa or desk move with it.
# room: [old x0, old x1, old z0, old z1,  new x0, new x1, new z0, new z1]
const ROOMS := [
	[-5.875, 1.375, -4.875, -0.125, -8.75, 2.125, -7.25, -0.125],   # bedroom
	[-5.875, 1.375, 0.125, 4.875, -8.75, 2.125, 0.125, 7.25],       # living room
	[1.625, 5.875, -4.875, -1.125, 2.375, 8.75, -7.25, -1.55],      # kitchen
	[1.625, 5.875, -0.875, 2.075, 2.375, 8.75, -1.30, 3.15],        # hall / laundry
	[1.625, 5.875, 2.325, 4.875, 2.375, 8.75, 3.40, 7.25],          # bathroom
	[6.125, 11.875, -2.875, 4.875, 9.0, 16.75, -3.25, 7.25],        # garage
]
const HUBS := ["table", "sofa", "desk"]
const HUB_RADIUS := 1.5
const TOP_RADIUS := 1.2
var _pieces: Array = []     # {old: Vector2, disp: Vector2, hub: bool}

var unit := 0.2
var fades: Array = []
const SHOW_PICKUP_MARKS := false   # set true to show the yellow orbs again
var pickups: Array = []     # food / drink lying around (picked up by tapping, see inventory.gd)
var _ok := false
var bath_node: Node3D        # the bathtub (house.gd makes it usable as a shower)


func setup() -> void:
	_ok = ResourceLoader.exists(DIR + "door_a.fbx")
	if not _ok:
		push_warning("House models are not imported yet - open the project once in the Godot editor.")
		return
	var m := _inst("door_a")
	if m != null:
		var bb := _bounds(m)
		if bb.size.y > 0.001:
			unit = 2.05 / bb.size.y
		m.free()


func _room_of(x: float, z: float) -> Array:
	var best: Array = ROOMS[0]
	var bd := 1e9
	for r in ROOMS:
		var dx := maxf(maxf(float(r[0]) - x, x - float(r[1])), 0.0)
		var dz := maxf(maxf(float(r[2]) - z, z - float(r[3])), 0.0)
		var d := dx * dx + dz * dz
		if d < bd:
			bd = d
			best = r
	return best


func _mx(r: Array, x: float) -> float:
	return float(r[4]) + (x - float(r[0])) * (float(r[5]) - float(r[4])) / (float(r[1]) - float(r[0]))


func _mz(r: Array, z: float) -> float:
	return float(r[6]) + (z - float(r[2])) * (float(r[7]) - float(r[6])) / (float(r[3]) - float(r[2]))


func _map(x: float, z: float) -> Vector2:
	var r := _room_of(x, z)
	return Vector2(_mx(r, x), _mz(r, z))


func _is_hub(nm: String) -> bool:
	for h in HUBS:
		if nm.find(h) >= 0:
			return true
	return false


func has_models() -> bool:
	return _ok


func top(nm: String) -> float:
	return float(TOP.get(nm, 0.8)) * unit / 0.2


# ---- model helpers -------------------------------------------------------------------------
func _inst(nm: String) -> Node3D:
	var ps := load(DIR + nm + ".fbx") as PackedScene
	if ps == null:
		push_warning("missing model: " + nm)
		return null
	return ps.instantiate() as Node3D


func _gather(n: Node, xf: Transform3D, acc: Array) -> void:
	var t := xf
	if n is Node3D:
		t = xf * (n as Node3D).transform
	if n is MeshInstance3D and (n as MeshInstance3D).mesh != null:
		acc.append(t * (n as MeshInstance3D).mesh.get_aabb())
	for c in n.get_children():
		_gather(c, t, acc)


func _bounds(root: Node3D) -> AABB:
	var acc: Array = []
	_gather(root, Transform3D.IDENTITY, acc)
	if acc.is_empty():
		return AABB()
	var bb: AABB = acc[0]
	for i in range(1, acc.size()):
		bb = bb.merge(acc[i])
	return bb


## model scaled + centred on x/z + standing on y=0 (holder carries meta "size")
func make(nm: String, mult: float = 1.0, fit_h: float = 0.0) -> Node3D:
	var m := _inst(nm)
	if m == null:
		return null
	var bb := _bounds(m)
	var s := unit * mult
	if fit_h > 0.0 and bb.size.y > 0.0001:
		s = fit_h / bb.size.y
	var holder := Node3D.new()
	holder.add_child(m)
	m.scale = Vector3(s, s, s)
	m.position = Vector3(-(bb.position.x + bb.size.x * 0.5), -bb.position.y,
		-(bb.position.z + bb.size.z * 0.5)) * s
	holder.set_meta("size", bb.size * s)
	return holder


func _finish(h: Node3D, pos: Vector3, yaw: float, collide: bool) -> Node3D:
	add_child(h)
	h.position = pos
	h.rotation_degrees.y = yaw + FRONT_YAW
	var sz: Vector3 = h.get_meta("size")
	if collide and sz.y > 0.25:
		var sb := StaticBody3D.new()
		var cs := CollisionShape3D.new()
		var bs := BoxShape3D.new()
		bs.size = sz
		cs.shape = bs
		cs.position = Vector3(0.0, sz.y * 0.5, 0.0)
		sb.add_child(cs)
		h.add_child(sb)
	return h


## free-standing: pos = centre of the footprint, y = underside, yaw 0 = front towards +z
## (pos is given in the original small-house coordinates; it is mapped into the bigger house)
func place(nm: String, pos: Vector3, yaw: float = 0.0, collide: bool = true,
		mult: float = 1.0, fit_h: float = 0.0) -> Node3D:
	var h := make(nm, mult, fit_h)
	if h == null:
		return null
	var o := Vector2(pos.x, pos.z)
	var disp := Vector2.ZERO
	var anchored := false
	if pos.y > 0.3:
		# standing on a surface or shelf: follows the nearest piece underneath
		var best := TOP_RADIUS
		for p in _pieces:
			var d := o.distance_to(p["old"])
			if d < best:
				best = d
				disp = p["disp"]
				anchored = true
	else:
		# on the floor next to a table / sofa / desk: stays grouped with it
		var best := HUB_RADIUS
		for p in _pieces:
			if p["hub"]:
				var d := o.distance_to(p["old"])
				if d < best:
					best = d
					disp = p["disp"]
					anchored = true
	if not anchored:
		disp = _map(o.x, o.y) - o
	var n := o + disp
	if pos.y <= 0.3:
		_pieces.append({"old": o, "disp": disp, "hub": _is_hub(nm)})
	return _finish(h, Vector3(n.x, pos.y, n.y), yaw, collide)


## back against a wall. wall = side the wall is on ("n" wall to the north ... ), face = inner
## face coordinate of that wall, along = position along the wall (original small-house
## coordinates - mapped into the bigger room, the piece ends up flush against the new wall)
func against(nm: String, wall: String, face: float, along: float, y: float = 0.0,
		collide: bool = true, mult: float = 1.0, gap: float = 0.02) -> Node3D:
	var h := make(nm, mult)
	if h == null:
		return null
	var sz: Vector3 = h.get_meta("size")
	var d := sz.z * 0.5 + gap
	var probe := Vector2.ZERO
	var oc := Vector2.ZERO          # old centre (xz)
	var nf := 0.0
	var na := 0.0
	match wall:
		"n":
			probe = Vector2(along, face + 0.3)
			oc = Vector2(along, face + d)
		"s":
			probe = Vector2(along, face - 0.3)
			oc = Vector2(along, face - d)
		"w":
			probe = Vector2(face + 0.3, along)
			oc = Vector2(face + d, along)
		_:
			probe = Vector2(face - 0.3, along)
			oc = Vector2(face - d, along)
	var r := _room_of(probe.x, probe.y)
	if wall == "n" or wall == "s":
		nf = _mz(r, face)
		na = _mx(r, along)
	else:
		nf = _mx(r, face)
		na = _mz(r, along)
	var node := _against_new(h, wall, nf, na, y, collide, d)
	var nc := Vector2(node.position.x, node.position.z)
	_pieces.append({"old": oc, "disp": nc - oc, "hub": _is_hub(nm)})
	return node


## same, but with coordinates that are already final (no mapping)
func _against_new(h: Node3D, wall: String, face: float, along: float, y: float,
		collide: bool, d: float) -> Node3D:
	match wall:
		"n":
			return _finish(h, Vector3(along, y, face + d), 0.0, collide)
		"s":
			return _finish(h, Vector3(along, y, face - d), 180.0, collide)
		"w":
			return _finish(h, Vector3(face + d, y, along), 90.0, collide)
		_:
			return _finish(h, Vector3(face - d, y, along), 270.0, collide)


func _against_raw(nm: String, wall: String, face: float, along: float, y: float = 0.0,
		collide: bool = true) -> Node3D:
	var h := make(nm, 1.0)
	if h == null:
		return null
	var sz: Vector3 = h.get_meta("size")
	return _against_new(h, wall, face, along, y, collide, sz.z * 0.5 + 0.02)


## hangs from the ceiling
func hang(nm: String, x: float, z: float, mult: float = 1.0) -> Node3D:
	var h := make(nm, mult)
	if h == null:
		return null
	var sz: Vector3 = h.get_meta("size")
	var n := _map(x, z)
	return _finish(h, Vector3(n.x, H - sz.y, n.y), 0.0, false)


## fits a model exactly into a box (doors, windows); fades together with the wall material
func fit_box(nm: String, size: Vector3, center: Vector3, rot: bool, src: StandardMaterial3D) -> Node3D:
	var m := _inst(nm)
	if m == null:
		return null
	var bb := _bounds(m)
	var tgt := Vector3(size.z, size.y, size.x) if rot else size
	var sc := Vector3(tgt.x / maxf(bb.size.x, 0.001), tgt.y / maxf(bb.size.y, 0.001),
		tgt.z / maxf(bb.size.z, 0.001))
	var holder := Node3D.new()
	holder.add_child(m)
	m.scale = sc
	m.position = -(bb.position + bb.size * 0.5) * sc
	holder.position = center
	if rot:
		holder.rotation_degrees.y = 90.0
	if src != null:
		_register_fade(m, src)
	return holder


func _register_fade(n: Node, src: StandardMaterial3D) -> void:
	var list: Array = []
	_collect_mats(n, list)
	fades.append({"mats": list, "src": src})


func _collect_mats(n: Node, list: Array) -> void:
	if n is MeshInstance3D and (n as MeshInstance3D).mesh != null:
		var mi := n as MeshInstance3D
		for i in mi.mesh.get_surface_count():
			var base := mi.mesh.surface_get_material(i)
			if base is StandardMaterial3D:
				var d: StandardMaterial3D = (base as StandardMaterial3D).duplicate()
				d.set_meta("orig_tr", d.transparency)
				d.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
				mi.set_surface_override_material(i, d)
				list.append(d)
	for c in n.get_children():
		_collect_mats(c, list)


func update_fades() -> void:
	for f in fades:
		var a: float = (f["src"] as StandardMaterial3D).albedo_color.a
		if a >= 0.99:
			a = 1.0
		for m in f["mats"]:
			var sm := m as StandardMaterial3D
			sm.albedo_color.a = a
			var orig: int = sm.get_meta("orig_tr", BaseMaterial3D.TRANSPARENCY_ALPHA)
			var mode := BaseMaterial3D.TRANSPARENCY_ALPHA
			if a >= 1.0 and orig == BaseMaterial3D.TRANSPARENCY_DISABLED:
				mode = BaseMaterial3D.TRANSPARENCY_DISABLED
			if sm.transparency != mode:
				sm.transparency = mode


# ---- the furnishing ------------------------------------------------------------------------
func furnish() -> void:
	if not _ok:
		return
	_bedroom()
	_living()
	_kitchen()
	_hall()
	_bath()
	_garage()
	_outside()
	_pickups()


func _bedroom() -> void:
	# beds in a row along the north wall: triple bunk, bunk, single, double
	against("triple_bunk_bed", "n", WN, -5.4, 0.0, true, 0.85)
	against("bunk_bed", "n", WN, -4.4)
	against("bed_single", "n", WN, -3.2)
	against("drawer_b", "n", WN, -2.4)
	against("bed_double", "n", WN, -1.2)
	against("drawer_b", "n", WN, 0.0)
	place("lamp_c", Vector3(-2.4, top("drawer_b"), WN + 0.3))
	place("alarm_clock", Vector3(0.0, top("drawer_b"), WN + 0.3), 20.0, false)
	place("phone", Vector3(0.15, top("drawer_b"), WN + 0.35), 40.0, false)
	place("glass", Vector3(-0.15, top("drawer_b"), WN + 0.3), 0.0, false)
	# west wall: window above the radiator, curtains
	against("radiator_a", "w", WW, -1.55)
	against("curtains", "w", WW, -1.55, 0.75, false)
	# dresser on the partition with an old TV on it
	against("drawer_a", "s", MN, -3.2)
	place("tv_a", Vector3(-3.4, top("drawer_a"), MN - 0.3), 180.0, false)
	place("vase", Vector3(-2.7, top("drawer_a"), MN - 0.3), 0.0, false)
	place("books_b", Vector3(-3.95, top("drawer_a"), MN - 0.3), 160.0, false)
	against("mirror_a", "s", MN, -4.8, 0.55, false)
	against("light_switch", "s", MN, 0.15, 1.3, false)
	against("socket", "s", MN, -2.0, 0.3, false)
	# desk corner on the east wall
	against("desk", "e", PWE, -3.0)
	var dt := top("desk")
	place("monitor", Vector3(0.95, dt, -3.4), 270.0, false)
	place("keyboard", Vector3(0.72, dt, -3.4), 270.0, false)
	place("laptop", Vector3(0.85, dt, -2.45), 250.0, false)
	place("tablet", Vector3(0.7, dt, -2.1), 300.0, false)
	place("speaker", Vector3(1.15, dt, -4.0), 270.0, false)
	place("globe", Vector3(1.15, dt, -2.2), 0.0, false)
	place("mug", Vector3(0.6, dt, -3.95), 0.0, false)
	place("books_a", Vector3(1.1, dt, -2.85), 270.0, false)
	place("pc", Vector3(1.0, 0.0, -1.55), 270.0, true, 0.7)
	place("chair_e", Vector3(-0.05, 0.0, -3.0), 80.0, false)
	place("lamp_a", Vector3(1.05, 0.0, -4.55))
	# small round table + floor fan + safe + rug
	place("rounded_table_b", Vector3(-4.8, 0.0, -1.2))
	place("plate", Vector3(-4.8, top("rounded_table_b"), -1.2), 0.0, false)
	place("fan", Vector3(-3.7, 0.0, -0.6), 200.0, false)
	place("safe_b", Vector3(-5.6, 0.0, -0.5), 90.0, false)
	place("carpet_a", Vector3(-2.3, 0.04, -1.4), 0.0, false)
	pass  # removed ceiling light: hang("ceiling_light", -2.3, -2.4)


func _living() -> void:
	place("sofa_d", Vector3(-3.7, 0.0, 2.7), 90.0)
	place("carpet_a", Vector3(-2.4, 0.04, 2.7), 90.0, false)
	place("table_c", Vector3(-2.4, 0.0, 2.7), 90.0)
	place("mug", Vector3(-2.4, top("table_c"), 2.3), 0.0, false)
	place("books_b", Vector3(-2.4, top("table_c"), 3.0), 70.0, false)
	place("sofa_b", Vector3(-1.1, 0.0, 4.0), 223.0)
	place("sofa_c", Vector3(-0.9, 0.0, 1.0), 320.0)
	against("sofa_a", "n", MS, -3.5)
	against("table_b", "n", MS, -2.1)
	place("lamp_c", Vector3(-2.1, top("table_b"), MS + 0.3))
	against("wall_shelf_a", "n", MS, -3.5, 1.7, false)
	place("bowl", Vector3(-3.9, 2.05, MS + 0.2), 0.0, false)
	place("glass", Vector3(-3.3, 2.05, MS + 0.2), 0.0, false)
	against("wall_shelf_b", "n", MS, -0.8, 1.7, false)
	place("plant_b", Vector3(-0.8, 2.05, MS + 0.2), 0.0, false)
	# TV wall
	against("table_d", "e", PWE, 3.3)
	var tt := top("table_d")
	place("tv_b", Vector3(PWE - 0.3, tt, 3.3), 270.0, false, 0.65)
	place("console_b", Vector3(PWE - 0.3, tt, 2.35), 270.0, false)
	place("console_a", Vector3(PWE - 0.3, tt, 4.3), 270.0, false)
	place("speaker", Vector3(1.1, 0.0, 1.9), 270.0, false)
	place("speaker", Vector3(1.1, 0.0, 4.7), 250.0, false)
	against("clock", "e", PWE, 3.3, 1.9, false)
	# shelves
	against("shelf_b", "w", WW, 0.9)
	place("books_a", Vector3(WW + 0.25, 1.08, 0.9), 90.0, false)
	place("books_b", Vector3(WW + 0.25, 1.64, 0.7), 90.0, false)
	place("vase", Vector3(WW + 0.25, top("shelf_b"), 1.1), 0.0, false)
	against("shelf_c", "w", WW, 3.75)
	place("plant_b", Vector3(WW + 0.25, 0.58, 3.75), 0.0, false)
	against("shelf_d", "s", WS, -5.0)
	place("books_a", Vector3(-5.0, 1.1, WS - 0.25), 180.0, false)
	against("shelf_e", "s", WS, 0.65)
	place("console_c", Vector3(0.45, 0.58, WS - 0.25), 180.0, false)
	place("console_d", Vector3(0.95, 1.08, WS - 0.25), 180.0, false)
	# windows: curtains, radiator, plants, lamps
	against("curtains", "s", WS, -1.05, 0.75, false)
	against("curtains", "w", WW, 2.4, 0.75, false)
	against("radiator_b", "w", WW, 2.4)
	place("lamp_a", Vector3(-5.5, 0.0, 4.45))
	place("lamp_b", Vector3(-0.3, 0.0, 4.45))
	against("wall_light", "s", WS, 1.0, 1.9, false)
	against("vent", "n", MS, -0.6, 2.25, false)
	place("carpet_c", Vector3(-3.0, 0.04, 4.4), 0.0, false)
	hang("ceiling_fan", -2.3, 2.7, 0.6)
	pass  # removed ceiling light: hang("ceiling_light", -4.8, 4.2)


func _kitchen() -> void:
	# north wall run: fridge, cupboard, sink, dishwasher, oven, cupboard
	against("fridge_a", "n", WN, 2.07)
	against("cupboard_a", "n", WN, 2.77)
	against("cupboard_sink", "n", WN, 3.55)
	against("dishwasher", "n", WN, 4.35)
	against("oven", "n", WN, 5.02)
	against("cupboard_d", "n", WN, 5.63)
	# east wall + west partition counters
	against("cupboard_f", "e", WE, -3.35)
	against("cupboard_b", "w", PEW, -3.45)
	against("cupboard_c", "w", PEW, -2.5)
	against("cupboard_e", "w", PEW, -1.58)
	# things on the counters
	place("toaster", Vector3(2.77, top("cupboard_a"), -4.55), 10.0, false, 1.0, 0.19)
	place("kettle", Vector3(5.63, top("cupboard_d"), -4.55), 0.0, false)
	place("microwave", Vector3(5.5, top("cupboard_f"), -3.4), 270.0, false)
	place("blender", Vector3(1.95, top("cupboard_c"), -2.5), 90.0, false)
	place("knife_block", Vector3(1.95, top("cupboard_b"), -3.45), 90.0, false)
	place("kitchen_roll", Vector3(3.9, top("cupboard_sink"), -4.4), 0.0, false)
	place("pot", Vector3(5.02, top("oven"), -4.5), 0.0, false)
	place("pan", Vector3(5.02, top("oven"), -4.05), 0.0, false)
	place("bowl", Vector3(4.35, top("dishwasher"), -4.5), 0.0, false)
	place("plate", Vector3(4.2, top("dishwasher"), -4.2), 0.0, false)
	place("mug", Vector3(1.95, top("cupboard_e"), -1.6), 0.0, false)
	against("wall_shelf_b", "n", WN, 2.77, 1.4, false)
	place("mug", Vector3(2.6, 1.75, WN + 0.2), 0.0, false)
	place("glass", Vector3(2.95, 1.75, WN + 0.2), 0.0, false)
	against("vent", "n", WN, 5.02, 2.0, false)
	against("socket", "n", WN, 4.7, 1.1, false)
	against("clock", "e", WE, -3.3, 1.7, false)
	against("light_switch", "s", KF, 3.7, 1.3, false)
	# window curtains
	against("curtains", "e", WE, -1.9, 0.75, false)
	# dining set
	place("rounded_table_a", Vector3(4.15, 0.0, -2.5), 90.0)
	var rt := top("rounded_table_a")
	place("vase", Vector3(4.15, rt, -2.5), 0.0, false)
	place("plate", Vector3(4.15, rt, -3.0), 0.0, false)
	place("plate", Vector3(4.15, rt, -2.0), 0.0, false)
	place("chair_a", Vector3(4.15, 0.0, -3.85), 0.0)
	place("chair_b", Vector3(3.1, 0.0, -2.5), 90.0)
	place("chair_c", Vector3(5.2, 0.0, -2.5), 270.0)
	place("chair_d", Vector3(4.15, 0.0, -1.4), 180.0)
	pass  # removed ceiling light: hang("ceiling_light", 3.7, -2.9)


func _hall() -> void:
	against("washing_machine", "n", HN, 4.4)
	place("safe_a", Vector3(4.4, top("washing_machine"), HN + 0.3), 0.0, false)
	against("fridge_b", "s", HS, 5.3)
	against("shelf_a", "w", PEW, -0.3, 0.0, true, 0.8)
	against("safe_b", "s", HS, 2.0)
	place("carpet_b", Vector3(3.7, 0.04, 0.8), 0.0, false)
	place("hoover", Vector3(3.2, 0.04, 1.2), 30.0, false)
	place("broom", Vector3(5.7, 0.0, -0.5), 0.0, false)
	against("wall_light", "n", HN, 3.0, 1.9, false)
	against("light_switch", "w", PEW, 1.65, 1.3, false)
	against("socket", "w", PEW, 1.85, 0.3, false)
	against("vent", "s", HS, 3.9, 2.1, false)
	pass  # removed ceiling light: hang("ceiling_light", 3.7, 0.6)


func _bath() -> void:
	bath_node = against("bath", "s", WS, 5.15)
	against("shower", "s", WS, 2.0)
	against("toilet", "e", WE, 3.3)
	against("sink", "e", WE, 2.6)
	against("mirror_b", "e", WE, 2.6, 1.15, false)
	against("toilet_roll_holder", "e", WE, 3.85, 0.6, false)
	place("toilet_rolls", Vector3(4.2, 0.0, 4.6), 20.0, false)
	against("towel_holder", "s", WS, 2.85, 1.1, false)
	against("radiator_a", "w", PEW, 3.25)
	against("vent", "n", BN, 5.0, 2.0, false)
	against("light_switch", "n", BN, 3.7, 1.3, false)
	pass  # removed ceiling light: hang("ceiling_light", 3.7, 3.6)


func _garage() -> void:
	against("shelf_b", "n", GN, 6.9)
	against("shelf_c", "n", GN, 8.0)
	against("shelf_d", "n", GN, 9.2)
	against("shelf_e", "n", GN, 10.5)
	against("shelf_a", "n", GN, 11.5, 0.0, true, 0.8)
	place("pot", Vector3(6.9, 1.08, GN + 0.25), 0.0, false)
	place("pan", Vector3(6.9, 1.64, GN + 0.25), 0.0, false)
	place("books_a", Vector3(9.2, 0.58, GN + 0.25), 0.0, false)
	place("bowl", Vector3(9.2, 1.08, GN + 0.25), 0.0, false)
	place("glass", Vector3(8.0, 1.08, GN + 0.25), 0.0, false)
	# workbench under the window
	against("table_d", "e", GEX, 1.35)
	var bt := top("table_d")
	place("laptop", Vector3(11.6, bt, 0.4), 270.0, false)
	place("speaker", Vector3(11.6, bt, 2.3), 250.0, false)
	against("table_a", "w", GWX, 3.4)
	place("mug", Vector3(6.7, top("table_a"), 3.1), 0.0, false)
	place("rounded_table_c", Vector3(9.4, 0.0, -1.2))
	place("plate", Vector3(9.4, top("rounded_table_c"), -1.2), 0.0, false)
	against("ladder", "e", GEX, 3.9)
	place("fan", Vector3(6.7, 0.0, -2.4), 40.0, false)
	pass  # removed ceiling light: hang("ceiling_light", 9.0, 1.0)


func _outside() -> void:
	# porch light, bin and plant at the front door, light next to the garage door
	# (final coordinates of the enlarged house: south wall outer face z = 7.5, front door x = -4.45)
	_against_raw("wall_light", "n", 7.5, -3.35, 1.9, false)
	_against_raw("wall_light", "n", 7.5, 15.5, 2.0, false)


func _place_raw(nm: String, pos: Vector3, yaw: float = 0.0, collide: bool = true) -> Node3D:
	var h := make(nm, 1.0)
	if h == null:
		return null
	return _finish(h, pos, yaw, collide)


# ---- items to pick up ------------------------------------------------------------------------
func _pickup(id: String, model: String, pos: Vector3, yaw: float = 0.0) -> void:
	var n := place(model, pos, yaw, false)
	if n == null:
		return
	n.set_meta("pickup", id)
	var sz: Vector3 = n.get_meta("size")
	var mk := MeshInstance3D.new()
	mk.name = "Mark"
	var sm := SphereMesh.new()
	sm.radius = 0.11
	sm.height = 0.22
	var m := StandardMaterial3D.new()
	m.albedo_color = Color(1.0, 0.9, 0.3)
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	sm.material = m
	mk.mesh = sm
	mk.position = Vector3(0.0, sz.y + 0.3, 0.0)
	mk.set_meta("base", sz.y + 0.3)
	mk.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mk.visible = SHOW_PICKUP_MARKS   # yellow orbs hidden; items stay tappable
	n.add_child(mk)
	pickups.append(n)


func _pickups() -> void:
	var rt := top("rounded_table_a")
	_pickup("soup", "bowl", Vector3(3.8, rt, -2.5))
	_pickup("meal", "plate", Vector3(4.5, rt, -2.5))
	_pickup("water", "glass", Vector3(4.6, top("dishwasher"), -4.3))
	_pickup("water", "glass", Vector3(-2.4, top("table_c"), 2.65))
	_pickup("tea", "mug", Vector3(-4.5, top("rounded_table_b"), -1.0))
