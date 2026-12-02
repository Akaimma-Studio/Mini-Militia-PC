extends TestSuite
## Interactive map objects: launch pads, boost rings, teleporters, hazards,
## barrels, crates and moving platforms.


## A flat room 3000 wide with the floor at y=1000, plus whatever is asked for.
func _room(extra: Dictionary = {}) -> World:
	var d := {"id": "objects_test", "bounds": [0, 0, 3000, 1000], "spawns": [[200, 1000], [2800, 1000]]}
	d.merge(extra)
	return MapLoader.from_dict(d)


func _inp(move: float = 0.0, angle: float = 0.0) -> InputFrame:
	var f := InputFrame.new()
	f.move_x = move
	f.aim_angle = angle
	return f


func _unblocked(sim: GameSim, p: PlayerState) -> bool:
	return not sim.world.box_blocked(p.box(sim.tuning).grow(-0.01))


# --- Pads and rings ------------------------------------------------------------

func test_pad_launches_and_is_not_cut_short() -> void:
	var sim := make_sim(_room({"pads": [{"pos": [600, 1000], "vel": [300, -1200], "delay": 0.5}]}))
	var p := place(sim, 1, 600.0)
	var launches := 0
	var f := InputFrame.new()
	f.jump = true  # held, then released: must not trigger the short-hop cut
	sim.step({1: f})
	launches += count_events(sim, &"pad")
	check(launches == 1, "standing on the pad launches at once")
	check(p.vel.y < -1100.0 and p.vel.x > 250.0, "takes the pad's velocity, got %s" % p.vel)
	sim.step({1: InputFrame.new()})
	check(p.vel.y < -1000.0, "releasing jump does not cut the launch short (vel.y=%.0f)" % p.vel.y)
	var start_y := 1000.0 - sim.tuning.body_half_h
	var apex := start_y
	for i in seconds(sim, 2.0):
		sim.step({})
		apex = minf(apex, p.pos.y)
		launches += count_events(sim, &"pad")
	check(start_y - apex > 300.0, "flies a long way up (%.0f px)" % (start_y - apex))


func test_pad_does_not_fire_twice_inside_its_delay() -> void:
	# A ceiling keeps the player on the pad.
	var sim := make_sim(_room({
		"pads": [{"pos": [600, 1000], "vel": [0, -900], "delay": 0.5}],
		"solids": [[400, 900, 400, 30]],
	}))
	place(sim, 1, 600.0)
	var launches := 0
	for i in seconds(sim, 1.2):
		sim.step({})
		launches += count_events(sim, &"pad")
	check(launches >= 2 and launches <= 3, "about one launch per half second, got %d" % launches)


func test_ring_speeds_you_up_along_your_path_up_to_a_cap() -> void:
	var sim := make_sim(_room({"rings": [{"pos": [800, 500], "radius": 50, "boost": 500, "max_speed": 900, "delay": 0.6}]}))
	var p := place(sim, 1, 700.0, 530.0)
	p.on_ground = false
	p.vel = Vector2(600.0, 0.0)
	var hits := 0
	for i in 20:
		sim.step({})
		hits += count_events(sim, &"ring")
		if hits > 0:
			break
	check(hits == 1, "flying through fires the ring")
	near(p.vel.length(), 900.0, 0.5, "sped up to the cap")
	check(p.vel.x > 800.0, "still heading the way it was going (%s)" % p.vel)
	# Already faster than the cap: left alone.
	var sim2 := make_sim(_room({"rings": [{"pos": [800, 500], "radius": 50, "boost": 500, "max_speed": 900}]}))
	var q := place(sim2, 1, 760.0, 530.0)
	q.on_ground = false
	q.vel = Vector2(1400.0, 0.0)
	sim2.step({})
	check(q.vel.x > 1300.0, "a faster player is not slowed down (%.0f)" % q.vel.x)


# --- Teleporters -----------------------------------------------------------------

