class_name PlayerState
extends RefCounted
## Everything the simulation knows about one player.

var id: int = 0
var name: String = ""
var is_bot: bool = false
var team: int = 0
var color_index: int = 0

# Body
var pos: Vector2 = Vector2.ZERO  # centre of the body box
var vel: Vector2 = Vector2.ZERO
var on_ground: bool = false
var crouching: bool = false
var aim_angle: float = 0.0

# Jump bookkeeping
var coyote: float = 0.0
var jump_buffer: float = 0.0
var jump_was_down: bool = false
var jumping: bool = false

# Jetpack
var fuel: float = 100.0
var jetting: bool = false
var fuel_wait: float = 0.0
## Seconds of faster (and free) flight left, from a boost pickup.
var boost_left: float = 0.0

# Vitals
var alive: bool = true
var health: float = 100.0
var armor: float = 0.0
var hurt_wait: float = 0.0
var respawn_left: float = 0.0
var protect_left: float = 0.0
var last_hit_by: int = 0
var last_hit_tick: int = 0

# Map objects: short waits so a pad, ring or door does not fire twice in a row
var pad_wait: float = 0.0
var ring_wait: float = 0.0
var tele_wait: float = 0.0
## Door just arrived through (teleporter index * 2 + side), or -1. No door
## works again until the player has stepped out of this one.
var tele_door: int = -1
var hazard_wait: float = 0.0

# Weapon in hand (mirrors the active inventory slot)
var weapon_id: StringName = &""
var ammo: int = 0
var reserve: int = -1
var cooldown: float = 0.0
var reload_left: float = 0.0
var fire_was_down: bool = false

# Inventory
var inv_ids: Array[StringName] = []
var inv_ammo: Array[int] = []
var inv_reserve: Array[int] = []
var active_slot: int = 0
var last_slot: int = 0

# Grenades and melee
var grenades: int = 0
var throw_wait: float = 0.0
var grenade_was_down: bool = false
var melee_wait: float = 0.0
var melee_was_down: bool = false

# Score
var kills: int = 0
var deaths: int = 0
var multi_count: int = 0
var multi_left: float = 0.0


## Movement collision box.
func box(t: Tuning) -> Rect2:
	return Rect2(pos.x - t.body_half_w, pos.y - t.body_half_h, t.body_half_w * 2.0, t.body_half_h * 2.0)


## Where shots can hit the body. Lower and wider while crouched.
func body_zone() -> Rect2:
	if crouching:
		return Rect2(pos.x - 16.0, pos.y - 2.0, 32.0, 32.0)
	return Rect2(pos.x - 15.0, pos.y - 10.0, 30.0, 40.0)


## Where shots count as headshots. Not a target while crouched.
func head_zone() -> Rect2:
	return Rect2(pos.x - 11.0, pos.y - 33.0, 22.0, 23.0)


func shoulder() -> Vector2:
	return pos + Vector2(0.0, 4.0 if crouching else -6.0)


func feet(t: Tuning) -> Vector2:
	return pos + Vector2(0.0, t.body_half_h)
