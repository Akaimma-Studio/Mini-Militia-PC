class_name Menu
extends Control
## The front screen: play against bots, host a game for other people, or join
## one with a code. Emits `chosen` with the options for the session to start.

signal chosen(options: Dictionary)

const SETTINGS := "user://settings.cfg"
const SKY_TOP := Color("2f6fc0")
const SKY_LOW := Color("a8c6e6")
const ACCENT := Color("ff7f1f")

## Shown under the buttons: why the last session ended, if it was not the player's choice.
var message: String = ""
## "host" or "join" to open with that panel showing.
var start_panel: String = ""

var _name: LineEdit
var _note: Label
var _main: VBoxContainer
var _host: VBoxContainer
var _join: VBoxContainer
var _bots: SpinBox
var _code: LineEdit
var _join_note: Label
var _settings := ConfigFile.new()
var _unattended: bool = false


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	_settings.load(SETTINGS)
	theme = make_theme()

	add_child(make_backdrop())

	var centre := CenterContainer.new()
	centre.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(centre)
	var column := VBoxContainer.new()
	column.custom_minimum_size = Vector2(640, 0)
	column.add_theme_constant_override("separation", 18)
	centre.add_child(column)

	var title := Label.new()
	title.text = "JETBRAWL"
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.add_theme_font_size_override("font_size", 120)
	title.add_theme_color_override("font_color", Hud.GOLD)
	title.add_theme_color_override("font_outline_color", Hud.INK)
	title.add_theme_constant_override("outline_size", 24)
	column.add_child(title)
	var tag := _label("Jetpacks, hills and things that explode", Hud.TEXT, 26)
	tag.add_theme_color_override("font_outline_color", Hud.INK)
	tag.add_theme_constant_override("outline_size", 8)
	column.add_child(tag)
	column.add_child(_gap(18))

	var panel := PanelContainer.new()
	column.add_child(panel)
	var inner := VBoxContainer.new()
	inner.add_theme_constant_override("separation", 14)
	panel.add_child(inner)

	var name_row := HBoxContainer.new()
	name_row.add_theme_constant_override("separation", 14)
	name_row.add_child(_label("Your name", Hud.DIM))
	_name = LineEdit.new()
	_name.max_length = 16
	_name.text = str(_settings.get_value("player", "name", ""))
	_name.placeholder_text = "Player"
	_name.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	name_row.add_child(_name)
	inner.add_child(name_row)

	# --- First screen
	_main = VBoxContainer.new()
	_main.add_theme_constant_override("separation", 12)
	inner.add_child(_main)
	_main.add_child(_button("Play against bots", func() -> void: _go({})))
	_main.add_child(_button("Host a game", func() -> void: _show(_host)))
	_main.add_child(_button("Join a game", func() -> void: _show(_join)))
	_main.add_child(_button("Quit", func() -> void: get_tree().quit()))
	_note = _label(message, ACCENT, 22)
	_note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_note.visible = message != ""
	_main.add_child(_note)

	# --- Hosting
	_host = VBoxContainer.new()
	_host.add_theme_constant_override("separation", 12)
	inner.add_child(_host)
	var bots_row := HBoxContainer.new()
	bots_row.add_theme_constant_override("separation", 14)
	bots_row.add_child(_label("Bots to fill the map", Hud.DIM))
	_bots = SpinBox.new()
	_bots.min_value = 0
	_bots.max_value = 7
	_bots.value = int(_settings.get_value("host", "bots", 3))
	bots_row.add_child(_bots)
	_host.add_child(bots_row)
	_host.add_child(_help("Next you get a lobby with a game code to send to your friends, wherever they are. They type it into Join a game. Nothing else to set up."))
	_host.add_child(_button("Open the lobby", _start_hosting))
	_host.add_child(_button("Back", func() -> void: _show(_main)))

	# --- Joining
	_join = VBoxContainer.new()
	_join.add_theme_constant_override("separation", 12)
	inner.add_child(_join)
	_join.add_child(_help("Type the code the host sent you from their lobby. A plain address such as example.host:12345 works too."))
	_code = LineEdit.new()
	_code.placeholder_text = "K7M-2QX"
	_code.alignment = HORIZONTAL_ALIGNMENT_CENTER
	_code.add_theme_font_size_override("font_size", 40)
	_code.text = str(_settings.get_value("join", "last", ""))
	_code.text_submitted.connect(func(_t: String) -> void: _start_joining())
	_join.add_child(_code)
	_join_note = _label("", ACCENT, 22)
	_join_note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_join.add_child(_join_note)
	_join.add_child(_button("Join", _start_joining))
	_join.add_child(_button("Back", func() -> void: _show(_main)))

	if not OS.has_feature("mobile"):
		var foot := _label("F11  window or full screen", Hud.INK, 20)
		column.add_child(foot)

	Input.joy_connection_changed.connect(func(_device: int, _connected: bool) -> void: _focus_for_pad())
	match start_panel:
		"host":
			_show(_host)
		"join":
			_show(_join)
		_:
			_show(_main)


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed(&"fullscreen"):
		var full := DisplayServer.window_get_mode() == DisplayServer.WINDOW_MODE_FULLSCREEN
		DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_WINDOWED if full else DisplayServer.WINDOW_MODE_FULLSCREEN)
	elif event.is_action_pressed(&"ui_cancel") and not _main.visible:
		_show(_main)