func test_teleporter_keeps_velocity_and_does_not_bounce_back() -> void:
	var sim := make_sim(_room({"teleporters": [{"a": [600, 1000], "b": [2400, 1000], "delay": 1.0}]}))
	var p := place(sim, 1, 500.0)
	var jumps := 0
	for i in 40:
		sim.step({1: _inp(1.0)})
		jumps += count_events(sim, &"teleport")
		if jumps > 0:
			break
	check(jumps == 1, "walking into the door teleports")
	check(p.pos.x > 2300.0, "arrives at the far door, x=%.1f" % p.pos.x)
	check(p.vel.x > 300.0, "keeps moving at the same speed (%.0f)" % p.vel.x)
	check(_unblocked(sim, p), "arrives in open space")
	# Stand still in the arrival door well past the delay: must not go back.
	for i in seconds(sim, 2.5):
		sim.step({})
		jumps += count_events(sim, &"teleport")
	check(jumps == 1, "standing in the exit does not send you back (%d teleports)" % jumps)
	# Step out and back in: now it works again.
	run(sim, 30, {1: _inp(1.0)})
	for i in 60:
		sim.step({1: _inp(-1.0)})
		jumps += count_events(sim, &"teleport")
	check(jumps == 2, "after stepping out, the door works again (%d)" % jumps)
	check(p.pos.x < 800.0, "and returns to the first door, x=%.1f" % p.pos.x)


func test_teleporter_waits_if_the_exit_is_blocked() -> void:
	var sim := make_sim(_room({
		"teleporters": [{"a": [600, 1000], "b": [2400, 1000]}],
		"crates": [{"pos": [2400, 1000], "size": [60, 60]}],
	}))
	var p := place(sim, 1, 600.0)
	var jumps := 0
	for i in 30:
		sim.step({})
		jumps += count_events(sim, &"teleport")
	check(jumps == 0 and p.pos.x < 700.0, "no teleport into a crate")


# --- Hazards ---------------------------------------------------------------------

func test_hazard_kill_is_credited_to_a_recent_attacker_only() -> void:
	for case: Array in [[1.0, 1], [8.0, 0]]:
		var wait_s: float = case[0]
		var sim := make_sim(_room({"hazards": [{"rect": [1000, 950, 300, 50], "kill": true}]}))
		var attacker := place(sim, 1, 300.0)
		var victim := place(sim, 2, 600.0)
		sim.apply_damage(victim, 10.0, 1, &"rifle", victim.pos, Vector2.RIGHT)
		run(sim, seconds(sim, wait_s))
		victim.health = sim.tuning.health_max
		victim.pos.x = 1100.0
		var died := false
		var by := -1
		for i in 10:
			sim.step({})
			for e in sim.events:
				if e["type"] == &"died":
					died = true
					by = e["by"]
		check(died, "the hazard kills")
		check(attacker.kills == case[1], "after %.0f s the kill count for the attacker should be %d, is %d" % [wait_s, case[1], attacker.kills])
		if case[1] == 0:
			check(by == 2, "an old hit earns nothing; it is the victim's own doing (by=%d)" % by)


func test_hazard_damage_comes_in_beats() -> void:
	var sim := make_sim(_room({"hazards": [{"rect": [1000, 950, 300, 50], "kill": false, "damage": 10, "interval": 0.5}]}))
	var p := place(sim, 1, 1100.0)
	var hits := 0
	for i in seconds(sim, 2.0):
		sim.step({})
		hits += count_events(sim, &"damaged")
	check(hits >= 4 and hits <= 5, "about two hits a second, got %d" % hits)
	check(p.alive, "ten at a time does not kill in two seconds")


# --- Crates ----------------------------------------------------------------------

func test_crate_blocks_until_broken_then_waits_to_come_back() -> void:
	var sim := make_sim(_room({"crates": [{"pos": [800, 1000], "size": [60, 60], "health": 40, "respawn": 2.0}]}))
	var t := sim.tuning
	var p := place(sim, 1, 600.0)
	var target := place(sim, 2, 1000.0)
	run(sim, seconds(sim, 1.0), {1: _inp(1.0)})
	near(p.pos.x, 770.0 - t.body_half_w, 0.01, "the crate stops you")
	# Shoot it: the first rounds are eaten by the crate, later ones reach the target.
	var f := _inp(0.0, 0.0)
	f.fire = true
	var broken := 0
	for i in seconds(sim, 1.0):
		sim.step({1: f})
		for e in sim.events:
			if e["type"] == &"object_destroyed" and e["kind"] == &"crate":
				broken += 1
				near(target.health, t.health_max, 0.001, "nothing got through before it broke")
	check(broken == 1, "the crate breaks once (%d)" % broken)
	check(target.health < t.health_max, "then shots pass and hit what was behind it")
	# Walk into the gap and stand there past the respawn time.
	run(sim, 20, {1: _inp(1.0)})
	p.pos.x = 800.0
	p.vel = Vector2.ZERO
	var back := 0
	for i in seconds(sim, 3.0):
		sim.step({})
		back += count_events(sim, &"object_respawned")
		check(_unblocked(sim, p), "the crate never reappears around a player")
	check(back == 0, "it waits while someone stands there")
	p.pos.x = 600.0
	for i in seconds(sim, 1.0):
		sim.step({})
		back += count_events(sim, &"object_respawned")
	check(back == 1, "and returns once the space is clear")
	check(sim.world.box_blocked(Rect2(790, 960, 20, 20)), "solid again")


