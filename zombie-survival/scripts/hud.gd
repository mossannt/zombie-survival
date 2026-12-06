extends Control
## Health / hunger / thirst bars, pickup messages and the game-over screen.

var player

var _msg := ""
var _msg_t := 0.0


func _ready() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE


func notify(text: String) -> void:
	_msg = text
	_msg_t = 2.0


func _process(delta: float) -> void:
	_msg_t = maxf(_msg_t - delta, 0.0)
	queue_redraw()


func _input(event: InputEvent) -> void:
	if player != null and player.dead and _tapped(event):
		get_tree().reload_current_scene()


func _tapped(event: InputEvent) -> bool:
	return (event is InputEventScreenTouch and event.pressed) \
		or (event is InputEventMouseButton and event.pressed)


func _bar(pos: Vector2, label: String, value: float, col: Color) -> void:
	var font := ThemeDB.fallback_font
	var size := Vector2(220, 20)
	draw_string(font, pos + Vector2(0, -4), label, HORIZONTAL_ALIGNMENT_LEFT, -1, 18, Color.WHITE)
	draw_rect(Rect2(pos, size), Color(0, 0, 0, 0.55))
	draw_rect(Rect2(pos, Vector2(size.x * clampf(value / 100.0, 0.0, 1.0), size.y)), col)
	draw_rect(Rect2(pos, size), Color(1, 1, 1, 0.5), false, 2.0)


func _draw() -> void:
	if player == null:
		return
	var font := ThemeDB.fallback_font
	var low_h: bool = player.hunger < 20.0
	var low_t: bool = player.thirst < 20.0
	_bar(Vector2(24, 40), "Health", player.health, Color(0.85, 0.2, 0.2))
	_bar(Vector2(24, 86), "Hunger", player.hunger, Color(0.9, 0.55, 0.1) if not low_h else Color(1, 0.2, 0.1))
	_bar(Vector2(24, 132), "Thirst", player.thirst, Color(0.25, 0.6, 0.95) if not low_t else Color(1, 0.2, 0.1))
	if _msg_t > 0.0:
		var s := get_viewport_rect().size
		draw_string(font, Vector2(0, 90), _msg, HORIZONTAL_ALIGNMENT_CENTER, s.x, 26, Color(1, 1, 1, clampf(_msg_t, 0.0, 1.0)))
	if player.dead:
		var s2 := get_viewport_rect().size
		draw_rect(Rect2(Vector2.ZERO, s2), Color(0, 0, 0, 0.7))
		draw_string(font, Vector2(0, s2.y * 0.45), "YOU DIED", HORIZONTAL_ALIGNMENT_CENTER, s2.x, 64, Color(0.9, 0.15, 0.15))
		draw_string(font, Vector2(0, s2.y * 0.45 + 50), "Tap to restart", HORIZONTAL_ALIGNMENT_CENTER, s2.x, 28, Color.WHITE)
