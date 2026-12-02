extends TestSuite
## Sloped and irregular terrain: slicing rock shapes into collision, walking
## up and down slopes, stepping over low ledges, and rays against slopes.

const RAMP_SLOPE := 0.5  # 200 px of rise over 400 px


## A floor at y=1000 with a ramp rising to a 200 px high plateau.
func _ramp_world(extra: Array[Rect2] = []) -> World:
	var w := World.new()
	w.bounds = Rect2(0, 0, 2000, 1000)
	for r in extra:
		w.solids.append(r)
	w.polys.append(PackedVector2Array([Vector2(400, 1000), Vector2(800, 800), Vector2(1200, 800), Vector2(1200, 1000)]))
	w.spawns = [Vector2(100, 1000), Vector2(1900, 1000)]
	w.seal_bounds()
	return w


func _move(dir: float) -> InputFrame:
	var f := InputFrame.new()
	f.move_x = dir
	return f


func _unblocked(sim: GameSim, p: PlayerState) -> bool:
	return not sim.world.box_blocked(p.box(sim.tuning).grow(-0.01))


func test_rock_shape_is_solid_inside_and_open_outside() -> void:
	var w := _ramp_world()
	check(w.is_solid(Vector2(1000, 900)), "inside the plateau")
	check(w.is_solid(Vector2(600, 950)), "inside the ramp, under its surface")
	check(not w.is_solid(Vector2(600, 850)), "above the ramp surface")
	check(not w.is_solid(Vector2(300, 990)), "left of the ramp")
	check(not w.is_solid(Vector2(1300, 900)), "right of the plateau wall")
	# The surface is where the shape says it is, to within one column of slope.
	for x: float in [450.0, 600.0, 750.0]:
		var expected := 1000.0 - (x - 400.0) * RAMP_SLOPE
		near(w.ground_below(Vector2(x, 500.0)), expected, World.COL_W * RAMP_SLOPE + 0.01, "ramp height at x=%d" % int(x))


func test_walking_up_a_slope() -> void:
	var sim := make_sim(_ramp_world())
	var p := place(sim, 1, 300.0)
	var airborne := 0
	var blocked := false
	for i in seconds(sim, 2.0):
		sim.step({1: _move(1.0)})
		if not p.on_ground:
			airborne += 1
		if not _unblocked(sim, p):
			blocked = true
	check(p.pos.x > 900.0, "should have climbed onto the plateau, x=%.1f" % p.pos.x)
	near(p.pos.y, 800.0 - sim.tuning.body_half_h, 0.01, "standing on the plateau")
	check(airborne <= 2, "feet stay on the slope while climbing (%d ticks in the air)" % airborne)
	check(not blocked, "never pushed into the rock")


func test_walking_down_a_slope_keeps_feet_on_the_ground() -> void:
	var sim := make_sim(_ramp_world())
	var p := place(sim, 1, 900.0, 800.0)
	var airborne := 0
	var landings := 0
	for i in seconds(sim, 2.0):
		sim.step({1: _move(-1.0)})
		if not p.on_ground:
			airborne += 1
		landings += count_events(sim, &"landed")
	check(p.pos.x < 380.0, "should be back on the floor, x=%.1f" % p.pos.x)
	near(p.pos.y, 1000.0 - sim.tuning.body_half_h, 0.01, "standing on the floor")
	check(airborne == 0, "no hopping on the way down (%d ticks in the air)" % airborne)
	check(landings == 0, "no landing thuds on a walk downhill")


func test_can_crouch_and_jump_on_a_slope() -> void:
	var sim := make_sim(_ramp_world())
	var p := place(sim, 1, 600.0, 900.0)
	run(sim, 10)
	var f := InputFrame.new()
	f.crouch = true
	f.move_x = -1.0
	var crouched := 0
	for i in 30:
		sim.step({1: f})
		if p.crouching:
			crouched += 1
	check(crouched >= 28, "crouch-walking downhill stays crouched (%d of 30 ticks)" % crouched)
	var j := InputFrame.new()
	j.jump = true
	sim.step({1: j})
	check(p.vel.y < 0.0 and not p.on_ground, "jumping off a slope works")


