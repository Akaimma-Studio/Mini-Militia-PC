class_name BotBrain
extends RefCounted
## A simple practice opponent. It produces the same InputFrame a human does,
## so bots go through exactly the same movement and weapon rules.

var id: int
## 0 = easy, 1 = hard. Affects aim error, turn speed and trigger discipline.
var skill: float = 0.45
var rng := RandomNumberGenerator.new()

var _inp := InputFrame.new()
var _aim: float = 0.0
var _aim_err: float = 0.0
var _err_timer: float = 0.0
var _burst_left: float = 0.0
var _rest_left: float = 0.0
var _strafe_dir: float = 1.0
var _strafe_timer: float = 0.0
var _stuck_time: float = 0.0
var _last_x: float = 0.0
var _climbing: bool = false
var _hop_timer: float = 0.0
var _slot_timer: float = 0.0
var _los_timer: int = 0
var _los_target: int = -1
var _los: bool = false
var _danger_ahead: bool = false
var _danger_below: bool = false
var _want_slot: int = 0


func _init(p_id: int, p_skill: float = 0.45) -> void:
	id = p_id
	skill = p_skill
	rng.seed = 7919 * p_id + 13


func think(sim: GameSim, me: PlayerState) -> InputFrame:
	var dt := sim.tuning.dt()
	_inp.clear()
	_inp.aim_angle = _aim
	if not me.alive:
		return _inp
	var target := _nearest_enemy(sim, me)
	if target == null:
		return _inp

	var eye := me.shoulder()
	var to := target.pos - eye
	var dist := to.length()
	_los_timer -= 1
	if _los_timer <= 0 or target.id != _los_target:
		_los_timer = 4
		_los_target = target.id
		_los = sim.world.line_clear(eye, target.pos)
	var has_los := _los
	var refreshed := _los_timer == 4

	# --- Horizontal: close in, back off, or strafe at a comfortable range ---
	_strafe_timer -= dt
	if _strafe_timer <= 0.0:
		_strafe_dir = 1.0 if rng.randf() < 0.5 else -1.0
		_strafe_timer = rng.randf_range(0.5, 1.6)
	var want_x: float
	if not has_los or dist > 560.0:
		want_x = signf(to.x) if absf(to.x) > 40.0 else _strafe_dir
	elif dist < 230.0:
		want_x = -signf(to.x)
	else:
		want_x = _strafe_dir
	_inp.move_x = want_x

	# --- Vertical: jump and jet toward higher targets or over obstacles ---
	if absf(me.pos.x - _last_x) < 0.5 and want_x != 0.0:
		_stuck_time += dt
	else:
		_stuck_time = 0.0
	_last_x = me.pos.x
	var want_up := to.y < -110.0 or _stuck_time > 0.12 or (not has_los and to.y < 40.0)
	# Burn in bursts: climb until nearly empty, then wait for the tank to recover.
	if me.fuel < 12.0:
		_climbing = false
	elif me.fuel > 55.0:
		_climbing = true
	if want_up:
		_hop_timer -= dt
		if me.on_ground and _hop_timer <= 0.0:
			_inp.jump = true
			_hop_timer = 0.3
		elif not me.on_ground:
			_inp.jump = me.vel.y < 0.0  # hold for full height
		if _climbing and (not me.on_ground or to.y < -110.0):
			_inp.jet = true
	elif not me.on_ground and me.vel.y > 700.0 and me.fuel > 20.0:
		_inp.jet = true  # soften long falls

	# --- Hazards: do not walk or drop into lava ---
	if refreshed and not sim.world.hazards.is_empty():
		var body := me.box(sim.tuning)
		_danger_ahead = sim.hazard_at(Rect2(body.position.x + want_x * 56.0, body.position.y, body.size.x, body.size.y + 180.0))
		_danger_below = sim.hazard_at(Rect2(body.position.x, body.position.y, body.size.x, body.size.y + 280.0))
	if _danger_ahead or _danger_below:
		_inp.jet = true
		_inp.jump = me.on_ground
		if _danger_ahead and not _danger_below and me.on_ground:
			_inp.move_x = -want_x  # back away from the edge rather than step off it

	# --- Aim: track with a turn-rate limit and a wandering error ---
	_err_timer -= dt
	if _err_timer <= 0.0:
		_aim_err = rng.randfn(0.0, deg_to_rad(lerpf(8.0, 1.5, skill)))
		_err_timer = rng.randf_range(0.2, 0.55)
	var true_angle := to.angle()
	_aim = lerp_angle(_aim, true_angle + _aim_err, 1.0 - exp(-dt * lerpf(5.0, 16.0, skill)))
	_inp.aim_angle = _aim

	# --- Weapon choice: re-think a few times a second ---
	_slot_timer -= dt
	if _slot_timer <= 0.0:
		_slot_timer = 0.4
		_want_slot = _best_slot(sim, me, dist)
	_inp.slot = _want_slot
	var def := sim.weapons.get_def(me.weapon_id)
	var reach := def.range if def != null else 1000.0

	# --- Trigger: short bursts when the target is visible and roughly lined up ---
	var lined_up := absf(angle_difference(_aim, true_angle)) < 0.2
	if has_los and dist < minf(reach, 1500.0) and lined_up and target.protect_left <= 0.0:
		if _rest_left > 0.0:
			_rest_left -= dt
		else:
			if _burst_left <= 0.0:
				_burst_left = rng.randf_range(0.25, 0.7)
			# Semi-automatic weapons need a fresh press for every shot.
			_inp.fire = true if (def == null or def.auto) else sim.tick % 2 == 0
			_burst_left -= dt
			if _burst_left <= 0.0:
				_rest_left = rng.randf_range(0.25, lerpf(0.9, 0.35, skill))
	else:
		_burst_left = 0.0

	# --- Up close: swing. At mid range, now and then, lob a grenade ---
	if dist < 78.0 and has_los:
		_inp.melee = sim.tick % 2 == 0
	elif has_los and me.grenades > 0 and dist > 260.0 and dist < 760.0 and to.y > -200.0:
		if rng.randf() < lerpf(0.002, 0.007, skill):
			_inp.grenade = true
			_inp.aim_angle = (to + Vector2(0.0, -dist * 0.35)).angle()  # lob it
	return _inp


