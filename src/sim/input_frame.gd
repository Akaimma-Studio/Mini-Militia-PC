class_name InputFrame
extends RefCounted
## One tick of intent for one player. This is the only thing the simulation
## reads from a player, whether it came from a keyboard, a bot or the network.

var move_x: float = 0.0
## Pressed this tick to leave the ground. Usually the same key as `jet`.
var jump: bool = false
## Held to fly.
var jet: bool = false
## Crouch on the ground, dive in the air.
var crouch: bool = false
var fire: bool = false
var reload: bool = false
var grenade: bool = false
var melee: bool = false
## Weapon slot the player wants in hand, or -1 for no change. A slot rather
## than "next", so a repeated or lost frame cannot skip a weapon.
var slot: int = -1
var aim_angle: float = 0.0


func clear() -> void:
	move_x = 0.0
	jump = false
	jet = false
	crouch = false
	fire = false
	reload = false
	grenade = false
	melee = false
	slot = -1
