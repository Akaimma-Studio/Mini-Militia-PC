extends TestSuite


func _jet(on: bool = true, move: float = 0.0) -> InputFrame:
	var f := InputFrame.new()
	f.jet = on
	f.move_x = move
	return f


func _tall_world() -> World:
	var w := World.new()
	w.bounds = Rect2(0, 0, 4000, 6000)
	w.spawns = [Vector2(2000, 6000)]
	w.seal_bounds()
	return w


## Most of this file is about the fuel rules, so it switches unlimited fuel off.
func _fuel_sim() -> GameSim:
	var t := real_tuning()
	t.jet_unlimited = false
	return make_sim(_tall_world(), t)


func test_fuel_is_unlimited_by_default() -> void:
	var sim := make_sim(_tall_world())
	var t := sim.tuning
	check(t.jet_unlimited, "the shipped tuning has unlimited fuel")
	var p := place(sim, 1, 2000.0, 6000.0)
	run(sim, seconds(sim, 8.0), {1: _jet()})
	near(p.fuel, t.fuel_max, 0.001, "eight seconds of thrust costs nothing")
	check(p.jetting and p.vel.y < 0.0, "still climbing")


func test_holding_down_in_the_air_dives() -> void:
	var speeds: Array[float] = []
	for dive in [false, true]:
		var sim := make_sim(_tall_world())
		var p := place(sim, 1, 2000.0, 2000.0)
		p.on_ground = false
		var f := InputFrame.new()
		f.crouch = dive
		run(sim, 20, {1: f})
		speeds.append(p.vel.y)
		check(not p.crouching, "crouching is for the ground only")
	check(speeds[1] > speeds[0] + 200.0, "diving (%.0f) should fall faster than free fall (%.0f)" % [speeds[1], speeds[0]])


func test_one_key_takes_off_and_flies() -> void:
	# W and Space send jump and jet together.
	var sim := make_sim(_tall_world())
	var p := place(sim, 1, 2000.0, 6000.0)
	var f := InputFrame.new()
	f.jump = true
	f.jet = true
	var start := p.pos.y
	var jumps := 0
	for i in seconds(sim, 2.0):
		sim.step({1: f})
		jumps += count_events(sim, &"jumped")
	check(jumps == 1, "leaves the ground with a hop")
	check(start - p.pos.y > 900.0, "and keeps climbing while held, rose %.0f px" % (start - p.pos.y))
	check(-p.vel.y <= sim.tuning.jet_max_rise + 0.01, "settles at the flight speed cap")


func test_jetpack_lifts_off_the_ground() -> void:
	var sim := _fuel_sim()
	var p := place(sim, 1, 2000.0, 6000.0)
	var start := p.pos.y
	run(sim, seconds(sim, 0.5), {1: _jet()})
	check(p.pos.y < start - 60.0, "should have climbed, rose %.1f" % (start - p.pos.y))
	check(p.jetting, "jetting flag should be set")
	check(not p.on_ground, "should be airborne")


func test_rise_speed_is_capped() -> void:
	var sim := _fuel_sim()
	var p := place(sim, 1, 2000.0, 6000.0)
	var fastest := 0.0
	for i in seconds(sim, 2.0):
		sim.step({1: _jet()})
		fastest = minf(fastest, p.vel.y)
	# Gravity is applied after thrust, so the cap is approached from below.
	check(-fastest <= sim.tuning.jet_max_rise + 0.01, "rise speed %.1f exceeds cap" % -fastest)
	check(-fastest > sim.tuning.jet_max_rise * 0.9, "rise speed %.1f never got near the cap" % -fastest)


func test_fuel_drains_at_configured_rate() -> void:
	var sim := _fuel_sim()
	var t := sim.tuning
	var p := place(sim, 1, 2000.0, 6000.0)
	run(sim, seconds(sim, 1.0), {1: _jet()})
	near(p.fuel, t.fuel_max - t.fuel_drain, 0.01, "fuel after one second of thrust")


func test_jet_cuts_out_when_empty_and_player_falls() -> void:
	var sim := _fuel_sim()
	var t := sim.tuning
	var p := place(sim, 1, 2000.0, 6000.0)
	var burn_time := t.fuel_max / t.fuel_drain
	run(sim, seconds(sim, burn_time) + 2, {1: _jet()})
	near(p.fuel, 0.0, 0.001, "fuel when empty")
	run(sim, seconds(sim, 0.5), {1: _jet()})
	check(not p.jetting, "jet should be off with an empty tank")
	check(p.vel.y > 0.0, "should be falling with an empty tank")
	near(p.fuel, 0.0, 0.001, "holding the key on empty must not regenerate fuel into thrust")


func test_fuel_regenerates_after_delay() -> void:
	var sim := _fuel_sim()
	var t := sim.tuning
	var p := place(sim, 1, 2000.0, 6000.0)
	run(sim, seconds(sim, 1.0), {1: _jet()})
	var after_burn := p.fuel
	run(sim, seconds(sim, t.fuel_regen_delay) - 1)
	near(p.fuel, after_burn, 0.001, "no regeneration during the delay")
	run(sim, seconds(sim, 6.0))
	near(p.fuel, t.fuel_max, 0.001, "tank refills to full and stops there")


func test_ground_regen_is_faster_than_air() -> void:
	var t := real_tuning()
	check(t.fuel_regen_ground > t.fuel_regen_air, "landing should be rewarded with faster refuelling")


func test_jet_brakes_a_fall() -> void:
	var sim := _fuel_sim()
	var p := place(sim, 1, 2000.0, 2000.0)
	p.on_ground = false
	p.vel.y = 1000.0
	run(sim, seconds(sim, 0.5), {1: _jet()})
	check(p.vel.y < 0.0, "half a second of thrust should turn a fast fall into a climb, vel.y=%.1f" % p.vel.y)


func test_air_control_is_stronger_while_jetting() -> void:
	var sim_a := _fuel_sim()
	var a := place(sim_a, 1, 2000.0, 3000.0)
	a.on_ground = false
	run(sim_a, 12, {1: _jet(true, 1.0)})
	var sim_b := _fuel_sim()
	var b := place(sim_b, 1, 2000.0, 3000.0)
	b.on_ground = false
	run(sim_b, 12, {1: _jet(false, 1.0)})
	check(a.vel.x > b.vel.x, "jetting sideways (%.1f) should out-accelerate plain air control (%.1f)" % [a.vel.x, b.vel.x])


func test_momentum_carries_after_jet_stops() -> void:
	var sim := _fuel_sim()
	var t := sim.tuning
	var p := place(sim, 1, 500.0, 3000.0)
	p.on_ground = false
	run(sim, seconds(sim, 1.0), {1: _jet(true, 1.0)})
	near(p.vel.x, t.jet_side_speed, 0.01, "sideways jet speed")
	run(sim, 6, {1: _jet(false, 1.0)})
	check(p.vel.x > t.run_speed, "speed should bleed off gradually, not snap to run speed (%.1f)" % p.vel.x)
