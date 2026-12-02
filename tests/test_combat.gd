extends TestSuite


func _fire(angle: float = 0.0, reload: bool = false, fire: bool = true) -> InputFrame:
	var f := InputFrame.new()
	f.fire = fire
	f.reload = reload
	f.aim_angle = angle
	return f


func _count_over(sim: GameSim, ticks: int, inputs: Dictionary, type: StringName) -> int:
	var n := 0
	for i in ticks:
		sim.step(inputs)
		n += count_events(sim, type)
	return n


func test_fire_rate_matches_weapon_data() -> void:
	var sim := make_sim()
	var p := place(sim, 1, 300.0)
	var def := sim.weapons.get_def(p.weapon_id)
	var shots := _count_over(sim, seconds(sim, 1.0), {1: _fire(-PI / 2.0)}, &"shot")
	var expected := int(round(1.0 / def.fire_interval))
	check(absi(shots - expected) <= 1, "expected about %d shots in a second, got %d" % [expected, shots])
	check(p.ammo == def.mag_size - shots, "ammo should drop one per shot")


func test_magazine_empties_then_reloads() -> void:
	var sim := make_sim()
	var p := place(sim, 1, 300.0)
	var def := sim.weapons.get_def(p.weapon_id)
	var mag_time := def.mag_size * def.fire_interval
	var shots := _count_over(sim, seconds(sim, mag_time) + 3, {1: _fire(-PI / 2.0)}, &"shot")
	check(shots == def.mag_size, "a full magazine is %d shots, got %d" % [def.mag_size, shots])
	check(p.reload_left > 0.0, "holding fire on empty should start a reload")
	var during := _count_over(sim, seconds(sim, def.reload_time) - 6, {1: _fire(-PI / 2.0)}, &"shot")
	check(during == 0, "no shots while reloading, got %d" % during)
	run(sim, 8, {1: _fire(0.0, false, false)})
	check(p.ammo == def.mag_size, "magazine should be full after the reload, ammo=%d" % p.ammo)


func test_manual_reload() -> void:
	var sim := make_sim()
	var p := place(sim, 1, 300.0)
	var def := sim.weapons.get_def(p.weapon_id)
	run(sim, seconds(sim, 0.5), {1: _fire(-PI / 2.0)})
	check(p.ammo < def.mag_size, "should have used some rounds")
	sim.step({1: _fire(0.0, true, false)})
	check(p.reload_left > 0.0, "R should start a reload")
	run(sim, seconds(sim, def.reload_time) + 2)
	check(p.ammo == def.mag_size, "magazine full after manual reload")


func test_no_reload_when_magazine_is_full() -> void:
	var sim := make_sim()
	var p := place(sim, 1, 300.0)
	sim.step({1: _fire(0.0, true, false)})
	check(p.reload_left == 0.0, "reloading a full magazine should do nothing")


func test_bullet_damages_target_but_not_shooter() -> void:
	var sim := make_sim()
	var t := sim.tuning
	var a := place(sim, 1, 300.0)
	var b := place(sim, 2, 700.0)
	var def := sim.weapons.get_def(a.weapon_id)
	var hits := 0
	var dealt := 0.0
	for i in 20:
		sim.step({1: _fire(0.0)})
		for e in sim.events:
			if e["type"] == &"damaged":
				hits += 1
				dealt += e["amount"]
				var expected: float = def.damage * (t.head_damage_mult if e["head"] else 1.0)
				near(e["amount"], expected, 0.001, "damage of one hit inside half range")
	check(hits >= 1, "a level shot at a target 400 px away should hit")
	near(b.health, t.health_max - dealt, 0.001, "target health")
	near(a.health, t.health_max, 0.001, "shooter must not hurt itself")


func test_wall_blocks_bullets() -> void:
	var wall := Rect2(480, 700, 40, 300)
	var sim := make_sim(flat_world([wall]))
	place(sim, 1, 300.0)
	var b := place(sim, 2, 700.0)
	var wall_hits := 0
	for i in 60:
		sim.step({1: _fire(0.0)})
		for e in sim.events:
			if e["type"] == &"impact" and e["surface"] == &"wall":
				wall_hits += 1
	near(b.health, sim.tuning.health_max, 0.001, "target behind a wall takes no damage")
	check(wall_hits >= 8, "shots should register on the wall, got %d" % wall_hits)


func test_bullet_does_not_tunnel_thin_wall() -> void:
	# A bullet moves about 40 px per tick; this wall is 6 px thick.
	var wall := Rect2(500, 0, 6, 1000)
	var sim := make_sim(flat_world([wall]))
	place(sim, 1, 300.0)
	var b := place(sim, 2, 700.0)
	run(sim, 90, {1: _fire(0.0)})
	near(b.health, sim.tuning.health_max, 0.001, "thin wall must still stop bullets")


