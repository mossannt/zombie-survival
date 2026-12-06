extends CharacterBody3D
## Drivable BMW with simple but real car physics (model faces +Z).
##  - engine force, quadratic air drag, rolling resistance, brakes, reverse
##  - bicycle-model steering: turn rate = speed * tan(steer) / wheelbase
##  - steering angle shrinks with speed (tyre grip limit), then the tyres slide a bit
##  - lateral tyre grip: sideways velocity is killed at a limited rate (drift / understeer)
##  - body pitch / roll from acceleration and cornering
##  - crashes cost speed and emit `crashed`

const FxScript = preload("res://scripts/car_fx.gd")
const LightsScript = preload("res://scripts/car_lights.gd")

signal crashed(impact: float)

const WHEELBASE := 2.8        # m
const MAX_STEER := 0.55       # rad, full lock at low speed
const GRIP := 9.0             # m/s^2 of sideways tyre grip (~0.9 g)
const GRIP_OVERSTEER := 1.15  # steering may ask for 15 % more than grip -> slight slide
const ENGINE_ACCEL := 6.5     # m/s^2 full throttle
const REV_ACCEL := 3.5        # m/s^2 reverse
const REV_MAX := 6.0          # m/s max reverse speed
const BRAKE_DECEL := 11.0     # m/s^2 full brake
const DRAG := 0.0098          # air drag -> top speed ~ 25 m/s (90 km/h)
const ROLL_RES := 0.4         # m/s^2 rolling resistance
const STEER_RATE := 3.0       # steering wheel speed toward the input (1/s)
const STEER_RETURN := 5.0     # self-centering speed (1/s)
const ROADKILL_SPEED := 3.5   # m/s
const WORLD_LIMIT := 57.0
const WHEEL_RADIUS := 0.298   # m (measured from the model)

# set by main / touch controls
var throttle := 0.0           # 0..1
var brake := 0.0              # 0..1 (brakes while rolling forward, reverses when stopped)
var steer_input := 0.0        # -1 = left button, +1 = right button
var driven := false
var lights_on := true         # headlights + tail lights (button in the HUD)

var yaw := 0.0
var vel := Vector3.ZERO       # horizontal world velocity (m/s)
var steer := 0.0              # actual steering, -1..1
var yaw_rate := 0.0           # rad/s, + = turning left

var _body: Node3D             # visual pivot (tilts)
var _prev_vf := 0.0
var _af := 0.0
var _crash_cd := 0.0
var _fx                       # tyre smoke + skid marks (car_fx.gd)
var _lights                   # headlights / brake / reverse lights (car_lights.gd)
var _wheels: Array = []       # {node, front, pos}
var _spin := 0.0              # wheel roll angle
var _wheel_yaw := 0.0         # front wheel steering angle (+ = left)


func _ready() -> void:
	collision_layer = 2          # characters (layer 4) collide with it, it ignores them
	collision_mask = 1           # ground + crates only
	var col := CollisionShape3D.new()
	var shape := BoxShape3D.new()
	shape.size = Vector3(1.9, 1.2, 4.7)
	col.shape = shape
	col.position.y = 0.7
	add_child(col)

	_body = Node3D.new()
	add_child(_body)
	_fx = FxScript.new()
	add_child(_fx)
	_lights = LightsScript.new()
	_body.add_child(_lights)
	var scene = load("res://assets/car.glb")
	if scene is PackedScene:
		var inst: Node = scene.instantiate()
		_body.add_child(inst)
		_find_wheels(inst)
	else:
		# fallback if the model is not imported yet: a plain box
		var mi := MeshInstance3D.new()
		var mesh := BoxMesh.new()
		mesh.size = shape.size
		mi.mesh = mesh
		mi.position.y = 0.7
		_body.add_child(mi)
	rotation.y = yaw


func _find_wheels(root: Node) -> void:
	# the model has nodes wheel_FL / wheel_FR / wheel_RL / wheel_RR (+ extra parts _1, _2),
	# each with its origin at the axle centre, so they can be rotated in place
	for n in root.find_children("wheel_*", "Node3D", true, false):
		_wheels.append({"node": n, "front": str(n.name).begins_with("wheel_F"), "pos": n.position})


func _animate_wheels(delta: float, vf: float) -> void:
	_spin = fposmod(_spin + vf / WHEEL_RADIUS * delta, TAU)
	var roll := Basis(Vector3.RIGHT, _spin)
	var steer_basis := Basis(Vector3.UP, _wheel_yaw) * roll
	for w in _wheels:
		var n: Node3D = w["node"]
		n.transform = Transform3D(steer_basis if w["front"] else roll, w["pos"])


func get_forward_speed() -> float:
	return vel.dot(Vector3(sin(yaw), 0.0, cos(yaw)))


func get_speed_kmh() -> float:
	return vel.length() * 3.6