## Does what a person would with the buttons, for checking the menu without one:
## "solo", "host", or "join=<code or address>".
func auto(step: String) -> void:
	_unattended = true
	if step == "host":
		_show(_host)
		_start_hosting()
	elif step.begins_with("join="):
		_show(_join)
		_code.text = step.substr(5)
		_start_joining()
	else:
		_go({})


## A controller moves between buttons only from one that has focus, so give
## the first button on screen focus whenever a controller is plugged in.
func _focus_for_pad() -> void:
	if not Controls.pad_connected() or not is_inside_tree():
		return
	var focused := get_viewport().gui_get_focus_owner()
	if focused != null and focused.is_visible_in_tree() and not focused is LineEdit:
		return
	for panel: VBoxContainer in [_main, _host, _join]:
		if not panel.visible:
			continue
		for child in panel.get_children():
			if child is Button and child.is_visible_in_tree():
				(child as Button).grab_focus()
				return


## The phone's Back: from a panel to the first screen; from there, out of the game.
func go_back() -> void:
	if _main.visible:
		get_tree().quit()
	else:
		_show(_main)


func _show(which: VBoxContainer) -> void:
	_main.visible = which == _main
	_host.visible = which == _host
	_join.visible = which == _join
	_focus_for_pad.call_deferred()
	if which == _join:
		_code.grab_focus()
		_code.select_all()


func _start_hosting() -> void:
	_settings.set_value("host", "bots", int(_bots.value))
	# Settings left by an older version, which offered these here.
	if _settings.has_section_key("host", "upnp"):
		_settings.erase_section_key("host", "upnp")
	if _settings.has_section_key("host", "tunnel"):
		_settings.erase_section_key("host", "tunnel")
	_go({"host": "true", "lobby": "true", "bots": str(int(_bots.value))})


func _start_joining() -> void:
	var target := JoinCode.parse_target(_code.text)
	if not target["ok"]:
		_join_note.text = target["error"]
		return
	_settings.set_value("join", "last", _code.text.strip_edges())
	_go({"join": _code.text.strip_edges()})


func _go(o: Dictionary) -> void:
	var player_name := _name.text.strip_edges()
	_settings.set_value("player", "name", player_name)
	if not _unattended:
		_settings.save(SETTINGS)
	if player_name != "":
		o["name"] = player_name
	chosen.emit(o)


# --- Look -----------------------------------------------------------------------

func _label(text: String, color: Color, font_size: int = 26) -> Label:
	var l := Label.new()
	l.text = text
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	l.add_theme_color_override("font_color", color)
	l.add_theme_font_size_override("font_size", font_size)
	return l


