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


func test_weapon_names_travel_in_alphabetical_order() -> void:
	# Both ends must number the names the same way on any machine, so the order
	# may only depend on the text of the names.
	var names := SimCodec.name_table(real_weapons())
	var rest: Array[String] = []
	for i in range(4, names.size()):
		rest.append(String(names[i]))
	var sorted := rest.duplicate()
	sorted.sort()
	check(rest == sorted and rest.size() >= 8, "weapon ids after the fixed four are alphabetical: %s" % str(rest))
	check(names.slice(0, 4) == [&"", &"bullet", &"rocket", &"grenade"], "the fixed four come first")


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


# --- A server and clients over a pretend network -----------------------------

## Delivers packets late, out of step and sometimes not at all. Reliable
## packets are never lost and keep their order, as on the real wire.
class FakeNet:
	extends RefCounted
	var now: int = 0
	var delay: int = 3
	var jitter: int = 2
	var loss: float = 0.0
	var rng := RandomNumberGenerator.new()
	var _queue: Array = []  # [due, order, target, peer, bytes]
	var _count: int = 0
	var _last_due: Dictionary = {}

	func post(target: Callable, peer: int, bytes: PackedByteArray, reliable: bool) -> void:
		if not reliable and rng.randf() < loss:
			return
		var due := now + delay + rng.randi_range(0, jitter)
		if reliable:
			var key := [target.get_object_id(), peer]
			due = maxi(due, _last_due.get(key, 0))
			_last_due[key] = due
		_count += 1
		_queue.append([due, _count, target, peer, bytes])

	func deliver() -> void:
		var ready: Array = []
		var later: Array = []
		for item: Array in _queue:
			if item[0] <= now:
				ready.append(item)
			else:
				later.append(item)
		_queue = later
		ready.sort_custom(func(x: Array, y: Array) -> bool: return x[0] < y[0] or (x[0] == y[0] and x[1] < y[1]))
		for item: Array in ready:
			var target: Callable = item[2]
			if item[3] < 0:
				target.call(item[4])
			else:
				target.call(item[3], item[4])


## A server on Burrow Hill with bots, and clients that are themselves driven
## by bot brains playing on their own predicted copy of the match.
class Rig:
	extends RefCounted
	var net := FakeNet.new()
	var server := NetServer.new()
	var brains: Dictionary = {}
	var clients: Array[NetClient] = []
	var pilots: Array = []
	var online: Array[bool] = []
	var idle_all: bool = false
	## tick -> the state bytes the server had at that tick
	var history: Dictionary = {}
	var shots_on_server: Dictionary = {}
	var deaths_on_server: int = 0
	var _tuning: Tuning
	var _weapons: WeaponDB

	func _init(tuning: Tuning, weapons: WeaponDB, bot_count: int, map_id: String = "burrow") -> void:
		_tuning = tuning
		_weapons = weapons
		net.rng.seed = 77
		server.sim = GameSim.new(tuning, weapons, MapLoader.load_map(map_id), 5)
		server.sim.kill_limit = 0
		server.map_id = map_id
		server.bots = brains
		server.send = func(peer: int, bytes: PackedByteArray, reliable: bool) -> void:
			if online[peer]:
				net.post(clients[peer].packet, -1, bytes, reliable)
		server.drop = func(peer: int) -> void: online[peer] = false
		for i in bot_count:
			server.sim.add_player(i + 1, "bot%d" % (i + 1), true)
			brains[i + 1] = BotBrain.new(i + 1, 0.6)

	func join(player_name: String) -> NetClient:
		var c := NetClient.new(_tuning, _weapons)
		var peer := clients.size()
		c.player_name = player_name
		c.send = func(bytes: PackedByteArray, reliable: bool) -> void:
			if online[peer]:
				net.post(server.packet, peer, bytes, reliable)
		clients.append(c)
		online.append(true)
		pilots.append(null)
		c.connected()
		return c

	func leave(peer: int) -> void:
		online[peer] = false
		server.peer_left(peer)

	func run(ticks: int) -> void:
		for i in ticks:
			net.now += 1
			net.deliver()
			var local := {}
			for id: int in brains:
				local[id] = InputFrame.new() if idle_all else brains[id].think(server.sim, server.sim.players[id])
			server.step(local)
			if server.phase == NetProto.Phase.PLAYING:
				history[server.sim.tick] = SimCodec.encode(server.sim)
				history.erase(server.sim.tick - 400)
			for e in server.sim.events:
				if e["type"] == &"shot":
					shots_on_server[e["id"]] = int(shots_on_server.get(e["id"], 0)) + 1
				elif e["type"] == &"died":
					deaths_on_server += 1
			for k in clients.size():
				var c := clients[k]
				if not online[k]:
					continue
				for n in c.ticks_to_run():
					var frame := InputFrame.new()
					if c.state == NetClient.State.PLAYING and not idle_all:
						if pilots[k] == null:
							pilots[k] = BotBrain.new(c.my_id, 0.7)
						frame = pilots[k].think(c.sim, c.sim.players[c.my_id])
					c.tick(frame)


