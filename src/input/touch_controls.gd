class_name TouchControls
extends Control
## On-screen controls for phones and tablets. They produce the same InputFrame
## the keyboard and mouse do, so nothing past this file knows the difference.
##
##  - Left thumb, anywhere on the left half: a stick that appears where the
##    thumb lands. Sideways moves; pushing up flies (a tap hops); pulling down
##    crouches on the ground and dives in the air.
##  - Right thumb, anywhere on the right half: a stick that aims. Pushed past
##    halfway it fires, and keeps firing while held there.
##  - Buttons above the right stick: grenade, melee, swap weapon, reload.
##  - Top corners: menu and scoreboard.
## While the game's menu is open the same layer shows Resume, Main menu and
## Quit buttons (and Copy code for a host), since there are no keys to press.

signal resume_pressed
signal main_menu_pressed
signal quit_pressed
signal copy_pressed
signal pause_pressed

## How far a stick can be pushed from where the thumb landed, in screen pixels.
const STICK_RADIUS := 130.0
## Stick deflection (0 to 1) past which it counts as pushed.
const DEAD := 0.22
const FLY_AT := 0.38
const CROUCH_AT := 0.55
const FIRE_AT := 0.5
const BUTTON_RADIUS := 64.0

var paused: bool = false
## True when this player is hosting and has a code to copy.
var can_copy: bool = false
## Held down: show the scoreboard.
var scores_held: bool = false

var _frame := InputFrame.new()
var _font: Font
## touch index -> what that finger is doing: "move", "aim" or a button name
var _fingers: Dictionary = {}
var _move_origin := Vector2.ZERO
var _move_at := Vector2.ZERO
var _aim_origin := Vector2.ZERO
var _aim_at := Vector2.ZERO
var _aim_angle: float = 0.0
var _taps: Dictionary = {}  # button name -> true while held, for "pressed this tick" buttons
var _swap_pending: bool = false
var _wanted_slot: int = -1
var _jump_ticks: int = 0


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_font = ThemeDB.fallback_font


## The buttons in play right now: name -> [centre, radius, label].
func buttons() -> Dictionary:
	var s := get_viewport_rect().size
	var out := {}
	if paused:
		var names: Array = ["resume", "main_menu", "quit"]
		if can_copy:
			names.insert(1, "copy")
		var labels := {"resume": "Resume", "main_menu": "Main menu", "quit": "Quit", "copy": "Copy code"}
		var x0 := s.x * 0.5 - (names.size() - 1) * 170.0
		for i in names.size():
			out[names[i]] = [Vector2(x0 + i * 340.0, s.y - 150.0), 120.0, labels[names[i]]]
		return out
	out["pause"] = [Vector2(70.0, s.y * 0.5 - 60.0), 46.0, "II"]
	out["scores"] = [Vector2(s.x - 70.0, 330.0), 46.0, "Tab"]
	var base := Vector2(s.x - 110.0, s.y - 400.0)
	out["grenade"] = [base + Vector2(-260.0, 40.0), BUTTON_RADIUS, "Nade"]
	out["melee"] = [base + Vector2(-120.0, -40.0), BUTTON_RADIUS, "Hit"]
	out["swap"] = [base + Vector2(0.0, -150.0), BUTTON_RADIUS, "Swap"]
	out["reload"] = [base + Vector2(0.0, 40.0), BUTTON_RADIUS * 0.8, "R"]
	return out


func _input(event: InputEvent) -> void:
	if event is InputEventScreenTouch:
		var t := event as InputEventScreenTouch
		if t.pressed:
			_press(t.index, t.position)
		else:
			_release(t.index)
		get_viewport().set_input_as_handled()
	elif event is InputEventScreenDrag:
		var d := event as InputEventScreenDrag
		match _fingers.get(d.index, ""):
			"move":
				_move_at = d.position
			"aim":
				_aim_at = d.position
		get_viewport().set_input_as_handled()


func _press(index: int, at: Vector2) -> void:
	for name: String in buttons():
		var b: Array = buttons()[name]
		if at.distance_to(b[0]) <= float(b[1]) * 1.15:
			_fingers[index] = name
			_taps[name] = true
			match name:
				"resume":
					resume_pressed.emit()
				"main_menu":
					main_menu_pressed.emit()
				"quit":
					quit_pressed.emit()
				"copy":
					copy_pressed.emit()
				"pause":
					pause_pressed.emit()
				"swap":
					_swap_pending = true
				"scores":
					scores_held = true
			queue_redraw()
			return
	if paused:
		return
	var left := at.x < get_viewport_rect().size.x * 0.5
	var role := "move" if left else "aim"
	if _fingers.values().has(role):
		return  # that thumb is already down
	_fingers[index] = role
	if left:
		_move_origin = at
		_move_at = at
	else:
		_aim_origin = at
		_aim_at = at
	queue_redraw()