func test_kill_awards_score_and_victim_respawns() -> void:
	var sim := make_sim()
	var t := sim.tuning
	var a := place(sim, 1, 300.0)
	var b := place(sim, 2, 600.0)
	var died := 0
	for i in seconds(sim, 3.0):
		if not b.alive:
			break
		sim.step({1: _fire(0.0)})
		died += count_events(sim, &"died")
	check(not b.alive, "target should be dead")
	check(died == 1, "exactly one death event, got %d" % died)
	check(a.kills == 1, "shooter gets one kill, has %d" % a.kills)
	check(b.deaths == 1, "victim gets one death, has %d" % b.deaths)
	var dead_ticks := 0
	while not b.alive and dead_ticks < 1000:
		sim.step({})
		dead_ticks += 1
	near(float(dead_ticks) / t.tick_rate, t.respawn_delay, 0.05, "respawn delay")
	near(b.health, t.health_max, 0.001, "respawn with full health")
	check(b.protect_left > 0.0, "fresh spawns are briefly protected")
	var def := sim.weapons.get_def(b.weapon_id)
	check(b.ammo == def.mag_size, "respawn with a full magazine")


func test_spawn_protection_blocks_damage() -> void:
	var sim := make_sim()
	place(sim, 1, 300.0)
	var b := place(sim, 2, 600.0)
	b.protect_left = 1.0
	run(sim, 20, {1: _fire(0.0)})
	near(b.health, sim.tuning.health_max, 0.001, "protected player takes no damage")


func test_respawn_picks_point_far_from_enemy() -> void:
	var sim := make_sim()
	var a := place(sim, 1, 320.0)
	var b := place(sim, 2, 600.0)
	sim.apply_damage(b, 1000.0, 1, &"rifle", b.pos, Vector2.RIGHT)
	while not b.alive:
		sim.step({})
	# Spawns are at x=300 and x=1700; the enemy stands at 320.
	check(b.pos.x > 1000.0, "should respawn at the far spawn, got x=%.1f" % b.pos.x)
	check(a.alive, "killer unaffected")


func test_respawn_is_safe_but_near_the_fight() -> void:
	var w := World.new()
	w.bounds = Rect2(0, 0, 6000, 1000)
	w.spawns = [Vector2(500, 1000), Vector2(1500, 1000), Vector2(5500, 1000)]
	w.seal_bounds()
	var sim := make_sim(w)
	var a := place(sim, 1, 300.0)
	var b := place(sim, 2, 320.0)
	for n in 6:
		sim.apply_damage(b, 1000.0, 1, &"rifle", b.pos, Vector2.RIGHT)
		while not b.alive:
			sim.step({})
		near(b.pos.x, 1500.0, 0.01, "not on top of the enemy (500) and not at the far end (5500)")
		b.protect_left = 0.0
	check(a.alive, "killer unaffected")


func test_respawn_falls_back_to_the_furthest_point_when_nowhere_is_safe() -> void:
	var sim := make_sim()
	place(sim, 1, 900.0)
	var b := place(sim, 2, 1000.0)
	# Spawns are at 300 and 1700; the enemy at 900 is within the safe distance of neither... of one.
	sim.tuning.spawn_safe_dist = 5000.0
	sim.apply_damage(b, 1000.0, 1, &"rifle", b.pos, Vector2.RIGHT)
	while not b.alive:
		sim.step({})
	near(b.pos.x, 1700.0, 0.01, "the furthest spawn is used when none is safe")


func test_health_regenerates_after_delay() -> void:
	var sim := make_sim()
	var t := sim.tuning
	var p := place(sim, 1, 300.0)
	sim.apply_damage(p, 40.0, 0, &"", p.pos, Vector2.RIGHT)
	run(sim, seconds(sim, t.health_regen_delay) - 2)
	near(p.health, t.health_max - 40.0, 0.001, "no regeneration during the delay")
	run(sim, seconds(sim, 2.0))
	check(p.health > t.health_max - 40.0, "health should be climbing")


func test_bots_fight_without_breaking_anything() -> void:
	var world := MapLoader.load_map("pinecrest")
	var sim := GameSim.new(real_tuning(), real_weapons(), world, 99)
	sim.kill_limit = 0
	var brains := {}
	for id in [1, 2, 3, 4]:
		sim.add_player(id, "bot%d" % id, true)
		brains[id] = BotBrain.new(id)
	var shots := 0
	var hits := 0
	var deaths := 0
	var taken := 0
	var blasts := 0
	var out_of_bounds := false
	for i in 60 * 90:
		var inputs := {}
		for id: int in brains:
			inputs[id] = brains[id].think(sim, sim.players[id])
		sim.step(inputs)
		shots += count_events(sim, &"shot")
		hits += count_events(sim, &"damaged")
		deaths += count_events(sim, &"died")
		taken += count_events(sim, &"pickup")
		blasts += count_events(sim, &"explosion")
		for id: int in sim.order:
			var p: PlayerState = sim.players[id]
			if not world.bounds.grow(1.0).has_point(p.pos) or is_nan(p.pos.x) or is_nan(p.pos.y):
				out_of_bounds = true
			if p.alive and world.box_blocked(p.box(sim.tuning).grow(-0.01)):
				out_of_bounds = true
	check(not out_of_bounds, "a player left the map or ended up inside a wall")
	check(shots > 50, "bots should shoot, got %d shots" % shots)
	check(hits > 5, "bots should land hits, got %d" % hits)
	check(deaths >= 1, "90 seconds of bot combat should produce a kill, got %d" % deaths)
	check(taken >= 3, "bots should collect pickups as they move, got %d" % taken)
	print("        (bot match: %d shots, %d hits, %d kills, %d pickups, %d explosions)" % [shots, hits, deaths, taken, blasts])
