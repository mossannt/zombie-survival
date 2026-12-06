extends Node3D
## Rain with levels 0..5 (0 = off, 5 = storm).
##  1 drizzle ... 4 heavy rain, 5 storm: wind-blown rain, dark sky, lightning + thunder.
## Rain is drawn by a GPU particle emitter that follows the player, there is a generated
## rain-noise loop + thunder sound, and a darkening / lightning overlay. Indoors the rain
## and its sound fade out.

const MAX_AMOUNT := 3000
const NAMES := ["Off", "Drizzle", "Light", "Rain", "Heavy", "STORM"]
const AMOUNT := [0.0, 0.07, 0.2, 0.4, 0.65, 1.0]          # share of MAX_AMOUNT
const DARK := [0.0, 0.08, 0.16, 0.24, 0.33, 0.45]          # overlay alpha
const WIND := [0.0, 0.05, 0.12, 0.2, 0.32, 0.55]           # sideways lean of the drops
const SPEED := [0.0, 17.0, 19.0, 21.0, 24.0, 28.0]
const VOL_DB := [-80.0, -26.0, -20.0, -15.0, -10.0, -5.0]

var main                         # set by main.gd
var level := 0

var _rain: GPUParticles3D
var _pmat: ParticleProcessMaterial
var _dark: ColorRect
var _flash: ColorRect
var _rain_snd: AudioStreamPlayer
var _thunder_snd: AudioStreamPlayer
var _ratio := 0.0                # smoothed particle share
var _dark_a := 0.0
var _flash_a := 0.0
var _bolt_t := 6.0               # time to the next lightning
var _bolts_left := 0
var _bolt_gap := 0.0
var _thunder_t := -1.0           # delay until the thunder sound


func _ready() -> void:
	# ---- rain particles --------------------------------------------------
	_pmat = ParticleProcessMaterial.new()
	_pmat.particle_flag_align_y = true
	_pmat.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_BOX
	_pmat.emission_box_extents = Vector3(24.0, 0.5, 24.0)
	_pmat.direction = Vector3(0, -1, 0)
	_pmat.spread = 0.0
	_pmat.gravity = Vector3.ZERO
	_pmat.initial_velocity_min = 20.0
	_pmat.initial_velocity_max = 22.0

	var drop := BoxMesh.new()
	drop.size = Vector3(0.025, 0.7, 0.025)
	var dm := StandardMaterial3D.new()
	dm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	dm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	dm.albedo_color = Color(0.72, 0.82, 1.0, 0.5)
	drop.material = dm

	_rain = GPUParticles3D.new()
	_rain.amount = MAX_AMOUNT
	_rain.amount_ratio = 0.0
	_rain.lifetime = 0.85
	_rain.fixed_fps = 30
	_rain.preprocess = 0.85
	_rain.local_coords = false
	_rain.visibility_aabb = AABB(Vector3(-40, -25, -40), Vector3(80, 50, 80))
	_rain.process_material = _pmat
	_rain.draw_pass_1 = drop
	_rain.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_rain.emitting = false
	add_child(_rain)

	# ---- overlays (below the game UI) ---------------------------------------
	var l1 := CanvasLayer.new()
	l1.layer = -1
	add_child(l1)
	_dark = ColorRect.new()
	_dark.color = Color(0.03, 0.05, 0.1, 0.0)
	_dark.set_anchors_preset(Control.PRESET_FULL_RECT)
	_dark.mouse_filter = Control.MOUSE_FILTER_IGNORE
	l1.add_child(_dark)

	var l2 := CanvasLayer.new()
	l2.layer = 0
	add_child(l2)
	_flash = ColorRect.new()
	_flash.color = Color(0.85, 0.9, 1.0, 0.0)
	_flash.set_anchors_preset(Control.PRESET_FULL_RECT)
	_flash.mouse_filter = Control.MOUSE_FILTER_IGNORE
	l2.add_child(_flash)


	# ---- sounds (generated) -----------------------------------------------------
	_rain_snd = AudioStreamPlayer.new()
	_rain_snd.stream = _make_rain_loop()
	_rain_snd.volume_db = -80.0
	add_child(_rain_snd)
	_thunder_snd = AudioStreamPlayer.new()
	_thunder_snd.stream = _make_thunder()
	_thunder_snd.volume_db = -4.0
	add_child(_thunder_snd)

	set_level(0)