func test_input_frames_survive_the_wire_exactly() -> void:
	var f := InputFrame.new()
	f.move_x = -1.0
	f.jet = true
	f.fire = true
	f.grenade = true
	f.slot = 2
	f.aim_angle = 1.2345678901
	var q := NetProto.quantize(f)
	check(q.move_x == -1.0 and q.jet and q.fire and q.grenade and not q.jump and not q.crouch and q.slot == 2, "flags and slot")
	check(absf(q.aim_angle - f.aim_angle) < 0.000001, "aim to within a millionth of a radian")
	var again := NetProto.quantize(q)
	check(again.aim_angle == q.aim_angle and again.move_x == q.move_x, "a second trip changes nothing")


func test_client_joins_and_sees_the_same_match() -> void:
	var rig := Rig.new(real_tuning(), real_weapons(), 3)
	var c := rig.join("Ada")
	rig.run(40)
	check(c.state == NetClient.State.PLAYING, "the client is playing within 40 ticks (state %d)" % c.state)
	check(c.my_id == 4, "it was given the next free id (%d)" % c.my_id)
	check(c.sim.order == rig.server.sim.order, "same roster: %s" % str(c.sim.order))
	check(c.sim.players[4].name == "Ada", "its name arrived")
	check(c.sim.players[1].is_bot and not c.sim.players[4].is_bot, "bots are known as bots")


func test_prediction_stays_close_to_the_server_on_a_bad_link() -> void:
	# 50 to 85 ms each way with one packet in twelve lost.
	var rig := Rig.new(real_tuning(), real_weapons(), 3)
	rig.net.loss = 0.08
	var c := rig.join("Ada")
	var mine := {}  # tick -> where the client thought it was
	var total := 0.0
	var worst := 0.0
	var n := 0
	var shots_shown := 0
	var seen := {}
	for i in 1500:
		rig.run(1)
		if c.state != NetClient.State.PLAYING:
			continue
		var me: PlayerState = c.sim.players[c.my_id]
		mine[c.sim.tick] = me.pos if me.alive else Vector2.INF
		for e in c.sim.events:
			if e["type"] == &"shot" and e["id"] == c.my_id:
				shots_shown += 1
		# Compare with what the server turned out to have at a tick the client predicted earlier.
		var t := rig.server.sim.tick
		if mine.has(t) and not seen.has(t):
			seen[t] = true
			var truth: PlayerState = rig.server.sim.players[c.my_id]
			if truth.alive and mine[t] != Vector2.INF:
				var err: float = (mine[t] as Vector2).distance_to(truth.pos)
				if err < 250.0:  # a respawn in between is not a prediction error
					total += err
					worst = maxf(worst, err)
					n += 1
			mine.erase(t)
	var mean := total / maxf(1.0, n)
	print("        prediction: mean error %.2f px, worst %.1f px over %d ticks; %d snapshots; worst self-correction %.1f px" % [
		mean, worst, n, c.snapshots_seen, c.worst_self_correction])
	check(n > 800, "the client predicted most ticks (%d compared)" % n)
	check(mean < 6.0, "own position is predicted to within a few pixels on average (%.2f)" % mean)
	var server_shots := int(rig.shots_on_server.get(c.my_id, 0))
	print("        own shots: %d shown on the client, %d on the server" % [shots_shown, server_shots])
	check(server_shots > 20, "the client fought (%d shots)" % server_shots)
	check(absi(shots_shown - server_shots) <= maxi(4, server_shots / 12), "own shots are shown once each, not replayed (%d vs %d)" % [shots_shown, server_shots])


func test_every_death_reaches_the_client_exactly_once() -> void:
	var rig := Rig.new(real_tuning(), real_weapons(), 5)
	rig.net.loss = 0.15
	var c := rig.join("Ada")
	rig.run(60)
	check(c.state == NetClient.State.PLAYING, "playing")
	var before := rig.deaths_on_server
	var shown := 0
	for i in 1500:
		rig.run(1)
		for e in c.sim.events:
			if e["type"] == &"died":
				shown += 1
	rig.idle_all = true
	for i in 60:
		rig.run(1)
		for e in c.sim.events:
			if e["type"] == &"died":
				shown += 1
	var happened := rig.deaths_on_server - before
	check(happened >= 3, "deaths happened (%d)" % happened)
	check(shown == happened, "all %d deaths were shown, none twice (shown %d)" % [happened, shown])


