extends Node3D
## Skinned humanoid + the walk / run / idle gait taken from the HumanoidWalk game.
## Driven only by how the parent actually moves (speed, acceleration, turning),
## so player and zombies share it. Flat ground.

const D = preload("res://scripts/skinned_data.gd")
const TEX_PATH := "res://assets/humanoid.png"

var is_zombie := false
## set by the owner: true when it is not trying to move (lets the stride finish cleanly)
var want_stop := true

var lean_node: Node3D
var skeleton: Skeleton3D
var bone := {}
var hips_rest := Vector3.ZERO
var gpos: Array[Vector3] = []

var speed_cur := 0.0
var accel_now := 0.0
var phase := 0.0
var amp := 0.0
var run := 0.0
var idle_t := 0.0
var settle_t := 0.0
var blood := 0.0              # 0..1 blood covering the body
var _blood_mat: ShaderMaterial
var brake := 0.0
var accl := 0.0
var turn_rate := 0.0
var turn_w := 0.0
var turn_phase := 0.0
var stride_s := 1.4
var slope_s := 0.0
var ik_w := 1.0
var exert := 0.0
var breath_t := 0.0
var arm_e := [0.0, 0.0]
var arm_e_prev := [0.0, 0.0]
var wrist := [0.0, 0.0]
var wrist_v := [0.0, 0.0]

var _prev_pos := Vector3.ZERO
var _prev_yaw := 0.0
var _vel_h := 0.0
var _started := false

# ---- combat overlay: bat swing (player), hit reaction + death (zombie) ----
const ATTACK_TIME := 0.5
const HIT_TIME := 0.6
const DEAD_TIME := 0.9
var armed := false          # player holds the bat
var attack_t := -1.0        # < 0 = not swinging
var hit_t := -1.0           # < 0 = no hit reaction
var dead_t := -1.0          # < 0 = alive
var carry_w := 0.0
var bat: Node3D
var _mat: StandardMaterial3D
var _base_col := Color.WHITE

const W_HIP: Array = [0.5411, 0.5198, 0.4892, 0.4364, 0.3627, 0.2800, 0.1978, 0.1196, 0.0479, -0.0168, -0.0748, -0.1268, -0.1745, -0.2124, -0.2064, -0.1333, -0.0247, 0.0920, 0.2094, 0.3214, 0.4199, 0.4970, 0.5452, 0.5579]
const W_KNEE: Array = [0.0698, 0.1815, 0.3016, 0.2829, 0.1872, 0.1110, 0.0809, 0.0801, 0.0911, 0.1091, 0.1495, 0.2294, 0.3573, 0.5222, 0.7094, 0.8936, 1.0388, 1.0916, 1.0041, 0.8118, 0.5916, 0.3855, 0.2189, 0.1079]
const W_ANK: Array = [0.0000, -0.0643, -0.1082, -0.0608, 0.0263, 0.0947, 0.1299, 0.1448, 0.1528, 0.1657, 0.1723, 0.1435, 0.0512, -0.0978, -0.2595, -0.3498, -0.2628, -0.1142, -0.0341, -0.0036, 0.0125, 0.0201, 0.0122, -0.0002]
const R_HIP: Array = [0.6632, 0.5807, 0.4992, 0.4068, 0.2956, 0.1697, 0.0349, -0.0994, -0.2114, -0.2759, -0.2735, -0.2171, -0.1305, -0.0230, 0.1116, 0.2790, 0.4673, 0.6510, 0.8048, 0.9088, 0.9464, 0.9169, 0.8446, 0.7544]
const R_KNEE: Array = [0.3142, 0.3866, 0.5527, 0.7034, 0.7376, 0.6490, 0.4976, 0.3444, 0.2436, 0.2369, 0.3549, 0.5709, 0.8378, 1.1144, 1.3837, 1.6344, 1.8360, 1.9031, 1.7555, 1.4506, 1.1216, 0.8463, 0.6111, 0.4098]
const R_ANK: Array = [0.0349, 0.1313, 0.2441, 0.3195, 0.3184, 0.2435, 0.1047, -0.0820, -0.2766, -0.4332, -0.5165, -0.5075, -0.4168, -0.2879, -0.1661, -0.0844, -0.0361, -0.0068, 0.0167, 0.0343, 0.0386, 0.0233, 0.0004, -0.0045]
const ROLL_W := 0.20  # extra ground travel from foot roll (walk / run)
const ROLL_R := 0.10