func set_level(l: int) -> void:
	level = clampi(l, 0, 5)
	var sp: float = SPEED[level]
	if level > 0:
		_pmat.initial_velocity_min = sp
		_pmat.initial_velocity_max = sp * 1.1
		_pmat.direction = Vector3(WIND[level], -1.0, WIND[level] * 0.4).normalized()
	_bolt_t = randf_range(3.0, 7.0)
	_bolts_left = 0
	if level == 0:
		_rain_snd.stop()
	elif not _rain_snd.playing:
		_rain_snd.play()


func _process(delta: float) -> void:
	if main == null or main.player == null:
		return
	# the emitter sits above the player and follows him (drops stay in the world)
	global_position = main.player.global_position + Vector3(0, 14.0, 0)

	var inside := false
	if main.get("house") != null:
		inside = main.house.player_inside
	var want: float = (AMOUNT[level] * (0.0 if inside else 1.0))
	_ratio = lerpf(_ratio, want, clampf(3.0 * delta, 0.0, 1.0))
	var pf: float = main.perf.rain_factor if main.get("perf") != null else 1.0
	_rain.amount_ratio = _ratio * pf
	_rain.emitting = _ratio > 0.01

	_dark_a = lerpf(_dark_a, DARK[level], clampf(1.5 * delta, 0.0, 1.0))
	_dark.color.a = _dark_a
	_dark.visible = _dark_a > 0.01

	var vol: float = VOL_DB[level] - (9.0 if inside else 0.0)
	_rain_snd.volume_db = lerpf(_rain_snd.volume_db, vol, clampf(3.0 * delta, 0.0, 1.0))

	_update_lightning(delta)


func _update_lightning(delta: float) -> void:
	# lightning only in a storm (5), a few far flashes in heavy rain (4)
	if level >= 4:
		_bolt_t -= delta
		if _bolt_t <= 0.0:
			_bolt_t = randf_range(4.0, 9.0) if level == 5 else randf_range(14.0, 26.0)
			_bolts_left = 2 if randf() < 0.5 else 1
			_bolt_gap = 0.0
	if _bolts_left > 0:
		_bolt_gap -= delta
		if _bolt_gap <= 0.0:
			_flash_a = 0.75 if level == 5 else 0.35
			_bolts_left -= 1
			_bolt_gap = 0.12
			if _thunder_t < 0.0:
				_thunder_t = randf_range(0.4, 2.0)
	_flash_a = maxf(_flash_a - delta * 3.5, 0.0)
	_flash.color.a = _flash_a
	_flash.visible = _flash_a > 0.01
	if _thunder_t >= 0.0:
		_thunder_t -= delta
		if _thunder_t < 0.0:
			_thunder_snd.volume_db = -4.0 if level == 5 else -12.0
			_thunder_snd.play()
			_thunder_t = -1.0


# ---- generated audio -------------------------------------------------------------
func _make_rain_loop() -> AudioStreamWAV:
	var rate := 22050
	var n := rate * 2
	var data := PackedByteArray()
	data.resize(n * 2)
	var y := 0.0
	var y2 := 0.0
	for i in n:
		var x := randf_range(-1.0, 1.0)
		y += 0.55 * (x - y)          # hiss
		y2 += 0.08 * (x - y2)        # softer body
		var v := clampf((y * 0.5 + y2 * 1.3) * 0.5, -1.0, 1.0)
		data.encode_s16(i * 2, int(v * 14000.0))
	var w := AudioStreamWAV.new()
	w.format = AudioStreamWAV.FORMAT_16_BITS
	w.mix_rate = rate
	w.stereo = false
	w.data = data
	w.loop_mode = AudioStreamWAV.LOOP_FORWARD
	w.loop_begin = 0
	w.loop_end = n
	return w


func _make_thunder() -> AudioStreamWAV:
	var rate := 22050
	var n := rate * 4
	var data := PackedByteArray()
	data.resize(n * 2)
	var y := 0.0
	for i in n:
		var t := float(i) / rate
		var env := exp(-t * 0.9) * minf(t * 12.0, 1.0)
		var rumble := 1.0 + 0.5 * sin(t * 9.0)
		y += 0.03 * (randf_range(-1.0, 1.0) - y)
		var v := clampf(y * 9.0 * env * rumble, -1.0, 1.0)
		data.encode_s16(i * 2, int(v * 24000.0))
	var w := AudioStreamWAV.new()
	w.format = AudioStreamWAV.FORMAT_16_BITS
	w.mix_rate = rate
	w.stereo = false
	w.data = data
	return w
