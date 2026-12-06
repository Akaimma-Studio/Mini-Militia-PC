class_name LocalInput
extends RefCounted
## Turns keyboard and mouse state into an InputFrame. This is the only place
## gameplay reads the Input singleton.
##
## Held keys are polled each tick. Weapon selection is different: a mouse wheel
## notch is pressed and released inside one frame, so it would be missed by
## polling. Those arrive through handle_event() and are latched as a wanted
## slot, which is sent every tick until the simulation shows it in hand.

var _frame := InputFrame.new()
var _wanted_slot: int = -1
## True when aiming is coming from a controller's right stick rather than the
## mouse: whichever was used last wins.
var pad_aiming: bool = false
var _pad_angle: float = 0.0


## Feed every unhandled input event here. Needs the player to resolve
## "next" and "previous" into a slot number.
func handle_event(event: InputEvent, me: PlayerState) -> void:
	if event is InputEventMouseMotion and (event as InputEventMouseMotion).relative.length() > 2.0:
		pad_aiming = false
	if me == null or me.inv_ids.is_empty():
		return
	var count := me.inv_ids.size()
	var from := _wanted_slot if _wanted_slot >= 0 else me.active_slot
	if event.is_action_pressed(&"weapon_next"):
		_wanted_slot = (from + 1) % count
	elif event.is_action_pressed(&"weapon_prev"):
		_wanted_slot = (from - 1 + count) % count
	elif event.is_action_pressed(&"weapon_last"):
		if me.last_slot < count:
			_wanted_slot = me.last_slot
	else:
		for i in 3:
			if event.is_action_pressed(StringName("weapon_%d" % (i + 1))) and i < count:
				_wanted_slot = i


func sample(me: PlayerState, aim_point: Vector2) -> InputFrame:
	_frame.move_x = Input.get_axis(&"move_left", &"move_right")
	_frame.jump = Input.is_action_pressed(&"jump")
	_frame.jet = Input.is_action_pressed(&"jetpack")
	_frame.crouch = Input.is_action_pressed(&"crouch")
	_frame.fire = Input.is_action_pressed(&"fire")
	_frame.reload = Input.is_action_pressed(&"reload")
	_frame.grenade = Input.is_action_pressed(&"grenade")
	_frame.melee = Input.is_action_pressed(&"melee")
	_frame.slot = -1
	if me != null:
		if _wanted_slot >= me.inv_ids.size() or _wanted_slot == me.active_slot or not me.alive:
			_wanted_slot = -1
		_frame.slot = _wanted_slot
		var stick := Input.get_vector(&"aim_left", &"aim_right", &"aim_up", &"aim_down")
		if stick.length() > 0.3:
			pad_aiming = true
			_pad_angle = stick.angle()
		if pad_aiming:
			_frame.aim_angle = _pad_angle
		else:
			var d := aim_point - me.shoulder()
			if d.length_squared() > 1.0:
				_frame.aim_angle = d.angle()
	return _frame
