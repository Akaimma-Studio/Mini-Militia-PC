class_name TestSuite
extends RefCounted
## Base class for test files: assertions plus helpers to build small worlds.

var current_failures: Array[String] = []


func check(cond: bool, message: String) -> void:
	if not cond:
		current_failures.append(message)


func near(actual: float, expected: float, tolerance: float, what: String) -> void:
	if absf(actual - expected) > tolerance:
		current_failures.append("%s: expected %.3f +/- %.3f, got %.3f" % [what, expected, tolerance, actual])


## A flat box room: floor top at y=1000, walls at x=0 and x=2000, ceiling at y=0.
func flat_world(extra_solids: Array[Rect2] = []) -> World:
	var w := World.new()
	w.bounds = Rect2(0, 0, 2000, 1000)
	for s in extra_solids:
		w.solids.append(s)
	w.spawns = [Vector2(300, 1000), Vector2(1700, 1000)]
	w.seal_bounds()
	return w


func real_tuning() -> Tuning:
	return Tuning.load_file("res://data/tuning.json")


func real_weapons() -> WeaponDB:
	return WeaponDB.load_file("res://data/weapons.json")


func make_sim(world: World = null, tuning: Tuning = null) -> GameSim:
	if world == null:
		world = flat_world()
	if tuning == null:
		tuning = real_tuning()
	var sim := GameSim.new(tuning, real_weapons(), world, 12345)
	# Most tests want one known automatic weapon and no round ending under them.
	sim.loadout = [&"rifle"]
	sim.kill_limit = 0
	return sim


## Adds a player standing on the floor at x, with spawn protection cleared.
func place(sim: GameSim, id: int, x: float, y_feet: float = 1000.0) -> PlayerState:
	var p := sim.add_player(id, "p%d" % id)
	p.pos = Vector2(x, y_feet - sim.tuning.body_half_h)
	p.vel = Vector2.ZERO
	p.on_ground = true
	p.protect_left = 0.0
	return p


## Replaces the inventory of a player; the first weapon is drawn.
func arm(sim: GameSim, p: PlayerState, ids: Array[StringName]) -> void:
	WeaponSystem.give_loadout(p, ids, sim.weapons)


func run(sim: GameSim, ticks: int, inputs: Dictionary = {}) -> void:
	for i in ticks:
		sim.step(inputs)


func seconds(sim: GameSim, s: float) -> int:
	return int(round(s * sim.tuning.tick_rate))


func count_events(sim: GameSim, type: StringName) -> int:
	var n := 0
	for e in sim.events:
		if e["type"] == type:
			n += 1
	return n
