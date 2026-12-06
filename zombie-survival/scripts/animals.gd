extends Node3D
## Ambient animals from the Project Zomboid pack. They wander, graze, run away from the
## player / car and the car can run them over. Low-poly textured models, simple bob-walk.

const KINDS := {
	# name: [walk speed, run speed, count]
	"cow": [0.9, 4.5, 4], "rabbit": [1.2, 7.0, 6],
}
const HALF := 52.0

var main
var animals: Array = []
var _scene_cache := {}


func _ready() -> void:
	for k in KINDS:
		for i in int(KINDS[k][2]):
			spawn(k)
	# two scarecrows: one by the house, one in the field (static)
	_add_scarecrow(main.HOUSE_POS + Vector3(-12.0, 0.0, 3.0))
	_add_scarecrow(Vector3(24.0, 0.0, 22.0))


func _model(kind: String) -> Node3D:
	if not _scene_cache.has(kind):
		_scene_cache[kind] = load("res://assets/animals/%s_rig.glb" % kind)
	var ps = _scene_cache[kind]
	return ps.instantiate() if ps != null else null


func _free_spot() -> Vector3:
	for i in 30:
		var p := Vector3(randf_range(-HALF, HALF), 0.0, randf_range(-HALF, HALF))
		if p.length() < 9.0:
			continue
		if p.x > main.HOUSE_POS.x - 12.0 and p.x < main.HOUSE_POS.x + 19.0 and absf(p.z - (main.HOUSE_POS.z + 1.0)) < 12.0:
			continue
		return p
	return Vector3(30, 0, 30)


func spawn(kind: String, at = null) -> void:
	var m := _model(kind)
	if m == null:
		return
	var a := CharacterBody3D.new()
	a.collision_layer = 0          # nothing collides with animals ...
	a.collision_mask = 1           # ... but they stop at crates, trees and walls
	var cs := CollisionShape3D.new()
	var sh := SphereShape3D.new()
	sh.radius = 0.35
	cs.shape = sh
	cs.position = Vector3(0, 0.4, 0)
	a.add_child(cs)
	a.add_child(m)
	a.position = at if at != null else _free_spot()
	a.rotation.y = randf() * TAU
	add_child(a)
	var legs: Array = _find_legs(m)
	animals.append({
		"legs": legs, "node": a, "model": m, "kind": kind, "dir": Vector3.ZERO, "state": "idle",
		"t": randf_range(0.5, 4.0), "phase": randf() * TAU, "dead": false, "fade": 0.0,
	})


## The model is exported as one body mesh + separate leg meshes whose origin is the hip.
## Legs are found by position (not by name): body = mesh at the origin, others = legs.
func _find_legs(m: Node) -> Array:
	var meshes: Array = m.find_children("*", "MeshInstance3D", true, false)
	var res: Array = []
	if meshes.size() < 3:
		return res
	var legs: Array = []
	for n in meshes:
		if (n as Node3D).position.length() > 0.001:
			legs.append(n)
	if legs.size() < 2:
		return res
	var zc := 0.0
	for l in legs:
		zc += (l as Node3D).position.z
	zc /= legs.size()
	for l in legs:
		var pos: Vector3 = (l as Node3D).position
		var front := pos.z > zc
		var sgn := 1.0 if ((front and pos.x < 0.0) or (not front and pos.x >= 0.0)) else -1.0
		res.append([l, sgn])
	return res


func info() -> String:
	var out := []
	for k in KINDS:
		var n := 0
		var legs := 0
		for an in animals:
			if an["kind"] == k:
				n += 1
				legs = (an["legs"] as Array).size()
		out.append("%s: %d animals, %d legs animated" % [k, n, legs])
	return "\n".join(out)


func _add_scarecrow(p: Vector3) -> void:
	var m := _model("scarecrow")
	if m == null:
		return
	var b := StaticBody3D.new()
	var cs := CollisionShape3D.new()
	var sh := CylinderShape3D.new()
	sh.radius = 0.3
	sh.height = 2.0
	cs.shape = sh
	cs.position = Vector3(0, 1.0, 0)
	b.add_child(cs)
	b.add_child(m)
	b.position = p
	b.rotation.y = randf() * TAU
	add_child(b)


