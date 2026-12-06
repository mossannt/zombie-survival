extends Node3D
## Builds the whole level from code: ground, crates, light, isometric camera,
## player, zombies and touch controls.

const PlayerScript = preload("res://scripts/player.gd")
const ZombieScript = preload("res://scripts/zombie.gd")
const VirtualInput = preload("res://scripts/virtual_input.gd")
const HudScript = preload("res://scripts/hud.gd")
const InventoryScript = preload("res://scripts/inventory.gd")
const CarScript = preload("res://scripts/car.gd")
const CarControls = preload("res://scripts/car_controls.gd")
const ConsoleScript = preload("res://scripts/console.gd")
const HouseScript = preload("res://scripts/house.gd")
const WeatherScript = preload("res://scripts/weather.gd")
const ForestScript = preload("res://scripts/forest.gd")
const AnimalsScript = preload("res://scripts/animals.gd")
const BloodScript = preload("res://scripts/blood.gd")
const PerfScript = preload("res://scripts/perf.gd")
const HOUSE_POS := Vector3(-24.0, 0.0, -16.0)

const ZOMBIE_COUNT := 10
const WORLD_HALF := 60.0
const CAM_YAW := deg_to_rad(45.0)
const CAM_PITCH := deg_to_rad(-35.264)   # true isometric angle
const ZOOM_MIN := 5.0     # orthographic size (smaller = closer)
const ZOOM_MAX := 28.0

var player
var camera: Camera3D
var joystick
var hud
var inventory
var car
var car_btn: Button
var lights_btn: Button
var night_btn: Button
var night := false
var house
var weather
var forest
var perf
var ground_mat: StandardMaterial3D
var _ground_tex := {}
var animals
var _env: Environment
var _sun: DirectionalLight3D
var controls
var _btn_driving := false
var driving := false
var _spawn_timer := 4.0
var _cam_size := 12.0


func _ready() -> void:
	randomize()
	process_priority = 100   # run after characters so camera follows the interpolated model
	_make_environment()
	_make_ground()
	_make_player()
	_make_house()
	_make_car()
	_make_nature()
	_make_zombies()
	_make_camera()
	_make_ui()
	perf = PerfScript.new()
	perf.main = self
	add_child(perf)
	weather = WeatherScript.new()
	weather.main = self
	add_child(weather)


func _physics_process(delta: float) -> void:
	if driving:
		var alive: bool = not player.dead
		car.throttle = controls.throttle if alive else 0.0
		car.brake = controls.brake if alive else 0.0
		car.steer_input = controls.steer if alive else 0.0
		player.input_vec = Vector2.ZERO
		player.teleport(car.global_position)
	else:
		player.input_vec = joystick.output
		car.throttle = 0.0
		car.brake = 0.0
		car.steer_input = 0.0
	_update_car_button()
	_spawn_timer -= delta
	if _spawn_timer <= 0.0:
		_spawn_timer = 4.0
		if get_tree().get_nodes_in_group("zombies").size() < ZOMBIE_COUNT:
			_spawn_zombie(28.0, 40.0)


func _place_car_btn(is_driving: bool) -> void:
	_btn_driving = is_driving
	if is_driving:
		# top-right, away from the pedals
		car_btn.set_anchors_preset(Control.PRESET_TOP_RIGHT)
		car_btn.offset_left = -260.0
		car_btn.offset_top = 40.0
		car_btn.offset_right = -40.0
		car_btn.offset_bottom = 130.0
	else:
		car_btn.set_anchors_preset(Control.PRESET_BOTTOM_RIGHT)
		car_btn.offset_left = -260.0
		car_btn.offset_top = -140.0
		car_btn.offset_right = -40.0
		car_btn.offset_bottom = -40.0


func _update_car_button() -> void:
	lights_btn.visible = driving and not player.dead
	if player.dead:
		car_btn.visible = false
		return
	if driving:
		if not _btn_driving:
			_place_car_btn(true)
		car_btn.text = "Exit car"
		car_btn.visible = true
	else:
		if _btn_driving:
			_place_car_btn(false)
		var d: Vector3 = car.global_position - player.global_position
		d.y = 0.0
		car_btn.text = "Enter car"
		car_btn.visible = d.length() < 3.8


func _on_car_button() -> void:
	if driving:
		if car.get_speed_kmh() > 10.0:
			hud.notify("Stop the car first")
			return
		driving = false
		car.driven = false
		controls.visible = false
		joystick.set_active(true)
		var side: Vector3 = car.global_transform.basis.x * 2.2
		player.set_in_car(false)
		player.teleport(car.global_position + side)
	else:
		driving = true
		car.driven = true
		controls.visible = true
		joystick.set_active(false)
		player.set_in_car(true)


func _on_lights_button() -> void:
	car.lights_on = not car.lights_on
	lights_btn.text = "Lights: ON" if car.lights_on else "Lights: OFF"