func test_with_quiet_inputs_the_client_matches_the_server_exactly() -> void:
	var rig := Rig.new(real_tuning(), real_weapons(), 4)
	rig.net.loss = 0.05
	var a := rig.join("Ada")
	var b := rig.join("Bo")
	rig.run(500)
	check(a.state == NetClient.State.PLAYING and b.state == NetClient.State.PLAYING, "both playing")
	# Everyone lets go of the keys. Once the last real input has worked its way
	# through, what a client predicts for tick T must be exactly what the server has at T.
	rig.idle_all = true
	rig.run(240)
	var predicted := {}
	for c: NetClient in [a, b]:
		predicted[c] = [c.sim.tick, SimCodec.encode(c.sim)]
	rig.run(40)
	for c: NetClient in [a, b]:
		var t: int = predicted[c][0]
		check(t > rig.server.sim.tick - 60 and rig.history.has(t), "the client was ahead of the server by a few ticks (tick %d)" % t)
		check(rig.history.get(t, PackedByteArray()) == predicted[c][1], "the state client %d predicted for tick %d is byte-for-byte what the server had" % [c.my_id, t])


func test_joining_late_leaving_and_a_full_game() -> void:
	var rig := Rig.new(real_tuning(), real_weapons(), 7)
	var a := rig.join("Ada")
	rig.run(60)
	check(rig.server.sim.order.size() == 8, "seven bots and Ada make eight")
	var b := rig.join("Bo")
	rig.run(60)
	check(b.state == NetClient.State.PLAYING, "Bo got in")
	check(rig.server.sim.order.size() == 8 and rig.brains.size() == 6, "a bot stepped aside for Bo (%d players, %d bots)" % [rig.server.sim.order.size(), rig.brains.size()])
	check(a.sim.order == rig.server.sim.order, "Ada sees the new roster")
	check(b.my_id == 9, "Bo did not inherit the id of the bot that left (%d)" % b.my_id)
	var colours := {}
	for id in rig.server.sim.order:
		colours[rig.server.sim.players[id].color_index] = true
	check(colours.size() == 8, "everyone has their own colour")
	rig.leave(1)
	rig.run(60)
	check(not rig.server.sim.players.has(b.my_id), "Bo left the match on the server")
	check(not a.sim.players.has(b.my_id), "and the copy Ada has")
	# No bots left to replace: a second person fills it, a third is turned away.
	var small := Rig.new(real_tuning(), real_weapons(), 0)
	small.server.max_players = 2
	var c1 := small.join("One")
	var c2 := small.join("Two")
	var c3 := small.join("Three")
	small.run(60)
	# The three hellos race each other across the network, so which two get in is not fixed.
	var playing := 0
	var turned_away := 0
	for c: NetClient in [c1, c2, c3]:
		if c.state == NetClient.State.PLAYING:
			playing += 1
		elif c.state == NetClient.State.REFUSED and c.refusal.contains("full"):
			turned_away += 1
	check(playing == 2, "two fit (%d playing)" % playing)
	check(turned_away == 1, "the other is told the game is full (%d refused)" % turned_away)


# --- The lobby ----------------------------------------------------------------

func _ready_count(c: NetClient) -> int:
	var n := 0
	for row: Dictionary in c.lobby.get("players", []):
		if row["ready"] and not row["bot"] and not row["host"]:
			n += 1
	return n


