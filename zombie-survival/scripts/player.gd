extends "res://scripts/character_base.gd"

const WALK_MAX := 1.7     # joystick up to 60 % = walk
const RUN_MAX_SPEED := 3.8  # joystick pushed to the edge = run

## Set every frame by main.gd. x = right, y = down on screen (-1..1)
var input_vec := Vector2.ZERO
var shower_t := 0.0            # > 0 while taking a shower (washes the blood off)
var _shower_fx: CPUParticles3D
## Yaw of the isometric camera, so "up" on the joystick = "up" on screen.
var cam_yaw := deg_to_rad(45.0)


signal died

const HUNGER_RATE := 0.0       # per second (0 = does not drain; try 0.12 later)
const THIRST_RATE := 0.0       # per second (0 = does not drain; try 0.20 later)
const RUN_EXTRA := 2.0         # thirst/hunger multiplier while running
const STARVE_DAMAGE := 1.0     # hp per second when hunger or thirst is 0
const REGEN := 0.5             # hp per second when both are above 60

var health := 100.0
var hunger := 100.0
var thirst := 100.0
var dead := false
var in_car := false

const BAT_DAMAGE := 50.0
const BAT_REACH := 2.1
const BAT_ARC := deg_to_rad(80.0)
const SWING_TIME := 0.5
const HIT_AT := 0.26
var _swing_t := -1.0
var _swing_hit := false


func _ready() -> void:
	_build_character(Color(1, 1, 1), false)


func take_damage(amount: float) -> void:
	if dead:
		return
	health = maxf(health - amount, 0.0)
	if health <= 0.0:
		dead = true
		died.emit()


func teleport(pos: Vector3) -> void:
	global_position = pos
	_prev_pos = pos
	_curr_pos = pos
	velocity = Vector3.ZERO
	speed_cur = 0.0


func set_in_car(value: bool) -> void:
	in_car = value
	visual.visible = not value
	collision_layer = 0 if value else CHAR_LAYER
	collision_mask = 0 if value else CHAR_MASK


func eat(amount: float) -> void:
	hunger = minf(hunger + amount, 100.0)


func drink(amount: float) -> void:
	thirst = minf(thirst + amount, 100.0)


func _update_stats(delta: float) -> void:
	var mult := RUN_EXTRA if speed_cur > WALK_MAX + 0.3 else 1.0
	hunger = maxf(hunger - HUNGER_RATE * mult * delta, 0.0)
	thirst = maxf(thirst - THIRST_RATE * mult * delta, 0.0)
	if hunger <= 0.0 or thirst <= 0.0:
		take_damage(STARVE_DAMAGE * delta)
	elif hunger > 60.0 and thirst > 60.0 and health < 100.0:
		health = minf(health + REGEN * delta, 100.0)


## swing the bat (called when the screen is tapped with the bat selected)
func attack() -> bool:
	if dead or in_car or _swing_t >= 0.0:
		return false
	var best: Node3D = null
	var bd := 3.0
	for z in get_tree().get_nodes_in_group("zombies"):
		if z.dead:
			continue
		var dd: Vector3 = z.global_position - global_position
		dd.y = 0.0
		if dd.length() < bd:
			bd = dd.length()
			best = z
	if best != null:        # turn towards the closest zombie
		var t := best.global_position - global_position
		yaw = atan2(t.x, t.z)
		yaw_vel = 0.0
	_swing_t = 0.0
	_swing_hit = false
	rig.start_attack()
	return true


func _bat_hit() -> void:
	var fwd := Vector3(sin(yaw), 0.0, cos(yaw))
	for z in get_tree().get_nodes_in_group("zombies"):
		if z.dead:
			continue
		var d: Vector3 = z.global_position - global_position
		d.y = 0.0
		var dist := d.length()
		if dist > BAT_REACH:
			continue
		if dist > 0.5 and fwd.angle_to(d) > BAT_ARC:
			continue
		z.hit(BAT_DAMAGE, d.normalized())
		rig.add_blood(0.10)   # spatter back onto the attacker


func _move(delta: float) -> void:
	if _swing_t >= 0.0:
		_swing_t += delta
		if not _swing_hit and _swing_t >= HIT_AT:
			_swing_hit = true
			_bat_hit()
		if _swing_t >= SWING_TIME:
			_swing_t = -1.0
	if not dead:
		_update_stats(delta)
	else:
		input_vec = Vector2.ZERO
	if in_car:
		input_vec = Vector2.ZERO
		speed_cur = 0.0
		rig.want_stop = true
		return
	if shower_t > 0.0:
		if input_vec.length() > 0.5:      # pushing the joystick walks out of the shower
			stop_shower()
		else:
			shower_t -= delta
			input_vec = Vector2.ZERO
			rig.add_blood(-0.22 * delta)
			if shower_t <= 0.0:
				stop_shower()
	var m := clampf(input_vec.length(), 0.0, 1.0)
	var moving := m > 0.08
	var tgt := 0.0
	var want_yaw := yaw
	if moving:
		var dir := Basis(Vector3.UP, cam_yaw) * Vector3(input_vec.x, 0.0, input_vec.y)
		want_yaw = atan2(dir.x, dir.z)
		if m <= 0.6:
			tgt = WALK_MAX * (m / 0.6)
		else:
			tgt = lerpf(WALK_MAX, RUN_MAX_SPEED, (m - 0.6) / 0.4)
	rig.want_stop = not moving

	var diff := angle_difference(yaw, want_yaw)
	_turn(want_yaw, delta)
	if moving:
		tgt *= _turn_slow(diff)
	if _swing_t >= 0.0:
		tgt *= 0.3     # planted while swinging

	var rate := 6.5 if tgt > speed_cur else lerpf(10.0, 7.0, clampf(speed_cur / RUN_MAX, 0.0, 1.0))
	speed_cur = move_toward(speed_cur, tgt, rate * delta)
	_go_along_facing(delta)
	# pushing into a wall: follow the real speed so the legs don't run in place
	if is_on_floor() and is_on_wall():
		var rv := get_real_velocity()
		var hs := Vector2(rv.x, rv.z).length()
		if hs < speed_cur - 0.4:
			speed_cur = move_toward(speed_cur, hs, 30.0 * delta)


func start_shower(seconds: float) -> void:
	shower_t = seconds
	if _shower_fx == null:
		_shower_fx = CPUParticles3D.new()
		_shower_fx.amount = 70
		_shower_fx.lifetime = 0.55
		_shower_fx.position = Vector3(0, 2.3, 0)
		_shower_fx.emission_shape = CPUParticles3D.EMISSION_SHAPE_BOX
		_shower_fx.emission_box_extents = Vector3(0.28, 0.02, 0.28)
		_shower_fx.direction = Vector3(0, -1, 0)
		_shower_fx.spread = 4.0
		_shower_fx.initial_velocity_min = 4.0
		_shower_fx.initial_velocity_max = 5.5
		_shower_fx.gravity = Vector3(0, -9, 0)
		var bm := BoxMesh.new()
		bm.size = Vector3(0.012, 0.16, 0.012)
		var wm := StandardMaterial3D.new()
		wm.albedo_color = Color(0.7, 0.85, 1.0, 0.6)
		wm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		wm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		bm.material = wm
		_shower_fx.mesh = bm
		add_child(_shower_fx)
	_shower_fx.emitting = true


func stop_shower() -> void:
	shower_t = 0.0
	if _shower_fx != null:
		_shower_fx.emitting = false
