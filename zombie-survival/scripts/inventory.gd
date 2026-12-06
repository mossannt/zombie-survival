extends Control
## Minecraft-style hotbar: 9 slots, one item per slot, no stacking.
## First version: food and drink only. Items are found lying around the house
## (tap one while standing close to pick it up). Tap a slot to select it, tap the
## selected slot again to use it (eat / drink). Desktop: keys 1-9.

const SLOTS := 9
const SLOT_SIZE := 76.0
const GAP := 6.0
const PICK_RADIUS := 70.0     # px: how close a tap must be to an item
const REACH := 4.5            # m: how close the player must be to pick it up

# id: [display name, hunger restored, thirst restored, message after use]
const ITEMS := {
	"water": ["Water", 0.0, 35.0, "You drank some water"],
	"tea": ["Tea", 0.0, 18.0, "You drank the tea"],
	"soup": ["Soup", 30.0, 5.0, "You ate the soup"],
	"meal": ["Meal", 45.0, 0.0, "You ate the meal"],
	"bat": ["Baseball Bat", 0.0, 0.0, ""],
}

var main                       # set by main.gd
var slots: Array = []          # item id per slot, "" = empty
var selected := 0

var _bar: HBoxContainer
var _buttons: Array = []
var _label: Label
var _icons := {}
var _t := 0.0
var _tap_ok := false
var _tap_idx := -1
var _tap_pos := Vector2.ZERO
var _tap_ms := 0


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)   # (set_anchors_preset alone leaves the size at 0)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	for i in SLOTS:
		slots.append("")
	for id in ITEMS:
		_icons[id] = _make_icon(id)

	_bar = HBoxContainer.new()
	_bar.add_theme_constant_override("separation", int(GAP))
	_bar.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	var w := SLOTS * SLOT_SIZE + (SLOTS - 1) * GAP
	_bar.offset_left = -w * 0.5
	_bar.offset_right = w * 0.5
	_bar.offset_top = -(SLOT_SIZE + 16.0)
	_bar.offset_bottom = -16.0
	add_child(_bar)
	for i in SLOTS:
		var b := Button.new()
		b.custom_minimum_size = Vector2(SLOT_SIZE, SLOT_SIZE)
		b.focus_mode = Control.FOCUS_NONE
		b.expand_icon = true
		b.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
		b.vertical_icon_alignment = VERTICAL_ALIGNMENT_CENTER
		b.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
		b.add_theme_constant_override("icon_max_width", int(SLOT_SIZE) - 22)
		b.pressed.connect(_on_slot.bind(i))
		_bar.add_child(b)
		_buttons.append(b)

	_label = Label.new()
	_label.add_theme_font_size_override("font_size", 24)
	_label.add_theme_color_override("font_outline_color", Color(0, 0, 0))
	_label.add_theme_constant_override("outline_size", 8)
	_label.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	_label.offset_left = -320.0
	_label.offset_right = 320.0
	_label.offset_top = -(SLOT_SIZE + 62.0)
	_label.offset_bottom = -(SLOT_SIZE + 24.0)
	_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	add_child(_label)
	_refresh()


# ---- slots ---------------------------------------------------------------------------------
func give(id: String) -> bool:
	if not ITEMS.has(id):
		return false
	for i in SLOTS:
		if slots[i] == "":
			slots[i] = id
			_refresh()
			return true
	return false


func _on_slot(i: int) -> void:
	if i == selected and slots[i] != "":
		_use(i)
	else:
		selected = i
	_refresh()


func _use(i: int) -> void:
	var id: String = slots[i]
	if id == "bat":
		return     # the bat is not consumed: tap the screen to swing it
	var p = main.player
	if id == "" or p == null or p.dead:
		return
	var it: Array = ITEMS[id]
	if float(it[1]) > 0.0:
		p.eat(float(it[1]))
	if float(it[2]) > 0.0:
		p.drink(float(it[2]))
	slots[i] = ""
	main.hud.notify(it[3])


func _style(sel: bool) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.05, 0.06, 0.08, 0.7)
	sb.set_corner_radius_all(6)
	sb.set_border_width_all(5 if sel else 2)
	sb.border_color = Color(1, 1, 1, 0.95) if sel else Color(0.6, 0.62, 0.66, 0.6)
	return sb


