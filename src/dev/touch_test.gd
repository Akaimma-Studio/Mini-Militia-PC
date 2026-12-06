class_name TouchTest
extends Node
## End-to-end check of the on-screen controls. Feeds synthetic screen touches
## through the engine's normal input path, as a phone would, and checks the
## player responds. Runs on a PC:
## Needs a window (touch coordinates mean nothing without a screen):
##   godot --path . -- --touch --touchtest --bots=0 --seed=3 --spawn=0

var game: Game
var _failures: Array[String] = []
var _checks: int = 0


func _ready() -> void:
	_run.call_deferred()


## Positions here are in the game's own coordinates; a real touch arrives in
## window pixels, so they are converted the way the screen would have them.
func _window(at: Vector2) -> Vector2:
	return get_viewport().get_final_transform() * at


func _touch(index: int, at: Vector2, pressed: bool) -> void:
	var e := InputEventScreenTouch.new()
	e.index = index
	e.position = _window(at)
	e.pressed = pressed
	Input.parse_input_event(e)


func _drag(index: int, at: Vector2) -> void:
	var e := InputEventScreenDrag.new()
	e.index = index
	e.position = _window(at)
	Input.parse_input_event(e)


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
		print("ok    touch :: " + what)
	else:
		_failures.append(what)
		print("FAIL  touch :: " + what)


func _button(name: String) -> Vector2:
	return game._touch.buttons()[name][0]


func _run() -> void:
	var me: PlayerState = game.sim.players[game.local_id]
	var size := game._touch.get_viewport_rect().size
	var left := Vector2(size.x * 0.2, size.y * 0.7)
	var right := Vector2(size.x * 0.8, size.y * 0.75)
	await _ticks(100)
	_check(game._touch != null, "on-screen controls are shown")
	_check(me.alive and me.on_ground, "player stands on the map")

	# Left stick sideways: run.
	_touch(0, left, true)
	await _ticks(2)
	_drag(0, left + Vector2(120.0, 0.0))
	await _ticks(30)
	_check(me.vel.x > 300.0, "left thumb pushed right runs right (vel.x=%.0f)" % me.vel.x)
	_touch(0, left + Vector2(120.0, 0.0), false)
	await _settle(me)
	_check(absf(me.vel.x) < 1.0, "letting go stops")

	# Left stick up: hop and fly.
	var y0 := me.pos.y
	_touch(0, left, true)
	await _ticks(2)
	_drag(0, left + Vector2(0.0, -120.0))
	await _ticks(40)
	_check(me.jetting and me.pos.y < y0 - 150.0, "left thumb pushed up flies (rose %.0f px)" % (y0 - me.pos.y))
	_touch(0, left + Vector2(0.0, -120.0), false)
	await _settle(me)

	# Left stick down on the ground: crouch.
	_touch(0, left, true)
	await _ticks(2)
	_drag(0, left + Vector2(0.0, 120.0))
	await _ticks(6)
	_check(me.crouching, "left thumb pulled down crouches")
	_touch(0, left + Vector2(0.0, 120.0), false)
	await _ticks(6)
	_check(not me.crouching, "letting go stands up")

	# Right stick a little: aim without firing. Further: fire.
	var ammo0 := me.ammo
	_touch(1, right, true)
	await _ticks(2)
	_drag(1, right + Vector2(-40.0, -10.0))
	await _ticks(12)
	_check(absf(angle_difference(me.aim_angle, Vector2(-40.0, -10.0).angle())) < 0.05, "right thumb aims (%.2f rad)" % me.aim_angle)
	_check(me.ammo == ammo0, "a small push does not fire")
	_drag(1, right + Vector2(-120.0, -30.0))
	await _ticks(30)
	_check(me.ammo < ammo0, "a long push fires (%d -> %d rounds)" % [ammo0, me.ammo])
	_touch(1, right + Vector2(-120.0, -30.0), false)
	await _ticks(10)

	# Both thumbs at once: run and shoot.
	ammo0 = me.ammo
	_touch(0, left, true)
	_touch(1, right, true)
	await _ticks(2)
	_drag(0, left + Vector2(-120.0, 0.0))
	_drag(1, right + Vector2(120.0, 0.0))
	await _ticks(25)
	_check(me.vel.x < -300.0 and me.ammo < ammo0 and absf(me.aim_angle) < 0.1, "two thumbs: running left while shooting right")
	_touch(0, left + Vector2(-120.0, 0.0), false)
	_touch(1, right + Vector2(120.0, 0.0), false)
	await _settle(me)

	# Buttons.
	var nades := me.grenades
	_touch(2, _button("grenade"), true)
	await _ticks(4)
	_touch(2, _button("grenade"), false)
	await _ticks(20)
	_check(me.grenades == nades - 1, "Nade throws a grenade (%d -> %d)" % [nades, me.grenades])
	var slot := me.active_slot
	_touch(2, _button("swap"), true)
	await _ticks(4)
	_touch(2, _button("swap"), false)
	await _ticks(60)
	_check(me.active_slot != slot, "Swap changes weapon (slot %d -> %d)" % [slot, me.active_slot])
	_touch(2, _button("scores"), true)
	await _ticks(4)
	_check(game.hud.show_scores, "holding Tab shows the scoreboard")
	_touch(2, _button("scores"), false)
	await _ticks(4)
	_check(not game.hud.show_scores, "letting go hides it")

	# The menu, with no keys.
	_touch(3, _button("pause"), true)
	_touch(3, _button("pause"), false)
	await _ticks(4)
	_check(game.paused and game._touch.buttons().has("resume"), "the II button opens the menu, with a Resume button")
	_touch(3, _button("resume"), true)
	_touch(3, _button("resume"), false)
	await _ticks(4)
	_check(not game.paused, "Resume closes it")
	game.go_back()
	await _ticks(2)
	_check(game.paused, "the phone's Back opens the menu too")
	game.go_back()
	await _ticks(2)

	print("%d touch checks, %d failed" % [_checks, _failures.size()])
	get_tree().quit(1 if not _failures.is_empty() else 0)
