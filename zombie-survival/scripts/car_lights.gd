extends Node3D
## Car lights (child of the car body, so they tilt with it). Model faces +Z.
##  - 2 headlights (spot lights + glow)
##  - tail lights: dim when the lights are on, bright red + red glow on the ground when braking
##  - white reverse lights (spot light behind the car + glow) while reversing

const HEAD_POS := [Vector3(0.55, 0.6, 2.0), Vector3(-0.55, 0.6, 2.0)]
const TAIL_POS := [Vector3(0.7, 0.8, -2.24), Vector3(-0.7, 0.8, -2.24)]
const REV_POS := [Vector3(0.4, 0.8, -2.26), Vector3(-0.4, 0.8, -2.26)]

var _head_spots: Array = []
var _head_halos: Array = []
var _tail_halos: Array = []
var _rev_halos: Array = []
var _head_lens: Array = []
var _tail_lens: Array = []
var _rev_lens: Array = []
var _head_lmat: StandardMaterial3D
var _tail_lmat: StandardMaterial3D
var _rev_lmat: StandardMaterial3D
var _tail_omni: OmniLight3D
var _rev_spot: SpotLight3D
var _tail_mat: StandardMaterial3D
var _key := -1


func _ready() -> void:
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

	var head_mat := _halo_mat(tex, Color(1.0, 0.95, 0.75, 0.9))
	_tail_mat = _halo_mat(tex, Color(1.0, 0.12, 0.08, 0.55))
	var rev_mat := _halo_mat(tex, Color(1.0, 1.0, 1.0, 0.8))

	_head_lmat = _lens_mat(Color(1.0, 0.96, 0.8))
	_tail_lmat = _lens_mat(Color(1.0, 0.1, 0.06))
	_rev_lmat = _lens_mat(Color(1.0, 1.0, 1.0))

	for p in HEAD_POS:
		var s := SpotLight3D.new()
		s.position = p
		# default beam goes along -Z; turn it to +Z and tilt it down a little
		s.rotation = Vector3(deg_to_rad(-6.0), PI, 0.0)
		s.spot_range = 24.0
		s.spot_angle = 32.0
		s.spot_angle_attenuation = 1.0
		s.light_energy = 5.0
		s.light_color = Color(1.0, 0.95, 0.8)
		s.shadow_enabled = false
		add_child(s)
		_head_spots.append(s)
		_head_lens.append(_make_lens(p, Vector2(0.36, 0.2), 0.0, _head_lmat))
		_head_halos.append(_make_halo(p + Vector3(0, 0, 0.04), 0.3, head_mat))

	for p in TAIL_POS:
		_tail_lens.append(_make_lens(p, Vector2(0.34, 0.14), PI, _tail_lmat))
		_tail_halos.append(_make_halo(p + Vector3(0, 0, -0.04), 0.22, _tail_mat))
	_tail_omni = OmniLight3D.new()
	_tail_omni.position = Vector3(0.0, 0.7, -2.7)
	_tail_omni.omni_range = 4.0
	_tail_omni.light_color = Color(1.0, 0.1, 0.05)
	_tail_omni.light_energy = 0.6
	_tail_omni.shadow_enabled = false
	add_child(_tail_omni)

	for p in REV_POS:
		_rev_lens.append(_make_lens(p, Vector2(0.14, 0.12), PI, _rev_lmat))
		_rev_halos.append(_make_halo(p + Vector3(0, 0, -0.04), 0.16, rev_mat))
	_rev_spot = SpotLight3D.new()
	_rev_spot.position = Vector3(0.0, 0.75, -2.4)
	_rev_spot.rotation = Vector3(deg_to_rad(-15.0), 0.0, 0.0)   # -Z = backwards
	_rev_spot.spot_range = 10.0
	_rev_spot.spot_angle = 45.0
	_rev_spot.light_energy = 2.5
	_rev_spot.shadow_enabled = false
	add_child(_rev_spot)

	update(true, false, false)


func _halo_mat(tex: Texture2D, col: Color) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	m.albedo_texture = tex
	m.albedo_color = col
	m.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
	m.billboard_keep_scale = true
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	return m


func _lens_mat(col: Color) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.albedo_color = col
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	return m


## small flat lens glued to the body surface (faces +Z, or -Z when yaw = PI)
func _make_lens(pos: Vector3, size: Vector2, yaw: float, mat: StandardMaterial3D) -> MeshInstance3D:
	var quad := QuadMesh.new()
	quad.size = size
	quad.material = mat
	var mi := MeshInstance3D.new()
	mi.mesh = quad
	mi.position = pos
	mi.rotation.y = yaw
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return mi   # lenses disabled: the model already has painted head/tail lights


func _make_halo(pos: Vector3, size: float, mat: StandardMaterial3D) -> MeshInstance3D:
	var quad := QuadMesh.new()
	quad.size = Vector2(size, size)
	quad.material = mat
	var mi := MeshInstance3D.new()
	mi.mesh = quad
	mi.position = pos
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return mi   # billboard glows disabled (they floated outside the body); real lights only


func update(lights_on: bool, brake_on: bool, reverse_on: bool) -> void:
	var key := int(lights_on) | (int(brake_on) << 1) | (int(reverse_on) << 2)
	if key == _key:
		return
	_key = key
	for s in _head_spots:
		s.visible = lights_on
	for h in _head_halos:
		h.visible = lights_on
	for l in _head_lens:
		l.visible = true
	_head_lmat.albedo_color = Color(1.0, 0.96, 0.8) if lights_on else Color(0.55, 0.57, 0.6)
	# tail: 0 off, 1 dim (lights on), 2 bright (braking works even with lights off)
	var level := 2 if brake_on else (1 if lights_on else 0)
	for h in _tail_halos:
		h.visible = level > 0
		h.scale = Vector3.ONE * (1.5 if level == 2 else 1.0)
	_tail_lmat.albedo_color = Color(1.0, 0.1, 0.06) if level == 2 else (Color(0.6, 0.04, 0.03) if level == 1 else Color(0.25, 0.03, 0.03))
	_tail_mat.albedo_color = Color(1.0, 0.12, 0.08, 1.0 if level == 2 else 0.55)
	_tail_omni.visible = level > 0
	_tail_omni.light_energy = 2.5 if level == 2 else 0.6
	_rev_spot.visible = reverse_on
	for h in _rev_halos:
		h.visible = reverse_on
	_rev_lmat.albedo_color = Color(1, 1, 1) if reverse_on else Color(0.5, 0.5, 0.5)
