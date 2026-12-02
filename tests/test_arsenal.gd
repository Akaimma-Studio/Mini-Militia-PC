extends TestSuite
## The rules added in Milestone 2: damage zones, range falloff, crouching,
## weapon classes, switching, explosives, melee and pickups.


func _inp(angle: float = 0.0) -> InputFrame:
	var f := InputFrame.new()
	f.aim_angle = angle
	return f


func _pickup_world(kind: String, item: String = "") -> World:
	var w := flat_world()
	w.pickups.append({"kind": StringName(kind), "item": StringName(item), "pos": Vector2(1000, 1000), "respawn": 5.0})
	return w


## One clean bullet from the left at a chosen height above the feet of the target.
func _shoot_at_height(sim: GameSim, target: PlayerState, height: float, weapon: StringName = &"rifle", from_dist: float = 200.0) -> float:
	var def := sim.weapons.get_def(weapon)
	var pr := Projectile.new()
	pr.kind = &"bullet"
	pr.owner_id = 99
	pr.weapon_id = weapon
	pr.pos = Vector2(target.pos.x - from_dist, 1000.0 - height)
	pr.prev_pos = pr.pos
	pr.spawn_pos = pr.pos
	pr.vel = Vector2(def.projectile_speed, 0.0)
	pr.damage = def.damage
	pr.life = 2.0
	sim.projectiles.append(pr)
	var before := target.health
	run(sim, 90)
	return before - target.health


func test_headshot_does_extra_damage() -> void:
	var sim := make_sim()
	var t := sim.tuning
	var def := sim.weapons.get_def(&"rifle")
	var body := _shoot_at_height(sim, place(sim, 1, 1000.0), 25.0)
	var sim2 := make_sim()
	var head := _shoot_at_height(sim2, place(sim2, 1, 1000.0), 52.0)
	near(body, def.damage, 0.001, "body shot")
	near(head, def.damage * t.head_damage_mult, 0.001, "head shot")


func test_crouching_removes_the_head_target() -> void:
	var sim := make_sim()
	var p := place(sim, 1, 1000.0)
	var crouch := InputFrame.new()
	crouch.crouch = true
	sim.step({1: crouch})
	check(p.crouching, "holding crouch on the ground should crouch")
	var pr_height := 52.0
	var def := sim.weapons.get_def(&"rifle")
	var g := Projectile.new()
	g.kind = &"bullet"
	g.owner_id = 99
	g.weapon_id = &"rifle"
	g.pos = Vector2(800.0, 1000.0 - pr_height)
	g.prev_pos = g.pos
	g.spawn_pos = g.pos
	g.vel = Vector2(def.projectile_speed, 0.0)
	g.damage = def.damage
	g.life = 2.0
	sim.projectiles.append(g)
	run(sim, 20, {1: crouch})
	near(p.health, sim.tuning.health_max, 0.001, "a head-height shot should pass over a crouched player")


func test_crouch_slows_movement_and_needs_ground() -> void:
	var sim := make_sim()
	var p := place(sim, 1, 500.0)
	var f := InputFrame.new()
	f.crouch = true
	f.move_x = 1.0
	run(sim, 40, {1: f})
	near(p.vel.x, sim.tuning.run_speed * sim.tuning.crouch_speed_mult, 0.01, "crouch-walk speed")
	f.jet = true
	run(sim, 10, {1: f})
	check(not p.crouching, "you cannot stay crouched while flying")


func test_damage_falls_off_past_half_range() -> void:
	var sim := make_sim()
	var def := sim.weapons.get_def(&"rifle")
	near(sim.falloff(def, def.range * 0.25), 1.0, 0.0001, "full damage inside half range")
	near(sim.falloff(def, def.range * 0.5), 1.0, 0.0001, "full damage at half range")
	near(sim.falloff(def, def.range * 0.75), 0.75, 0.0001, "three quarters of the way")
	near(sim.falloff(def, def.range), sim.tuning.falloff_min, 0.0001, "minimum at full range")
	# And through a real shot: 1200 px with a 1300 px rifle.
	var wide := World.new()
	wide.bounds = Rect2(0, 0, 4000, 1000)
	wide.spawns = [Vector2(100, 1000)]
	wide.seal_bounds()
	var sim2 := make_sim(wide)
	var far := _shoot_at_height(sim2, place(sim2, 1, 2000.0), 25.0, &"rifle", 1200.0)
	check(far < def.damage * 0.7 and far > def.damage * 0.5, "a 1200 px rifle hit should be weakened, did %.2f" % far)


