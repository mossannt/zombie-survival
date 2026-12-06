extends CharacterBody3D
## Shared base for player + zombies.
## Physics (movement + turning) runs in _physics_process; the visible model is
## placed every rendered frame, interpolated between physics ticks.

const Rig = preload("res://scripts/humanoid_rig.gd")
const RUN_MAX := 3.8

var visual: Node3D          # top-level, interpolated, holds the rig
var rig

var yaw := 0.0              # facing (physics state)
var yaw_vel := 0.0
var speed_cur := 0.0        # speed along the facing direction

var _prev_pos := Vector3.ZERO
var _curr_pos := Vector3.ZERO
var _prev_yaw := 0.0


const CHAR_LAYER := 4     # characters live on layer 4
const CHAR_MASK := 7      # and collide with world (1), car (2) and each other (4)


func _build_character(tint: Color, zombie: bool, model_scale: float = 1.0) -> void:
	collision_layer = CHAR_LAYER
	collision_mask = CHAR_MASK
	var col := CollisionShape3D.new()
	var shape := CapsuleShape3D.new()
	shape.radius = 0.35
	shape.height = 1.8
	col.shape = shape
	col.position.y = 0.9
	add_child(col)

	visual = Node3D.new()
	visual.top_level = true
	add_child(visual)
	visual.global_position = global_position
	visual.scale = Vector3.ONE * model_scale

	rig = Rig.new()
	visual.add_child(rig)
	rig.setup(tint, zombie)

	_prev_pos = global_position
	_curr_pos = global_position
	_prev_yaw = yaw
	visual.rotation.y = yaw


func _physics_process(delta: float) -> void:
	_prev_pos = _curr_pos
	_prev_yaw = yaw
	_move(delta)
	_curr_pos = global_position


func _process(delta: float) -> void:
	var a := Engine.get_physics_interpolation_fraction()
	visual.global_position = _prev_pos.lerp(_curr_pos, a)
	visual.rotation.y = lerp_angle(_prev_yaw, yaw, a)
	rig.animate(delta)


## override: set velocity + move_and_slide
func _move(_delta: float) -> void:
	pass


## limited turn rate with eased angular acceleration (slower when fast) -> real arcs
func _turn(want_yaw: float, delta: float) -> void:
	var diff := angle_difference(yaw, want_yaw)
	var sf := clampf(absf(speed_cur) / RUN_MAX, 0.0, 1.0)
	var rate_max := lerpf(6.0, 2.6, sf)
	var yaw_target := clampf(diff * 4.5, -rate_max, rate_max)
	yaw_vel = move_toward(yaw_vel, yaw_target, lerpf(16.0, 8.0, sf) * delta)
	yaw += yaw_vel * delta


## slow down while the body is still pointing away from where it wants to go
func _turn_slow(diff: float) -> float:
	return lerpf(0.25, 1.0, _sm(-0.3, 0.8, cos(diff)))


func _ease(x: float) -> float:
	x = clampf(x, 0.0, 1.0)
	return x * x * (3.0 - 2.0 * x)


func _sm(a: float, b: float, x: float) -> float:
	return _ease((x - a) / (b - a))


func _go_along_facing(delta: float) -> void:
	velocity.x = sin(yaw) * speed_cur
	velocity.z = cos(yaw) * speed_cur
	if is_on_floor():
		velocity.y = 0.0
	else:
		velocity.y -= 20.0 * delta
	move_and_slide()