func _refresh() -> void:
	for i in SLOTS:
		var b: Button = _buttons[i]
		var sb := _style(i == selected)
		for st in ["normal", "hover", "pressed", "focus", "disabled"]:
			b.add_theme_stylebox_override(st, sb)
		var id: String = slots[i]
		b.icon = _icons[id] if id != "" else null
	var cur: String = slots[selected]
	if cur == "bat":
		_label.text = "Baseball Bat  -  tap the screen to swing"
	else:
		_label.text = "" if cur == "" else "%s  -  tap again to use" % ITEMS[cur][0]


# ---- pickups -------------------------------------------------------------------------------
func _pickups() -> Array:
	if main == null or main.house == null or main.house.props == null:
		return []
	return main.house.props.pickups


## index of the pickup under a screen position, or -1
func pickup_at(pos: Vector2) -> int:
	if main == null or main.player == null or main.driving or main.player.dead:
		return -1
	var cam := get_viewport().get_camera_3d()
	if cam == null:
		return -1
	var list := _pickups()
	var best := -1
	var bd := PICK_RADIUS
	for i in list.size():
		var n: Node3D = list[i]
		if not is_instance_valid(n) or not n.is_visible_in_tree():
			continue
		var c := n.global_position + Vector3(0, 0.15, 0)
		if cam.is_position_behind(c):
			continue
		var d := cam.unproject_position(c).distance_to(pos)
		if d < bd:
			bd = d
			best = i
	return best


func _try_pickup(i: int) -> void:
	var list := _pickups()
	var n: Node3D = list[i]
	var pp: Vector3 = main.player.global_position
	if Vector2(n.global_position.x - pp.x, n.global_position.z - pp.z).length() > REACH:
		main.hud.notify("Get closer")
		return
	var id: String = n.get_meta("pickup")
	if not give(id):
		main.hud.notify("Hotbar is full")
		return
	list.remove_at(i)
	n.queue_free()
	main.hud.notify("Picked up " + String(ITEMS[id][0]).to_lower())


func _input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo:
		var k: int = event.physical_keycode - KEY_1
		if k >= 0 and k < SLOTS:
			_on_slot(k)
		return
	if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT \
			and not DisplayServer.is_touchscreen_available():
		if _can_swing() and not _over_ui(event.position) and not _bar.get_global_rect().has_point(event.position):
			_swing()
		return
	if event is InputEventScreenDrag:
		if _tap_ok and event.index == _tap_idx and event.position.distance_to(_tap_pos) > 40.0:
			_tap_ok = false
		return
	if not (event is InputEventScreenTouch):
		return
	if not event.pressed:
		if _tap_ok and event.index == _tap_idx and Time.get_ticks_msec() - _tap_ms < 300 \
				and event.position.distance_to(_tap_pos) < 40.0:
			_swing()
		_tap_ok = false
		return
	if event.index != _tap_idx:
		_tap_ok = false      # a second finger = pinch / joystick, never a swing
	if not _bar.visible or _bar.get_global_rect().has_point(event.position):
		return
	var i := pickup_at(event.position)
	if i >= 0:
		_try_pickup(i)
		get_viewport().set_input_as_handled()
		return
	if _can_swing() and not _over_ui(event.position) and not _near_door(event.position):
		_tap_ok = true
		_tap_idx = event.index
		_tap_pos = event.position
		_tap_ms = Time.get_ticks_msec()


func _can_swing() -> bool:
	return main != null and main.player != null and not main.driving and not main.player.dead \
		and slots[selected] == "bat"


func _swing() -> void:
	if _can_swing():
		main.player.attack()


func _near_door(pos: Vector2) -> bool:
	var h = main.house
	if h == null:
		return false
	return h._menu.visible or h._door_at(pos, h.TAP_RADIUS) >= 0


## true if a button / text box / popup panel is under the finger
func _over_ui(pos: Vector2) -> bool:
	for c in get_parent().get_children():
		if c != self and _hit_ui(c, pos):
			return true
	return false