func test_bullets_stop_at_their_range() -> void:
	var wide := World.new()
	wide.bounds = Rect2(0, 0, 4000, 1000)
	wide.spawns = [Vector2(100, 1000)]
	wide.seal_bounds()
	var sim := make_sim(wide)
	var def := sim.weapons.get_def(&"shotgun")
	var target := place(sim, 1, 2000.0)
	var shooter := place(sim, 2, 2000.0 - def.range - 300.0)
	arm(sim, shooter, [&"shotgun"])
	var f := _inp(0.0)
	f.fire = true
	sim.step({2: f})
	run(sim, 60)
	near(target.health, sim.tuning.health_max, 0.001, "shotgun pellets should not reach beyond their range")
	check(sim.projectiles.is_empty(), "spent pellets are removed")


func test_empty_magazine_reloads_by_itself() -> void:
	var sim := make_sim()
	var p := place(sim, 1, 300.0)
	p.ammo = 0
	sim.step({})
	check(p.reload_left > 0.0, "no key press needed to start the reload")
	run(sim, seconds(sim, sim.weapons.get_def(p.weapon_id).reload_time) + 2)
	check(p.ammo == sim.weapons.get_def(p.weapon_id).mag_size, "and the magazine ends up full")


func test_every_gun_fires_while_the_trigger_is_held() -> void:
	var db := real_weapons()
	for id: StringName in db.defs:
		var def: WeaponDef = db.defs[id]
		if not def.is_slot_weapon():
			continue
		var sim := make_sim()
		var p := place(sim, 1, 300.0)
		arm(sim, p, [id])
		var held := _inp(-PI / 2.0)
		held.fire = true
		var shots := 0
		for i in seconds(sim, def.fire_interval * 2.5):
			sim.step({1: held})
			shots += count_events(sim, &"shot")
		check(shots >= 2, "%s should keep firing while held, fired %d" % [id, shots])


func test_shotgun_fires_a_spread_of_pellets() -> void:
	var sim := make_sim()
	var p := place(sim, 1, 300.0)
	arm(sim, p, [&"shotgun"])
	var def := sim.weapons.get_def(&"shotgun")
	var f := _inp(0.0)
	f.fire = true
	sim.step({1: f})
	check(sim.projectiles.size() == def.pellets, "one shell is %d pellets, got %d" % [def.pellets, sim.projectiles.size()])
	check(p.ammo == def.mag_size - 1, "one shell used")


func test_semi_auto_needs_a_press_per_shot() -> void:
	var sim := make_sim()
	var p := place(sim, 1, 300.0)
	arm(sim, p, [&"pistol"])
	sim.weapons.get_def(&"pistol").auto = false  # the shipped guns all hold-to-fire
	var held := _inp(-PI / 2.0)
	held.fire = true
	var shots := 0
	for i in 60:
		sim.step({1: held})
		shots += count_events(sim, &"shot")
	check(shots == 1, "holding the trigger on a pistol fires once, got %d" % shots)
	var tapped := 0
	for i in 60:
		var f := _inp(-PI / 2.0)
		f.fire = i % 2 == 0
		sim.step({1: f})
		tapped += count_events(sim, &"shot")
	check(tapped >= 5, "tapping fires repeatedly, got %d" % tapped)


func test_reserve_ammo_runs_out() -> void:
	var sim := make_sim()
	var p := place(sim, 1, 300.0)
	arm(sim, p, [&"sniper"])
	var def := sim.weapons.get_def(&"sniper")
	var total := def.mag_size + def.reserve_ammo
	var shots := 0
	for i in 60 * 60:
		var f := _inp(-PI / 2.0)
		f.fire = i % 2 == 0
		sim.step({1: f})
		shots += count_events(sim, &"shot")
	check(shots == total, "every round can be fired exactly once: %d of %d" % [shots, total])
	check(p.ammo == 0 and p.reserve == 0, "nothing left, and no reload loop")
	check(p.reload_left == 0.0, "should not be stuck reloading with no spare rounds")


