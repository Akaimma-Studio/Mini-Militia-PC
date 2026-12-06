class_name Lobby
extends Control
## The waiting room of a hosted game. The host sees the codes to send to
## friends (each with a Copy button), who has arrived and who is ready, and a
## Start button that works once everyone is. People who joined see the same
## list and a Ready button. Start runs a countdown, then the round begins.
##
## This screen only shows what it is told through show_state() and reports
## clicks through signals; the session decides what they mean.

signal start_pressed
signal cancel_pressed
signal ready_changed(ready: bool)
signal leave_pressed
## The host asked for the router to be opened to the internet.
signal upnp_pressed
## The host typed the public address of a tunnel.
signal tunnel_entered(address: String)

const GOOD := Color("7ee06a")
const WAIT := Color("ffb347")

var is_host: bool = false

var _codes_box: VBoxContainer
var _notes: Label
var _internet_row: HBoxContainer
var _upnp_button: Button
var _tunnel: LineEdit
var _players_box: VBoxContainer
var _status: Label
var _action: Button
var _built: String = ""
var _state: Dictionary = {}
var _copied: Button


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	theme = Menu.make_theme()
	add_child(Menu.make_backdrop())

	var centre := CenterContainer.new()
	centre.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(centre)
	var column := VBoxContainer.new()
	column.custom_minimum_size = Vector2(820, 0)
	column.add_theme_constant_override("separation", 14)
	centre.add_child(column)

	var title := _label("LOBBY", Hud.GOLD, 84)
	title.add_theme_color_override("font_outline_color", Hud.INK)
	title.add_theme_constant_override("outline_size", 18)
	column.add_child(title)

	var panel := PanelContainer.new()
	column.add_child(panel)
	var inner := VBoxContainer.new()
	inner.add_theme_constant_override("separation", 12)
	panel.add_child(inner)

	_codes_box = VBoxContainer.new()
	_codes_box.add_theme_constant_override("separation", 8)
	inner.add_child(_codes_box)
	_notes = _label("", Hud.DIM, 20)
	_notes.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	inner.add_child(_notes)

	_internet_row = HBoxContainer.new()
	_internet_row.add_theme_constant_override("separation", 10)
	_upnp_button = Button.new()
	_upnp_button.text = "Ask my router (UPnP)"
	_upnp_button.pressed.connect(func() -> void: upnp_pressed.emit())
	_internet_row.add_child(_upnp_button)
	_tunnel = LineEdit.new()
	_tunnel.placeholder_text = "or paste a tunnel address"
	_tunnel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_tunnel.add_theme_font_size_override("font_size", 22)
	_tunnel.text_submitted.connect(func(t: String) -> void: tunnel_entered.emit(t.strip_edges()))
	_internet_row.add_child(_tunnel)
	var use := Button.new()
	use.text = "Use"
	use.pressed.connect(func() -> void: tunnel_entered.emit(_tunnel.text.strip_edges()))
	_internet_row.add_child(use)
	inner.add_child(_internet_row)

	inner.add_child(HSeparator.new())
	_players_box = VBoxContainer.new()
	_players_box.add_theme_constant_override("separation", 6)
	inner.add_child(_players_box)
	inner.add_child(HSeparator.new())

	_status = _label("", Hud.TEXT, 30)
	_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_status.custom_minimum_size = Vector2(0, 48)
	inner.add_child(_status)

	var buttons := HBoxContainer.new()
	buttons.add_theme_constant_override("separation", 12)
	_action = Button.new()
	_action.custom_minimum_size = Vector2(0, 68)
	_action.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_action.size_flags_stretch_ratio = 3.0
	_action.add_theme_font_size_override("font_size", 34)
	_action.pressed.connect(_on_action)
	buttons.add_child(_action)
	var leave := Button.new()
	leave.text = "Leave"
	leave.custom_minimum_size = Vector2(0, 68)
	leave.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	leave.pressed.connect(func() -> void: leave_pressed.emit())
	buttons.add_child(leave)
	inner.add_child(buttons)
	if not _state.is_empty():
		show_state(_state)
	_pad_focus.call_deferred()
	Input.joy_connection_changed.connect(func(_device: int, _connected: bool) -> void: _pad_focus())


## With a controller, the big button (Start, or Ready) has focus, so A presses it.
func _pad_focus() -> void:
	if Controls.pad_connected() and is_inside_tree() and _action != null and get_viewport().gui_get_focus_owner() == null:
		_action.grab_focus()


