extends Control
## Driving touch controls (shown only while in the car).
##   left  : steer left / steer right
##   right : gas (top) and brake / reverse (bottom)
## Multi-touch: you can hold steer + gas at the same time.

var car          # set by main, used for the speed display

var steer := 0.0       # -1 left, +1 right
var throttle := 0.0    # 0..1, ramps up/down smoothly
var brake := 0.0       # 0..1

var _touches := {}     # finger index -> position
var _left := false
var _right := false
var _gas := false
var _rev := false

const MARGIN := 40.0
const BTN_W := 190.0
const BTN_H := 150.0
const GAP := 20.0


func _ready() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE


func _rects() -> Dictionary:
	var s := get_viewport_rect().size
	return {
		"left": Rect2(MARGIN, s.y - MARGIN - BTN_H, BTN_W, BTN_H),
		"right": Rect2(MARGIN + BTN_W + GAP, s.y - MARGIN - BTN_H, BTN_W, BTN_H),
		"rev": Rect2(s.x - MARGIN - BTN_W, s.y - MARGIN - BTN_H, BTN_W, BTN_H),
		"gas": Rect2(s.x - MARGIN - BTN_W, s.y - MARGIN - BTN_H * 2.0 - GAP, BTN_W, BTN_H),
	}


func _input(event: InputEvent) -> void:
	if not visible:
		return
	if event is InputEventScreenTouch:
		var e := event as InputEventScreenTouch
		if e.pressed:
			_touches[e.index] = e.position
		else:
			_touches.erase(e.index)
	elif event is InputEventScreenDrag:
		var d := event as InputEventScreenDrag
		_touches[d.index] = d.position


func _process(delta: float) -> void:
	if not visible:
		_touches.clear()
		steer = 0.0
		throttle = 0.0
		brake = 0.0
		return
	var r := _rects()
	_left = false
	_right = false
	_gas = false
	_rev = false
	for p in _touches.values():
		if (r["left"] as Rect2).has_point(p):
			_left = true
		if (r["right"] as Rect2).has_point(p):
			_right = true
		if (r["gas"] as Rect2).has_point(p):
			_gas = true
		if (r["rev"] as Rect2).has_point(p):
			_rev = true
	steer = (1.0 if _right else 0.0) - (1.0 if _left else 0.0)
	# pedals ramp so the car doesn't lurch
	throttle = move_toward(throttle, 1.0 if _gas else 0.0, (3.5 if _gas else 8.0) * delta)
	brake = move_toward(brake, 1.0 if _rev else 0.0, (5.0 if _rev else 8.0) * delta)
	queue_redraw()


func _button(rect: Rect2, pressed: bool, label: String) -> void:
	var font := ThemeDB.fallback_font
	draw_rect(rect, Color(1, 1, 1, 0.38 if pressed else 0.16))
	draw_rect(rect, Color(1, 1, 1, 0.75), false, 3.0)
	var fs := 30
	draw_string(font, Vector2(rect.position.x, rect.position.y + rect.size.y * 0.5 + fs * 0.35),
		label, HORIZONTAL_ALIGNMENT_CENTER, rect.size.x, fs, Color.WHITE)


func _arrow(rect: Rect2, pressed: bool, dir: float) -> void:
	draw_rect(rect, Color(1, 1, 1, 0.38 if pressed else 0.16))
	draw_rect(rect, Color(1, 1, 1, 0.75), false, 3.0)
	var c := rect.get_center()
	var pts := PackedVector2Array([
		c + Vector2(40.0 * dir, 0.0),
		c + Vector2(-25.0 * dir, -38.0),
		c + Vector2(-25.0 * dir, 38.0),
	])
	draw_colored_polygon(pts, Color(1, 1, 1, 0.9))


func _draw() -> void:
	if not visible:
		return
	var r := _rects()
	_arrow(r["left"], _left, -1.0)
	_arrow(r["right"], _right, 1.0)
	_button(r["gas"], _gas, "GAS")
	_button(r["rev"], _rev, "BRAKE / R")
	if car != null:
		var s := get_viewport_rect().size
		var fwd: float = car.get_forward_speed()
		var txt := "%d km/h" % int(round(car.get_speed_kmh()))
		if fwd < -0.5:
			txt = "R  " + txt
		draw_string(ThemeDB.fallback_font, Vector2(0, s.y - 60.0), txt,
			HORIZONTAL_ALIGNMENT_CENTER, s.x, 40, Color.WHITE)