func test_switching_weapons_keeps_each_magazine() -> void:
	var sim := make_sim()
	var p := place(sim, 1, 300.0)
	arm(sim, p, [&"rifle", &"pistol"])
	var f := _inp(-PI / 2.0)
	f.fire = true
	run(sim, 30, {1: f})
	var rifle_ammo := p.ammo
	check(rifle_ammo < 30, "rifle used some rounds")
	var sw := _inp()
	sw.slot = 1
	sim.step({1: sw})
	check(p.weapon_id == &"pistol", "slot 1 should be the pistol")
	check(p.ammo == sim.weapons.get_def(&"pistol").mag_size, "pistol magazine untouched")
	check(p.cooldown > 0.0, "there is a short draw delay")
	sw.slot = 0
	run(sim, 30, {1: sw})
	check(p.weapon_id == &"rifle" and p.ammo == rifle_ammo, "rifle comes back with what it had (%d)" % p.ammo)


func test_rocket_blast_hurts_and_pushes() -> void:
	var sim := make_sim()
	var a := place(sim, 1, 300.0)
	var b := place(sim, 2, 900.0)
	arm(sim, a, [&"rocket"])
	var f := _inp(0.0)
	f.fire = true
	sim.step({1: f})
	var boom := 0
	for i in 90:
		sim.step({})
		boom += count_events(sim, &"explosion")
	check(boom == 1, "the rocket should explode once, got %d" % boom)
	check(b.health < sim.tuning.health_max - 40.0, "a direct rocket hit should hurt a lot, health %.1f" % b.health)
	check(b.pos.x > 905.0, "the blast should throw the target away from the shooter, x=%.1f" % b.pos.x)
	near(a.health, sim.tuning.health_max, 0.001, "the shooter is out of the blast")


func test_blast_is_blocked_by_walls_and_weaker_far_away() -> void:
	var wall := Rect2(1000, 700, 40, 300)
	var sim := make_sim(flat_world([wall]))
	var near_p := place(sim, 1, 940.0)
	var far_p := place(sim, 2, 820.0)
	var hidden := place(sim, 3, 1100.0)
	var def := sim.weapons.get_def(&"grenade")
	sim._explode(Vector2(970.0, 970.0), def, 0)
	check(near_p.health < far_p.health, "closer means more damage (%.1f vs %.1f)" % [near_p.health, far_p.health])
	check(far_p.health < sim.tuning.health_max, "still inside the radius")
	near(hidden.health, sim.tuning.health_max, 0.001, "a wall shields from the blast")


func test_crouching_halves_blast_damage() -> void:
	var def := real_weapons().get_def(&"grenade")
	var results: Array[float] = []
	for crouched in [false, true]:
		var sim := make_sim()
		var p := place(sim, 1, 1000.0)
		p.crouching = crouched
		sim._explode(Vector2(1100.0, 970.0), def, 0)
		results.append(sim.tuning.health_max - p.health)
	near(results[1], results[0] * real_tuning().crouch_blast_mult, 0.01, "crouched blast damage")


func test_grenade_bounces_then_explodes_on_fuse() -> void:
	var sim := make_sim()
	var p := place(sim, 1, 300.0)
	var def := sim.weapons.get_def(&"grenade")
	var f := _inp(-0.3)
	f.grenade = true
	sim.step({1: f})
	check(p.grenades == sim.tuning.grenades_start - 1, "one grenade used")
	check(sim.projectiles.size() == 1, "grenade in flight")
	var bounces := 0
	var boom_tick := -1
	for i in 240:
		sim.step({})
		bounces += count_events(sim, &"bounce")
		if count_events(sim, &"explosion") > 0 and boom_tick < 0:
			boom_tick = i
	check(bounces >= 1, "it should bounce off the floor")
	near(float(boom_tick + 2) / sim.tuning.tick_rate, def.fuse, 0.06, "fuse time")
	check(sim.projectiles.is_empty(), "nothing left after the blast")


