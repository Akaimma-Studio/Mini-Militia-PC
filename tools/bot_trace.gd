extends SceneTree
## Prints where every bot is, and what it is trying to do, every few seconds.
## For finding out why bots are not fighting on a map.
##   tools/godot.sh --headless -s res://tools/bot_trace.gd -- --map=burrow --seed=11 --seconds=60


func _init() -> void:
	var map_id := "burrow"
	var seconds := 60
	var match_seed := 11
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--map="):
			map_id = a.substr(6)
		elif a.begins_with("--seconds="):
			seconds = int(a.substr(10))
		elif a.begins_with("--seed="):
			match_seed = int(a.substr(7))
	var tuning := Tuning.load_file("res://data/tuning.json")
	var world := MapLoader.load_map(map_id)
	var sim := GameSim.new(tuning, WeaponDB.load_file("res://data/weapons.json"), world, match_seed)
	sim.kill_limit = 0
	var brains := {}
	for id in [1, 2, 3, 4, 5, 6]:
		sim.add_player(id, "bot%d" % id, true)
		brains[id] = BotBrain.new(id, 0.5)
	var moved := {}
	var last := {}
	for id in sim.order:
		moved[id] = 0.0
		last[id] = sim.players[id].pos
	for i in seconds * tuning.tick_rate:
		var inputs := {}
		for id: int in brains:
			inputs[id] = brains[id].think(sim, sim.players[id])
		sim.step(inputs)
		for id: int in sim.order:
			var p: PlayerState = sim.players[id]
			moved[id] += p.pos.distance_to(last[id])
			last[id] = p.pos
		if (i + 1) % (10 * tuning.tick_rate) == 0:
			print("t=%ds" % ((i + 1) / tuning.tick_rate))
			for id: int in sim.order:
				var p: PlayerState = sim.players[id]
				var brain: BotBrain = brains[id]
				var f: InputFrame = inputs[id]
				var route := "none"
				if brain._route >= 0:
					route = "%s@%s" % [world.hints[brain._route]["kind"], world.hints[brain._route]["pos"]]
				print("  %s at %s  moved %5.0f px  ground=%s move=%+.0f jet=%s crouch=%s  lost=%.1fs route=%s danger=%s/%s K%d D%d" % [
					p.name, p.pos.round(), moved[id], p.on_ground, f.move_x, f.jet, f.crouch, brain._lost, route,
					brain._danger_ahead, brain._danger_below, p.kills, p.deaths])
				moved[id] = 0.0
	quit()
