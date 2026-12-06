extends Node3D
## Tyre smoke (4 emitters, world space) + skid marks (one MultiMesh, 1 draw call).
## Child of the car, so local positions are car-relative. Driven by car.gd via update().

const WHEEL_X := 0.75
const WHEEL_FRONT := 1.52
const WHEEL_REAR := -1.24

const MARK_POOL := 600       # skid-mark segments kept at once (oldest are overwritten)
const MARK_SPACING := 0.5    # m between segments
const MARK_WIDTH := 0.24
const MARK_LIFE := 14.0      # seconds until a mark has faded out
const MARK_ALPHA := 0.55

# order: rear-left, rear-right, front-left, front-right
const WHEEL_POS := [
	Vector3(WHEEL_X, 0.0, WHEEL_REAR),
	Vector3(-WHEEL_X, 0.0, WHEEL_REAR),
	Vector3(WHEEL_X, 0.0, WHEEL_FRONT),
	Vector3(-WHEEL_X, 0.0, WHEEL_FRONT),
]

var _smoke: Array = []
var _mm: MultiMesh
var _times := PackedFloat32Array()
var _next := 0
var _last: Array = [null, null, null, null]
var _now := 0.0
var _fade_t := 0.0


func _ready() -> void:
	_build_smoke()
	_build_marks()


func _build_smoke() -> void:
	# soft round puff texture
	var g := Gradient.new()
	g.set_color(0, Color(1, 1, 1, 1))
	g.set_color(1, Color(1, 1, 1, 0))
	var tex := GradientTexture2D.new()
	tex.gradient = g
	tex.fill = GradientTexture2D.FILL_RADIAL
	tex.fill_from = Vector2(0.5, 0.5)
	tex.fill_to = Vector2(1.0, 0.5)
	tex.width = 64
	tex.height = 64

	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.vertex_color_use_as_albedo = true
	mat.albedo_texture = tex
	mat.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
	mat.billboard_keep_scale = true
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	mat.disable_receive_shadows = true
	var quad := QuadMesh.new()
	quad.size = Vector2(1.0, 1.0)
	quad.material = mat

	var ramp := Gradient.new()
	ramp.set_color(0, Color(0.92, 0.92, 0.92, 0.55))
	ramp.set_color(1, Color(0.65, 0.65, 0.65, 0.0))
	var grow := Curve.new()
	grow.min_value = 0.0
	grow.max_value = 3.0
	grow.add_point(Vector2(0.0, 0.5))
	grow.add_point(Vector2(1.0, 2.2))

	for p in WHEEL_POS:
		var e := CPUParticles3D.new()
		e.position = (p as Vector3) + Vector3(0.0, 0.12, 0.0)
		e.emitting = false
		e.amount = 30
		e.lifetime = 1.3
		e.local_coords = false          # smoke stays where it was made
		e.randomness = 1.0
		e.mesh = quad
		e.emission_shape = CPUParticles3D.EMISSION_SHAPE_SPHERE
		e.emission_sphere_radius = 0.15
		e.direction = Vector3.UP
		e.spread = 35.0
		e.initial_velocity_min = 0.6
		e.initial_velocity_max = 1.6
		e.gravity = Vector3(0.0, 0.5, 0.0)
		e.damping_min = 0.4
		e.damping_max = 1.0
		e.scale_amount_min = 0.6
		e.scale_amount_max = 1.0
		e.scale_amount_curve = grow
		e.color_ramp = ramp
		add_child(e)
		_smoke.append(e)


func _build_marks() -> void:
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.vertex_color_use_as_albedo = true
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	var plane := PlaneMesh.new()
	plane.size = Vector2(1.0, 1.0)      # flat on XZ, length along Z
	plane.material = mat

	_mm = MultiMesh.new()
	_mm.transform_format = MultiMesh.TRANSFORM_3D
	_mm.use_colors = true
	_mm.mesh = plane
	_mm.instance_count = MARK_POOL
	_mm.custom_aabb = AABB(Vector3(-150, -1, -150), Vector3(300, 2, 300))
	for i in MARK_POOL:
		_mm.set_instance_color(i, Color(0, 0, 0, 0))
	_times.resize(MARK_POOL)
	_times.fill(-1.0)

	var node := MultiMeshInstance3D.new()
	node.multimesh = _mm
	node.top_level = true               # marks live in world space, not on the car
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(node)


## rear_on / front_on: tyres are skidding right now
func update(delta: float, rear_on: bool, front_on: bool) -> void:
	_now += delta
	var flags := [rear_on, rear_on, front_on, front_on]
	for i in 4:
		var on: bool = flags[i]
		(_smoke[i] as CPUParticles3D).emitting = on
		if on:
			_add_mark(i)
		else:
			_last[i] = null
	_fade_t -= delta
	if _fade_t <= 0.0:
		_fade_t = 0.25
		_fade()


func _add_mark(i: int) -> void:
	var p: Vector3 = global_transform * (WHEEL_POS[i] as Vector3)
	p.y = 0.025
	var last = _last[i]
	if last == null:
		_last[i] = p
		return
	var d: Vector3 = p - (last as Vector3)
	var dist := d.length()
	if dist < MARK_SPACING:
		return
	var dir := d / dist
	var b := Basis(Vector3.UP, atan2(dir.x, dir.z)) * Basis.from_scale(Vector3(MARK_WIDTH, 1.0, dist * 1.12))
	_mm.set_instance_transform(_next, Transform3D(b, ((last as Vector3) + p) * 0.5))
	_mm.set_instance_color(_next, Color(0, 0, 0, MARK_ALPHA))
	_times[_next] = _now
	_next = (_next + 1) % MARK_POOL
	_last[i] = p


func _fade() -> void:
	for k in MARK_POOL:
		var t := _times[k]
		if t < 0.0:
			continue
		var age := _now - t
		if age >= MARK_LIFE:
			_mm.set_instance_color(k, Color(0, 0, 0, 0))
			_times[k] = -1.0
		else:
			_mm.set_instance_color(k, Color(0, 0, 0, MARK_ALPHA * (1.0 - age / MARK_LIFE)))
