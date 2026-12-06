class_name PadTest
extends Node
## End-to-end check of game controller support. Feeds synthetic controller
## events through the engine's normal input path and checks the player
## responds, the same way SelfTest does for keyboard and mouse:
##   godot --headless --path . -- --padtest --bots=0 --seed=3 --spawn=0

var game: Game
var _failures: Array[String] = []
var _checks: int = 0


func _ready() -> void:
	_run.call_deferred()


func _axis(axis: JoyAxis, value: float) -> void:
	var e := InputEventJoypadMotion.new()
	e.device = 0
	e.axis = axis
	e.axis_value = value
	Input.parse_input_event(e)


func _button(button: JoyButton, pressed: bool) -> void:
	var e := InputEventJoypadButton.new()
	e.device = 0
	e.button_index = button
	e.pressed = pressed
	Input.parse_input_event(e)


func _press(button: JoyButton) -> void:
	_button(button, true)
	await _ticks(3)
	_button(button, false)
	await _ticks(3)


func _ticks(n: int) -> void:
	for i in n:
		await get_tree().physics_frame


func _settle(me: PlayerState) -> void:
	var calm := 0
	var waited := 0
	while calm < 12 and waited < 600:
		await _ticks(1)
		waited += 1
		calm = calm + 1 if (me.on_ground and me.vel.length() < 1.0) else 0


func _check(cond: bool, what: String) -> void:
	_checks += 1
	if cond:
		print("ok    pad :: " + what)
	else:
		_failures.append(what)
		print("FAIL  pad :: " + what)


func _run() -> void:
	var me: PlayerState = game.sim.players[game.local_id]
	await _ticks(100)
	_check(me.alive and me.on_ground, "player stands on the map")

	_axis(JOY_AXIS_LEFT_X, 1.0)
	await _ticks(30)
	_check(me.vel.x > 300.0, "left stick right runs right (vel.x=%.0f)" % me.vel.x)
	_axis(JOY_AXIS_LEFT_X, 0.0)
	await _settle(me)
	_check(absf(me.vel.x) < 1.0, "letting go stops")

	_axis(JOY_AXIS_LEFT_X, 0.4)
	_axis(JOY_AXIS_LEFT_Y, -0.3)
	await _ticks(20)
	_check(not me.jetting and me.on_ground, "a light diagonal push does not take off")
	_axis(JOY_AXIS_LEFT_X, 0.0)
	_axis(JOY_AXIS_LEFT_Y, 0.0)
	await _settle(me)

	var y0 := me.pos.y
	_axis(JOY_AXIS_LEFT_Y, -1.0)
	await _ticks(40)
	_check(me.jetting and me.pos.y < y0 - 150.0, "left stick up flies (rose %.0f px)" % (y0 - me.pos.y))
	_axis(JOY_AXIS_LEFT_Y, 0.0)
	await _settle(me)

	y0 = me.pos.y
	_button(JOY_BUTTON_A, true)
	await _ticks(40)
	_check(me.jetting and me.pos.y < y0 - 150.0, "holding A flies (rose %.0f px)" % (y0 - me.pos.y))
	_button(JOY_BUTTON_A, false)
	await _settle(me)

	_axis(JOY_AXIS_LEFT_Y, 1.0)
	await _ticks(6)
	_check(me.crouching, "left stick down crouches")
	_axis(JOY_AXIS_LEFT_Y, 0.0)
	await _ticks(6)

	_axis(JOY_AXIS_RIGHT_X, -0.7)
	_axis(JOY_AXIS_RIGHT_Y, -0.7)
	await _ticks(6)
	_check(absf(angle_difference(me.aim_angle, Vector2(-1, -1).angle())) < 0.05, "right stick aims up and left (%.2f rad)" % me.aim_angle)
	_check(game.view.aim_override_active, "and the camera and crosshair follow the stick")
	_axis(JOY_AXIS_RIGHT_X, 0.0)
	_axis(JOY_AXIS_RIGHT_Y, 0.0)
	await _ticks(6)
	_check(absf(angle_difference(me.aim_angle, Vector2(-1, -1).angle())) < 0.05, "letting go of the stick keeps the aim")

	var ammo0 := me.ammo
	_axis(JOY_AXIS_TRIGGER_RIGHT, 1.0)
	await _ticks(30)
	_check(me.ammo < ammo0, "holding RT fires (%d -> %d)" % [ammo0, me.ammo])
	_axis(JOY_AXIS_TRIGGER_RIGHT, 0.0)
	await _ticks(10)

	var nades := me.grenades
	_axis(JOY_AXIS_TRIGGER_LEFT, 1.0)
	await _ticks(4)
	_axis(JOY_AXIS_TRIGGER_LEFT, 0.0)
	await _ticks(20)
	_check(me.grenades == nades - 1, "LT throws a grenade (%d -> %d)" % [nades, me.grenades])

	var slot := me.active_slot
	await _press(JOY_BUTTON_RIGHT_SHOULDER)
	await _ticks(60)
	_check(me.active_slot != slot, "RB switches weapon (slot %d -> %d)" % [slot, me.active_slot])
	await _press(JOY_BUTTON_LEFT_SHOULDER)
	await _ticks(60)
	_check(me.active_slot == slot, "LB switches back (slot %d)" % me.active_slot)

	var swings := me.melee_wait
	await _press(JOY_BUTTON_B)
	_check(me.melee_wait > swings, "B swings the melee")

	_button(JOY_BUTTON_BACK, true)
	await _ticks(3)
	_check(game.hud.show_scores, "holding Back shows the scoreboard")
	_button(JOY_BUTTON_BACK, false)
	await _ticks(3)

	await _press(JOY_BUTTON_START)
	_check(game.paused, "Start opens the menu")
	await _press(JOY_BUTTON_START)
	_check(not game.paused, "Start again closes it")

	# The mouse takes aiming back as soon as it moves.
	var m := InputEventMouseMotion.new()
	m.relative = Vector2(40, 0)
	m.position = Vector2(1500, 300)
	Input.parse_input_event(m)
	await _ticks(4)
	_check(not game.view.aim_override_active, "moving the mouse hands aiming back to it")

	_check(InputMap.action_has_event(&"ui_accept", Controls.make_event({"pad": JOY_BUTTON_A})), "A presses menu buttons")

	print("%d pad checks, %d failed" % [_checks, _failures.size()])
	get_tree().quit(1 if not _failures.is_empty() else 0)