func _physics_process(delta: float) -> void:
	_crash_cd = maxf(_crash_cd - delta, 0.0)
	var f := Vector3(sin(yaw), 0.0, cos(yaw))
	var l := Vector3(cos(yaw), 0.0, -sin(yaw))      # car's left
	var vf := vel.dot(f)
	var vl := vel.dot(l)

	# ---- pedals -> longitudinal speed -----------------------------------
	var th := throttle if driven else 0.0
	var br := brake if driven else 0.0
	var a := 0.0
	var braking := 0.0 if driven else BRAKE_DECEL * 0.6   # parked: handbrake
	if th > 0.0:
		if vf < -0.5:
			braking += BRAKE_DECEL * th                   # still rolling backwards: brake first
		else:
			a += ENGINE_ACCEL * th
	if br > 0.0:
		if vf > 0.5:
			braking += BRAKE_DECEL * br
		elif vf > -REV_MAX:
			a -= REV_ACCEL * br                           # stopped: reverse
	vf += a * delta
	vf = move_toward(vf, 0.0, (DRAG * vf * vf + ROLL_RES) * delta)
	vf = move_toward(vf, 0.0, braking * delta)
	vel = f * vf + l * vl

	# ---- steering (bicycle model) ---------------------------------------
	var target := clampf(steer_input, -1.0, 1.0) if driven else 0.0
	var sr := STEER_RATE if absf(target) > absf(steer) else STEER_RETURN
	steer = move_toward(steer, target, sr * delta)
	var lim := MAX_STEER
	var av := absf(vf)
	if av > 1.0:
		lim = minf(MAX_STEER, atan(WHEELBASE * GRIP * GRIP_OVERSTEER / (av * av)))
	_wheel_yaw = -steer * lim
	yaw_rate = vf * tan(_wheel_yaw) / WHEELBASE
	yaw += yaw_rate * delta

	# ---- tyre grip: sideways velocity (relative to the NEW heading) dies at a limited rate
	f = Vector3(sin(yaw), 0.0, cos(yaw))
	l = Vector3(cos(yaw), 0.0, -sin(yaw))
	vf = vel.dot(f)
	vl = vel.dot(l)
	var new_vl := move_toward(vl, 0.0, GRIP * delta)
	var removed := absf(vl - new_vl)
	var sliding := removed / maxf(delta, 0.0001) >= GRIP * 0.98
	vf = move_toward(vf, 0.0, removed * (0.35 if sliding else 0.08))   # scrubbing loses speed
	vel = f * vf + l * new_vl

	# ---- tyre effects: skid when the car really slides sideways, locks the brakes or spins
	var slip := absf(new_vl) / maxf(absf(vf), 1.0)            # ~tan(slip angle)
	var lat := clampf((slip - 0.07) / 0.18, 0.0, 1.0)
	var brake_lock := br >= 0.85 and vf > 6.0
	var wheelspin := th >= 0.95 and absf(vf) < 2.5
	var rear_on := (lat > 0.25 and absf(vf) > 3.0) or brake_lock or wheelspin
	var front_on := brake_lock or (lat > 0.9 and absf(vf) > 8.0)
	_fx.update(delta, rear_on, front_on)

	# ---- lights: brake light = actually braking, reverse light = reverse engaged / rolling back
	var brake_on := (br > 0.1 and vf > 0.5) or (th > 0.1 and vf < -0.5)
	var reverse_on := driven and ((br > 0.1 and vf < 0.5) or vf < -0.3)
	_lights.update(lights_on, brake_on, reverse_on)

	# ---- move ------------------------------------------------------------
	rotation.y = yaw
	velocity.x = vel.x
	velocity.z = vel.z
	if is_on_floor():
		velocity.y = 0.0
	else:
		velocity.y -= 20.0 * delta
	move_and_slide()

	var rv := get_real_velocity()
	var newh := Vector3(rv.x, 0.0, rv.z)
	var impact := vel.length() - newh.length()
	if impact > 4.0 and is_on_wall() and _crash_cd <= 0.0:
		_crash_cd = 0.5
		var n := get_wall_normal()
		newh += Vector3(n.x, 0.0, n.z).normalized() * impact * 0.2     # small bounce
		crashed.emit(impact)
	vel = newh

	# world edge
	if absf(global_position.x) > WORLD_LIMIT:
		global_position.x = clampf(global_position.x, -WORLD_LIMIT, WORLD_LIMIT)
		vel.x = 0.0
	if absf(global_position.z) > WORLD_LIMIT:
		global_position.z = clampf(global_position.z, -WORLD_LIMIT, WORLD_LIMIT)
		vel.z = 0.0

	# ---- body pitch / roll ----------------------------------------------
	var vf_now := vel.dot(f)
	var af := (vf_now - _prev_vf) / maxf(delta, 0.0001)
	_prev_vf = vf_now
	_af = lerpf(_af, af, 1.0 - exp(-6.0 * delta))
	var k := 1.0 - exp(-8.0 * delta)
	_body.rotation.x = lerpf(_body.rotation.x, clampf(-_af * 0.006, -0.05, 0.05), k)
	_body.rotation.z = lerpf(_body.rotation.z, clampf(yaw_rate * vf_now * 0.004, -0.06, 0.06), k)

	_animate_wheels(delta, vf_now)

	if absf(vf_now) > ROADKILL_SPEED:
		_roadkill()


func _roadkill() -> void:
	var inv := global_transform.affine_inverse()
	for z in get_tree().get_nodes_in_group("zombies"):
		var local: Vector3 = inv * z.global_position
		if absf(local.x) < 1.2 and absf(local.z) < 2.6:
			z.queue_free()
			vel *= 0.94      # each zombie takes a bit of speed