func test_stacked_crate_falls_with_its_support() -> void:
	var sim := make_sim(_room({"crates": [
		{"pos": [800, 1000], "size": [60, 60], "health": 40, "respawn": 1.0},
		{"pos": [800, 1000], "size": [60, 60], "health": 40, "respawn": 1.0},
	]}))
	var w := sim.world
	near((w.crates[1]["rect"] as Rect2).end.y, (w.crates[0]["rect"] as Rect2).position.y, 0.001, "the second crate sits on the first")
	sim._damage_crate(0, 999.0, 0)
	check(sim.crate_wait[1] > 0.0, "breaking the bottom crate breaks the one on top")
	check(not w.box_blocked(Rect2(790, 900, 20, 20)), "nothing is left hanging in the air")
	# The top one must not come back before the bottom one does.
	sim.crate_wait[1] = 0.05
	sim.crate_wait[0] = 0.6
	run(sim, 20)
	check(w.dyn_on[w.crates[1]["slot"]] == 0, "the top crate waits for its support")
	run(sim, seconds(sim, 1.5))
	check(w.dyn_on[w.crates[0]["slot"]] == 1 and w.dyn_on[w.crates[1]["slot"]] == 1, "both are back in the end")


# --- Barrels ---------------------------------------------------------------------

func test_barrels_chain_and_credit_the_shooter() -> void:
	var sim := make_sim(_room({"barrels": [
		{"pos": [900, 1000], "health": 20}, {"pos": [1040, 1000], "health": 20}, {"pos": [1180, 1000], "health": 20},
	]}))
	var shooter := place(sim, 1, 400.0)
	var victim := place(sim, 2, 1260.0)
	var f := _inp(0.0, 0.0)
	f.fire = true
	var boom_ticks: Array[int] = []
	var killed_by := -1
	var weapon := &""
	for i in seconds(sim, 2.0):
		sim.step({1: f} if boom_ticks.is_empty() else {})
		if count_events(sim, &"explosion") > 0:
			boom_ticks.append(i)
		for e in sim.events:
			if e["type"] == &"died" and e["id"] == 2:
				killed_by = e["by"]
				weapon = e["weapon"]
	check(boom_ticks.size() == 3, "all three go off, got %d" % boom_ticks.size())
	if boom_ticks.size() == 3:
		check(boom_ticks[0] < boom_ticks[1] and boom_ticks[1] < boom_ticks[2], "one after another, not all at once: %s" % str(boom_ticks))
	check(killed_by == 1, "the kill belongs to whoever shot the first barrel (by=%d)" % killed_by)
	check(weapon == &"barrel", "and is recorded as a barrel kill")
	check(shooter.kills == 1, "one kill on the scoreboard")
	check(not victim.alive, "the player beside the last barrel died")


func test_barrel_does_not_block_walking_and_comes_back() -> void:
	var sim := make_sim(_room({"barrels": [{"pos": [800, 1000], "health": 10, "respawn": 2.0}]}))
	var p := place(sim, 1, 600.0)
	run(sim, seconds(sim, 1.0), {1: _inp(1.0)})
	check(p.pos.x > 900.0, "you can walk past a barrel, x=%.1f" % p.pos.x)
	sim._damage_barrel(0, 50.0, 0)
	run(sim, 20)
	check(sim.barrel_wait[0] > 0.0, "gone after exploding")
	var back := 0
	for i in seconds(sim, 2.5):
		sim.step({})
		back += count_events(sim, &"object_respawned")
	check(back == 1 and sim.barrel_hp[0] > 0.0, "and it returns")


# --- Moving platforms --------------------------------------------------------------

