class_name Tuning
extends RefCounted
## Every gameplay number the simulation uses. Values here are fallbacks;
## data/tuning.json is the file to edit. Units: pixels and seconds.

var tick_rate: int = 60

# Body (collision and hit box, centred on the player position)
var body_half_w: float = 15.0
var body_half_h: float = 30.0
## Rises up to this high are walked over, which is what makes slopes and small
## ledges walkable. Feet also follow the ground down by this much per tick.
var step_height: float = 14.0
## Steepest slope that can be walked up, as rise over run (1 is 45 degrees).
var max_walk_slope: float = 1.0

# Ground and air movement
var run_speed: float = 400.0
var ground_accel: float = 3800.0
var ground_decel: float = 4400.0
var turn_boost: float = 1.6
var air_accel: float = 1700.0
var air_decel: float = 450.0

# Gravity and jumping
var gravity: float = 1800.0
var fall_gravity_mult: float = 1.2
var max_fall_speed: float = 1250.0
var jump_speed: float = 680.0
var jump_cut_mult: float = 0.45
var coyote_time: float = 0.1
var jump_buffer_time: float = 0.12

# Jetpack
var jet_thrust: float = 3300.0
var jet_brake_mult: float = 1.5
var jet_max_rise: float = 560.0
var jet_side_accel: float = 2400.0
var jet_side_speed: float = 470.0
## When true the tank never empties. The fuel numbers below still apply when
## this is switched off (a host option later).
var jet_unlimited: bool = true
## Extra downward pull while holding crouch in the air.
var dive_accel: float = 1500.0
var fuel_max: float = 100.0
var fuel_drain: float = 34.0
var fuel_regen_ground: float = 42.0
var fuel_regen_air: float = 16.0
var fuel_regen_delay: float = 0.45
var fuel_restart_min: float = 6.0

# Health and respawn
var health_max: float = 100.0
var health_regen: float = 5.0
var health_regen_delay: float = 6.0
var respawn_delay: float = 3.0
## A spawn point is only used if no enemy is nearer than this.
var spawn_safe_dist: float = 700.0
## Among safe spawn points, any within this much of the closest one may be picked.
var spawn_band: float = 600.0
var spawn_protection: float = 1.5

# Crouching (on the ground only)
var crouch_speed_mult: float = 0.45
var crouch_spread_mult: float = 0.5
var crouch_blast_mult: float = 0.5

# Damage rules
var head_damage_mult: float = 1.5
var falloff_min: float = 0.5
var self_blast_mult: float = 0.5
var armor_max: float = 50.0
var armor_absorb: float = 0.6

# Inventory and pickups
var spawn_weapons: Array = ["smg", "pistol"]
var max_weapons: int = 3
var switch_time: float = 0.25
var grenades_start: int = 2
var grenades_max: int = 4
var health_pack: float = 50.0
var boost_time: float = 12.0
## Flight and run speed multiplier while a boost pickup is active.
var boost_speed_mult: float = 1.35

# Map objects
## Seconds a barrel hisses before it goes off once destroyed.
var barrel_fuse: float = 0.14
## A hazard kill is credited to the last attacker if they hit within this long.
var hazard_credit_time: float = 5.0

# Rounds
var kill_limit: int = 15
var match_over_time: float = 7.0
var multi_kill_window: float = 4.0


static func load_file(path: String) -> Tuning:
	var t := Tuning.new()
	var data: Variant = JsonUtil.read(path)
	if data is Dictionary:
		for key in JsonUtil.apply(t, data):
			push_warning("%s: unknown tuning key '%s'" % [path, key])
	return t


func dt() -> float:
	return 1.0 / float(tick_rate)
