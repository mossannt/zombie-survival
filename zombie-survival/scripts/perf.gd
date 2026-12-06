extends Node
## FPS counter (next to the health bars) + automatic quality control.
## Quality tiers lower the 3D resolution (the UI stays sharp) and switch shadows off.
## It only ever goes DOWN on its own (so it never flaps); type "quality 0..3" in the console
## to pick a tier by hand.

const TIERS := [
	# [3D resolution scale, sun shadows, rain share]
	[1.0, true, 1.0],
	[0.75, true, 0.8],
	[0.6, false, 0.6],
	[0.45, false, 0.4],
]
const START_TIER := 2

var main
var level := START_TIER
var rain_factor := 1.0

var _label: Label
var _acc := 0.0
var _frames := 0
var _label_t := 0.0
var _cooldown := 4.0           # let the scene settle before judging


func _ready() -> void:
	var layer := CanvasLayer.new()
	layer.layer = 5
	add_child(layer)
	_label = Label.new()
	_label.position = Vector2(340, 24)
	_label.add_theme_font_size_override("font_size", 26)
	_label.add_theme_color_override("font_color", Color(1, 1, 0.6))
	_label.add_theme_color_override("font_outline_color", Color(0, 0, 0))
	_label.add_theme_constant_override("outline_size", 6)
	_label.text = "FPS --"
	layer.add_child(_label)
	apply(level)


func apply(l: int) -> void:
	level = clampi(l, 0, TIERS.size() - 1)
	var t: Array = TIERS[level]
	if main != null:
		main.get_viewport().scaling_3d_mode = Viewport.SCALING_3D_MODE_BILINEAR
		main.get_viewport().scaling_3d_scale = t[0]
		main._sun.shadow_enabled = t[1]
	rain_factor = t[2]


func _process(delta: float) -> void:
	_frames += 1
	_acc += delta
	_label_t += delta
	if _label_t >= 0.3:
		_label.text = "FPS %d  (Q%d)" % [Engine.get_frames_per_second(), level]
		_label_t = 0.0
	# judge the average over 2 s windows
	if _acc >= 2.0:
		var avg := float(_frames) / _acc
		_frames = 0
		_acc = 0.0
		_cooldown -= 2.0
		if _cooldown <= 0.0 and avg < 26.0 and level < TIERS.size() - 1:
			apply(level + 1)
			_cooldown = 4.0
