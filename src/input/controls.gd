class_name Controls
extends RefCounted
## The action list and default bindings. Actions are registered from this table
## at startup, so rebinding (Milestone 5) only has to edit InputMap and save it.
##
## "Up" is one key for the player: W, Space and the up arrow are bound to both
## jump and jetpack, so pressing it hops off the ground and holding it flies.

const DEFAULTS := {
	&"move_left": [{"key": KEY_A}, {"key": KEY_LEFT}],
	&"move_right": [{"key": KEY_D}, {"key": KEY_RIGHT}],
	&"jump": [{"key": KEY_W}, {"key": KEY_SPACE}, {"key": KEY_UP}],
	&"jetpack": [{"key": KEY_W}, {"key": KEY_SPACE}, {"key": KEY_UP}, {"key": KEY_SHIFT}],
	&"crouch": [{"key": KEY_S}, {"key": KEY_DOWN}, {"key": KEY_CTRL}],
	&"fire": [{"mouse": MOUSE_BUTTON_LEFT}],
	&"grenade": [{"mouse": MOUSE_BUTTON_RIGHT}, {"key": KEY_G}],
	&"melee": [{"mouse": MOUSE_BUTTON_MIDDLE}, {"key": KEY_V}, {"key": KEY_E}],
	&"reload": [{"key": KEY_R}],
	&"weapon_next": [{"mouse": MOUSE_BUTTON_WHEEL_DOWN}],
	&"weapon_prev": [{"mouse": MOUSE_BUTTON_WHEEL_UP}],
	&"weapon_last": [{"key": KEY_Q}],
	&"weapon_1": [{"key": KEY_1}],
	&"weapon_2": [{"key": KEY_2}],
	&"weapon_3": [{"key": KEY_3}],
	&"scoreboard": [{"key": KEY_TAB}],
	&"pause": [{"key": KEY_ESCAPE}],
	&"fullscreen": [{"key": KEY_F11}],
	&"debug_overlay": [{"key": KEY_F3}],
}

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
		for binding: Dictionary in DEFAULTS[action]:
			InputMap.action_add_event(action, make_event(binding))


static func make_event(binding: Dictionary) -> InputEvent:
	if binding.has("key"):
		var k := InputEventKey.new()
		k.physical_keycode = binding["key"]
		return k
	var m := InputEventMouseButton.new()
	m.button_index = binding["mouse"]
	return m