func test_lobby_holds_the_match_until_everyone_is_ready_and_the_host_starts() -> void:
	var rig := Rig.new(real_tuning(), real_weapons(), 2)
	rig.server.sim.add_player(3, "Host")
	rig.server.host_id = 3
	rig.server.open_lobby()
	var a := rig.join("Ada")
	var b := rig.join("Bo")
	rig.run(60)
	check(rig.server.phase == NetProto.Phase.LOBBY, "the server is waiting in the lobby")
	check(rig.server.sim.tick == 0, "and the match has not moved (tick %d)" % rig.server.sim.tick)
	check(a.state == NetClient.State.LOADING and not a.lobby.is_empty(), "a client is in, and has been told about the lobby")
	check(a.lobby["players"].size() == 5, "it sees two bots, the host and two people (%d)" % a.lobby.get("players", []).size())
	var names := {}
	for row: Dictionary in a.lobby["players"]:
		names[row["name"]] = row
	check(names.has("Ada") and names.has("Bo") and names.has("Host"), "by name")
	check(names["Host"]["host"] and names["Host"]["ready"] and names["bot1"]["bot"], "it knows who is the host and who is a bot")
	check(not names["Ada"]["ready"], "nobody who joined is ready yet")

	check(not rig.server.start(), "the host cannot start while people are not ready")
	a.set_ready(true)
	rig.run(20)
	check(not rig.server.start(), "nor with only one of two ready")
	check(_ready_count(b) == 1 and a.is_ready(), "the other client sees who is ready")
	b.set_ready(true)
	rig.run(20)
	check(rig.server.everyone_ready() and rig.server.start(), "with both ready the host can start")
	check(rig.server.phase == NetProto.Phase.COUNTDOWN, "which begins a countdown")
	rig.run(20)
	check(a.lobby["phase"] == NetProto.Phase.COUNTDOWN, "the clients see the countdown")
	var seconds_left: float = a.lobby["countdown"] / 60.0
	check(seconds_left > 4.0 and seconds_left <= 5.0, "starting from five seconds (%.2f left a moment later)" % seconds_left)
	check(rig.server.sim.tick == 0, "the match is still held")
	rig.run(4 * 60 + 20)
	check(rig.server.phase == NetProto.Phase.COUNTDOWN, "it is still counting just before five seconds are up")
	rig.run(60)
	check(rig.server.phase == NetProto.Phase.PLAYING, "after five seconds the game is on")
	check(rig.server.sim.tick > 0 and rig.server.sim.tick < 60, "and only now does the match run (tick %d)" % rig.server.sim.tick)
	check(a.state == NetClient.State.PLAYING and b.state == NetClient.State.PLAYING, "both clients are playing")
	check(a.sim.order == rig.server.sim.order, "with the same roster")
	var p: PlayerState = rig.server.sim.players[a.my_id]
	check(p.alive and p.kills == 0 and p.deaths == 0, "everyone starts fresh")


func test_changing_your_mind_or_a_newcomer_stops_the_countdown() -> void:
	var rig := Rig.new(real_tuning(), real_weapons(), 1)
	rig.server.open_lobby()
	var a := rig.join("Ada")
	rig.run(30)
	a.set_ready(true)
	rig.run(20)
	check(rig.server.start(), "started")
	rig.run(60)
	a.set_ready(false)
	rig.run(20)
	check(rig.server.phase == NetProto.Phase.LOBBY, "un-readying sends everyone back to the lobby")
	check(a.lobby["phase"] == NetProto.Phase.LOBBY, "and the client is told")
	a.set_ready(true)
	rig.run(20)
	check(rig.server.start(), "started again")
	rig.run(60)
	var b := rig.join("Bo")
	rig.run(30)
	check(rig.server.phase == NetProto.Phase.LOBBY, "someone walking in stops the countdown too")
	check(not rig.server.start(), "and the host cannot start until they are ready")
	rig.server.start()
	rig.leave(1)
	rig.run(20)
	check(a.lobby["players"].size() == 2, "when they leave, the list shrinks (%d)" % a.lobby["players"].size())
	check(rig.server.start(), "and the host can start again")
	rig.server.cancel()
	check(rig.server.phase == NetProto.Phase.LOBBY, "the host can call the countdown off")
	check(b.state != NetClient.State.PLAYING, "nobody was let into a match that never began")


func test_a_host_alone_can_start_and_a_latecomer_walks_straight_in() -> void:
	var rig := Rig.new(real_tuning(), real_weapons(), 3)
	rig.server.open_lobby()
	check(rig.server.start(), "with nobody else there, the host may start")
	rig.run(5 * 60 + 5)
	check(rig.server.phase == NetProto.Phase.PLAYING, "and the game begins")
	var late := rig.join("Late")
	rig.run(60)
	check(late.state == NetClient.State.PLAYING, "someone who joins after the start is playing within a second")
	check(late.lobby.is_empty() or late.lobby["phase"] == NetProto.Phase.PLAYING, "without being shown a lobby")


# --- Meeting up across the internet ---------------------------------------------

## Stands in for the public message service: notice boards kept in memory.
class FakeService:
	extends RefCounted
	var kept: Dictionary = {}
	var boards: Array = []
	var online: bool = true
	var posts: int = 0


