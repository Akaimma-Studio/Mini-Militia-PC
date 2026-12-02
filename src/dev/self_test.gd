class_name SelfTest
extends Node
## End-to-end input check. Feeds synthetic key and mouse events through the
## engine's normal input pipeline (the same path real hardware takes:
## InputMap -> actions -> LocalInput -> simulation) and verifies the player
## actually responds. Safe to run headless:
##   godot --headless --path . -- --selftest --bots=0 --seed=3

var game: Game
var _failures: Array[String] = []
var _checks: int = 0


func _ready() -> void:
	_run.call_deferred()


func _key(code: Key, pressed: bool) -> void:
	var e := InputEventKey.new()
	e.physical_keycode = code
	e.keycode = code
	e.pressed = pressed
	Input.parse_input_event(e)


func _tap(code: Key) -> void:
	_key(code, true)
	await _ticks(3)
	_key(code, false)
	await _ticks(3)


func _mouse(button: MouseButton, pressed: bool) -> void:
	var e := InputEventMouseButton.new()
	e.button_index = button
	e.pressed = pressed
	e.position = get_viewport().get_mouse_position()
	Input.parse_input_event(e)


## One notch of the wheel: press and release in the same frame, as hardware does.
func _wheel(button: MouseButton) -> void:
	_mouse(button, true)
	_mouse(button, false)


func _ticks(n: int) -> void:
	for i in n:
		await get_tree().physics_frame


## Waits until the player has been standing still on the ground for a moment.
## A run can end on a slope or a ledge, so "landed once" is not enough.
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
		print("ok    input :: " + what)
	else:
		_failures.append(what)
		print("FAIL  input :: " + what)


func _run() -> void:
	var sim := game.sim
	var me: PlayerState = sim.players[game.local_id]
	await _ticks(100)
	_check(me.alive and me.on_ground, "player spawns and stands on the map")
	_check(me.inv_ids.size() >= 2, "spawns with a primary and a sidearm (%d weapons)" % me.inv_ids.size())

	_key(KEY_D, true)
	await _ticks(30)
	_check(me.vel.x > 300.0, "D runs right (vel.x=%.0f)" % me.vel.x)
	_key(KEY_D, false)
	# The run may have carried the player off a ledge; judge the stop once settled.
	await _settle(me)
	var waited := 0
	_check(me.on_ground and absf(me.vel.x) < 1.0, "releasing D stops (vel.x=%.1f, grounded=%s)" % [me.vel.x, me.on_ground])

	_key(KEY_A, true)
	await _ticks(30)
	_check(me.vel.x < -300.0, "A runs left (vel.x=%.0f)" % me.vel.x)
	_key(KEY_A, false)
	await _settle(me)

	_key(KEY_S, true)
	await _ticks(6)
	_check(me.crouching, "S crouches")
	_key(KEY_S, false)
	await _ticks(6)
	_check(not me.crouching, "releasing S stands up")

	var y0 := me.pos.y
	_key(KEY_SPACE, true)
	await _ticks(12)
	_check(me.pos.y < y0 - 50.0, "Space jumps (rose %.0f px)" % (y0 - me.pos.y))
	_key(KEY_SPACE, false)
	await _settle(me)
	_check(me.on_ground, "lands after the jump")

	y0 = me.pos.y
	var fuel0 := me.fuel
	_key(KEY_SHIFT, true)
	await _ticks(40)
	_check(me.jetting, "Shift fires the jetpack")
	_check(me.pos.y < y0 - 80.0, "jetpack climbs (rose %.0f px)" % (y0 - me.pos.y))
	_check(me.fuel >= fuel0, "fuel is unlimited (%.0f -> %.0f)" % [fuel0, me.fuel])
	_key(KEY_SHIFT, false)
	waited = 0
	while not me.on_ground and waited < 400:
		await _ticks(1)
		waited += 1
	await _ticks(10)

	y0 = me.pos.y
	_key(KEY_W, true)
	await _ticks(40)
	_check(me.jetting and me.pos.y < y0 - 150.0, "holding W alone takes off and keeps flying (rose %.0f px)" % (y0 - me.pos.y))
	_key(KEY_W, false)
	await _ticks(150)

	# The flight may have collected a weapon; make sure an automatic one is in hand.
	await _tap(KEY_1)
	await _ticks(20)
	var ammo0 := me.ammo
	_mouse(MOUSE_BUTTON_LEFT, true)
	await _ticks(30)
	_mouse(MOUSE_BUTTON_LEFT, false)
	_check(me.ammo <= ammo0 - 4, "left mouse button shoots (%d -> %d rounds)" % [ammo0, me.ammo])

	_key(KEY_R, true)
	await _ticks(3)
	_key(KEY_R, false)
	_check(me.reload_left > 0.0, "R reloads")

	# Weapon switching: the wheel is the case that polling would miss.
	var first := me.weapon_id
	_wheel(MOUSE_BUTTON_WHEEL_DOWN)
	await _ticks(6)
	_check(me.weapon_id != first, "one wheel notch switches weapon (%s -> %s)" % [first, me.weapon_id])
	_wheel(MOUSE_BUTTON_WHEEL_UP)
	await _ticks(6)
	_check(me.weapon_id == first, "a notch the other way switches back")
	var before := me.active_slot
	var other := 1 if before != 1 else 0
	await _tap(KEY_2 if other == 1 else KEY_1)
	_check(me.active_slot == other, "number keys select a weapon directly")
	await _tap(KEY_Q)
	_check(me.active_slot == before, "Q returns to the last weapon")

	var g0 := me.grenades
	_mouse(MOUSE_BUTTON_RIGHT, true)
	await _ticks(3)
	_mouse(MOUSE_BUTTON_RIGHT, false)
	await _ticks(3)
	_check(me.grenades == g0 - 1, "right mouse button throws a grenade (%d -> %d)" % [g0, me.grenades])
	var swings := 0
	_mouse(MOUSE_BUTTON_MIDDLE, true)
	for i in 4:
		await _ticks(1)
		for e in sim.events:
			if e["type"] == &"melee":
				swings += 1
	_mouse(MOUSE_BUTTON_MIDDLE, false)
	_check(swings == 1, "middle mouse button swings once (%d)" % swings)
	await _ticks(130)  # let the grenade go off

	_key(KEY_ESCAPE, true)
	_key(KEY_ESCAPE, false)
	await _ticks(3)
	var tick_at_pause := sim.tick
	await _ticks(10)
	_check(game.paused and sim.tick == tick_at_pause, "Esc pauses the simulation")
	_key(KEY_ESCAPE, true)
	_key(KEY_ESCAPE, false)
	await _ticks(10)
	_check(not game.paused and sim.tick > tick_at_pause, "Esc resumes")

	_key(KEY_TAB, true)
	for i in 6:
		await get_tree().process_frame
	_check(game.hud.show_scores, "Tab shows the scoreboard")
	_key(KEY_TAB, false)

	print("\n%d input checks, %d failed" % [_checks, _failures.size()])
	get_tree().quit(1 if not _failures.is_empty() else 0)