func test_steep_face_blocks_walking_but_not_flying() -> void:
	var w := World.new()
	w.bounds = Rect2(0, 0, 2000, 1000)
	# A 63 degree face: 200 px up over 100 px.
	w.polys.append(PackedVector2Array([Vector2(600, 1000), Vector2(700, 800), Vector2(1100, 800), Vector2(1100, 1000)]))
	w.spawns = [Vector2(100, 1000)]
	w.seal_bounds()
	var sim := make_sim(w)
	var p := place(sim, 1, 300.0)
	run(sim, seconds(sim, 2.0), {1: _move(1.0)})
	check(p.pos.x < 640.0, "too steep to walk up, x=%.1f" % p.pos.x)
	check(_unblocked(sim, p), "stopped against it, not inside it")
	var f := _move(1.0)
	f.jet = true
	run(sim, seconds(sim, 2.0), {1: f})
	check(p.pos.x > 760.0, "flying gets over it, x=%.1f" % p.pos.x)


func test_low_ledge_is_stepped_over_and_high_one_is_not() -> void:
	var t := real_tuning()
	for case: Array in [[12.0, true], [24.0, false]]:
		var height: float = case[0]
		var sim := make_sim(flat_world([Rect2(600, 1000.0 - height, 400, height)]))
		var p := place(sim, 1, 400.0)
		run(sim, seconds(sim, 1.0), {1: _move(1.0)})
		if case[1]:
			check(p.pos.x > 620.0, "a %d px ledge is walked over (x=%.1f)" % [int(height), p.pos.x])
			near(p.pos.y, 1000.0 - height - t.body_half_h, 0.01, "standing on it")
		else:
			near(p.pos.x, 600.0 - t.body_half_w, 0.01, "a %d px ledge stops you" % int(height))


func test_no_stepping_up_without_headroom() -> void:
	# A 12 px ledge with a ceiling 60 px above the floor: there is no room on top.
	var sim := make_sim(flat_world([Rect2(600, 988, 400, 12), Rect2(600, 900, 400, 40)]))
	var p := place(sim, 1, 400.0)
	run(sim, seconds(sim, 1.0), {1: _move(1.0)})
	near(p.pos.x, 600.0 - sim.tuning.body_half_w, 0.01, "stopped at the ledge")
	check(_unblocked(sim, p), "not wedged under the ceiling")


func test_flying_along_a_ceiling_slips_under_small_bumps() -> void:
	# A flat ceiling with its underside at y=700, and a 10 px bump hanging from it.
	var sim := make_sim(flat_world([Rect2(200, 660, 1600, 40), Rect2(1000, 700, 60, 10)]))
	var p := place(sim, 1, 400.0, 760.0)
	p.on_ground = false
	var f := InputFrame.new()
	f.jet = true
	f.move_x = 1.0
	var blocked := false
	for i in seconds(sim, 3.0):
		sim.step({1: f})
		if sim.world.box_blocked(p.box(sim.tuning).grow(-0.01)):
			blocked = true
	check(p.pos.x > 1300.0, "the bump did not stop the flight, x=%.1f" % p.pos.x)
	check(not blocked, "and the player was never inside it")
	# A real obstacle hanging from the ceiling still stops you.
	var sim2 := make_sim(flat_world([Rect2(200, 660, 1600, 40), Rect2(1000, 700, 60, 60)]))
	var q := place(sim2, 1, 400.0, 760.0)
	q.on_ground = false
	run(sim2, seconds(sim2, 3.0), {1: f})
	check(q.pos.x < 1000.0, "a 60 px block is not a bump, x=%.1f" % q.pos.x)


func test_bullet_stops_on_a_slope_with_a_tilted_normal() -> void:
	var w := _ramp_world()
	# Fire level at the ramp face from the left.
	var t := w.segment_cast(Vector2(300, 900), Vector2(900, 900))
	check(t >= 0.0, "the ramp stops the shot")
	var hit_x := lerpf(300.0, 900.0, t)
	near(hit_x, 600.0, World.COL_W + 0.01, "hit where the ramp is 100 px high")
	var n := w.last_normal
	var want := Vector2(-RAMP_SLOPE, -1.0).normalized()
	check(n.dot(want) > 0.97, "normal should lean out of the slope, got %s (want about %s)" % [n, want])
	check(w.line_clear(Vector2(300, 700), Vector2(1500, 700)), "a shot over the plateau is clear")
	check(not w.line_clear(Vector2(300, 900), Vector2(1500, 900)), "a shot through the plateau is not")


