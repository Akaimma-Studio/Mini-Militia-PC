class_name Projectile
extends RefCounted

## bullet, rocket or grenade.
var kind: StringName = &"bullet"
var owner_id: int = 0
var weapon_id: StringName = &""
var pos: Vector2 = Vector2.ZERO
var prev_pos: Vector2 = Vector2.ZERO
var spawn_pos: Vector2 = Vector2.ZERO
var vel: Vector2 = Vector2.ZERO
var gravity: float = 0.0
var damage: float = 0.0
## Seconds left: flight time for bullets and rockets, fuse for grenades.
var life: float = 1.0
var travelled: float = 0.0