func test_holding_grenade_key_throws_once() -> void:
	var sim := make_sim()
	var p := place(sim, 1, 300.0)
	var f := _inp(-1.2)
	f.grenade = true
	run(sim, 90, {1: f})
	check(p.grenades == sim.tuning.grenades_start - 1, "one press, one grenade (left %d)" % p.grenades)


func test_melee_hits_in_front_only() -> void:
	var sim := make_sim()
	var a := place(sim, 1, 500.0)
	var front := place(sim, 2, 550.0)
	var behind := place(sim, 3, 450.0)
	var def := sim.weapons.get_def(&"melee")
	var f := _inp(0.0)
	f.melee = true
	sim.step({1: f})
	near(front.health, sim.tuning.health_max - def.damage, 0.001, "target in front is hit")
	near(behind.health, sim.tuning.health_max, 0.001, "target behind is not")
	check(front.vel.x > 0.0, "the hit shoves the target away")
	near(a.health, sim.tuning.health_max, 0.001, "no self damage")


func test_melee_out_of_reach_misses() -> void:
	var sim := make_sim()
	place(sim, 1, 500.0)
	var b := place(sim, 2, 700.0)
	var f := _inp(0.0)
	f.melee = true
	sim.step({1: f})
	near(b.health, sim.tuning.health_max, 0.001, "200 px away is out of reach")


func test_armor_soaks_part_of_the_damage() -> void:
	var sim := make_sim()
	var t := sim.tuning
	var p := place(sim, 1, 500.0)
	p.armor = t.armor_max
	sim.apply_damage(p, 40.0, 0, &"", p.pos, Vector2.RIGHT)
	near(p.health, t.health_max - 40.0 * (1.0 - t.armor_absorb), 0.001, "health after an armored hit")
	near(p.armor, t.armor_max - 40.0 * t.armor_absorb, 0.001, "armor after the hit")


func test_health_pack_heals_and_respawns() -> void:
	var sim := make_sim(_pickup_world("health"))
	var t := sim.tuning
	var p := place(sim, 1, 1000.0)
	sim.step({})
	check(sim.pickup_wait[0] == 0.0, "a healthy player leaves the pack alone")
	p.health = 30.0
	p.hurt_wait = 99.0
	sim.step({})
	near(p.health, 30.0 + t.health_pack, 0.001, "healed by the pack")
	check(sim.pickup_wait[0] > 0.0, "pack is gone for now")
	p.pos.x = 300.0
	run(sim, seconds(sim, 5.0) + 2)
	check(sim.pickup_wait[0] == 0.0, "pack comes back after its respawn time")


func test_weapon_pickup_fills_a_free_slot_and_draws_it() -> void:
	var sim := make_sim(_pickup_world("weapon", "shotgun"))
	var p := place(sim, 1, 1000.0)
	sim.step({})
	check(p.inv_ids.size() == 2, "picked up into a free slot")
	check(p.weapon_id == &"shotgun", "new weapon is drawn")
	check(p.ammo == sim.weapons.get_def(&"shotgun").mag_size, "comes loaded")


func test_full_hands_trade_a_spare_gun_automatically() -> void:
	var sim := make_sim(_pickup_world("weapon", "sniper"))
	var p := place(sim, 1, 1000.0)
	arm(sim, p, [&"rifle", &"pistol", &"smg"])
	sim.step({})
	check(p.inv_ids.has(&"sniper") and p.weapon_id == &"sniper", "the new weapon is taken and drawn")
	check(p.inv_ids.size() == 3, "still three weapons")
	check(p.inv_ids.has(&"rifle"), "the gun that was in hand is kept")
	check(not p.inv_ids.has(&"smg"), "the spare gun made way")
	check(p.inv_ids.has(&"pistol"), "the sidearm is never given up")


func test_only_gun_in_hand_is_traded_when_nothing_else_can_go() -> void:
	var sim := make_sim(_pickup_world("weapon", "shotgun"))
	sim.tuning.max_weapons = 2
	var p := place(sim, 1, 1000.0)
	arm(sim, p, [&"rifle", &"pistol"])
	sim.step({})
	check(p.weapon_id == &"shotgun" and p.inv_ids.has(&"pistol"), "rifle traded, sidearm kept (%s)" % str(p.inv_ids))