func _on_night_button() -> void:
	night = not night
	night_btn.text = "Day" if night else "Night"
	if night:
		_env.background_color = Color(0.015, 0.02, 0.035)
		_env.ambient_light_color = Color(0.3, 0.36, 0.6)
		_env.ambient_light_energy = 0.35
		_sun.light_color = Color(0.5, 0.6, 1.0)
		_sun.light_energy = 0.12
	else:
		_env.background_color = Color(0.08, 0.09, 0.11)
		_env.ambient_light_color = Color(0.55, 0.6, 0.7)
		_env.ambient_light_energy = 0.7
		_sun.light_color = Color(1, 1, 1)
		_sun.light_energy = 1.1


func _on_car_crash(impact: float) -> void:
	if not driving:
		return
	var dmg := (impact - 6.0) * 2.0
	if dmg > 0.0:
		player.take_damage(dmg)
		hud.notify("Crash!")


func _process(delta: float) -> void:
	# smooth camera follow + smooth zoom (wider view the faster the car goes)
	var offset := Basis.from_euler(Vector3(CAM_PITCH, CAM_YAW, 0.0)) * Vector3(0, 0, 50)
	var follow: Vector3 = car.global_position if driving else player.visual.global_position
	var want: Vector3 = follow + Vector3(0, 0.9, 0) + offset
	var k := 12.0 if driving else 8.0
	camera.global_position = camera.global_position.lerp(want, 1.0 - exp(-k * delta))
	var target_size := _cam_size
	if driving:
		target_size *= 1.0 + clampf(car.get_speed_kmh() / 90.0, 0.0, 1.0) * 0.35
	camera.size = lerpf(camera.size, target_size, clampf(8.0 * delta, 0.0, 1.0))


func _on_zoom(factor: float) -> void:
	# fingers spreading (factor>1) => zoom in => smaller ortho size
	_cam_size = clampf(_cam_size / factor, ZOOM_MIN, ZOOM_MAX)


func _make_environment() -> void:
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color(0.08, 0.09, 0.11)
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.55, 0.6, 0.7)
	env.ambient_light_energy = 0.7
	_env = env
	var we := WorldEnvironment.new()
	we.environment = env
	add_child(we)

	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-55, 30, 0)
	sun.light_energy = 1.1
	sun.shadow_enabled = true
	sun.directional_shadow_max_distance = 30.0
	sun.directional_shadow_mode = DirectionalLight3D.SHADOW_ORTHOGONAL   # one cascade: much cheaper
	_sun = sun
	add_child(sun)


func _make_ground() -> void:
	var body := StaticBody3D.new()
	add_child(body)

	var col := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(WORLD_HALF * 2.0, 1.0, WORLD_HALF * 2.0)
	col.shape = box
	col.position.y = -0.5
	body.add_child(col)

	var mat := StandardMaterial3D.new()
	mat.albedo_texture = _season_ground("summer")
	ground_mat = mat
	mat.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST_WITH_MIPMAPS
	mat.uv1_scale = Vector3(WORLD_HALF, WORLD_HALF, 1.0)
	mat.roughness = 1.0

	var plane := PlaneMesh.new()
	plane.size = Vector2(WORLD_HALF * 2.0, WORLD_HALF * 2.0)
	plane.material = mat
	var mi := MeshInstance3D.new()
	mi.mesh = plane
	body.add_child(mi)


## procedural tiled ground (so movement is visible), one look per season
func _season_ground(season: String) -> ImageTexture:
	if _ground_tex.has(season):
		return _ground_tex[season]
	var rng := RandomNumberGenerator.new()
	rng.seed = 77
	var img := Image.create(64, 64, false, Image.FORMAT_RGB8)
	for y in 64:
		for x in 64:
			var even := ((x / 32 + y / 32) % 2 == 0)
			var n := rng.randf_range(-0.04, 0.04)
			var base: Color
			match season:
				"autumn":
					base = Color(0.37, 0.3, 0.16) if even else Color(0.33, 0.26, 0.14)
					var r := rng.randf()
					if r < 0.07:
						base = Color(0.72, 0.38, 0.1)      # fallen orange leaves
					elif r < 0.11:
						base = Color(0.5, 0.17, 0.09)      # red leaves
					elif r < 0.15:
						base = Color(0.3, 0.36, 0.18)      # green leftovers
				"winter":
					base = Color(0.84, 0.88, 0.92) if even else Color(0.77, 0.82, 0.88)
					n = rng.randf_range(-0.03, 0.03)
					if rng.randf() < 0.035:
						base = Color(0.4, 0.42, 0.34)      # grass poking through the snow
				_:
					base = Color(0.27, 0.36, 0.22) if even else Color(0.24, 0.32, 0.2)
			if x % 32 == 0 or y % 32 == 0:
				base = base.darkened(0.12 if season == "winter" else 0.25)
			img.set_pixel(x, y, Color(base.r + n, base.g + n, base.b + n))
	var tex := ImageTexture.create_from_image(img)
	_ground_tex[season] = tex
	return tex


func set_ground_season(season: String) -> void:
	if ground_mat != null:
		ground_mat.albedo_texture = _season_ground(season)