func setup(tint: Color, zombie: bool = false) -> void:
	is_zombie = zombie
	idle_t = randf() * 50.0
	lean_node = Node3D.new()
	add_child(lean_node)
	_build_model(tint)


func _build_model(tint: Color) -> void:
	skeleton = Skeleton3D.new()
	lean_node.add_child(skeleton)
	var bp := PackedFloat32Array(D.BONE_POS)
	var n: int = D.BONE_NAMES.size()
	for i in n:
		skeleton.add_bone(D.BONE_NAMES[i])
		bone[D.BONE_NAMES[i]] = i
	for i in n:
		var p: int = D.BONE_PARENTS[i]
		skeleton.set_bone_parent(i, p)
		var g := Vector3(bp[i * 3], bp[i * 3 + 1], bp[i * 3 + 2])
		var pg := Vector3.ZERO
		if p >= 0:
			pg = Vector3(bp[p * 3], bp[p * 3 + 1], bp[p * 3 + 2])
		skeleton.set_bone_rest(i, Transform3D(Basis.IDENTITY, g - pg))
		gpos.append(g)
	skeleton.reset_bone_poses()
	hips_rest = skeleton.get_bone_rest(bone["Hips"]).origin

	var pos := PackedFloat32Array(D.POS)
	var nrm := PackedFloat32Array(D.NRM)
	var uv := PackedFloat32Array(D.UV)
	var vc := pos.size() / 3
	var verts := PackedVector3Array()
	var norms := PackedVector3Array()
	var uvs := PackedVector2Array()
	for i in vc:
		verts.append(Vector3(pos[i * 3], pos[i * 3 + 1], pos[i * 3 + 2]))
		norms.append(Vector3(nrm[i * 3], nrm[i * 3 + 1], nrm[i * 3 + 2]))
		uvs.append(Vector2(uv[i * 2], uv[i * 2 + 1]))
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_NORMAL] = norms
	arrays[Mesh.ARRAY_TEX_UV] = uvs
	arrays[Mesh.ARRAY_BONES] = PackedInt32Array(D.BONES)
	arrays[Mesh.ARRAY_WEIGHTS] = PackedFloat32Array(D.WEIGHTS)
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	mesh.custom_aabb = AABB(Vector3(-1.5, -0.3, -1.5), Vector3(3, 2.8, 3))

	var mat := StandardMaterial3D.new()
	mat.albedo_texture = load(TEX_PATH)
	mat.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR
	mat.albedo_color = tint if is_zombie else Color(0.82, 0.82, 0.82)
	mat.roughness = 0.95
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	mesh.surface_set_material(0, mat)
	_mat = mat
	var bsh := Shader.new()
	bsh.code = BLOOD_SHADER
	_blood_mat = ShaderMaterial.new()
	_blood_mat.shader = bsh
	_blood_mat.set_shader_parameter("amount", 0.0)
	_blood_mat.render_priority = 1
	mat.next_pass = _blood_mat
	_base_col = mat.albedo_color

	var mi := MeshInstance3D.new()
	skeleton.add_child(mi)
	mi.mesh = mesh
	mi.skin = skeleton.create_skin_from_rest_transforms()
	mi.skeleton = NodePath("..")
	mi.extra_cull_margin = 2.0
	if not is_zombie:
		_build_bat()