class FakeBoard:
	extends RefCounted
	var svc: FakeService
	var events: Array = []
	var listening: String = ""

	func _init(service: FakeService) -> void:
		svc = service
		svc.boards.append(self)

	func post(topic: String, text: String, keep: bool) -> void:
		if not svc.online:
			events.append(["post_failed", topic, "offline"])
			return
		svc.posts += 1
		if keep:
			svc.kept[topic] = text
		for b: FakeBoard in svc.boards:
			if b.listening == topic:
				b.events.append(["message", topic, text])
		events.append(["posted", topic])

	func ask(topic: String) -> void:
		events.append(["asked", topic, svc.kept.get(topic, "") if svc.online else "", svc.online])

	func listen(topic: String) -> void:
		listening = topic
		events.append(["listening", topic] if svc.online else ["error", "offline"])

	func take() -> Array:
		var out := events
		events = []
		return out

	func close() -> void:
		listening = ""


func test_game_codes_are_short_and_say_nothing_about_the_host() -> void:
	var code := RoomCode.make()
	check(code.length() == 6, "six characters: %s" % code)
	var legal := true
	for ch in code:
		if JoinCode.ALPHABET.find(ch) < 0:
			legal = false
	check(legal, "from the easy-to-read alphabet")
	check(RoomCode.make() != RoomCode.make() or RoomCode.make() != RoomCode.make(), "and random")
	check(RoomCode.pretty("K7M2QX") == "K7M-2QX", "shown in two groups")
	check(RoomCode.clean(" k7m-2qx ") == "K7M2QX" and RoomCode.clean("k7m 2qx") == "K7M2QX", "typed in lower case with a dash or spaces it is understood")
	check(RoomCode.clean("K7M2Q") == "" and RoomCode.clean("K7M2Q0") == "", "five characters or a zero are not a game code")
	var host_board := RoomCode.topic("K7M2QX", "host")
	check(host_board != RoomCode.topic("K7M2QX", "join"), "host and joiners write on different boards")
	check(not host_board.contains("K7M2QX") and host_board.length() <= 64, "the board name does not contain the code")
	var t := JoinCode.parse_target("k7m-2qx")
	check(t["ok"] and t.get("room", "") == "K7M2QX", "the join box recognises one")
	t = JoinCode.parse_target(JoinCode.encode("10.0.0.7"))
	check(t["ok"] and not t.has("room") and t["host"] == "10.0.0.7", "and still takes the longer address codes")


func test_notes_can_only_be_read_with_the_code() -> void:
	var sealed := RoomCode.seal("K7M2QX", {"jb": 1, "pub": ["203.0.113.5", 27815]})
	check(not sealed.contains("203"), "the address is not readable in what is sent")
	var back := RoomCode.open("K7M2QX", sealed)
	check(back.get("pub", []) == ["203.0.113.5", 27815.0] or back.get("pub", []) == ["203.0.113.5", 27815], "the right code opens it: %s" % str(back))
	check(RoomCode.open("K7M2QY", sealed).is_empty(), "another code does not")
	check(RoomCode.open("K7M2QX", "not a note at all").is_empty(), "rubbish is ignored")
	check(RoomCode.open("K7M2QX", "").is_empty(), "so is nothing")
	check(RoomCode.seal("K7M2QX", {"jb": 1}) != RoomCode.seal("K7M2QX", {"jb": 1}), "the same note never looks the same twice")