func _make_crates() -> void:
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.45, 0.33, 0.2)
	mat.roughness = 0.9
	for i in 25:
		var size := Vector3(randf_range(1.0, 2.5), randf_range(0.8, 1.4), randf_range(1.0, 2.5))
		var pos := Vector3(randf_range(-40, 40), size.y * 0.5, randf_range(-40, 40))
		if pos.length() < 10.0:
			continue
		if pos.x > HOUSE_POS.x - 12.0 and pos.x < HOUSE_POS.x + 19.0 and absf(pos.z - (HOUSE_POS.z + 1.0)) < 11.0:
			continue   # keep the house area free
		var body := StaticBody3D.new()
		body.position = pos
		body.rotation.y = randf() * TAU
		add_child(body)
		var mesh := BoxMesh.new()
		mesh.size = size
		mesh.material = mat
		var mi := MeshInstance3D.new()
		mi.mesh = mesh
		body.add_child(mi)
		var col := CollisionShape3D.new()
		var shape := BoxShape3D.new()
		shape.size = size
		col.shape = shape
		body.add_child(col)


func _make_player() -> void:
	player = CharacterBody3D.new()
	player.set_script(PlayerScript)
	player.cam_yaw = CAM_YAW
	player.position = Vector3(0, 0.05, 0)
	add_child(player)


func _make_nature() -> void:
	forest = ForestScript.new()
	forest.main = self
	add_child(forest)
	var blood := BloodScript.new()
	add_child(blood)
	animals = AnimalsScript.new()
	animals.main = self
	add_child(animals)


func _make_house() -> void:
	house = HouseScript.new()
	house.main = self
	house.position = HOUSE_POS
	add_child(house)


func _make_car() -> void:
	car = CharacterBody3D.new()
	car.set_script(CarScript)
	car.yaw = deg_to_rad(135.0)
	car.position = Vector3(5.0, 0.05, -3.0)
	add_child(car)
	car.crashed.connect(_on_car_crash)


func _make_zombies() -> void:
	for i in ZOMBIE_COUNT:
		_spawn_zombie(10.0, 30.0)


func _spawn_zombie(rmin: float, rmax: float) -> void:
	var z = CharacterBody3D.new()
	z.set_script(ZombieScript)
	z.target = player
	var a := randf() * TAU
	var r := randf_range(rmin, rmax)
	var c: Vector3 = player.global_position
	var x := clampf(c.x + sin(a) * r, -WORLD_HALF + 2.0, WORLD_HALF - 2.0)
	var zz := clampf(c.z + cos(a) * r, -WORLD_HALF + 2.0, WORLD_HALF - 2.0)
	z.position = Vector3(x, 0.05, zz)
	add_child(z)


func _make_camera() -> void:
	camera = Camera3D.new()
	camera.projection = Camera3D.PROJECTION_ORTHOGONAL
	camera.size = _cam_size
	camera.near = 0.1
	camera.far = 200.0
	camera.rotation = Vector3(CAM_PITCH, CAM_YAW, 0.0)
	add_child(camera)
	camera.global_position = player.global_position + \
		Basis.from_euler(camera.rotation) * Vector3(0, 0, 50)


func _make_ui() -> void:
	var layer := CanvasLayer.new()
	add_child(layer)
	joystick = VirtualInput.new()
	layer.add_child(joystick)
	joystick.zoom_changed.connect(_on_zoom)
	hud = HudScript.new()
	hud.player = player
	layer.add_child(hud)
	inventory = InventoryScript.new()
	inventory.main = self
	layer.add_child(inventory)
	inventory.give("bat")     # starting weapon (slot 1, already selected)
	controls = CarControls.new()
	controls.car = car
	controls.visible = false
	layer.add_child(controls)
	car_btn = Button.new()
	car_btn.text = "Enter car"
	car_btn.add_theme_font_size_override("font_size", 30)
	car_btn.set_anchors_preset(Control.PRESET_BOTTOM_RIGHT)
	car_btn.offset_left = -260.0
	car_btn.offset_top = -140.0
	car_btn.offset_right = -40.0
	car_btn.offset_bottom = -40.0
	car_btn.visible = false
	car_btn.pressed.connect(_on_car_button)
	layer.add_child(car_btn)

	night_btn = _side_button("Night", 150.0)
	night_btn.visible = true
	night_btn.pressed.connect(_on_night_button)
	layer.add_child(night_btn)
	lights_btn = _side_button("Lights: ON", 240.0)
	lights_btn.visible = false
	lights_btn.pressed.connect(_on_lights_button)
	layer.add_child(lights_btn)

	var console := ConsoleScript.new()
	console.main = self
	layer.add_child(console)


## small button in the right column (below the Exit button), top = distance from the screen top
func _side_button(text: String, top: float) -> Button:
	var b := Button.new()
	b.text = text
	b.add_theme_font_size_override("font_size", 26)
	b.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	b.offset_left = -260.0
	b.offset_right = -40.0
	b.offset_top = top
	b.offset_bottom = top + 70.0
	return b