const BLOOD_SHADER := """
shader_type spatial;
render_mode blend_mix, depth_draw_never, cull_disabled;
uniform float amount = 0.0;
float h(vec2 p){ return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453); }
float vn(vec2 p){
	vec2 i = floor(p); vec2 f = fract(p); f = f * f * (3.0 - 2.0 * f);
	return mix(mix(h(i), h(i + vec2(1.0, 0.0)), f.x), mix(h(i + vec2(0.0, 1.0)), h(i + vec2(1.0, 1.0)), f.x), f.y);
}
void vertex(){ VERTEX += NORMAL * 0.004; }
void fragment(){
	float n = vn(UV * 24.0) * 0.6 + vn(UV * 53.0) * 0.4;
	float t = 1.0 - amount * 0.8;
	float m = smoothstep(t, t + 0.06, n) * step(0.001, amount);
	ALBEDO = mix(vec3(0.5, 0.02, 0.02), vec3(0.25, 0.0, 0.0), vn(UV * 90.0));
	ROUGHNESS = 0.2;
	ALPHA = m * 0.95;
}
"""


func add_blood(a: float) -> void:
	blood = clampf(blood + a, 0.0, 1.0)
	if _blood_mat != null:
		_blood_mat.set_shader_parameter("amount", blood)


## Call once per rendered frame, after the parent has been moved / turned.
func animate(delta: float) -> void:
	delta = minf(delta, 0.05)
	if delta <= 0.0:
		return
	var gp := global_position
	var fwd_w := global_transform.basis.z
	var yaw_now := atan2(fwd_w.x, fwd_w.z)
	if not _started:
		_started = true
		_prev_pos = gp
		_prev_yaw = yaw_now
	var hv := (gp - _prev_pos) / delta
	hv.y = 0.0
	_prev_pos = gp
	var raw_speed := hv.length()
	var prev_s := speed_cur
	speed_cur = lerpf(speed_cur, raw_speed, 1.0 - exp(-16.0 * delta))
	accel_now = lerpf(accel_now, (speed_cur - prev_s) / delta, 1.0 - exp(-12.0 * delta))
	var yv := angle_difference(_prev_yaw, yaw_now) / delta
	_prev_yaw = yaw_now
	turn_rate = lerpf(turn_rate, yv, 1.0 - exp(-8.0 * delta))

	if blood > 0.0:   # player slowly gets clean, zombies stay bloody much longer
		blood = maxf(blood - (0.004 if is_zombie else 0.012) * delta, 0.0)
		_blood_mat.set_shader_parameter("amount", blood)
	lean_node.transform = Transform3D.IDENTITY
	_animate(delta)
	_detail_layer(delta)
	if is_zombie:
		_zombie_arms()
	_combat(delta)


func _zombie_arms() -> void:
	var X := Vector3.RIGHT
	var Y := Vector3.UP
	var t := idle_t
	for side in 2:
		var s: String = "R" if side == 0 else "L"
		var sg := 1.0 if side == 0 else -1.0
		var sway := 0.07 * sin(t * 2.2 + side * 2.0)
		skeleton.set_bone_pose_rotation(bone["UpperArm_" + s],
			Quaternion(Y, sg * 0.14) * Quaternion(X, -1.45 + sway))
		skeleton.set_bone_pose_rotation(bone["Forearm_" + s], Quaternion(X, -0.18))
	_add_rot("Spine", Quaternion(X, 0.20))
	_add_rot("Head", Quaternion(X, -0.10))


func start_attack() -> void:
	attack_t = 0.0


func start_hit() -> void:
	hit_t = 0.0


func start_death() -> void:
	dead_t = 0.0


func set_armed(v: bool) -> void:
	armed = v
	if bat != null:
		bat.visible = v


## wooden bat held in the right hand (a bone attachment, so it follows every arm pose)
func _build_bat() -> void:
	var ba := BoneAttachment3D.new()
	skeleton.add_child(ba)
	ba.bone_name = "Hand_R"
	bat = Node3D.new()
	ba.add_child(bat)
	var axis := Vector3(0.0, -0.55, 0.8).normalized()   # bat direction in the hand's frame
	bat.basis = Basis(Quaternion(Vector3.UP, axis))
	bat.position = axis * 0.30
	var wood := StandardMaterial3D.new()
	wood.albedo_color = Color(0.72, 0.52, 0.3)
	wood.roughness = 0.8
	var tape := StandardMaterial3D.new()
	tape.albedo_color = Color(0.1, 0.1, 0.12)
	var barrel := CylinderMesh.new()
	barrel.top_radius = 0.05
	barrel.bottom_radius = 0.022
	barrel.height = 0.85
	barrel.radial_segments = 8
	barrel.rings = 1
	barrel.material = wood
	var mi := MeshInstance3D.new()
	mi.mesh = barrel
	bat.add_child(mi)
	var grip := CylinderMesh.new()
	grip.top_radius = 0.025
	grip.bottom_radius = 0.025
	grip.height = 0.22
	grip.radial_segments = 8
	grip.rings = 1
	grip.material = tape
	var gi := MeshInstance3D.new()
	gi.mesh = grip
	gi.position.y = -0.315
	bat.add_child(gi)
	bat.visible = false


