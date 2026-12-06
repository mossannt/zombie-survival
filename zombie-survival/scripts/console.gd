extends Control
## In-game console: a "Console" button opens a panel where you type commands
## (or tap the quick buttons). The game is paused while it is open.

var main            # set by main.gd
var _panel: Control
var _out: RichTextLabel
var _input: LineEdit
var _open_btn: Button
var _history: Array = []
var _hist_i := 0
var god := false


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE

	_open_btn = Button.new()
	_open_btn.text = "Console"
	_open_btn.add_theme_font_size_override("font_size", 24)
	_open_btn.set_anchors_preset(Control.PRESET_CENTER_TOP)
	_open_btn.offset_left = -80.0
	_open_btn.offset_right = 80.0
	_open_btn.offset_top = 12.0
	_open_btn.offset_bottom = 68.0
	_open_btn.pressed.connect(open_console)
	add_child(_open_btn)

	_panel = PanelContainer.new()
	_panel.set_anchors_preset(Control.PRESET_FULL_RECT)
	_panel.offset_left = 110.0
	_panel.offset_right = -30.0
	_panel.offset_top = 14.0
	_panel.offset_bottom = -14.0
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.04, 0.05, 0.06, 0.94)
	sb.set_corner_radius_all(10)
	sb.set_content_margin_all(12)
	_panel.add_theme_stylebox_override("panel", sb)
	_panel.visible = false
	add_child(_panel)

	var vb := VBoxContainer.new()
	vb.add_theme_constant_override("separation", 8)
	_panel.add_child(vb)

	var top := HBoxContainer.new()
	vb.add_child(top)
	var title := Label.new()
	title.text = "Console  (type help)"
	title.add_theme_font_size_override("font_size", 24)
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	top.add_child(title)
	var close := Button.new()
	close.text = "  Close  "
	close.add_theme_font_size_override("font_size", 24)
	close.pressed.connect(close_console)
	top.add_child(close)

	_out = RichTextLabel.new()
	_out.bbcode_enabled = true
	_out.scroll_following = true
	_out.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_out.add_theme_font_size_override("normal_font_size", 20)
	vb.add_child(_out)

	# quick buttons
	var grid := HFlowContainer.new()
	grid.add_theme_constant_override("h_separation", 6)
	grid.add_theme_constant_override("v_separation", 6)
	vb.add_child(grid)
	for c in ["heal", "feed", "drink", "god", "revive", "zombies 5", "killzombies", "night", "day", "rain 3", "rain 5", "rain 0", "season autumn", "season winter", "season summer", "bringcar", "tp 0 0", "help"]:
		var b := Button.new()
		b.text = c
		b.add_theme_font_size_override("font_size", 20)
		b.pressed.connect(func(): _run(c))
		grid.add_child(b)

	var row := HBoxContainer.new()
	vb.add_child(row)
	_input = LineEdit.new()
	_input.placeholder_text = "command..."
	_input.add_theme_font_size_override("font_size", 24)
	_input.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_input.text_submitted.connect(func(t): _submit(t))
	row.add_child(_input)
	var run := Button.new()
	run.text = "  Run  "
	run.add_theme_font_size_override("font_size", 24)
	run.pressed.connect(func(): _submit(_input.text))
	row.add_child(run)

	_print("[color=gray]Type [b]help[/b] to see commands.[/color]")


func open_console() -> void:
	_panel.visible = true
	_open_btn.visible = false
	mouse_filter = Control.MOUSE_FILTER_STOP
	get_tree().paused = true


func close_console() -> void:
	_panel.visible = false
	_open_btn.visible = true
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_input.release_focus()
	get_tree().paused = false


func _physics_process(_delta: float) -> void:
	if god and main != null and not main.player.dead:
		main.player.health = 100.0


func _print(t: String) -> void:
	_out.append_text(t + "\n")


func _submit(t: String) -> void:
	_input.text = ""
	_run(t)
	_input.grab_focus()


