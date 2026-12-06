extends Node3D
## Blood: particle spray + splats projected onto ground / walls (raycast quads, pooled).
## Call from anywhere:  get_tree().get_first_node_in_group("blood").splat(pos, dir, amount)

const MAX_SPLATS := 90
const WORLD_MASK := 1
const TEX_SIZE := 96

var _mats: Array[StandardMaterial3D] = []
var _quad := QuadMesh.new()
var _pool: Array[MeshInstance3D] = []
var _idx := 0
var _emitters: Array[CPUParticles3D] = []
var _eidx := 0


func _ready() -> void:
	add_to_group("blood")
	_quad.size = Vector2.ONE
	for v in 4:
		var m := StandardMaterial3D.new()
		m.albedo_texture = _make_tex(1000 + v * 77)
		m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		m.cull_mode = BaseMaterial3D.CULL_DISABLED
		m.roughness = 0.25
		m.metallic_specular = 0.8
		m.render_priority = 2
		_mats.append(m)
	var drop := SphereMesh.new()
	drop.radius = 0.035
	drop.height = 0.07
	drop.radial_segments = 6
	drop.rings = 3
	var dm := StandardMaterial3D.new()
	dm.albedo_color = Color(0.5, 0.02, 0.02)
	dm.roughness = 0.2
	drop.material = dm
	for i in 6:
		var p := CPUParticles3D.new()
		p.emitting = false
		p.one_shot = true
		p.amount = 22
		p.lifetime = 0.75
		p.explosiveness = 1.0
		p.mesh = drop
		p.gravity = Vector3(0, -15, 0)
		p.initial_velocity_min = 1.5
		p.initial_velocity_max = 5.5
		p.spread = 50.0
		p.scale_amount_min = 0.5
		p.scale_amount_max = 1.5
		p.top_level = true
		add_child(p)
		_emitters.append(p)


func _make_tex(seed_v: int) -> ImageTexture:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_v
	var noise := FastNoiseLite.new()
	noise.seed = seed_v
	noise.frequency = 0.045
	var img := Image.create(TEX_SIZE, TEX_SIZE, false, Image.FORMAT_RGBA8)
	var drops: Array = []
	for i in 9:
		var a := rng.randf() * TAU
		var d := rng.randf_range(0.22, 0.46)
		drops.append([Vector2(cos(a), sin(a)) * d, rng.randf_range(0.015, 0.05)])
	for y in TEX_SIZE:
		for x in TEX_SIZE:
			var uv := Vector2(float(x) / TEX_SIZE - 0.5, float(y) / TEX_SIZE - 0.5)
			var n := noise.get_noise_2d(x, y)
			var edge := 0.17 * (1.0 + 0.9 * n) + 0.03
			var dist := uv.length()
			var a := 1.0 - smoothstep(edge - 0.02, edge + 0.01, dist)
			for dr in drops:
				var dd: float = uv.distance_to(dr[0])
				a = maxf(a, 1.0 - smoothstep(dr[1] - 0.008, dr[1], dd))
			var shade := 0.55 + 0.3 * (n * 0.5 + 0.5)
			img.set_pixel(x, y, Color(0.42 * shade, 0.015, 0.02, a * 0.93))
	return ImageTexture.create_from_image(img)


## pos = where the body was hit, dir = flight direction of the blow (horizontal), amount ~ 0.5 .. 2
func splat(pos: Vector3, dir: Vector3, amount: float = 1.0) -> void:
	dir.y = 0.0
	if dir.length() < 0.01:
		dir = Vector3.FORWARD
	dir = dir.normalized()
	_spray(pos, dir, amount)
	var space := get_world_3d().direct_space_state
	# ground
	for i in int(2.0 + 3.0 * amount):
		var o := pos + dir * randf_range(0.0, 1.6 * amount) + Vector3(randf_range(-0.4, 0.4), 0.0, randf_range(-0.4, 0.4))
		_place_ray(space, o, o + Vector3(0, -4.0, 0), randf_range(0.35, 0.8) * minf(amount, 1.6) + 0.1)
	# walls / objects around (mostly in the blow direction, some backwards onto what is behind the attacker)
	for i in int(3.0 + 2.0 * amount):
		var sgn := 1.0 if randf() < 0.7 else -1.0
		var a := randf_range(-1.1, 1.1)
		var d := (dir * sgn).rotated(Vector3.UP, a)
		d.y = randf_range(-0.25, 0.45)
		d = d.normalized()
		_place_ray(space, pos, pos + d * (2.2 + 2.0 * amount), randf_range(0.25, 0.6) * minf(amount, 1.5) + 0.1)


## big pool under a dead body (grows for a few seconds)
func puddle(pos: Vector3) -> void:
	await get_tree().create_timer(0.6).timeout
	var space := get_world_3d().direct_space_state
	var mi := _place_ray(space, pos + Vector3(0, 0.6, 0), pos + Vector3(0, -3.0, 0), 0.2)
	if mi == null:
		return
	var tw := create_tween()
	tw.tween_property(mi, "scale", Vector3(1.5, 1.5, 1.0), 4.0).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	mi.set_meta("tw", tw)


func _spray(pos: Vector3, dir: Vector3, amount: float) -> void:
	var n := 1 if amount < 1.3 else 2
	for k in n:
		var p := _emitters[_eidx]
		_eidx = (_eidx + 1) % _emitters.size()
		p.global_position = pos
		p.direction = (dir + Vector3(0, 0.45, 0)).normalized()
		p.initial_velocity_max = 5.5 + amount
		p.restart()
		p.emitting = true


func _place_ray(space: PhysicsDirectSpaceState3D, from: Vector3, to: Vector3, size: float) -> MeshInstance3D:
	var q := PhysicsRayQueryParameters3D.create(from, to, WORLD_MASK)
	var h := space.intersect_ray(q)
	if h.is_empty():
		return null
	return _place(h["position"], h["normal"], size)


func _place(p: Vector3, n: Vector3, size: float) -> MeshInstance3D:
	var mi: MeshInstance3D
	if _pool.size() < MAX_SPLATS:
		mi = MeshInstance3D.new()
		mi.mesh = _quad
		mi.top_level = true
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(mi)
		_pool.append(mi)
	else:
		mi = _pool[_idx]
		_idx = (_idx + 1) % MAX_SPLATS
		if mi.has_meta("tw"):
			var old: Tween = mi.get_meta("tw")
			if old != null and old.is_valid():
				old.kill()
			mi.remove_meta("tw")
	mi.material_override = _mats[randi() % _mats.size()]
	var z := n.normalized()
	var up := Vector3.UP if absf(z.y) < 0.9 else Vector3.RIGHT
	var x := up.cross(z).normalized()
	var y := z.cross(x)
	var b := Basis(x, y, z).rotated(z, randf() * TAU)
	mi.global_transform = Transform3D(b, p + z * 0.012)
	mi.scale = Vector3(size, size, 1.0)
	mi.visible = true
	return mi
