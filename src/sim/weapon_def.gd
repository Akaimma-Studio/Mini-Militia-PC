class_name WeaponDef
extends RefCounted
## The numbers for one weapon, filled from data/weapons.json.

var id: StringName = &""
var display_name: String = ""
## bullet, rocket, grenade or melee.
var kind: String = "bullet"
## True keeps firing while the trigger is held; false needs a press per shot.
var auto: bool = true
var damage: float = 10.0
var fire_interval: float = 0.1
var projectile_speed: float = 2000.0
var projectile_gravity: float = 0.0
## Distance a shot travels. Damage is full to half of this, then slides to
## Tuning.falloff_min at the end.
var range: float = 1000.0
var spread_deg: float = 0.0
var pellets: int = 1
var mag_size: int = 30
var reload_time: float = 1.5
## Spare rounds a player gets with the weapon. -1 means unlimited.
var reserve_ammo: int = -1
## Push on the shooter per shot, pixels per second, away from the aim.
var recoil_push: float = 0.0

# Explosives
var blast_damage: float = 0.0
var blast_radius: float = 0.0
var knockback: float = 0.0
var fuse: float = 0.0
var bounce: float = 0.0

# Melee
var melee_range: float = 0.0

# Presentation only
var view_kick: float = 4.0
var shake: float = 2.0
var muzzle_length: float = 44.0
var look_ahead: float = 0.18
var view_style: String = "rifle"
var sound: String = ""


func is_slot_weapon() -> bool:
	return kind == "bullet" or kind == "rocket"