func test_grenade_resting_on_a_slope_still_hurts() -> void:
	var sim := make_sim(_ramp_world())
	var p := place(sim, 1, 640.0, 880.0)
	run(sim, 20)
	check(p.on_ground, "standing on the ramp")
	# Roll one down from the plateau and let it go off.
	var def := sim.weapons.get_def(&"grenade")
	var g := Projectile.new()
	g.kind = &"grenade"
	g.owner_id = 99
	g.weapon_id = def.id
	g.pos = Vector2(700, 800)
	g.prev_pos = g.pos
	g.vel = Vector2(-60, 0)
	g.gravity = def.projectile_gravity
	g.life = def.fuse
	sim.projectiles.append(g)
	var boom := Vector2.ZERO
	for i in seconds(sim, def.fuse) + 5:
		sim.step({})
		for e in sim.events:
			if e["type"] == &"explosion":
				boom = e["pos"]
	check(boom != Vector2.ZERO, "the grenade went off")
	check(not sim.world.is_solid(boom), "it went off on the surface, not inside the rock (%s)" % boom)
	check(p.health < sim.tuning.health_max, "the player beside it is hurt (health %.1f)" % p.health)


func test_blast_cannot_throw_a_player_through_thin_rock() -> void:
	var w := World.new()
	w.bounds = Rect2(0, 0, 3000, 1000)
	# A sliver of rock 12 px thick.
	w.polys.append(PackedVector2Array([Vector2(1000, 600), Vector2(1012, 600), Vector2(1012, 1000), Vector2(1000, 1000)]))
	w.spawns = [Vector2(100, 1000)]
	w.seal_bounds()
	var sim := make_sim(w)
	var p := place(sim, 1, 900.0)
	p.vel = Vector2(2400.0, 0.0)  # 40 px per tick, far more than the sliver is thick
	run(sim, 30)
	check(p.pos.x < 1000.0, "the sliver stops the player, x=%.1f" % p.pos.x)
	check(_unblocked(sim, p), "and the player is not inside it")


func test_every_map_shape_is_drawable_and_matches_its_collision() -> void:
	var dir := DirAccess.open(MapLoader.MAP_DIR)
	for file in dir.get_files():
		if not file.ends_with(".json"):
			continue
		var w := MapLoader.load_file(MapLoader.MAP_DIR + file)
		var index := 0
		for poly in w.polys + w.caves + w.backs:
			index += 1
			check(not Geometry2D.triangulate_polygon(poly).is_empty(), "%s: shape %d cannot be triangulated (does it cross itself?)" % [file, index])
		for poly in w.polys:
			# Step in and out from the middle of every edge: 8 px inside is rock, 8 px outside is not
			# (unless another piece of terrain is there).
			for i in poly.size():
				var a := poly[i]
				var b := poly[(i + 1) % poly.size()]
				if a.distance_to(b) < 40.0:
					continue
				var mid := (a + b) * 0.5
				var n := (b - a).orthogonal().normalized()
				var inside := mid + n * 8.0
				var outside := mid - n * 8.0
				if not Geometry2D.is_point_in_polygon(inside, poly):
					var swap := inside
					inside = outside
					outside = swap
				if not w.bounds.grow(-12.0).has_point(mid):
					continue
				var hollow := false
				for cave in w.caves:
					if Geometry2D.is_point_in_polygon(inside, cave) or Geometry2D.is_point_in_polygon(outside, cave):
						hollow = true
				if hollow:
					continue  # a cave meets this edge; the cave check below covers it
				check(w.is_solid(inside), "%s: %s is drawn as rock but is not solid" % [file, inside])
				var covered := false
				for other in w.polys:
					if other != poly and Geometry2D.is_point_in_polygon(outside, other):
						covered = true
				for r in w.solids:
					if r.has_point(outside):
						covered = true
				if not covered:
					check(not w.is_solid(outside), "%s: %s is drawn as open but is solid" % [file, outside])


func test_cave_carves_a_walkable_tunnel() -> void:
	var w := MapLoader.from_dict({
		"id": "cave_test", "bounds": [0, 0, 2000, 1000],
		"polys": [["raw", 600, 400, 1400, 400, 1400, 1000, 600, 1000]],
		"caves": [["raw", 500, 880, 1500, 880, 1500, 1000, 500, 1000]],
		"spawns": [[300, 1000]],
	})
	check(w.is_solid(Vector2(1000, 600)), "rock above the tunnel is solid")
	check(not w.is_solid(Vector2(1000, 940)), "the tunnel is open")
	check(w.is_solid(Vector2(1000, 870)), "the tunnel roof is solid")
	var sim := make_sim(w)
	var p := place(sim, 1, 300.0)
	var f := InputFrame.new()
	f.move_x = 1.0
	var blocked := false
	for i in seconds(sim, 5.0):
		sim.step({1: f})
		if sim.world.box_blocked(p.box(sim.tuning).grow(-0.01)):
			blocked = true
	check(p.pos.x > 1500.0, "walked through the hill, x=%.1f" % p.pos.x)
	check(not blocked, "never inside the rock")
	check(not w.line_clear(Vector2(300, 700), Vector2(1700, 700)), "a shot at the hill above the tunnel is stopped")
	check(w.line_clear(Vector2(300, 950), Vector2(1700, 950)), "a shot along the tunnel passes")


