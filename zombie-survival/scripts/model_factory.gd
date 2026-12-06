extends RefCounted
## Loads Humanoid.fbx, auto-scales it to a target height, puts the feet at y=0
## and centers it. Returns a Node3D whose origin is at the character's feet.

const MODEL_PATH := "res://assets/Humanoid.fbx"
const TEX_PATH := "res://assets/NonOverlapping.png"
const TARGET_HEIGHT := 1.8
## If the character walks backwards/sideways, change this to PI or PI/2.
const FACING_OFFSET := 0.0


static func build(tint: Color) -> Node3D:
	var holder := Node3D.new()
	var fit := Node3D.new()
	holder.add_child(fit)

	var scene = load(MODEL_PATH)
	if scene == null:
		push_warning("Could not load %s - using placeholder capsule" % MODEL_PATH)
		var mi := MeshInstance3D.new()
		var cap := CapsuleMesh.new()
		cap.height = TARGET_HEIGHT
		cap.radius = 0.3
		mi.mesh = cap
		mi.position.y = TARGET_HEIGHT * 0.5
		mi.material_override = _make_material(tint)
		holder.add_child(mi)
		return holder

	var inst: Node3D = scene.instantiate()
	fit.add_child(inst)

	var meshes: Array = []
	var boxes: Array = []
	_collect(inst, Transform3D.IDENTITY, meshes, boxes)

	var mat := _make_material(tint)
	for m in meshes:
		(m as MeshInstance3D).material_override = mat

	if boxes.size() > 0:
		var total: AABB = boxes[0]
		for i in range(1, boxes.size()):
			total = total.merge(boxes[i])
		var h: float = max(total.size.y, 0.0001)
		var s: float = TARGET_HEIGHT / h
		var c := total.get_center()
		fit.scale = Vector3.ONE * s
		fit.position = Vector3(-c.x * s, -total.position.y * s, -c.z * s)
	return holder


static func _make_material(tint: Color) -> StandardMaterial3D:
	var mat := StandardMaterial3D.new()
	if ResourceLoader.exists(TEX_PATH):
		mat.albedo_texture = load(TEX_PATH)
	mat.albedo_color = tint
	mat.roughness = 0.9
	return mat


static func _collect(node: Node, xf: Transform3D, meshes: Array, boxes: Array) -> void:
	var cur := xf
	if node is Node3D:
		cur = xf * (node as Node3D).transform
	if node is MeshInstance3D:
		var mi := node as MeshInstance3D
		if mi.mesh != null:
			meshes.append(mi)
			boxes.append(cur * mi.mesh.get_aabb())
	for c in node.get_children():
		_collect(c, cur, meshes, boxes)