func _help(text: String) -> Label:
	var l := _label(text, Hud.DIM, 20)
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	return l


func _gap(height: float) -> Control:
	var c := Control.new()
	c.custom_minimum_size = Vector2(0, height)
	return c


func _button(text: String, action: Callable) -> Button:
	var b := Button.new()
	b.text = text
	b.custom_minimum_size = Vector2(0, 62)
	b.pressed.connect(action)
	return b


## The sky and hills behind the menu and the lobby.
static func make_backdrop() -> Control:
	var root := Control.new()
	root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var sky := TextureRect.new()
	var grad := Gradient.new()
	grad.set_color(0, SKY_TOP)
	grad.set_color(1, SKY_LOW)
	var tex := GradientTexture2D.new()
	tex.gradient = grad
	tex.fill_from = Vector2(0, 0)
	tex.fill_to = Vector2(0, 1)
	sky.texture = tex
	sky.stretch_mode = TextureRect.STRETCH_SCALE
	sky.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	sky.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(sky)
	var hills := _Hills.new()
	hills.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	root.add_child(hills)
	return root


static func box(bg: Color, border: Color, width: int = 3, radius: int = 12) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = bg
	sb.border_color = border
	sb.set_border_width_all(width)
	sb.set_corner_radius_all(radius)
	sb.set_content_margin_all(14)
	return sb


static func make_theme() -> Theme:
	var t := Theme.new()
	t.default_font_size = 28
	t.set_stylebox("panel", "PanelContainer", box(Color(0.08, 0.09, 0.16, 0.88), Hud.INK, 4, 18))
	t.set_stylebox("normal", "Button", box(Color(0.16, 0.18, 0.3), Hud.INK))
	t.set_stylebox("hover", "Button", box(Color(0.24, 0.27, 0.44), Hud.GOLD))
	t.set_stylebox("pressed", "Button", box(Color(0.1, 0.11, 0.2), Hud.GOLD))
	t.set_stylebox("focus", "Button", box(Color(0, 0, 0, 0), Hud.GOLD))
	t.set_color("font_color", "Button", Hud.TEXT)
	t.set_color("font_hover_color", "Button", Hud.GOLD)
	t.set_stylebox("normal", "LineEdit", box(Color(0.04, 0.05, 0.1), Hud.INK))
	t.set_stylebox("focus", "LineEdit", box(Color(0.04, 0.05, 0.1), Hud.GOLD))
	t.set_color("font_color", "LineEdit", Hud.TEXT)
	t.set_color("font_placeholder_color", "LineEdit", Color(Hud.DIM, 0.55))
	for state: String in ["normal", "hover", "pressed", "focus", "hover_pressed"]:
		t.set_stylebox(state, "CheckBox", StyleBoxEmpty.new())
	t.set_color("font_color", "CheckBox", Hud.TEXT)
	t.set_color("font_hover_color", "CheckBox", Hud.GOLD)
	t.set_color("font_pressed_color", "CheckBox", Hud.TEXT)
	return t


## Rolling hills along the bottom, so the menu is not a flat gradient.
class _Hills:
	extends Control

	func _ready() -> void:
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		resized.connect(queue_redraw)

	func _draw() -> void:
		var w := size.x
		var h := size.y
		for band: Array in [[0.70, 60.0, 0.0035, Color("7fa9c9")], [0.78, 48.0, 0.0052, Color("5c8f7b")], [0.87, 36.0, 0.0071, Color("3f7355")]]:
			var pts := PackedVector2Array([Vector2(0, h)])
			var x := 0.0
			while x <= w + 24.0:
				pts.append(Vector2(x, h * band[0] + sin(x * band[2] + band[1]) * band[1] + sin(x * band[2] * 2.7) * band[1] * 0.3))
				x += 24.0
			pts.append(Vector2(w, h))
			draw_colored_polygon(pts, band[3])