func test_lift_carries_a_rider_up_and_down_exactly() -> void:
	var sim := make_sim(_room({"platforms": [{"from": [800, 900], "to": [800, 500], "size": [120, 20], "speed": 200, "pause": 0.5}]}))
	var hh := sim.tuning.body_half_h
	var p := place(sim, 1, 860.0, 900.0)
	var airborne := 0
	var highest := 2000.0
	var lowest_after := 0.0
	for i in seconds(sim, 6.0):
		sim.step({})
		var top := sim.world.dyn[sim.world.platforms[0]["slot"]].position.y
		if not p.on_ground:
			airborne += 1
		else:
			near(p.pos.y + hh, top, 0.001, "feet on the platform at tick %d" % i)
		highest = minf(highest, p.pos.y + hh)
		if i > 200:
			lowest_after = maxf(lowest_after, p.pos.y + hh)
	near(highest, 500.0, 0.1, "rides to the top of the track")
	near(lowest_after, 900.0, 0.1, "and back down again")
	check(airborne <= 1, "stays standing the whole ride (%d ticks in the air)" % airborne)


func test_ferry_carries_a_rider_sideways() -> void:
	var sim := make_sim(_room({"platforms": [{"from": [800, 700], "to": [1600, 700], "size": [120, 20], "speed": 240, "pause": 0.3}]}))
	var p := place(sim, 1, 860.0, 700.0)
	var furthest := 0.0
	for i in seconds(sim, 4.0):
		sim.step({})
		furthest = maxf(furthest, p.pos.x)
		check(_unblocked(sim, p), "never inside anything")
	near(furthest, 860.0 + 800.0, 0.5, "carried the whole 800 px")
	check(p.on_ground, "still standing on it")


func test_rider_is_not_carried_into_a_wall() -> void:
	# The wall leaves the ferry room to pass underneath, but not a standing rider.
	var sim := make_sim(_room({
		"platforms": [{"from": [800, 700], "to": [1600, 700], "size": [120, 20], "speed": 240, "pause": 0.3}],
		"solids": [[1300, 400, 40, 296]],
	}))
	var p := place(sim, 1, 860.0, 700.0)
	var ok := true
	for i in seconds(sim, 4.0):
		sim.step({})
		if not _unblocked(sim, p):
			ok = false
	check(ok, "the rider is never pushed into the wall")
	check(p.pos.x < 1300.0, "the rider was left behind at the wall, x=%.1f" % p.pos.x)
	check(sim.platform_phase[0] > 200, "the ferry carried on without them (phase %d)" % sim.platform_phase[0])


func test_lift_waits_for_someone_underneath() -> void:
	var sim := make_sim(_room({"platforms": [{"from": [800, 500], "to": [800, 980], "size": [120, 20], "speed": 200, "pause": 0.2}]}))
	var p := place(sim, 1, 860.0)
	var slot: int = sim.world.platforms[0]["slot"]
	run(sim, seconds(sim, 5.0))
	var top := sim.world.dyn[slot].position.y
	check(top + 20.0 <= p.pos.y - sim.tuning.body_half_h + 0.01, "the lift stopped above their head (bottom at %.1f)" % (top + 20.0))
	check(_unblocked(sim, p) and p.alive, "nobody is crushed")
	p.pos.x = 400.0
	run(sim, seconds(sim, 3.0))
	check(sim.platform_phase[0] > 0 and sim.world.dyn[slot].position.y != top, "and it carries on once they move")


func test_lift_waits_under_a_low_ceiling_instead_of_squashing() -> void:
	# The track runs up to y=500, but a beam with its underside at y=560 hangs over
	# the right half of the lift, leaving no headroom for a rider standing there.
	var sim := make_sim(_room({
		"platforms": [{"from": [800, 900], "to": [800, 500], "size": [120, 20], "speed": 200, "pause": 0.2}],
		"solids": [[870, 540, 200, 20]],
	}))
	var p := place(sim, 1, 890.0, 900.0)
	var slot: int = sim.world.platforms[0]["slot"]
	var ok := true
	var highest := 2000.0
	for i in seconds(sim, 5.0):
		sim.step({})
		highest = minf(highest, sim.world.dyn[slot].position.y)
		if not _unblocked(sim, p):
			ok = false
	check(ok, "a rider is never pressed into the beam")
	near(highest, 560.0 + sim.tuning.body_half_h * 2.0, 3.0, "the lift stops where the rider's head meets the beam")


# --- All together ------------------------------------------------------------------

