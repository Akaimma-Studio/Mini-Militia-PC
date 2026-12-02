extends TestSuite
## Multiplayer: saving and restoring the simulation, join codes, and a server
## with clients talking over a pretend network that delays and drops packets.


func _burrow_sim(match_seed: int) -> GameSim:
	return GameSim.new(real_tuning(), real_weapons(), MapLoader.load_map("burrow"), match_seed)


func _bots(sim: GameSim, n: int) -> Dictionary:
	var brains := {}
	for i in n:
		sim.add_player(i + 1, "bot%d" % (i + 1), true)
		brains[i + 1] = BotBrain.new(i + 1, 0.6)
	return brains


func _think(brains: Dictionary, sim: GameSim) -> Dictionary:
	var inputs := {}
	for id: int in brains:
		inputs[id] = brains[id].think(sim, sim.players[id])
	return inputs


func test_every_state_field_can_be_carried() -> void:
	var bad := SimCodec.unsupported(PlayerState.new()) + SimCodec.unsupported(Projectile.new())
	check(bad.is_empty(), "fields the codec cannot carry: %s" % str(bad))
	check(SimCodec.fields_of(PlayerState.new()).size() > 50, "player fields were found by reflection")
	check(SimCodec.fields_of(Projectile.new()).size() >= 11, "projectile fields were found by reflection")


func test_restored_match_plays_out_identically() -> void:
	# A fight in full swing, with every kind of awkward state present at once.
	var a := _burrow_sim(41)
	a.kill_limit = 0
	var brains := _bots(a, 6)
	for i in 420:
		a.step(_think(brains, a))
	a._damage_crate(0, 999.0, 1)   # a crate missing from the collision
	a._damage_barrel(0, 999.0, 2)  # a barrel with its fuse burning
	var lift: Rect2 = a.world.dyn[a.world.platforms[0]["slot"]]
	var rider: PlayerState = a.players[3]
	rider.alive = true
	rider.pos = Vector2(lift.get_center().x, lift.position.y - a.tuning.body_half_h)
	rider.vel = Vector2.ZERO
	rider.on_ground = true
	var toss := InputFrame.new()
	toss.grenade = true
	a.step({3: toss})              # a grenade in the air
	lift = a.world.dyn[a.world.platforms[0]["slot"]]
	check(a.projectiles.size() > 0, "there are projectiles in flight to carry")
	check(a.barrel_fuse[0] > 0.0, "a barrel is lit")

	var bytes := SimCodec.encode(a)
	var b := _burrow_sim(999)      # a different seed, no players: everything must come from the bytes
	check(SimCodec.decode(b, bytes), "the state decodes")
	check(SimCodec.encode(b) == bytes, "and encodes back to the same bytes")
	check(b.world.dyn_on[b.world.crates[0]["slot"]] == 0, "the broken crate is gone from the copy's collision")
	check(b.world.dyn[b.world.platforms[0]["slot"]] == lift, "the lift is where it was")

	var same := true
	var moved := false
	for i in 300:
		var inputs := _think(brains, a)
		a.step(inputs)
		b.step(inputs)
		if i % 50 == 49 and SimCodec.encode(a) != SimCodec.encode(b):
			same = false
			break
		if a.world.dyn[a.world.platforms[0]["slot"]] != lift:
			moved = true
	check(same, "300 ticks later the copy is still byte-for-byte the same")
	check(moved, "and the lift moved in that time")
	check(a.events.size() == b.events.size(), "both report the same events")


func test_restore_reuses_player_objects_and_follows_the_roster() -> void:
	var a := make_sim()
	place(a, 1, 400.0)
	place(a, 2, 800.0)
	var b := make_sim()
	var mine := place(b, 2, 100.0)
	place(b, 7, 100.0)
	check(SimCodec.decode(b, SimCodec.encode(a)), "decodes")
	check(b.order == a.order, "the copy has the same players in the same order: %s" % str(b.order))
	check(b.players[2] == mine, "a player it already had is the same object, updated in place")
	check(is_equal_approx(mine.pos.x, 800.0), "with the new position")
	check(not b.players.has(7), "a player who left is gone")
	check(b.players[1].name == "p1", "names travel too")


func test_state_from_another_map_is_refused() -> void:
	var a := _burrow_sim(1)
	var b := make_sim()
	place(b, 1, 400.0)
	check(not SimCodec.decode(b, SimCodec.encode(a)), "refused")
	check(b.players.has(1) and b.tick == 0, "and the simulation is untouched")
	check(not SimCodec.decode(b, PackedByteArray([1, 2, 3])), "garbage is refused")
