extends SceneTree
## Plays bot-only matches on a map and reports how they went: how people died,
## how much of the time was spent underground, and which objects got used.
##   tools/godot.sh --headless -s res://tools/bot_report.gd -- --map=burrow --seconds=60
## Useful after changing a map or the bots, because "the tests pass" does not
## say whether the bots actually fight.


func _init() -> void:
	var map_id := "burrow"
	var seconds := 60
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--map="):
			map_id = a.substr(6)
		elif a.begins_with("--seconds="):
			seconds = int(a.substr(10))
	var tuning := Tuning.load_file("res://data/tuning.json")
	var weapons := WeaponDB.load_file("res://data/weapons.json")
	for match_seed in [3, 11, 29]:
		var world := MapLoader.load_map(map_id)
		var sim := GameSim.new(tuning, weapons, world, match_seed)
		sim.kill_limit = 0
		var brains := {}
		for id in [1, 2, 3, 4, 5, 6]:
			sim.add_player(id, "bot%d" % id, true)
			brains[id] = BotBrain.new(id, 0.5)
		var by_weapon := {}
		var used := {}
		var underground := 0
		var alive_ticks := 0
		var self_inflicted := 0
		for i in seconds * tuning.tick_rate:
			var inputs := {}
			for id: int in brains:
				inputs[id] = brains[id].think(sim, sim.players[id])
			sim.step(inputs)
			for e in sim.events:
				var type: StringName = e["type"]
				if type == &"died":
					by_weapon[e["weapon"]] = int(by_weapon.get(e["weapon"], 0)) + 1
					if e["by"] == e["id"]:
						self_inflicted += 1
				elif type in [&"pad", &"ring", &"teleport", &"barrel_lit", &"object_destroyed", &"pickup"]:
					used[type] = int(used.get(type, 0)) + 1
			for id: int in sim.order:
				var p: PlayerState = sim.players[id]
				if not p.alive:
					continue
				alive_ticks += 1
				for cave in world.caves:
					if Geometry2D.is_point_in_polygon(p.pos, cave):
						underground += 1
						break
		var total := 0
		for k: StringName in by_weapon:
			total += int(by_weapon[k])
		print("%s seed %d: %d deaths in %d s (%d self-inflicted) %s" % [map_id, match_seed, total, seconds, self_inflicted, str(by_weapon)])
		print("    underground %.0f%% of the time; used: %s" % [100.0 * underground / maxf(1.0, alive_ticks), str(used)])
	quit()
