class_name PlayerController
extends RefCounted
## Character movement: running, jumping, jetpack and collision.
## Pure function of (state, input, world, tuning, dt), so the server and a
## predicting client produce the same result from the same inputs.


static func step(p: PlayerState, inp: InputFrame, world: World, t: Tuning, dt: float, events: Array[Dictionary]) -> void:
	var was_on_ground := p.on_ground
	var move := clampf(inp.move_x, -1.0, 1.0)

	# --- Jump (buffered, with coyote time and variable height) ---
	var jump_pressed := inp.jump and not p.jump_was_down
	p.jump_was_down = inp.jump
	p.jump_buffer = t.jump_buffer_time if jump_pressed else maxf(0.0, p.jump_buffer - dt)
	p.coyote = t.coyote_time if p.on_ground else maxf(0.0, p.coyote - dt)

	var jumped := false
	if p.jump_buffer > 0.0 and p.coyote > 0.0:
		jumped = true
		p.vel.y = -t.jump_speed
		p.jump_buffer = 0.0
		p.coyote = 0.0
		p.jumping = true
		p.on_ground = false
		events.append({"type": &"jumped", "id": p.id, "pos": p.feet(t)})
	if p.jumping:
		if p.vel.y >= 0.0:
			p.jumping = false
		elif not inp.jump:
			p.vel.y *= t.jump_cut_mult
			p.jumping = false

	# --- Jetpack ---
	var boosted := p.boost_left > 0.0
	var free_fuel := boosted or t.jet_unlimited
	var speed_mult := t.boost_speed_mult if boosted else 1.0
	var can_burn := free_fuel or (p.fuel > 0.0 and (p.jetting or p.fuel >= t.fuel_restart_min))
	var jet_now := inp.jet and can_burn
	if jet_now:
		var thrust := t.jet_thrust * speed_mult * (t.jet_brake_mult if p.vel.y > 0.0 else 1.0)
		# Thrust never pushes past the rise cap, but it does not slow a faster jump either.
		p.vel.y = maxf(p.vel.y - thrust * dt, minf(p.vel.y, -t.jet_max_rise * speed_mult))
		if free_fuel:
			p.fuel = t.fuel_max
		else:
			p.fuel = maxf(0.0, p.fuel - t.fuel_drain * dt)
		p.fuel_wait = t.fuel_regen_delay
		p.jumping = false
		if not p.jetting:
			events.append({"type": &"jet_start", "id": p.id})
	else:
		if p.jetting:
			events.append({"type": &"jet_stop", "id": p.id})
		# Holding the key on an empty tank does not refuel: let go to recover.
		if inp.jet:
			p.fuel_wait = t.fuel_regen_delay
		else:
			p.fuel_wait = maxf(0.0, p.fuel_wait - dt)
		if p.fuel_wait <= 0.0 and p.fuel < t.fuel_max:
			var regen := t.fuel_regen_ground if p.on_ground else t.fuel_regen_air
			p.fuel = minf(t.fuel_max, p.fuel + regen * dt)
	p.jetting = jet_now

	# --- Crouch: only with both feet on the ground ---
	p.crouching = inp.crouch and p.on_ground and not jet_now

	# --- Horizontal ---
	var max_speed := (t.jet_side_speed if jet_now else t.run_speed) * speed_mult
	if p.crouching:
		max_speed *= t.crouch_speed_mult
	var target := move * max_speed
	var accel: float
	if p.on_ground:
		if move == 0.0:
			accel = t.ground_decel
		elif p.vel.x != 0.0 and signf(p.vel.x) != signf(move):
			accel = t.ground_accel * t.turn_boost
		else:
			accel = t.ground_accel
	else:
		if move == 0.0:
			accel = t.air_decel
		elif signf(p.vel.x) == signf(move) and absf(p.vel.x) > absf(target):
			accel = t.air_decel  # keep momentum gained from the jetpack or a blast
		elif jet_now:
			accel = t.jet_side_accel
		else:
			accel = t.air_accel
	p.vel.x = move_toward(p.vel.x, target, accel * dt)

	# --- Gravity ---
	var g := t.gravity * (t.fall_gravity_mult if p.vel.y > 0.0 else 1.0)
	if inp.crouch and not p.on_ground and not jet_now:
		g += t.dive_accel  # holding down in the air drops you faster
	p.vel.y = minf(p.vel.y + g * dt, t.max_fall_speed)

	# --- Move and collide ---
	# One axis at a time. Fast moves (a blast, a boosted dive) are cut into
	# short hops so nothing thin can be skipped over.
	var hw := t.body_half_w
	var hh := t.body_half_h
	var fall_speed := p.vel.y
	var grounded := false
	var hops := maxi(1, int(ceil(maxf(absf(p.vel.x), absf(p.vel.y)) * dt / 12.0)))
	var hop_dt := dt / float(hops)
	for hop in hops:
		if p.vel.x != 0.0:
			var going_right := p.vel.x > 0.0
			var nx := p.pos.x + p.vel.x * hop_dt
			var body := Rect2(nx - hw, p.pos.y - hh, hw * 2.0, hh * 2.0)
			if world.box_blocked(body):
				# Low enough to walk over, with room to stand on it?
				var top := world.step_top(body)
				var rise := p.pos.y + hh - top
				# A kerb is flat beyond the step; a steep face keeps rising.
				var lead := (nx + hw) if going_right else (nx - hw - 12.0)
				var ahead := world.step_top(Rect2(lead, top - 40.0, 12.0, 39.9))
				var too_steep := ahead != INF and top - ahead > 12.0 * t.max_walk_slope
				var room := not world.box_blocked(Rect2(nx - hw, top - hh * 2.0, hw * 2.0, hh * 2.0))
				# Or is it only a bump in the ceiling that the body can slip under?
				var dip := world.step_bottom(body) - (p.pos.y - hh)
				var duck := not was_on_ground and dip > 0.0 and dip <= t.step_height \
						and not world.box_blocked(Rect2(nx - hw, p.pos.y - hh + dip, hw * 2.0, hh * 2.0))
				if rise > 0.0 and rise <= t.step_height and not too_steep and room:
					p.pos.x = nx
					p.pos.y = top - hh
				elif duck:
					p.pos.x = nx
					p.pos.y += dip
				else:
					p.pos.x = world.resolve_x(p.pos.y, hw, hh, nx, going_right)
					p.vel.x = 0.0
			else:
				p.pos.x = nx

		if p.vel.y != 0.0:
			var going_down := p.vel.y > 0.0
			var ny := world.resolve_y(p.pos.x, hw, hh, p.pos.y + p.vel.y * hop_dt, going_down)
			if world.last_hit:
				grounded = going_down
				p.vel.y = 0.0
			else:
				grounded = false
			p.pos.y = ny

	# Walking downhill: keep the feet on the ground instead of skipping off
	# every step. Never on a tick that jumps or thrusts.
	if not grounded and was_on_ground and not jumped and not jet_now and p.vel.y >= 0.0:
		var feet := p.pos.y + hh
		var top := world.first_top_between(p.pos.x, hw, feet - 0.5, feet + t.step_height)
		if top != INF and not world.box_blocked(Rect2(p.pos.x - hw, top - hh * 2.0, hw * 2.0, hh * 2.0)):
			p.pos.y = top - hh
			p.vel.y = 0.0
			grounded = true
	p.on_ground = grounded

	if grounded and not was_on_ground and fall_speed > 200.0:
		events.append({"type": &"landed", "id": p.id, "pos": p.feet(t), "speed": fall_speed})