func test_owned_weapon_pickup_refills_ammo() -> void:
	var sim := make_sim(_pickup_world("weapon", "rifle"))
	var p := place(sim, 1, 1000.0)
	sim.step({})
	check(sim.pickup_wait[0] == 0.0, "full ammo: leave it for someone else")
	p.reserve = 10
	sim.step({})
	check(p.reserve == sim.weapons.get_def(&"rifle").reserve_ammo, "spare ammo topped up")


func test_boost_makes_flight_faster_for_a_while() -> void:
	var tall := World.new()
	tall.bounds = Rect2(0, 0, 2000, 30000)
	tall.spawns = [Vector2(500, 30000)]
	tall.pickups.append({"kind": &"boost", "item": &"", "pos": Vector2(1000, 30000), "respawn": 99.0})
	tall.seal_bounds()
	var sim := make_sim(tall)
	var t := sim.tuning
	var p := place(sim, 1, 1000.0, 30000.0)
	sim.step({})
	check(p.boost_left > 0.0, "boost collected")
	var f := InputFrame.new()
	f.jet = true
	run(sim, seconds(sim, 2.0), {1: f})
	# Gravity is applied after thrust, so steady climb sits one tick of gravity under the cap.
	near(-p.vel.y, t.jet_max_rise * t.boost_speed_mult - t.gravity * t.dt(), 1.0, "boosted climb speed")
	run(sim, seconds(sim, t.boost_time), {1: f})
	check(p.boost_left == 0.0, "the boost wears off")
	check(-p.vel.y <= t.jet_max_rise + 0.01, "and flight is back to normal speed (%.0f)" % -p.vel.y)


func test_boost_refuels_when_fuel_is_limited() -> void:
	var tall := World.new()
	tall.bounds = Rect2(0, 0, 2000, 30000)
	tall.spawns = [Vector2(500, 30000)]
	tall.pickups.append({"kind": &"boost", "item": &"", "pos": Vector2(1000, 30000), "respawn": 99.0})
	tall.seal_bounds()
	var limited := real_tuning()
	limited.jet_unlimited = false
	var sim := make_sim(tall, limited)
	var p := place(sim, 1, 1000.0, 30000.0)
	var f := InputFrame.new()
	f.jet = true
	run(sim, seconds(sim, 5.0), {1: f})
	near(p.fuel, limited.fuel_max, 0.001, "a boost means free flight while it lasts")


func test_round_ends_at_kill_limit_and_restarts() -> void:
	var sim := make_sim()
	sim.kill_limit = 2
	var a := place(sim, 1, 300.0)
	var b := place(sim, 2, 600.0)
	var over := 0
	for n in 2:
		b.protect_left = 0.0
		sim.apply_damage(b, 999.0, 1, &"rifle", b.pos, Vector2.RIGHT)
		over += count_events(sim, &"match_over")
		if n == 0:
			while not b.alive:
				sim.step({})
	check(over == 1, "reaching the limit ends the round")
	check(sim.winner_id == 1, "the killer wins")
	var tick_pos := a.pos
	var f := InputFrame.new()
	f.move_x = 1.0
	run(sim, 30, {1: f})
	check(a.pos == tick_pos, "nobody moves while the result is shown")
	var started := 0
	for i in seconds(sim, sim.tuning.match_over_time) + 2:
		sim.step({})
		started += count_events(sim, &"match_start")
	check(started == 1, "a new round starts")
	check(a.kills == 0 and b.deaths == 0 and b.alive, "scores reset and everyone is back")


func test_double_kill_is_announced() -> void:
	var sim := make_sim()
	place(sim, 1, 300.0)
	var b := place(sim, 2, 600.0)
	var c := place(sim, 3, 700.0)
	sim.apply_damage(b, 999.0, 1, &"rifle", b.pos, Vector2.RIGHT)
	sim.apply_damage(c, 999.0, 1, &"rifle", c.pos, Vector2.RIGHT)
	var streaks := 0
	for e in sim.events:
		if e["type"] == &"streak":
			streaks += 1
			check(e["count"] == 2, "second quick kill is a double")
	check(streaks == 1, "one announcement, got %d" % streaks)