func clear_all() -> int:
	var n := animals.size()
	for an in animals:
		an["node"].queue_free()
	animals.clear()
	return n


func _physics_process(delta: float) -> void:
	if main == null or main.player == null:
		return
	var pp: Vector3 = main.player.global_position
	var car = main.car
	var cp: Vector3 = car.global_position
	var cspeed := absf(car.get_forward_speed())
	for an in animals:
		var a: CharacterBody3D = an["node"]
		if not is_instance_valid(a):
			continue
		if an["dead"]:
			continue
		if a.global_position.distance_squared_to(pp) > 2500.0:
			continue    # more than 50 m away: frozen, costs nothing
		var kind: String = an["kind"]
		var walk: float = KINDS[kind][0]
		var run: float = KINDS[kind][1]

		# run over by the car
		var dc := Vector2(a.global_position.x - cp.x, a.global_position.z - cp.z).length()
		if dc < 1.9 and cspeed > 3.5:
			an["dead"] = true
			(an["model"] as Node3D).rotation.z = PI / 2.0
			(an["model"] as Node3D).position.y = 0.2
			for l in an["legs"]:
				(l[0] as Node3D).rotation.x = 0.0
			continue

		# scared?
		var away := Vector3.ZERO
		var dp := Vector2(a.global_position.x - pp.x, a.global_position.z - pp.z)
		if dp.length() < 6.0:
			away += Vector3(dp.x, 0, dp.y).normalized()
		var dcar := Vector2(a.global_position.x - cp.x, a.global_position.z - cp.z)
		if dcar.length() < 9.0 and cspeed > 2.0:
			away += Vector3(dcar.x, 0, dcar.y).normalized() * 1.5
		var speed := 0.0
		if away != Vector3.ZERO:
			an["dir"] = away.normalized()
			an["state"] = "run"
			an["t"] = 1.2
			speed = run
		else:
			an["t"] -= delta
			if an["t"] <= 0.0:
				if an["state"] == "walk" or an["state"] == "run":
					an["state"] = "idle"
					an["dir"] = Vector3.ZERO
					an["t"] = randf_range(2.0, 6.0)
				else:
					an["state"] = "walk"
					var ang := randf() * TAU
					an["dir"] = Vector3(sin(ang), 0, cos(ang))
					an["t"] = randf_range(2.0, 5.0)
			speed = walk if an["state"] == "walk" else 0.0

		# keep inside the world
		var gp := a.global_position
		if absf(gp.x) > HALF or absf(gp.z) > HALF:
			an["dir"] = Vector3(-gp.x, 0, -gp.z).normalized()
			speed = maxf(speed, walk)

		a.velocity = an["dir"] * speed
		a.velocity.y = -2.0
		a.move_and_slide()
		a.global_position.y = 0.0
		var mdl: Node3D = an["model"]
		var moving: bool = speed > 0.1 and an["dir"] != Vector3.ZERO
		var running: bool = an["state"] == "run"
		if moving:
			var target := atan2(an["dir"].x, an["dir"].z)
			a.rotation.y = lerp_angle(a.rotation.y, target, clampf(8.0 * delta, 0.0, 1.0))
			an["phase"] += delta * minf(4.0 + speed * 1.4, 15.0)
		var amp := (0.85 if running else 0.5) * (0.7 if kind == "rabbit" else 1.0)
		var k := clampf(10.0 * delta, 0.0, 1.0)
		for l in an["legs"]:
			var leg: Node3D = l[0]
			var goal := sin(an["phase"]) * amp * float(l[1]) if moving else 0.0
			leg.rotation.x = lerpf(leg.rotation.x, goal, k)
		if moving:
			if kind == "rabbit":     # hops
				mdl.position.y = absf(sin(an["phase"])) * (0.22 if running else 0.1)
				mdl.rotation.x = -sin(an["phase"]) * 0.25
			else:
				mdl.position.y = absf(sin(an["phase"] * 2.0)) * (0.05 if running else 0.02)
				mdl.rotation.z = sin(an["phase"]) * (0.05 if running else 0.03)
		else:
			mdl.position.y = lerpf(mdl.position.y, 0.0, k)
			mdl.rotation.x = lerpf(mdl.rotation.x, 0.0, k)
			mdl.rotation.z = lerpf(mdl.rotation.z, 0.0, k)