func _run(line: String) -> void:
	line = line.strip_edges()
	if line == "":
		return
	_print("[color=cyan]> " + line + "[/color]")
	var a := line.split(" ", false)
	var cmd := a[0].to_lower()
	var p = main.player
	match cmd:
		"help":
			_print("heal, feed, drink, fill (all bars)\ngod (toggle), revive\nzombies [n] (spawn), killzombies, count\ntp x z, pos, house, garage, parkcar, bringcar\nseason summer|autumn|winter, animal <kind>, killanimals, doors open|close (all),  quality 0-3, night, day, lights, rain 0-5 (5 = storm)\nzoom [size], clear")
		"heal":
			p.health = 100.0
			_print("health 100")
		"feed":
			p.hunger = 100.0
			_print("hunger 100")
		"drink":
			p.thirst = 100.0
			_print("thirst 100")
		"fill":
			p.health = 100.0
			p.hunger = 100.0
			p.thirst = 100.0
			_print("all bars full")
		"give":
			var item := a[1].to_lower() if a.size() > 1 else ""
			if main.inventory.give(item):
				_print("added " + item)
			else:
				_print("usage: give water|tea|soup|meal  (or the hotbar is full)")
		"god":
			god = not god
			_print("god mode " + ("ON" if god else "OFF"))
		"revive":
			p.dead = false
			p.health = 100.0
			_print("revived")
		"zombies":
			var n := int(a[1]) if a.size() > 1 else 1
			n = clampi(n, 1, 50)
			for i in n:
				main._spawn_zombie(8.0, 16.0)
			_print("spawned %d" % n)
		"killzombies":
			var k := 0
			for z in get_tree().get_nodes_in_group("zombies"):
				z.queue_free()
				k += 1
			_print("removed %d zombies" % k)
		"count":
			_print("zombies: %d" % get_tree().get_nodes_in_group("zombies").size())
		"pos":
			var g: Vector3 = p.global_position
			_print("x %.1f  z %.1f" % [g.x, g.z])
		"tp":
			if a.size() < 3:
				_print("[color=orange]usage: tp x z[/color]")
			else:
				var lim: float = main.car.WORLD_LIMIT - 1.0
				var t := Vector3(clampf(float(a[1]), -lim, lim), 0.05, clampf(float(a[2]), -lim, lim))
				if main.driving:
					main.car.global_position = t
				else:
					p.teleport(t)
				_print("teleported")
		"rain":
			if a.size() > 1:
				main.weather.set_level(int(a[1]))
			_print("rain level %d  (0 off .. 5 storm)" % main.weather.level)
		"doors":
			var o: bool = a.size() > 1 and a[1].to_lower() == "open"
			main.house.set_all_doors(o)
			_print("doors " + ("opened" if o else "closed"))
		"season":
			var sn := a[1].to_lower() if a.size() > 1 else ""
			if main.forest.set_season(sn):
				_print("season: " + sn)
			else:
				_print("usage: season summer | autumn | winter")
		"animal":
			var kind := a[1].to_lower() if a.size() > 1 else ""
			if main.animals.KINDS.has(kind):
				main.animals.spawn(kind, p.global_position + Vector3(3.0, 0.0, 3.0))
				_print("spawned " + kind)
			else:
				_print("kinds: " + ", ".join(main.animals.KINDS.keys()))
		"animalinfo":
			_print(main.animals.info())
		"killanimals":
			_print("removed %d animals" % main.animals.clear_all())
		"quality":
			if a.size() > 1:
				main.perf.apply(int(a[1]))
			_print("quality tier %d  (0 best .. 3 fastest)" % main.perf.level)
		"garage":
			var gd: Vector3 = main.HOUSE_POS + Vector3(12.875, 0.05, 10.9)
			if main.driving:
				main.car.global_position = gd
			else:
				p.teleport(gd)
			_print("at the garage door")
		"parkcar":
			if main.driving:
				_print("[color=orange]get out of the car first[/color]")
			else:
				main.car.global_position = main.HOUSE_POS + Vector3(12.875, 0.05, 2.0)
				main.car.yaw = 0.0
				main.car.vel = Vector3.ZERO
				_print("car parked in the garage (open the door by tapping it)")
		"house":
			var d: Vector3 = main.HOUSE_POS + Vector3(-4.45, 0.05, 9.9)
			if main.driving:
				main.car.global_position = d
			else:
				p.teleport(d)
			_print("at the house door")
		"bringcar":
			if main.driving:
				_print("[color=orange]you are in the car[/color]")
			else:
				var g: Vector3 = p.global_position
				main.car.global_position = g + Vector3(3.0, 0.05, 0.0)
				main.car.vel = Vector3.ZERO
				_print("car brought")
		"night":
			if not main.night:
				main._on_night_button()
			_print("night")
		"day":
			if main.night:
				main._on_night_button()
			_print("day")
		"lights":
			main._on_lights_button()
			_print("lights " + ("ON" if main.car.lights_on else "OFF"))
		"zoom":
			if a.size() > 1:
				main._cam_size = clampf(float(a[1]), main.ZOOM_MIN, main.ZOOM_MAX)
			_print("zoom size %.1f" % main._cam_size)
		"clear":
			_out.clear()
		_:
			_print("[color=orange]unknown command: " + cmd + " (type help)[/color]")