func _blend_rot(bn: String, q: Quaternion, w: float) -> void:
	var i: int = bone[bn]
	skeleton.set_bone_pose_rotation(i, skeleton.get_bone_pose_rotation(i).slerp(q, clampf(w, 0.0, 1.0)))


func _combat(delta: float) -> void:
	var X := Vector3.RIGHT
	var Y := Vector3.UP
	var Z := Vector3.BACK
	if not is_zombie:
		carry_w = move_toward(carry_w, 1.0 if armed else 0.0, delta * 6.0)
		var ua := 0.9      # upper arm pitch (forward)
		var az := 0.1      # arm out to the side
		var fe := 0.9      # elbow bend
		var tw := 0.0      # torso twist
		var ln := 0.0      # torso lean
		var lunge := 0.0
		var w := carry_w
		var wl := 0.0      # left arm joins the swing (two-handed)
		if attack_t >= 0.0:
			attack_t += delta
			var u := attack_t / ATTACK_TIME
			if u >= 1.0:
				attack_t = -1.0
			else:
				w = 1.0
				wl = clampf(u / 0.1, 0.0, 1.0) * clampf((1.0 - u) / 0.15, 0.0, 1.0)
				if u < 0.35:            # wind-up: bat back over the shoulder
					var p := _ease(u / 0.35)
					ua = lerpf(0.9, 2.6, p)
					az = lerpf(0.1, 0.6, p)
					fe = lerpf(0.9, 1.5, p)
					tw = lerpf(0.0, 0.6, p)
					ln = lerpf(0.0, -0.15, p)
				elif u < 0.6:           # strike
					var q := _ease((u - 0.35) / 0.25)
					ua = lerpf(2.6, 1.0, q)
					az = lerpf(0.6, -0.1, q)
					fe = lerpf(1.5, 0.05, q)
					tw = lerpf(0.6, -0.7, q)
					ln = lerpf(-0.15, 0.3, q)
					lunge = 0.2 * q
				else:                   # recover
					var r := _ease((u - 0.6) / 0.4)
					ua = lerpf(1.0, 0.9, r)
					az = lerpf(-0.1, 0.1, r)
					fe = lerpf(0.05, 0.9, r)
					tw = lerpf(-0.7, 0.0, r)
					ln = lerpf(0.3, 0.0, r)
					lunge = 0.2 * (1.0 - r)
		if w > 0.001:
			_blend_rot("UpperArm_R", Quaternion(Z, az) * Quaternion(X, -ua), w)
			_blend_rot("Forearm_R", Quaternion(X, -fe), w)
		if wl > 0.001:
			_blend_rot("UpperArm_L", Quaternion(Z, -az * 0.6) * Quaternion(X, -ua * 0.9), wl)
			_blend_rot("Forearm_L", Quaternion(X, -fe), wl)
		if tw != 0.0 or ln != 0.0:
			_add_rot("Spine", Quaternion(Y, tw) * Quaternion(X, ln))
			_add_rot("Head", Quaternion(Y, -tw * 0.5))
		lean_node.position.z = lunge
	else:
		var h := 0.0
		if hit_t >= 0.0:
			hit_t += delta
			var uh := hit_t / HIT_TIME
			if uh >= 1.0:
				hit_t = -1.0
			else:
				h = sin(PI * pow(uh, 0.6))
		var fall := 0.0
		if dead_t >= 0.0:
			dead_t = minf(dead_t + delta, DEAD_TIME)
			fall = _ease(dead_t / DEAD_TIME)
		if h > 0.0 or fall > 0.0:
			lean_node.rotation.x = -0.45 * h - fall * 1.5
			lean_node.position.y = fall * 0.14
			_add_rot("Spine", Quaternion(X, -0.35 * h))
			_add_rot("Head", Quaternion(X, -0.6 * h))
			_add_rot("UpperArm_R", Quaternion(Z, 0.8 * h + fall * 1.1))
			_add_rot("UpperArm_L", Quaternion(Z, -(0.8 * h + fall * 1.1)))
		if _mat != null:
			_mat.albedo_color = _base_col.lerp(Color(1.0, 0.25, 0.2), clampf(h * 0.85, 0.0, 1.0))