func test_host_and_joiner_find_each_other_through_the_meeting_point() -> void:
	var svc := FakeService.new()
	var host := HostMeet.new()
	host.start(FakeBoard.new(svc), {"ip": "203.0.113.5", "port": 27815}, [["192.168.1.20", 27815]])
	check(host.tick(0.016).is_empty() and host.state == HostMeet.State.OPEN, "the host's code is live")

	var joiner := JoinMeet.new()
	joiner.start(FakeBoard.new(svc), host.code, {"ip": "198.51.100.7", "port": 40123})
	joiner.tick()
	check(joiner.state == JoinMeet.State.FOUND, "the joiner found the game (%s)" % joiner.problem)
	check(joiner.candidates == [["203.0.113.5", 27815]], "and was told to try the host's public address: %s" % str(joiner.candidates))
	check(joiner.host_nat == "unknown" and not joiner.same_address, "it knows nothing yet about the host's kind of connection")
	check(host.tick(0.016).is_empty(), "the host aims at nobody until a joiner says it is ready")

	# The joiner's note is the starting gun for both sides.
	joiner.announce({"ip": "198.51.100.7", "port": 40123}, 0, 0)
	check(not joiner.echoed, "the joiner has not seen its own note yet")
	var fired: Array = host.tick(0.016)
	joiner.tick()
	check(fired == [["198.51.100.7", 40123]], "the host fires at where the joiner is coming from the moment it reads the note: %s" % str(fired))
	check(joiner.echoed, "and the joiner sees its own note come back, which is its cue to fire too")
	var shots := 0
	var seconds := 0.0
	var last_shot := 0.0
	while seconds < 8.0:
		seconds += 1.0 / 60.0
		var now: Array = host.tick(1.0 / 60.0)
		if not now.is_empty():
			shots += now.size()
			last_shot = seconds
	check(shots > 150 and shots < 200, "it keeps firing on every tick (%d packets)" % shots)
	check(last_shot > 2.6 and last_shot < 3.4, "for about three seconds, then stops (last at %.1f s)" % last_shot)
	check(svc.posts == 2, "all with one note each (%d)" % svc.posts)

	# A note may ask the host to hold back, so a later attempt can shift the timing.
	joiner.announce({"ip": "198.51.100.7", "port": 40777}, 1, 500)
	var early := 0
	for k in 24:  # 0.4 s
		early += host.tick(1.0 / 60.0).size()
	var later := 0
	for k in 24:
		later += host.tick(1.0 / 60.0).size()
	check(early == 0 and later > 10, "asked to wait half a second, the host does (%d packets early, %d after)" % [early, later])
	check(host.notes_seen == 2, "each attempt, from its own port, counts as a note (%d)" % host.notes_seen)

	# A copy of the game from before attempts were timed still gets its ten seconds of slower fire.
	var old_board := FakeBoard.new(svc)
	old_board.post(RoomCode.topic(host.code, "join"), RoomCode.seal(host.code, {"jb": 1, "pub": ["198.51.100.99", 41000]}), false)
	var old_shots := 0
	var old_last := 0.0
	seconds = 0.0
	while seconds < 14.0:
		seconds += 1.0 / 60.0
		for t: Array in host.tick(1.0 / 60.0):
			if t[1] == 41000:
				old_shots += 1
				old_last = seconds
	check(old_shots > 40 and old_shots < 60 and old_last > 9.0 and old_last < 11.0, "an older joiner is still served (%d packets, last at %.1f s)" % [old_shots, old_last])

	# A host that has examined its own connection passes the verdict on, so a failed joiner can name the side at fault.
	var picky := HostMeet.new()
	var elsewhere := FakeService.new()
	picky.start(FakeBoard.new(elsewhere), {"ip": "203.0.113.77", "port": 27815}, [], "", "changes")
	picky.tick(0.016)
	var unlucky := JoinMeet.new()
	unlucky.start(FakeBoard.new(elsewhere), picky.code, {"ip": "198.51.100.7", "port": 40123})
	unlucky.tick()
	check(unlucky.state == JoinMeet.State.FOUND and unlucky.host_nat == "changes", "the joiner learns that the host cannot be reached directly (%s)" % unlucky.host_nat)


func test_two_players_behind_one_router_are_pointed_at_the_local_address() -> void:
	var svc := FakeService.new()
	var host := HostMeet.new()
	host.start(FakeBoard.new(svc), {"ip": "203.0.113.5", "port": 27815}, [["192.168.1.20", 27815]])
	host.tick(0.016)
	var joiner := JoinMeet.new()
	joiner.start(FakeBoard.new(svc), host.code, {"ip": "203.0.113.5", "port": 51000})
	joiner.tick(0.016)
	check(joiner.candidates.size() == 2 and joiner.candidates[0] == ["192.168.1.20", 27815], "local address first: %s" % str(joiner.candidates))
	check(joiner.same_address, "and it knows the two share a public address")
	# A joiner who could not work out its own address tries both as well.
	var blind := JoinMeet.new()
	blind.start(FakeBoard.new(svc), host.code, {})
	blind.tick(0.016)
	check(blind.state == JoinMeet.State.FOUND and blind.candidates.size() == 2, "a joiner with no public address still gets both to try")