## Shows the lobby as it now is.
## state: {phase, countdown (ticks), tick_rate, my_id, players: [{id, name,
## ready, bot, host, color}], codes: [[label, code]], notes: String,
## can_upnp: bool, show_manual: bool (offer the router and tunnel fallbacks),
## joined: String}
func show_state(state: Dictionary) -> void:
	_state = state
	if _action == null:
		return  # not on screen yet; _ready shows it
	var players: Array = state.get("players", [])
	var codes: Array = state.get("codes", [])

	# Rows are rebuilt only when they change, so a button is not replaced under the mouse.
	var signature := str(codes) + str(players) + str(is_host)
	if signature != _built:
		_built = signature
		_rebuild(codes, players, state.get("my_id", 0), str(state.get("joined", "")))
	_notes.text = str(state.get("notes", ""))
	_notes.visible = _notes.text != ""
	_internet_row.visible = is_host and state.get("show_manual", false)
	_upnp_button.visible = state.get("can_upnp", false)

	var waiting := 0
	var mine_ready := false
	for row: Dictionary in players:
		if not row["ready"]:
			waiting += 1
		if row["id"] == state.get("my_id", 0):
			mine_ready = row["ready"]
	var phase: int = state.get("phase", NetProto.Phase.LOBBY)
	_action.disabled = false
	if phase == NetProto.Phase.COUNTDOWN:
		var seconds := ceili(float(state.get("countdown", 0)) / float(state.get("tick_rate", 60)))
		_status.text = "Starting in %d" % maxi(1, seconds)
		_status.add_theme_color_override("font_color", Hud.GOLD)
		_status.add_theme_font_size_override("font_size", 48)
		_action.text = "Cancel" if is_host else "Not ready after all"
	elif phase == NetProto.Phase.PLAYING:
		_status.text = "Here we go"
		_status.add_theme_color_override("font_color", Hud.GOLD)
		_status.add_theme_font_size_override("font_size", 48)
		_action.text = "Starting"
		_action.disabled = true
	else:
		_status.add_theme_font_size_override("font_size", 30)
		if waiting > 0:
			_status.text = "Waiting for %d %s to be ready" % [waiting, "player" if waiting == 1 else "players"]
			_status.add_theme_color_override("font_color", WAIT)
		elif is_host:
			var people := 0
			for row: Dictionary in players:
				if not row["bot"] and not row["host"]:
					people += 1
			_status.text = "Everyone is ready" if people > 0 else "Send the code to your friends, or start on your own"
			_status.add_theme_color_override("font_color", GOOD)
		else:
			_status.text = "Everyone is ready. Waiting for the host to start"
			_status.add_theme_color_override("font_color", GOOD)
		if is_host:
			_action.text = "Start game"
			_action.disabled = waiting > 0
		else:
			_action.text = "Not ready after all" if mine_ready else "I am ready"


## Presses the big button the way a click would (and like a click, does
## nothing while it is greyed out). For unattended runs.
func press_action() -> bool:
	if _action == null or _action.disabled:
		return false
	_action.pressed.emit()
	return true


func _on_action() -> void:
	var phase: int = _state.get("phase", NetProto.Phase.LOBBY)
	if is_host:
		if phase == NetProto.Phase.COUNTDOWN:
			cancel_pressed.emit()
		else:
			start_pressed.emit()
		return
	var mine_ready := false
	for row: Dictionary in _state.get("players", []):
		if row["id"] == _state.get("my_id", 0):
			mine_ready = row["ready"]
	ready_changed.emit(not mine_ready)


func _rebuild(codes: Array, players: Array, my_id: int, joined: String) -> void:
	for child in _codes_box.get_children():
		child.queue_free()
	_copied = null
	if is_host:
		_codes_box.add_child(_left("Send your friends a code. They pick Join a game and type it in.", Hud.DIM, 22))
		for row: Array in codes:
			var line := HBoxContainer.new()
			line.add_theme_constant_override("separation", 14)
			var main := str(row[0]) == "Game"
			var what := _left("%s code" % row[0], Hud.TEXT if main else Hud.DIM, 28 if main else 24)
			what.custom_minimum_size = Vector2(250, 0)
			line.add_child(what)
			var code := _left(row[1], Hud.GOLD, 56 if main else 38)
			code.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			line.add_child(code)
			var copy := Button.new()
			copy.text = "Copy"
			copy.custom_minimum_size = Vector2(130, 0)
			copy.pressed.connect(_copy.bind(str(row[1]), copy))
			line.add_child(copy)
			_codes_box.add_child(line)
	elif joined != "":
		_codes_box.add_child(_label("You are in game %s" % joined, Hud.DIM, 22))

	for child in _players_box.get_children():
		child.queue_free()
	for row: Dictionary in players:
		var line := HBoxContainer.new()
		line.add_theme_constant_override("separation", 12)
		var dot := ColorRect.new()
		dot.color = PlayerView.color_for(row.get("color", 0))
		dot.custom_minimum_size = Vector2(18, 18)
		dot.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		line.add_child(dot)
		var who := str(row["name"])
		if row["id"] == my_id:
			who += "  (you)"
		var name_label := _left(who, Hud.TEXT if not row["bot"] else Hud.DIM, 28)
		name_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		line.add_child(name_label)
		var state_text := "Not ready"
		var state_color := WAIT
		if row["bot"]:
			state_text = "Bot"
			state_color = Hud.DIM
		elif row["host"]:
			state_text = "Host"
			state_color = Hud.GOLD
		elif row["ready"]:
			state_text = "Ready"
			state_color = GOOD
		line.add_child(_left(state_text, state_color, 26))
		_players_box.add_child(line)


func _copy(code: String, button: Button) -> void:
	DisplayServer.clipboard_set(code)
	if _copied != null and is_instance_valid(_copied):
		_copied.text = "Copy"
	button.text = "Copied"
	_copied = button


func _label(text: String, color: Color, font_size: int) -> Label:
	var l := Label.new()
	l.text = text
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	l.add_theme_color_override("font_color", color)
	l.add_theme_font_size_override("font_size", font_size)
	return l


func _left(text: String, color: Color, font_size: int) -> Label:
	var l := _label(text, color, font_size)
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	return l
