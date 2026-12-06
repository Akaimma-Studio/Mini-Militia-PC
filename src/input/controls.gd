class_name Controls
extends RefCounted
## The action list and default bindings. Actions are registered from this table
## at startup, so rebinding (Milestone 5) only has to edit InputMap and save it.
##
## "Up" is one key for the player: W, Space and the up arrow are bound to both
## jump and jetpack, so pressing it hops off the ground and holding it flies.

const DEFAULTS := {
	&"move_left": [{"key": KEY_A}, {"key": KEY_LEFT}, {"pad": JOY_BUTTON_DPAD_LEFT}, {"axis": JOY_AXIS_LEFT_X, "dir": -1.0}],
	&"move_right": [{"key": KEY_D}, {"key": KEY_RIGHT}, {"pad": JOY_BUTTON_DPAD_RIGHT}, {"axis": JOY_AXIS_LEFT_X, "dir": 1.0}],
	&"jump": [{"key": KEY_W}, {"key": KEY_SPACE}, {"key": KEY_UP}, {"pad": JOY_BUTTON_A}, {"axis": JOY_AXIS_LEFT_Y, "dir": -1.0}],
	&"jetpack": [{"key": KEY_W}, {"key": KEY_SPACE}, {"key": KEY_UP}, {"key": KEY_SHIFT}, {"pad": JOY_BUTTON_A}, {"axis": JOY_AXIS_LEFT_Y, "dir": -1.0}],
	&"crouch": [{"key": KEY_S}, {"key": KEY_DOWN}, {"key": KEY_CTRL}, {"pad": JOY_BUTTON_DPAD_DOWN}, {"axis": JOY_AXIS_LEFT_Y, "dir": 1.0}],
	&"fire": [{"mouse": MOUSE_BUTTON_LEFT}, {"axis": JOY_AXIS_TRIGGER_RIGHT, "dir": 1.0}],
	&"grenade": [{"mouse": MOUSE_BUTTON_RIGHT}, {"key": KEY_G}, {"axis": JOY_AXIS_TRIGGER_LEFT, "dir": 1.0}],
	&"melee": [{"mouse": MOUSE_BUTTON_MIDDLE}, {"key": KEY_V}, {"key": KEY_E}, {"pad": JOY_BUTTON_B}],
	&"reload": [{"key": KEY_R}, {"pad": JOY_BUTTON_X}],
	&"weapon_next": [{"mouse": MOUSE_BUTTON_WHEEL_DOWN}, {"pad": JOY_BUTTON_RIGHT_SHOULDER}, {"pad": JOY_BUTTON_Y}],
	&"weapon_prev": [{"mouse": MOUSE_BUTTON_WHEEL_UP}, {"pad": JOY_BUTTON_LEFT_SHOULDER}],
	&"weapon_last": [{"key": KEY_Q}],
	&"weapon_1": [{"key": KEY_1}],
	&"weapon_2": [{"key": KEY_2}],
	&"weapon_3": [{"key": KEY_3}],
	&"scoreboard": [{"key": KEY_TAB}, {"pad": JOY_BUTTON_BACK}],
	&"pause": [{"key": KEY_ESCAPE}, {"pad": JOY_BUTTON_START}],
	&"fullscreen": [{"key": KEY_F11}],
	&"debug_overlay": [{"key": KEY_F3}],
	# The right stick aims.
	&"aim_left": [{"axis": JOY_AXIS_RIGHT_X, "dir": -1.0}],
	&"aim_right": [{"axis": JOY_AXIS_RIGHT_X, "dir": 1.0}],
	&"aim_up": [{"axis": JOY_AXIS_RIGHT_Y, "dir": -1.0}],
	&"aim_down": [{"axis": JOY_AXIS_RIGHT_Y, "dir": 1.0}],
}

## How far a stick or trigger must go before an action counts as pressed.
## Flying and crouching need a deliberate push, so moving diagonally on the
## left stick does not take off or duck by accident.
const DEADZONES := {
	&"jump": 0.5, &"jetpack": 0.5, &"crouch": 0.6, &"fire": 0.35, &"grenade": 0.5,
	&"aim_left": 0.15, &"aim_right": 0.15, &"aim_up": 0.15, &"aim_down": 0.15,
}

## The same, for a gamepad (Xbox names; other pads have the same buttons in the same places).
const PAD_HELP: Array = [
	["Left stick", "Move; push up to fly, down to crouch or dive"],
	["A", "Fly up (tap to hop)"],
	["Right stick", "Aim"],
	["RT  /  LT", "Shoot  /  throw a grenade"],
	["B", "Melee"],
	["RB  or  Y  /  LB", "Next  /  previous weapon"],
	["X", "Reload early"],
	["Back (hold)", "Scoreboard"],
	["Start", "This menu"],
]

## True while a game controller is plugged in.
static func pad_connected() -> bool:
	return not Input.get_connected_joypads().is_empty()


## The same, for on-screen controls.
const TOUCH_HELP: Array = [
	["Left thumb", "Move; push up to fly, down to crouch or dive"],
	["Right thumb", "Aim; push past the red ring to shoot"],
	["Nade", "Throw a grenade"],
	["Hit", "Melee"],
	["Swap", "Next weapon"],
	["R", "Reload early"],
	["Tab (hold)", "Scoreboard"],
]

## What the player is told, in the order it is shown on the pause screen.
const HELP: Array = [
	["W  or  Space", "Fly up (tap to hop)"],
	["A  /  D", "Move left and right"],
	["S", "Crouch on the ground, dive in the air"],
	["Mouse", "Aim"],
	["Left button", "Shoot (hold to keep firing)"],
	["Right button", "Throw a grenade"],
	["Middle button  or  V", "Melee"],
	["Wheel  or  1 2 3", "Switch weapon (Q for the last one)"],
	["R", "Reload early"],
	["Tab", "Scoreboard"],
]


static func register_defaults() -> void:
	for action: StringName in DEFAULTS:
		if InputMap.has_action(action):
			InputMap.action_erase_events(action)
		else:
			InputMap.add_action(action, 0.2)
		InputMap.action_set_deadzone(action, DEADZONES.get(action, 0.2))
		for binding: Dictionary in DEFAULTS[action]:
			InputMap.action_add_event(action, make_event(binding))
	# Godot's own menu actions know the D-pad and left stick but not A and B.
	for pair: Array in [[&"ui_accept", JOY_BUTTON_A], [&"ui_cancel", JOY_BUTTON_B]]:
		var e := make_event({"pad": pair[1]})
		if not InputMap.action_has_event(pair[0], e):
			InputMap.action_add_event(pair[0], e)


static func make_event(binding: Dictionary) -> InputEvent:
	if binding.has("key"):
		var k := InputEventKey.new()
		k.physical_keycode = binding["key"]
		return k
	if binding.has("pad"):
		var b := InputEventJoypadButton.new()
		b.button_index = binding["pad"]
		b.device = -1  # any controller
		return b
	if binding.has("axis"):
		var a := InputEventJoypadMotion.new()
		a.axis = binding["axis"]
		a.axis_value = binding["dir"]
		a.device = -1
		return a
	var m := InputEventMouseButton.new()
	m.button_index = binding["mouse"]
	return m