func _add_rot(bn: String, q: Quaternion) -> void:
	var i: int = bone[bn]
	skeleton.set_bone_pose_rotation(i, skeleton.get_bone_pose_rotation(i) * q)


## wrist follow-through, footstep impact, tired posture (from the old detail layer)
func _detail_layer(delta: float) -> void:
	var v := absf(speed_cur)
	var idle := _ease(1.0 - amp)
	var w := run
	var X := Vector3.RIGHT
	var Z := Vector3.BACK
	for side in 2:
		var sg := 1.0 if side == 0 else -1.0
		var vel: float = (arm_e[side] - arm_e_prev[side]) / maxf(delta, 0.0001)
		arm_e_prev[side] = arm_e[side]
		var tgt := clampf(-vel * 0.045, -0.55, 0.55)
		var acc: float = 120.0 * (tgt - wrist[side]) - 14.0 * wrist_v[side]
		wrist_v[side] += acc * minf(delta, 0.033)
		wrist[side] += wrist_v[side] * minf(delta, 0.033)
		var curl := 0.14 + 0.10 * w * amp
		var hand := Quaternion(X, -(curl + wrist[side])) * Quaternion(Z, sg * (0.05 + 0.10 * w * amp))
		skeleton.set_bone_pose_rotation(bone["Hand_" + ("R" if side == 0 else "L")], hand)

	var u := fposmod(phase * 2.0, 1.0)
	var imp := exp(-u * 10.0) * _sm(0.0, 0.05, u) * amp * (0.35 + 0.65 * _sm(0.3, 1.8, v))
	_add_rot("Spine", Quaternion(X, imp * 0.03))
	_add_rot("Head", Quaternion(X, -imp * 0.03))
	_add_rot("UpperArm_R", Quaternion(Z, imp * 0.025))
	_add_rot("UpperArm_L", Quaternion(Z, -imp * 0.025))
	skeleton.set_bone_pose_position(bone["Hips"], skeleton.get_bone_pose_position(bone["Hips"]) + Vector3(0.0, -imp * 0.008 * (0.5 + w), 0.0))

	var tired := exert * idle
	_add_rot("Spine", Quaternion(X, tired * 0.10))
	_add_rot("Head", Quaternion(X, -tired * 0.05))
	_add_rot("UpperArm_R", Quaternion(Z, tired * 0.10))
	_add_rot("UpperArm_L", Quaternion(Z, -tired * 0.10))


func _smax(a: float, b: float) -> float:
	var k := 40.0
	return log(exp(k * a) + exp(k * b)) / k


func _ease(x: float) -> float:
	x = clampf(x, 0.0, 1.0)
	return x * x * (3.0 - 2.0 * x)


func _sm(a: float, b: float, x: float) -> float:
	return _ease((x - a) / (b - a))


func _breath_curve(t: float) -> float:
	# 0..1: short inhale (40%) then a longer relaxed exhale, 4.4 s cycle
	var u := fposmod(t / 4.4, 1.0)
	if u < 0.4:
		return _ease(u / 0.4)
	return 1.0 - _ease((u - 0.4) / 0.6)