func test_shaping_is_repeatable_and_stays_close() -> void:
	var square := PackedVector2Array([Vector2(0, 0), Vector2(600, 0), Vector2(600, 400), Vector2(0, 400)])
	var a := TerrainShaper.shape(square, 4242)
	var b := TerrainShaper.shape(square, 4242)
	var c := TerrainShaper.shape(square, 4243)
	check(a == b, "the same seed gives the same shape")
	check(a != c, "a different seed gives a different shape")
	check(a.size() > square.size() * 3, "edges are broken into pieces (%d points)" % a.size())
	check(not Geometry2D.triangulate_polygon(a).is_empty(), "the shaped outline is still drawable")
	var worst := 0.0
	for p in a:
		var d := minf(minf(absf(p.x), absf(p.x - 600.0)), minf(absf(p.y), absf(p.y - 400.0)))
		worst = maxf(worst, d)
	check(worst <= 60.0, "points stay near the outline the author drew (worst %.1f px)" % worst)
	# The top edge must still be walkable end to end.
	var steepest := 0.0
	for i in a.size():
		var p := a[i]
		var q := a[(i + 1) % a.size()]
		if p.y < 30.0 and q.y < 30.0 and minf(p.x, q.x) > 150.0 and maxf(p.x, q.x) < 450.0:
			steepest = maxf(steepest, absf(q.y - p.y) / absf(q.x - p.x))
	check(steepest < 0.6, "a flat edge stays gentle after shaping (steepest %.2f)" % steepest)


func test_dynamic_solid_blocks_only_while_switched_on() -> void:
	var w := flat_world()
	var slot := w.add_dynamic(Rect2(600, 900, 60, 100), Rect2(600, 900, 140, 100))
	check(w.box_blocked(Rect2(610, 950, 10, 10)), "solid while on")
	check(not w.line_clear(Vector2(300, 950), Vector2(900, 950)), "stops a ray while on")
	check(w.last_dyn == slot, "the ray reports which one it hit")
	near(w.ground_below(Vector2(630, 500)), 900.0, 0.001, "its top is ground")
	w.dyn_on[slot] = 0
	check(not w.box_blocked(Rect2(610, 950, 10, 10)), "open once switched off")
	check(w.line_clear(Vector2(300, 950), Vector2(900, 950)), "rays pass once switched off")
	w.dyn_on[slot] = 1
	w.dyn[slot] = Rect2(640, 900, 60, 100)
	check(not w.box_blocked(Rect2(605, 950, 10, 10)), "follows the rectangle when it moves")
	check(w.box_blocked(Rect2(680, 950, 10, 10)), "and blocks at the new place")


func test_bots_play_every_map_without_getting_stuck_in_terrain() -> void:
	var dir := DirAccess.open(MapLoader.MAP_DIR)
	for file in dir.get_files():
		if not file.ends_with(".json"):
			continue
		var world := MapLoader.load_file(MapLoader.MAP_DIR + file)
		var sim := GameSim.new(real_tuning(), real_weapons(), world, 7)
		sim.kill_limit = 0
		var brains := {}
		for id in [1, 2, 3, 4, 5, 6]:
			sim.add_player(id, "bot%d" % id, true)
			brains[id] = BotBrain.new(id, 0.6)
		var bad := ""
		var kills := 0
		var started := Time.get_ticks_usec()
		var ticks := 60 * 60
		for i in ticks:
			var inputs := {}
			for id: int in brains:
				inputs[id] = brains[id].think(sim, sim.players[id])
			sim.step(inputs)
			kills += count_events(sim, &"died")
			for id: int in sim.order:
				var p: PlayerState = sim.players[id]
				if bad == "" and p.alive and world.box_blocked(p.box(sim.tuning).grow(-0.01)):
					bad = "%s inside terrain at %s on tick %d" % [p.name, p.pos, i]
				if bad == "" and not world.bounds.grow(1.0).has_point(p.pos):
					bad = "%s left the map at %s" % [p.name, p.pos]
		var per_tick := float(Time.get_ticks_usec() - started) / float(ticks) / 1000.0
		check(bad == "", "%s: %s" % [file, bad])
		check(kills >= 2, "%s: bots should find and fight each other, got %d kills" % [file, kills])
		check(per_tick < 4.0, "%s: a 6-bot tick took %.2f ms, which is too slow" % [file, per_tick])
		print("        (%s: %d kills, %.2f ms per tick with 6 bots)" % [file, kills, per_tick])