## Scores each carried weapon for the current distance and returns the best slot.
func _best_slot(sim: GameSim, me: PlayerState, dist: float) -> int:
	var best := me.active_slot
	var best_score := -1.0
	for i in me.inv_ids.size():
		var d := sim.weapons.get_def(me.inv_ids[i])
		if d == null:
			continue
		var rounds := me.ammo if i == me.active_slot else me.inv_ammo[i]
		var spare := me.reserve if i == me.active_slot else me.inv_reserve[i]
		if rounds <= 0 and spare == 0:
			continue
		var per_shot := d.blast_damage if d.kind == "rocket" else d.damage * d.pellets
		var score := per_shot / maxf(d.fire_interval, 0.05)
		if dist > d.range:
			score *= 0.1
		elif dist > d.range * 0.5:
			score *= 0.6
		if d.kind == "rocket" and dist < 260.0:
			score *= 0.05  # too close to be safe
		if d.reserve_ammo < 0:
			score *= 0.7  # the sidearm is the fallback
		if score > best_score:
			best_score = score
			best = i
	return best


func _nearest_enemy(sim: GameSim, me: PlayerState) -> PlayerState:
	var best: PlayerState = null
	var best_d := INF
	for pid in sim.order:
		var q: PlayerState = sim.players[pid]
		if q == me or not q.alive:
			continue
		var d := q.pos.distance_squared_to(me.pos)
		if d < best_d:
			best_d = d
			best = q
	return best