func _cat(arr: Array, ph: float) -> float:
	# periodic Catmull-Rom sample of a gait curve, ph in cycles
	var n := arr.size()
	var p := fposmod(ph, 1.0) * n
	var i := int(floor(p))
	var t := p - i
	var p0: float = arr[posmod(i - 1, n)]
	var p1: float = arr[posmod(i, n)]
	var p2: float = arr[posmod(i + 1, n)]
	var p3: float = arr[posmod(i + 2, n)]
	return 0.5 * ((2.0 * p1) + (-p0 + p2) * t + (2.0 * p0 - 5.0 * p1 + 4.0 * p2 - p3) * t * t + (-p0 + 3.0 * p1 - 3.0 * p2 + p3) * t * t * t)


# returns Vector3(thigh forward, knee flex, ankle dorsiflexion) blended walk -> run


func _angles(ph: float, g: Dictionary) -> Vector3:
	var w: float = g.w
	var f := lerpf(_cat(W_HIP, ph) * g.swh, _cat(R_HIP, ph) * g.srh, w)
	var k := lerpf(_cat(W_KNEE, ph) * g.swk, _cat(R_KNEE, ph) * g.srk, w)
	var a := lerpf(_cat(W_ANK, ph), _cat(R_ANK, ph), w)
	return Vector3(f, k, a)


func _zank(f: float, k: float) -> float:
	return 0.43 * sin(f) + 0.42 * sin(f - k)


func _foot_low(p: float) -> float:
	# lowest point of the foot (heel or toe) relative to the ankle, p = toes-up pitch
	return minf(-0.07 * sin(p) - 0.08 * cos(p), 0.17 * sin(p) - 0.08 * cos(p))




