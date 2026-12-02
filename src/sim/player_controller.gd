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

	if p.jump_buffer > 0.0 and p.coyote > 0.0:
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

	# --- Move and collide, one axis at a time ---
	var hw := t.body_half_w
	var hh := t.body_half_h
	var fall_speed := p.vel.y

	var nx := p.pos.x + p.vel.x * dt
	if p.vel.x != 0.0:
		var going_right := p.vel.x > 0.0
		for s in world.solids:
			if nx + hw > s.position.x and nx - hw < s.end.x and p.pos.y + hh > s.position.y and p.pos.y - hh < s.end.y:
				nx = (s.position.x - hw) if going_right else (s.end.x + hw)
				p.vel.x = 0.0
	p.pos.x = nx

	var ny := p.pos.y + p.vel.y * dt
	var grounded := false
	if p.vel.y != 0.0:
		var going_down := p.vel.y > 0.0
		for s in world.solids:
			if p.pos.x + hw > s.position.x and p.pos.x - hw < s.end.x and ny + hh > s.position.y and ny - hh < s.end.y:
				if going_down:
					ny = s.position.y - hh
					grounded = true
				else:
					ny = s.end.y + hh
				p.vel.y = 0.0
	p.pos.y = ny
	p.on_ground = grounded

	if grounded and not was_on_ground and fall_speed > 200.0:
		events.append({"type": &"landed", "id": p.id, "pos": p.feet(t), "speed": fall_speed})
