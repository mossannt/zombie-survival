extends Control
## Touch controls:
##  - Left side of the screen: floating joystick (appears where you touch)
##  - Two fingers (pinch): zoom camera in / out
##  - Desktop testing: mouse drag = joystick, mouse wheel / trackpad pinch = zoom

signal zoom_changed(factor: float)   # >1 = fingers spread (zoom in)

const RADIUS := 110.0
const DEAD := 0.12
const JOY_ZONE := 0.5   # left 50% of screen starts the joystick
const CONVERT_MS := 300 # 2nd finger within this time after the 1st => pinch, not joystick

var output := Vector2.ZERO
## false while driving (the car has its own buttons)
var active := true
## screen area taken by UI (hotbar): touches there never start the joystick
var blocked := Rect2()

var _touches := {}          # index -> Vector2 (all active fingers)
var _joy_index := -1
var _joy_origin := Vector2.ZERO
var _joy_pos := Vector2.ZERO
var _joy_start_ms := 0
var _pinch_prev := 0.0
var _idle_center := Vector2(180, 540)


func _ready() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	get_viewport().size_changed.connect(_on_resize)
	_on_resize()


func _on_resize() -> void:
	var s := get_viewport_rect().size
	_idle_center = Vector2(minf(180.0, s.x * 0.18), s.y - 170.0)
	queue_redraw()


func set_active(value: bool) -> void:
	active = value
	visible = value
	if not value:
		_touches.clear()
		_release_joy()


func _input(event: InputEvent) -> void:
	if not active and (event is InputEventScreenTouch or event is InputEventScreenDrag):
		return
	if event is InputEventScreenTouch:
		var e := event as InputEventScreenTouch
		if e.pressed and blocked.has_point(e.position):
			return
		if e.pressed:
			_touches[e.index] = e.position
			_on_down(e.index, e.position)
		else:
			_touches.erase(e.index)
			_on_up(e.index)
	elif event is InputEventScreenDrag:
		var d := event as InputEventScreenDrag
		_touches[d.index] = d.position
		if d.index == _joy_index:
			_update_joy(d.position)
		_update_pinch()
	elif event is InputEventMouseButton:
		var m := event as InputEventMouseButton
		if m.pressed and m.button_index == MOUSE_BUTTON_WHEEL_UP:
			zoom_changed.emit(1.1)
		elif m.pressed and m.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			zoom_changed.emit(1.0 / 1.1)
	elif event is InputEventMagnifyGesture:
		zoom_changed.emit((event as InputEventMagnifyGesture).factor)


func _on_down(index: int, pos: Vector2) -> void:
	var width := get_viewport_rect().size.x
	var others := _touches.size() - 1

	# 2nd finger landed very soon after the 1st started the joystick => treat as pinch
	if others == 1 and _joy_index != -1 \
			and Time.get_ticks_msec() - _joy_start_ms < CONVERT_MS:
		_release_joy()

	if _joy_index == -1 and pos.x < width * JOY_ZONE and _free_fingers_excluding(index) == 0:
		_joy_index = index
		_joy_origin = pos
		_joy_pos = pos
		_joy_start_ms = Time.get_ticks_msec()
		output = Vector2.ZERO
		queue_redraw()
	_reset_pinch()


func _on_up(index: int) -> void:
	if index == _joy_index:
		_release_joy()
	_reset_pinch()


func _release_joy() -> void:
	_joy_index = -1
	output = Vector2.ZERO
	queue_redraw()


func _free_fingers_excluding(index: int) -> int:
	# Fingers that are down, are not the joystick and are not `index`
	var n := 0
	for k in _touches.keys():
		if k != index and k != _joy_index:
			n += 1
	return n


func _update_joy(pos: Vector2) -> void:
	var off := pos - _joy_origin
	if off.length() > RADIUS:
		off = off.normalized() * RADIUS
	_joy_pos = _joy_origin + off
	var v := off / RADIUS
	output = Vector2.ZERO if v.length() < DEAD else v
	queue_redraw()


func _pinch_fingers() -> Array:
	var arr: Array = []
	for k in _touches.keys():
		if k != _joy_index:
			arr.append(_touches[k])
	return arr


func _reset_pinch() -> void:
	var f := _pinch_fingers()
	_pinch_prev = (f[0] as Vector2).distance_to(f[1]) if f.size() >= 2 else 0.0


func _update_pinch() -> void:
	var f := _pinch_fingers()
	if f.size() < 2:
		return
	var dist := (f[0] as Vector2).distance_to(f[1])
	if _pinch_prev > 1.0 and dist > 1.0:
		zoom_changed.emit(dist / _pinch_prev)
	_pinch_prev = dist


func _draw() -> void:
	var active := _joy_index != -1
	var center := _joy_origin if active else _idle_center
	var knob := _joy_pos if active else _idle_center
	var a := 0.45 if active else 0.2
	draw_circle(center, RADIUS, Color(1, 1, 1, a * 0.35))
	draw_arc(center, RADIUS, 0.0, TAU, 48, Color(1, 1, 1, a + 0.15), 3.0, true)
	draw_circle(knob, 42.0, Color(1, 1, 1, a + 0.25))