func test_joining_fails_with_a_reason() -> void:
	var svc := FakeService.new()
	var nobody := JoinMeet.new()
	nobody.start(FakeBoard.new(svc), "AAAAAA", {"ip": "198.51.100.7", "port": 40123})
	nobody.tick(0.016)
	check(nobody.state == JoinMeet.State.FAILED and nobody.problem.contains("No game was found"), "a code nobody is hosting: %s" % nobody.problem)

	var host := HostMeet.new()
	host.start(FakeBoard.new(svc), {"ip": "203.0.113.5", "port": 27815}, [])
	host.tick(0.016)
	var code := host.code
	host.close()
	var late := JoinMeet.new()
	late.start(FakeBoard.new(svc), code, {"ip": "198.51.100.7", "port": 40123})
	late.tick(0.016)
	check(late.state == JoinMeet.State.FAILED and late.problem.contains("has ended"), "a game that has closed: %s" % late.problem)

	# The service refusing a note mid-join stops the attempts with its own explanation.
	var refused_host := HostMeet.new()
	refused_host.start(FakeBoard.new(svc), {"ip": "203.0.113.5", "port": 27815}, [])
	refused_host.tick(0.016)
	var refused := JoinMeet.new()
	refused.start(FakeBoard.new(svc), refused_host.code, {"ip": "198.51.100.7", "port": 40123})
	refused.tick()
	check(refused.state == JoinMeet.State.FOUND, "found the game")
	svc.online = false
	refused.announce({"ip": "198.51.100.7", "port": 40123}, 0, 0)
	refused.tick()
	check(refused.state == JoinMeet.State.FAILED and refused.problem == "offline", "a note the meeting point will not take ends the join with its reason: %s" % refused.problem)

	var cut_off := JoinMeet.new()
	cut_off.start(FakeBoard.new(svc), code, {})
	cut_off.tick(0.016)
	check(cut_off.state == JoinMeet.State.FAILED and cut_off.problem.contains("Could not reach"), "no internet: %s" % cut_off.problem)


func test_a_host_that_starts_offline_recovers_when_the_connection_returns() -> void:
	var svc := FakeService.new()
	svc.online = false
	var board := FakeBoard.new(svc)
	var host := HostMeet.new()
	host.start(board, {}, [["192.168.1.20", 27815]])
	host.tick(0.016)
	check(host.state == HostMeet.State.FAILED and host.problem != "", "it says the code is not working yet")
	svc.online = true
	board.events.append(["listening", board.listening])  # the board reconnects by itself
	host.tick(0.016)
	host.tick(0.016)
	check(host.state == HostMeet.State.OPEN, "and pins its note as soon as it can")
	check(svc.kept.has(RoomCode.topic(host.code, "host")), "so the code now works")
	# A note that fails to go up while the listening connection is fine is simply tried again.
	var flaky := FakeService.new()
	var flaky_board := FakeBoard.new(flaky)
	var second := HostMeet.new()
	flaky_board.listen("warm-up")  # so "listening" is reported as it would be on a live line
	flaky.online = false
	second.start(flaky_board, {}, [["192.168.1.20", 27815]])
	flaky_board.events = [["listening", "x"], ["post_failed", "x", "timed out"]]
	second.tick(0.016)
	check(second.state == HostMeet.State.FAILED and second.problem == "timed out", "a note that did not go up is reported")
	flaky.online = true
	var waited := 0.0
	while waited < 5.0 and second.state != HostMeet.State.OPEN:
		waited += 0.1
		second.tick(0.1)
	check(second.state == HostMeet.State.OPEN and waited > 2.0, "and put up again a few seconds later without anyone asking (after %.1f s)" % waited)

	# Once it is up, a dropped connection does not take the code away again.
	board.events.append(["error", "the line dropped"])
	host.tick(0.016)
	check(host.state == HostMeet.State.OPEN and host.problem != "", "a later drop leaves the code showing, with a note that it is reconnecting")
	board.events.append(["listening", board.listening])
	host.tick(0.016)
	check(host.state == HostMeet.State.OPEN and host.problem == "", "and the note clears when the connection is back")


func test_stun_answers_are_read_correctly() -> void:
	var req := StunProbe.request()
	var bytes: PackedByteArray = req[0]
	check(bytes.size() == 20 and bytes[0] == 0 and bytes[1] == 1, "a request is a 20 byte binding request")
	# An answer saying "you are 203.0.113.5 port 51700", in the scrambled form servers use.
	var b := StreamPeerBuffer.new()
	b.big_endian = true
	b.put_u16(0x0101)
	b.put_u16(12)
	b.put_u32(StunProbe.MAGIC)
	b.put_data(req[1])
	b.put_u16(0x0020)
	b.put_u16(8)
	b.put_u16(0x0001)
	b.put_u16(51700 ^ (StunProbe.MAGIC >> 16))
	b.put_u32(((203 << 24) | (0 << 16) | (113 << 8) | 5) ^ StunProbe.MAGIC)
	var got := StunProbe.parse(b.data_array, req[1])
	check(got.get("ip", "") == "203.0.113.5" and got.get("port", 0) == 51700, "address and port come out right: %s" % str(got))
	check(StunProbe.parse(b.data_array, StunProbe.request()[1]).is_empty(), "an answer to someone else's question is ignored")
	check(StunProbe.parse(PackedByteArray([1, 2, 3]), req[1]).is_empty(), "so is a stray packet")