func _hit_ui(n: Node, pos: Vector2) -> bool:
	if n is Control:
		var ctl := n as Control
		if not ctl.visible:
			return false
		if (n is Button or n is LineEdit or n is PanelContainer) and ctl.get_global_rect().has_point(pos):
			return true
	for ch in n.get_children():
		if _hit_ui(ch, pos):
			return true
	return false


func _process(delta: float) -> void:
	if main == null:
		return
	_t += delta
	var show_bar: bool = not main.driving and main.player != null and not main.player.dead
	_bar.visible = show_bar
	_label.visible = show_bar
	if main.joystick != null:
		main.joystick.blocked = _bar.get_global_rect().grow(10.0) if show_bar else Rect2()
	if main.player != null and main.player.rig != null:
		main.player.rig.set_armed(slots[selected] == "bat" and not main.driving)
	# bobbing markers above the pickups
	var list := _pickups()
	for i in list.size():
		var n: Node3D = list[i]
		if is_instance_valid(n) and n.has_node("Mark"):
			var mk: Node3D = n.get_node("Mark")
			mk.position.y = float(mk.get_meta("base")) + sin(_t * 3.0 + i) * 0.05


# ---- pixel-art icons -------------------------------------------------------------------------
func _r(img: Image, x: int, y: int, w: int, h: int, c: Color) -> void:
	for yy in range(y, y + h):
		for xx in range(x, x + w):
			img.set_pixel(xx, yy, c)


func _make_icon(id: String) -> ImageTexture:
	var img := Image.create(16, 16, false, Image.FORMAT_RGBA8)
	img.fill(Color(0, 0, 0, 0))
	match id:
		"water":
			_r(img, 4, 3, 8, 11, Color(0.75, 0.85, 0.9))
			_r(img, 5, 4, 6, 9, Color(0.35, 0.6, 0.95))
			_r(img, 5, 4, 6, 3, Color(0.75, 0.88, 0.95))
		"tea":
			_r(img, 3, 6, 8, 8, Color(0.55, 0.3, 0.15))
			_r(img, 4, 7, 6, 2, Color(0.8, 0.5, 0.2))
			_r(img, 11, 7, 3, 1, Color(0.55, 0.3, 0.15))
			_r(img, 13, 8, 1, 3, Color(0.55, 0.3, 0.15))
			_r(img, 11, 11, 3, 1, Color(0.55, 0.3, 0.15))
			_r(img, 5, 2, 1, 3, Color(0.9, 0.9, 0.9, 0.7))
			_r(img, 8, 3, 1, 2, Color(0.9, 0.9, 0.9, 0.7))
		"soup":
			_r(img, 2, 8, 12, 2, Color(0.9, 0.9, 0.85))
			_r(img, 3, 10, 10, 2, Color(0.8, 0.8, 0.78))
			_r(img, 5, 12, 6, 2, Color(0.7, 0.7, 0.68))
			_r(img, 3, 7, 10, 2, Color(0.9, 0.5, 0.15))
			_r(img, 5, 7, 2, 1, Color(0.5, 0.75, 0.2))
		"bat":
			_r(img, 11, 1, 3, 3, Color(0.78, 0.58, 0.34))
			_r(img, 9, 3, 3, 3, Color(0.72, 0.52, 0.3))
			_r(img, 7, 5, 3, 3, Color(0.72, 0.52, 0.3))
			_r(img, 5, 7, 2, 3, Color(0.66, 0.46, 0.26))
			_r(img, 3, 9, 2, 3, Color(0.1, 0.1, 0.12))
			_r(img, 1, 11, 3, 3, Color(0.1, 0.1, 0.12))
		"meal":
			_r(img, 1, 5, 14, 8, Color(0.92, 0.92, 0.9))
			_r(img, 3, 6, 10, 6, Color(0.82, 0.82, 0.8))
			_r(img, 4, 7, 4, 4, Color(0.65, 0.4, 0.2))
			_r(img, 9, 7, 3, 2, Color(0.4, 0.7, 0.25))
			_r(img, 9, 9, 3, 2, Color(0.9, 0.8, 0.3))
	return ImageTexture.create_from_image(img)