func _animate(delta: float) -> void:
	idle_t += delta
	var v := absf(speed_cur)
	# stopping: carry the stride on to the next foot-strike (phase 0 / 0.5) instead of freezing mid-step
	# (epsilon so a phase that lands a hair past a foot-strike counts as arrived, instead of
	# chasing the NEXT strike forever = legs walking in place)
	var nxt := ceilf(phase * 2.0 - 0.006) * 0.5
	var rem := maxf(nxt - phase, 0.0)
	var settling := want_stop and v < 0.9 and v > 0.2 and amp > 0.05 and rem > 0.003
	if not want_stop or v >= 0.9:
		settle_t = 0.0
	elif settling:
		settle_t += delta
	if settle_t > 0.5:   # safety: never keep settling longer than half a second
		settling = false
	var amp_t := 1.0 if settling else _sm(0.1, 0.5, v)
	amp = lerpf(amp, amp_t, 1.0 - exp(-(10.0 if amp_t > amp else (14.0 if want_stop else 6.0)) * delta))
	run = lerpf(run, _sm(1.8, 2.9, v), 1.0 - exp(-6.0 * delta))
	var w := run
	# exertion: builds while running / boosting, drains slowly at rest; breathing gets faster and deeper
	var ex_t := w
	exert = move_toward(exert, ex_t, delta * (0.30 if ex_t > exert else 0.05))
	breath_t += delta * (1.0 + exert * 1.9)
	var tw := clampf((v - 0.6) / 1.1, 0.0, 1.0)
	var tr := clampf((v - 2.0) / 1.8, 0.0, 1.0)

	# braking / accelerating / turning state
	var brake_t := clampf(-accel_now / 8.0, 0.0, 1.0) * _sm(0.3, 1.8, v)
	brake = lerpf(brake, brake_t, 1.0 - exp(-(16.0 if brake_t > brake else 5.0) * delta))
	var accl_t := clampf(accel_now / 8.0, 0.0, 1.0)
	accl = lerpf(accl, accl_t, 1.0 - exp(-(10.0 if accl_t > accl else 4.0) * delta))
	var turn_t := clampf((absf(turn_rate) - 0.8) / 1.8, 0.0, 1.0) * (1.0 - _sm(0.15, 0.7, v))
	turn_w = lerpf(turn_w, turn_t, 1.0 - exp(-10.0 * delta))
	if turn_w > 0.02:
		turn_phase = fposmod(turn_phase + delta * (1.1 + 0.2 * absf(turn_rate)), 1.0)
	var lead := clampf(turn_rate * 0.12, -0.4, 0.4)   # head/shoulders lead into the turn
	lean_node.rotation.z = clampf(-turn_rate * v * 0.03, -0.28, 0.28) * _sm(0.3, 1.2, v)
	var g := {
		"w": w,
		"swh": lerpf(0.65, 0.92, tw), "swk": lerpf(0.85, 1.0, tw),
		"srh": lerpf(0.75, 1.25, tr), "srk": lerpf(0.8, 1.1, tr),
	}
	# stride length from the leg geometry, so the planted foot matches ground speed
	var st := lerpf(0.60, 0.36, w)
	var a0 := _angles(0.0, g)
	var a1 := _angles(st, g)
	var dist := _zank(a0.x, a0.y) - _zank(a1.x, a1.y)
	var stride := (dist + lerpf(ROLL_W, ROLL_R, w)) / st
	stride_s = lerpf(stride_s, stride, 1.0 - exp(-10.0 * delta))
	# starting from rest: begin on a foot-strike so the first step is clean
	if not want_stop and amp < 0.02 and v < 0.6:
		phase = fposmod(roundf(phase * 2.0) * 0.5, 1.0)
	var dph := v / stride_s * delta
	if settling:
		# finish the last step quickly (faster when the body is already still) so it never looks like walking in place
		var fin := 6.0 if v < 0.25 else 2.5
		dph = minf(maxf(dph, fin * delta), rem)
	phase = fposmod(phase + dph * (-1.0 if speed_cur < -0.03 else 1.0), 1.0)  # phase = fraction of the full cycle

	var X := Vector3.RIGHT
	var Y := Vector3.UP
	var Z := Vector3.BACK
	var H := [0.0, 0.0]
	var LF := [0.0, 0.0]   # per-leg FK thigh / knee / toes-up pitch, fed to the IK pass below
	var LK := [0.0, 0.0]
	var LP := [0.0, 0.0]

	# ---- idle signals (scaled by `idle`, they fade out while moving) ----
	var idle := _ease(1.0 - amp)
	var br := _breath_curve(breath_t)
	var shift := sin(idle_t * 0.42) * 0.7 + sin(idle_t * 0.19 + 1.3) * 0.3
	var lagged := sin(idle_t * 0.42 - 0.6) * 0.7 + sin(idle_t * 0.19 + 0.7) * 0.3
	var sway_yaw := sin(idle_t * 0.31 + 0.7)
	var glance := sin(idle_t * 0.37) * sin(idle_t * 0.23 + 1.0)
	var nod := sin(idle_t * 0.29 + 2.0)
	var hip_dx := idle * 0.014 * shift
	var hip_roll := idle * 0.030 * shift
	var hip_yaw := idle * 0.025 * sway_yaw

	# ---- gait pelvis motion: sway over the standing leg, drop on the swing side ----
	var sh := sin(TAU * (phase - 0.05))
	var tsh := sin(TAU * (turn_phase - 0.5))  # weight shifts onto the planted foot while stepping around
	hip_dx += lerpf(0.022, 0.012, w) * amp * sh + turn_w * 0.016 * tsh
	var groll := lerpf(0.055, 0.04, w) * amp * sh + turn_w * 0.04 * tsh
	hip_roll += groll
	var leg_z := -(hip_roll + hip_dx / 0.85)  # thighs counter-rotate so feet stay under the body
	var leg_y := -idle * 0.025 * sway_yaw

	for side in 2:  # 0 = right, 1 = left
		var s: String = "R" if side == 0 else "L"
		var sg := 1.0 if side == 0 else -1.0
		var pl := phase + 0.5 * side
		var ang := _angles(pl, g)
		var fg := ang.x * amp
		var kg := ang.y * amp
		var ag := ang.z * amp
		# turn-in-place: alternate small knee-lift steps
		var lift := maxf(0.0, sin(TAU * (turn_phase + 0.5 * side)))
		fg += turn_w * 0.38 * lift
		kg += turn_w * 0.70 * lift
		ag -= turn_w * 0.25 * lift
		# braking: sit back, knees absorb (ankle stays under the body, foot stays flat)
		fg += brake * 0.17
		kg += brake * 0.35
		ag += brake * 0.18
		var ki := idle * 0.06 * maxf(0.0, -shift * sg)  # unloaded leg relaxes its knee a little
		var f := fg + ki * 0.49                          # thigh swings forward so the ankle stays put
		var k := kg + ki
		var pitch := (fg - kg) + ag
		LF[side] = f
		LK[side] = k
		LP[side] = pitch
		H[side] = 0.43 * cos(f) + 0.42 * cos(f - k) - _foot_low(pitch)

		# arms: swing opposite to the same-side leg, elbow bends more when running
		var an := -cos(TAU * pl)
		var anf := -cos(TAU * (pl - 0.06))   # the forearm trails the upper arm a little
		var a := lerpf(0.40, 0.75, w) * amp * an
		a += brake * 0.15
		a += idle * (0.05 + 0.012 * sin(idle_t * 0.5 + side))
		var e := amp * lerpf(0.20 + 0.30 * (0.5 + 0.5 * anf), 1.35 + 0.30 * anf, w)
		e += idle * (0.16 + 0.04 * sin(idle_t * 0.5 + side * 1.7))
		arm_e[side] = e
		var az := amp * sg * lerpf(0.03, 0.10, w) + 0.6 * hip_roll + brake * sg * 0.10
		az += idle * (sg * (0.02 + 0.02 * br) + 0.012 * lagged)
		skeleton.set_bone_pose_rotation(bone["UpperArm_" + s], Quaternion(Z, az) * Quaternion(X, -a))
		skeleton.set_bone_pose_rotation(bone["Forearm_" + s], Quaternion(X, -e))

	var psi := lerpf(0.10, 0.18, w) * amp
	var c := cos(TAU * phase)
	var lean := amp * lerpf(0.03, 0.20, w) - brake * 0.15 + accl * 0.10
	lean += clampf(atan(slope_s) * 0.6, -0.35, 0.35) * ik_w   # lean into hills
	var chest := -(idle + amp * exert * 0.5) * 0.020 * br * (1.0 + exert * 2.2) + idle * 0.006 * sin(idle_t * 0.5)   # chest heaves harder when tired
	skeleton.set_bone_pose_rotation(bone["Hips"], Quaternion(Y, -psi * c + hip_yaw) * Quaternion(Z, hip_roll))
	skeleton.set_bone_pose_rotation(bone["Spine"], Quaternion(X, lean + chest) * Quaternion(Y, psi * 1.2 * c - hip_yaw * 0.8 + lead * 0.4) * Quaternion(Z, -hip_roll * 1.6))
	skeleton.set_bone_pose_rotation(bone["Head"], Quaternion(X, -lean * 0.7 - chest * 0.6 + idle * 0.03 * nod) * Quaternion(Y, -psi * 0.2 * c + idle * 0.17 * glance + lead * 0.6) * Quaternion(Z, hip_roll * 0.5))

	# hips ride on whichever leg is planted (flat-ground solution); running adds a flight bounce
	var maxH := _smax(H[0], H[1])
	var dy := maxH - 0.93
	dy += amp * w * 0.045 * pow(0.5 + 0.5 * cos(2.0 * TAU * (phase - 0.425)), 1.5)


	# ---- legs on flat ground: the gait curves already reach the floor ----
	for side in 2:
		var s3: String = "R" if side == 0 else "L"
		var f0: float = LF[side]
		var k0: float = LK[side]
		var p_fk: float = LP[side]
		skeleton.set_bone_pose_rotation(bone["Thigh_" + s3], Quaternion(Y, leg_y) * Quaternion(Z, leg_z) * Quaternion(X, -f0))
		skeleton.set_bone_pose_rotation(bone["Shin_" + s3], Quaternion(X, maxf(k0, 0.0)))
		skeleton.set_bone_pose_rotation(bone["Foot_" + s3], Quaternion(X, -(p_fk - (f0 - k0))))
	skeleton.set_bone_pose_position(bone["Hips"], hips_rest + Vector3(hip_dx, dy, 0.0))