func test_trying_several_addresses_ends_with_exactly_one_connection() -> void:
	# Two places that both answer (as a host's local and public address can), and one that does not.
	var one := EnetLink.new()
	var two := EnetLink.new()
	check(one.host(27961, "127.0.0.1") == OK and two.host(27962, "127.0.0.1") == OK, "two hosts on this PC")
	var client := EnetLink.new()
	check(client.open_client("127.0.0.1", 27963) == OK, "a client on a port of its choosing")
	check(client.connect_many([["127.0.0.1", 27969], ["127.0.0.1", 27961], ["127.0.0.1", 27962]]) == OK, "trying three addresses")
	var opened := 0
	var closed := 0
	var peers_at_hosts := 0
	for i in 150:
		OS.delay_msec(10)
		for ev: Array in client.poll():
			if ev[0] == EnetLink.OPENED:
				opened += 1
			elif ev[0] == EnetLink.CLOSED:
				closed += 1
		for h: EnetLink in [one, two]:
			for ev: Array in h.poll():
				if ev[0] == EnetLink.OPENED:
					peers_at_hosts += 1
				elif ev[0] == EnetLink.CLOSED:
					peers_at_hosts -= 1
	check(opened == 1 and closed == 0, "the client reports one connection, no failures (%d opened, %d closed)" % [opened, closed])
	check(peers_at_hosts == 1, "and only one host is left holding it (%d)" % peers_at_hosts)
	client.close()
	one.close()
	two.close()


# --- Join codes ---------------------------------------------------------------

func test_join_codes_round_trip() -> void:
	var code := JoinCode.encode("192.168.1.42")
	check(code.length() == 9 and code[4] == "-", "the usual port gives two groups of four: %s" % code)
	var back := JoinCode.decode(code)
	check(back["ok"] and back["host"] == "192.168.1.42" and back["port"] == NetProto.DEFAULT_PORT, "and decodes to the same address")
	var long := JoinCode.encode("203.0.113.9", 31234)
	check(long.length() == 14, "another port gives three groups: %s" % long)
	back = JoinCode.decode(long.to_lower().replace("-", " "))
	check(back["ok"] and back["host"] == "203.0.113.9" and back["port"] == 31234, "typed in lower case with spaces it still works")
	var rng := RandomNumberGenerator.new()
	rng.seed = 9
	var all_ok := true
	for i in 500:
		var ip := "%d.%d.%d.%d" % [rng.randi_range(1, 255), rng.randi_range(0, 255), rng.randi_range(0, 255), rng.randi_range(0, 255)]
		var port := NetProto.DEFAULT_PORT if i % 2 == 0 else rng.randi_range(1024, 65535)
		var d := JoinCode.decode(JoinCode.encode(ip, port))
		if not d["ok"] or d["host"] != ip or d["port"] != port:
			all_ok = false
	check(all_ok, "500 random addresses survive the trip")
	check(JoinCode.encode("not an address") == "" and JoinCode.encode("1.2.3.999") == "", "nonsense gives no code")


func test_a_mistyped_code_is_caught() -> void:
	var code := JoinCode.encode("192.168.1.42").replace("-", "")
	var caught := 0
	var tried := 0
	for i in code.length():
		for ch in JoinCode.ALPHABET:
			if ch == code[i]:
				continue
			tried += 1
			var wrong := code.substr(0, i) + ch + code.substr(i + 1)
			if not JoinCode.decode(wrong)["ok"]:
				caught += 1
	check(caught == tried, "every single wrong character is caught (%d of %d)" % [caught, tried])
	check(not JoinCode.decode("ABCD")["ok"], "too short is refused")
	check(not JoinCode.decode("ABCD-EF0H")["ok"], "a zero is refused with a hint")
	check(str(JoinCode.decode("ABCD-EF0H")["error"]).contains("0, 1, I or O"), "and the hint says why")


func test_the_join_box_takes_codes_and_addresses() -> void:
	var t := JoinCode.parse_target("  " + JoinCode.encode("10.0.0.7") + " ")
	check(t["ok"] and t["host"] == "10.0.0.7", "a code")
	t = JoinCode.parse_target("example.tunnel.host:31234")
	check(t["ok"] and t["host"] == "example.tunnel.host" and t["port"] == 31234, "a host name with a port")
	t = JoinCode.parse_target("203.0.113.9")
	check(t["ok"] and t["host"] == "203.0.113.9" and t["port"] == NetProto.DEFAULT_PORT, "a bare address gets the usual port")
	t = JoinCode.parse_target("localhost")
	check(t["ok"] and t["host"] == "localhost", "localhost")
	check(not JoinCode.parse_target("")["ok"], "nothing typed")
	check(not JoinCode.parse_target("host:notaport")["ok"], "a bad port")

