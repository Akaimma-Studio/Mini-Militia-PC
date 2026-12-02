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
		for poly in w.polys + w.backs:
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