func _playground() -> Dictionary:
	return {
		"id": "playground", "bounds": [0, 0, 3000, 1400],
		"polys": [[0, 1200, 900, 1200, 1100, 1300, 1900, 1300, 2100, 1200, 3000, 1200, 3000, 1500, 0, 1500]],
		"spawns": [[200, 1200], [2800, 1200], [700, 1200], [2300, 1200], [1500, 1300], [1200, 1300]],
		"pads": [{"pos": [400, 1200], "vel": [500, -1100]}, {"pos": [2600, 1200], "vel": [-500, -1100]}],
		"rings": [{"pos": [1500, 500]}, {"pos": [900, 700]}, {"pos": [2100, 700]}],
		"teleporters": [{"a": [150, 1200], "b": [2850, 1200]}],
		"hazards": [{"rect": [1400, 1280, 200, 60], "kill": true}],
		"barrels": [{"pos": [1250, 1300]}, {"pos": [1750, 1300]}, {"pos": [600, 1200]}],
		"crates": [{"pos": [1000, 1250]}, {"pos": [2000, 1250]}, {"pos": [2400, 1200]}],
		"platforms": [
			{"from": [1300, 1000], "to": [1700, 1000], "size": [140, 20], "speed": 160, "pause": 0.5},
			{"from": [700, 1150], "to": [700, 700], "size": [120, 20], "speed": 180, "pause": 0.5},
		],
		"pickups": [{"kind": "weapon", "item": "rocket", "pos": [1500, 1000]}, {"kind": "health", "pos": [2300, 1200]}],
	}


func _snapshot(sim: GameSim) -> String:
	var parts: Array[String] = []
	for id in sim.order:
		var p: PlayerState = sim.players[id]
		parts.append("%s %s %.3f %d" % [p.pos, p.vel, p.health, p.kills])
	parts.append(str(sim.barrel_hp) + str(sim.barrel_wait) + str(sim.crate_hp) + str(sim.crate_wait) + str(sim.platform_phase))
	return "|".join(parts)


func test_same_inputs_same_result_with_every_object_active() -> void:
	var results: Array[String] = []
	for n in 2:
		var sim := GameSim.new(real_tuning(), real_weapons(), MapLoader.from_dict(_playground()), 31)
		sim.kill_limit = 0
		var brains := {}
		for id in [1, 2, 3, 4]:
			sim.add_player(id, "bot%d" % id, true)
			brains[id] = BotBrain.new(id, 0.6)
		for i in 60 * 20:
			var inputs := {}
			for id: int in brains:
				inputs[id] = brains[id].think(sim, sim.players[id])
			sim.step(inputs)
		results.append(_snapshot(sim))
	check(results[0] == results[1], "two identical runs ended differently")


func test_bots_on_a_map_full_of_objects_never_end_up_inside_anything() -> void:
	var world := MapLoader.from_dict(_playground())
	var sim := GameSim.new(real_tuning(), real_weapons(), world, 5)
	sim.kill_limit = 0
	var brains := {}
	for id in [1, 2, 3, 4, 5, 6]:
		sim.add_player(id, "bot%d" % id, true)
		brains[id] = BotBrain.new(id, 0.6)
	var bad := ""
	var seen := {}
	var started := Time.get_ticks_usec()
	var ticks := 60 * 60
	for i in ticks:
		var inputs := {}
		for id: int in brains:
			inputs[id] = brains[id].think(sim, sim.players[id])
		sim.step(inputs)
		for e in sim.events:
			seen[e["type"]] = int(seen.get(e["type"], 0)) + 1
		for id: int in sim.order:
			var p: PlayerState = sim.players[id]
			if bad == "" and p.alive and world.box_blocked(p.box(sim.tuning).grow(-0.01)):
				bad = "%s inside something at %s on tick %d" % [p.name, p.pos, i]
			if bad == "" and (is_nan(p.pos.x) or not world.bounds.grow(1.0).has_point(p.pos)):
				bad = "%s left the map at %s" % [p.name, p.pos]
	var per_tick := float(Time.get_ticks_usec() - started) / float(ticks) / 1000.0
	check(bad == "", bad)
	check(per_tick < 1.0, "a 6-bot tick with every object took %.2f ms" % per_tick)
	check(int(seen.get(&"died", 0)) >= 2, "bots still fight (%d deaths)" % int(seen.get(&"died", 0)))
	print("        (objects: %.2f ms per tick; pads %d, rings %d, teleports %d, barrels %d, crates %d, deaths %d)" % [
		per_tick, int(seen.get(&"pad", 0)), int(seen.get(&"ring", 0)), int(seen.get(&"teleport", 0)),
		int(seen.get(&"barrel_lit", 0)), int(seen.get(&"object_destroyed", 0)), int(seen.get(&"died", 0))])
