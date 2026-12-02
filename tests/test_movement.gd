extends TestSuite


func _inp(move: float = 0.0, jump: bool = false) -> InputFrame:
	var f := InputFrame.new()
	f.move_x = move
	f.jump = jump
	return f


func test_falls_and_rests_on_floor() -> void:
	var sim := make_sim()
	var p := place(sim, 1, 1000.0, 700.0)
	p.on_ground = false
	run(sim, seconds(sim, 2.0))
	check(p.on_ground, "should be standing after falling")
	near(p.pos.y, 1000.0 - sim.tuning.body_half_h, 0.001, "rest height")
	near(p.vel.y, 0.0, 0.001, "vertical speed at rest")


func test_run_reaches_top_speed_and_no_more() -> void:
	var sim := make_sim()
	var p := place(sim, 1, 300.0)
	var top := 0.0
	for i in seconds(sim, 1.0):
		sim.step({1: _inp(1.0)})
		top = maxf(top, p.vel.x)
	near(top, sim.tuning.run_speed, 0.01, "top run speed")
	check(p.pos.x > 600.0, "should have covered ground, x=%.1f" % p.pos.x)


func test_reaches_top_speed_quickly() -> void:
	var sim := make_sim()
	var p := place(sim, 1, 300.0)
	run(sim, seconds(sim, 0.15), {1: _inp(1.0)})
	check(p.vel.x >= sim.tuning.run_speed * 0.99, "top speed within 0.15 s, got %.1f" % p.vel.x)


func test_stops_quickly_when_input_released() -> void:
	var sim := make_sim()
	var p := place(sim, 1, 300.0)
	run(sim, seconds(sim, 0.5), {1: _inp(1.0)})
	run(sim, seconds(sim, 0.15))
	near(p.vel.x, 0.0, 0.001, "speed after releasing for 0.15 s")


func test_wall_stops_player() -> void:
	var wall := Rect2(1000, 800, 60, 200)
	var sim := make_sim(flat_world([wall]))
	var p := place(sim, 1, 800.0)
	run(sim, seconds(sim, 2.0), {1: _inp(1.0)})
	near(p.pos.x, wall.position.x - sim.tuning.body_half_w, 0.001, "x against wall")
	near(p.vel.x, 0.0, 0.001, "speed against wall")


func test_map_edge_stops_player() -> void:
	var sim := make_sim()
	var p := place(sim, 1, 200.0)
	run(sim, seconds(sim, 2.0), {1: _inp(-1.0)})
	near(p.pos.x, sim.tuning.body_half_w, 0.001, "x against left edge")


func test_full_jump_height() -> void:
	var sim := make_sim()
	var t := sim.tuning
	var p := place(sim, 1, 1000.0)
	var start := p.pos.y
	var apex := start
	for i in seconds(sim, 1.5):
		sim.step({1: _inp(0.0, true)})
		apex = minf(apex, p.pos.y)
	var expected := t.jump_speed * t.jump_speed / (2.0 * t.gravity)
	near(start - apex, expected, 8.0, "full jump height")
	check(p.on_ground, "should land again")


func test_tap_jump_is_lower_than_held_jump() -> void:
	var sim := make_sim()
	var p := place(sim, 1, 1000.0)
	var start := p.pos.y
	var apex := start
	for i in seconds(sim, 1.5):
		sim.step({1: _inp(0.0, i < 3)})
		apex = minf(apex, p.pos.y)
	var t := sim.tuning
	var full := t.jump_speed * t.jump_speed / (2.0 * t.gravity)
	var tap := start - apex
	check(tap > 15.0, "tap jump should still leave the ground, got %.1f" % tap)
	check(tap < full * 0.6, "tap jump (%.1f) should be well under a full jump (%.1f)" % [tap, full])


func test_holding_jump_does_not_bounce() -> void:
	var sim := make_sim()
	place(sim, 1, 1000.0)
	var jumps := 0
	for i in seconds(sim, 3.0):
		sim.step({1: _inp(0.0, true)})
		jumps += count_events(sim, &"jumped")
	check(jumps == 1, "one press should give one jump, got %d" % jumps)


func test_coyote_jump_after_walking_off_ledge() -> void:
	var ledge := Rect2(0, 800, 500, 200)
	var sim := make_sim(flat_world([ledge]))
	var p := place(sim, 1, 480.0, 800.0)
	# Walk off the right edge of the ledge.
	var left_ground_at := -1
	for i in 30:
		sim.step({1: _inp(1.0)})
		if not p.on_ground:
			left_ground_at = i
			break
	check(left_ground_at >= 0, "should walk off the ledge")
	run(sim, 3, {1: _inp(1.0)})  # 3 ticks of air, inside the coyote window
	sim.step({1: _inp(1.0, true)})
	check(count_events(sim, &"jumped") == 1, "jump should still work just after leaving a ledge")
	check(p.vel.y < 0.0, "should be moving up after a coyote jump")


func test_no_jump_long_after_leaving_ledge() -> void:
	var ledge := Rect2(0, 600, 500, 400)
	var sim := make_sim(flat_world([ledge]))
	var p := place(sim, 1, 480.0, 600.0)
	run(sim, 30, {1: _inp(1.0)})
	check(not p.on_ground, "should be falling")
	sim.step({1: _inp(1.0, true)})
	check(count_events(sim, &"jumped") == 0, "no air jump once the coyote window has passed")


func test_jump_buffer_before_landing() -> void:
	var sim := make_sim()
	var p := place(sim, 1, 1000.0, 960.0)
	p.on_ground = false
	var jumped := 0
	# Press jump while still a few ticks above the floor, then release.
	for i in 30:
		sim.step({1: _inp(0.0, i == 5)})
		jumped += count_events(sim, &"jumped")
	check(jumped == 1, "a press just before landing should be remembered, got %d" % jumped)


func test_ceiling_stops_upward_motion() -> void:
	var ceiling := Rect2(900, 880, 200, 20)
	var sim := make_sim(flat_world([ceiling]))
	var p := place(sim, 1, 1000.0)
	var min_y := p.pos.y
	for i in seconds(sim, 1.0):
		sim.step({1: _inp(0.0, true)})
		min_y = minf(min_y, p.pos.y)
	near(min_y, ceiling.end.y + sim.tuning.body_half_h, 0.001, "head should stop at the ceiling")


func test_fast_fall_does_not_tunnel_thin_platform() -> void:
	var thin := Rect2(900, 700, 200, 24)
	var sim := make_sim(flat_world([thin]))
	var p := place(sim, 1, 1000.0, 300.0)
	p.on_ground = false
	p.vel.y = sim.tuning.max_fall_speed
	run(sim, seconds(sim, 1.0))
	near(p.pos.y, thin.position.y - sim.tuning.body_half_h, 0.001, "should land on the thin platform")


func test_same_inputs_give_same_result() -> void:
	# Prediction and reconciliation rely on this.
	var results: Array[Vector2] = []
	for n in 2:
		var sim := make_sim()
		var p := place(sim, 1, 500.0)
		for i in 240:
			var f := InputFrame.new()
			f.move_x = 1.0 if (i / 40) % 2 == 0 else -1.0
			f.jump = i % 50 < 10
			f.jet = i % 90 > 60
			f.fire = i % 7 < 3
			f.aim_angle = i * 0.05
			sim.step({1: f})
		results.append(p.pos)
		results.append(p.vel)
	check(results[0] == results[2] and results[1] == results[3], "two identical runs diverged: %s vs %s" % [results[0], results[2]])
