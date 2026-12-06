extends "res://scripts/character_base.gd"

const WANDER_SPEED := 0.9
const CHASE_SPEED := 1.9
const SIGHT_RANGE := 11.0

var target: Node3D

var _wander_dir := Vector3.ZERO
var _wander_timer := 0.0
var _attack_cd := 0.0
var health := 100.0
var dead := false
var _stun := 0.0
var _knock := Vector3.ZERO

const ATTACK_RANGE := 1.1
const ATTACK_DAMAGE := 10.0
const ATTACK_COOLDOWN := 1.0


func _ready() -> void:
	add_to_group("zombies")
	yaw = randf() * TAU
	_build_character(Color(0.55, 0.85, 0.5), true, randf_range(0.95, 1.08))


## called by the player's bat
func hit(dmg: float, from_dir: Vector3) -> void:
	if dead:
		return
	health -= dmg
	_knock = from_dir * 5.5
	_stun = 0.45
	rig.start_hit()
	rig.add_blood(0.16 if health > 0.0 else 0.35)
	var bl := get_tree().get_first_node_in_group("blood")
	if bl != null:
		bl.splat(global_position + Vector3(0, 1.15, 0), from_dir, 1.0 if health > 0.0 else 1.8)
	if health <= 0.0:
		_die()


func _die() -> void:
	dead = true
	remove_from_group("zombies")
	collision_layer = 0
	collision_mask = 0
	velocity = Vector3.ZERO
	speed_cur = 0.0
	rig.want_stop = true
	rig.start_death()
	var bl := get_tree().get_first_node_in_group("blood")
	if bl != null:
		bl.puddle(global_position)
	await get_tree().create_timer(6.0).timeout
	queue_free()


func _move(delta: float) -> void:
	if dead:
		return
	var dir := Vector3.ZERO
	var speed := WANDER_SPEED
	_attack_cd -= delta
	if _stun > 0.0:       # staggering from a hit: knocked back, can't move or bite
		_stun -= delta
		_knock = _knock.move_toward(Vector3.ZERO, 14.0 * delta)
		velocity.x = _knock.x
		velocity.z = _knock.z
		velocity.y = 0.0 if is_on_floor() else velocity.y - 20.0 * delta
		speed_cur = 0.0
		rig.want_stop = true
		move_and_slide()
		return

	if target != null and not target.dead:
		var to_player := target.global_position - global_position
		to_player.y = 0.0
		if to_player.length() < ATTACK_RANGE and _attack_cd <= 0.0 and not target.in_car:
			_attack_cd = ATTACK_COOLDOWN
			target.take_damage(ATTACK_DAMAGE)
			target.rig.add_blood(0.12)
			var bl := get_tree().get_first_node_in_group("blood")
			if bl != null:
				bl.splat(target.global_position + Vector3(0, 1.1, 0), to_player.normalized(), 0.7)
		if to_player.length() < SIGHT_RANGE and to_player.length() > 0.9:
			dir = to_player.normalized()
			speed = CHASE_SPEED

	if dir == Vector3.ZERO:
		_wander_timer -= delta
		if _wander_timer <= 0.0:
			_wander_timer = randf_range(1.5, 4.0)
			if randf() < 0.35:
				_wander_dir = Vector3.ZERO
			else:
				var a := randf() * TAU
				_wander_dir = Vector3(sin(a), 0.0, cos(a))
		dir = _wander_dir

	var moving := dir.length() > 0.05
	var tgt := speed if moving else 0.0
	var want_yaw := yaw
	if moving:
		want_yaw = atan2(dir.x, dir.z)
	rig.want_stop = not moving

	var diff := angle_difference(yaw, want_yaw)
	_turn(want_yaw, delta)
	if moving:
		tgt *= _turn_slow(diff)
	speed_cur = move_toward(speed_cur, tgt, (4.0 if tgt > speed_cur else 6.0) * delta)
	_go_along_facing(delta)
