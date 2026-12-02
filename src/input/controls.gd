class_name Controls
extends RefCounted
## The action list and default bindings. Actions are registered from this table
## at startup, so rebinding (Milestone 5) only has to edit InputMap and save it.

const DEFAULTS := {
	&"move_left": [{"key": KEY_A}, {"key": KEY_LEFT}],
	&"move_right": [{"key": KEY_D}, {"key": KEY_RIGHT}],
	&"jump": [{"key": KEY_SPACE}, {"key": KEY_W}],
	&"crouch": [{"key": KEY_S}, {"key": KEY_CTRL}, {"key": KEY_DOWN}],
	&"jetpack": [{"key": KEY_SHIFT}, {"mouse": MOUSE_BUTTON_RIGHT}],
	&"fire": [{"mouse": MOUSE_BUTTON_LEFT}],
	&"reload": [{"key": KEY_R}],
	&"grenade": [{"key": KEY_G}],
	&"melee": [{"key": KEY_E}],
	&"use": [{"key": KEY_F}],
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

const LABELS := {
	&"move_left": "Move left",
	&"move_right": "Move right",
	&"jump": "Jump",
	&"crouch": "Crouch",
	&"jetpack": "Jetpack",
	&"fire": "Shoot",
	&"reload": "Reload",
	&"grenade": "Throw grenade",
	&"melee": "Melee",
	&"use": "Swap weapon",
	&"weapon_next": "Next weapon",
	&"weapon_prev": "Previous weapon",
	&"weapon_last": "Last weapon",
	&"weapon_1": "Weapon 1",
	&"weapon_2": "Weapon 2",
	&"weapon_3": "Weapon 3",
	&"scoreboard": "Scoreboard",
	&"pause": "Pause",
	&"fullscreen": "Toggle fullscreen",
	&"debug_overlay": "Debug overlay",
}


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