func _release(index: int) -> void:
	var role: String = _fingers.get(index, "")
	_fingers.erase(index)
	_taps.erase(role)
	if role == "scores":
		scores_held = false
	queue_redraw()


## The input for this tick, for player `me`.
func sample(me: PlayerState) -> InputFrame:
	var move := _stick("move", _move_origin, _move_at)
	var aim := _stick("aim", _aim_origin, _aim_at)
	_frame.clear()
	_frame.move_x = 0.0 if absf(move.x) < DEAD else clampf((move.x - signf(move.x) * DEAD) / (1.0 - DEAD) * 1.4, -1.0, 1.0)
	var up := -move.y > FLY_AT
	_frame.jet = up
	# Jump is a press, not a hold: give it a few ticks each time the stick goes up.
	if up and _jump_ticks == 0:
		_jump_ticks = 1
	elif not up:
		_jump_ticks = 0
	_frame.jump = up and _jump_ticks < 8
	if _jump_ticks > 0:
		_jump_ticks += 1
	_frame.crouch = move.y > CROUCH_AT
	if aim.length() > DEAD:
		_aim_angle = aim.angle()
	elif me != null and absf(_frame.move_x) > 0.1 and not _fingers.values().has("aim"):
		# No right thumb down: look the way we are going.
		_aim_angle = 0.0 if _frame.move_x > 0.0 else PI
	_frame.aim_angle = _aim_angle
	_frame.fire = aim.length() > FIRE_AT
	_frame.grenade = _taps.has("grenade")
	_frame.melee = _taps.has("melee")
	_frame.reload = _taps.has("reload")
	_frame.slot = -1
	if me != null and not me.inv_ids.is_empty():
		var count := me.inv_ids.size()
		if _swap_pending:
			_swap_pending = false
			var from := _wanted_slot if _wanted_slot >= 0 else me.active_slot
			_wanted_slot = (from + 1) % count
		if _wanted_slot >= count or _wanted_slot == me.active_slot or not me.alive:
			_wanted_slot = -1
		_frame.slot = _wanted_slot
	queue_redraw()
	return _frame


## How far and which way a stick is pushed, 0 to 1 in each direction.
func _stick(role: String, origin: Vector2, at: Vector2) -> Vector2:
	if not _fingers.values().has(role):
		return Vector2.ZERO
	return ((at - origin) / STICK_RADIUS).limit_length(1.0)


func _draw() -> void:
	var ink := Color(0.05, 0.06, 0.12, 0.55)
	var line := Color(1, 1, 1, 0.55)
	for name: String in buttons():
		var b: Array = buttons()[name]
		var held := _taps.has(name)
		var r: float = b[1]
		draw_circle(b[0], r, Color(0.08, 0.09, 0.16, 0.85) if paused else (Color(1, 0.85, 0.3, 0.55) if held else ink))
		draw_arc(b[0], r, 0.0, TAU, 48, Color(Hud.GOLD, 0.9) if paused else line, 3.0, true)
		var size := 34 if paused else (26 if r > 50.0 else 22)
		var text: String = b[2]
		var w := _font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, size).x
		draw_string_outline(_font, b[0] + Vector2(-w * 0.5, size * 0.35), text, HORIZONTAL_ALIGNMENT_LEFT, -1, size, 6, Color(0, 0, 0, 0.6))
		draw_string(_font, b[0] + Vector2(-w * 0.5, size * 0.35), text, HORIZONTAL_ALIGNMENT_LEFT, -1, size, Color.WHITE)
	if paused:
		return
	var s := get_viewport_rect().size
	for role: String in ["move", "aim"]:
		var down := _fingers.values().has(role)
		var origin := (_move_origin if role == "move" else _aim_origin) if down \
				else (Vector2(300.0, s.y - 340.0) if role == "move" else Vector2(s.x - 640.0, s.y - 300.0))
		var at := (_move_at if role == "move" else _aim_at) if down else origin
		var knob := origin + (at - origin).limit_length(STICK_RADIUS)
		draw_circle(origin, STICK_RADIUS, Color(0.05, 0.06, 0.12, 0.28 if down else 0.18))
		draw_arc(origin, STICK_RADIUS, 0.0, TAU, 64, Color(1, 1, 1, 0.35 if down else 0.2), 3.0, true)
		if role == "aim" and down:
			draw_arc(origin, STICK_RADIUS * FIRE_AT, 0.0, TAU, 48, Color(1, 0.4, 0.3, 0.35), 2.0, true)
		draw_circle(knob, 52.0, Color(1, 1, 1, 0.45 if down else 0.22))
		if not down:
			var hint := "Move / fly" if role == "move" else "Aim / fire"
			var w := _font.get_string_size(hint, HORIZONTAL_ALIGNMENT_LEFT, -1, 22).x
			draw_string(_font, origin + Vector2(-w * 0.5, STICK_RADIUS + 34.0), hint, HORIZONTAL_ALIGNMENT_LEFT, -1, 22, Color(1, 1, 1, 0.5))
