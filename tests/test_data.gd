extends TestSuite
## Checks that the data files are well formed and a map is actually playable.


func test_tuning_file_has_no_unknown_keys() -> void:
	var data: Variant = JsonUtil.read("res://data/tuning.json")
	check(data is Dictionary, "tuning.json should parse to an object")
	var unknown := JsonUtil.apply(Tuning.new(), data)
	check(unknown.is_empty(), "unknown keys in tuning.json: %s" % str(unknown))


func test_tuning_file_overrides_defaults() -> void:
	var t := Tuning.new()
	JsonUtil.apply(t, {"run_speed": 123.0, "tick_rate": 30})
	near(t.run_speed, 123.0, 0.0, "float override")
	check(t.tick_rate == 30, "int override")


func test_weapons_file_is_valid() -> void:
	var data: Variant = JsonUtil.read("res://data/weapons.json")
	check(data is Dictionary, "weapons.json should parse to an object")
	var db := real_weapons()
	check(db.has(&"rifle"), "the default weapon must exist")
	for key: String in data:
		if key.begins_with("_"):
			continue
		var unknown := JsonUtil.apply(WeaponDef.new(), data[key])
		check(unknown.is_empty(), "weapon '%s' has unknown keys: %s" % [key, str(unknown)])
		var def := db.get_def(StringName(key))
		check(def.fire_interval > 0.0, "%s: fire_interval must be positive" % key)
		check(def.mag_size > 0, "%s: mag_size must be positive" % key)
		check(def.projectile_speed > 0.0, "%s: projectile_speed must be positive" % key)


func test_every_map_is_playable() -> void:
	var t := real_tuning()
	var dir := DirAccess.open(MapLoader.MAP_DIR)
	check(dir != null, "maps folder should exist")
	if dir == null:
		return
	var count := 0
	for file in dir.get_files():
		if not file.ends_with(".json"):
			continue
		count += 1
		var w := MapLoader.load_file(MapLoader.MAP_DIR + file)
		check(w != null, "%s should load" % file)
		if w == null:
			continue
		check(w.spawns.size() >= 8, "%s: needs at least 8 spawns for 8 players, has %d" % [file, w.spawns.size()])
		for s in w.spawns:
			var body := Rect2(s.x - t.body_half_w, s.y - t.body_half_h * 2.0, t.body_half_w * 2.0, t.body_half_h * 2.0)
			check(w.bounds.encloses(body), "%s: spawn %s is outside the map" % [file, s])
			check(not w.box_blocked(body.grow(-0.01)), "%s: spawn %s is inside a solid" % [file, s])
			var below := Rect2(body.position + Vector2(0.0, 2.0), body.size)
			check(w.box_blocked(below), "%s: spawn %s is not standing on anything" % [file, s])
		for pk in w.pickups:
			var at: Vector2 = pk["pos"]
			check(absf(w.ground_below(at) - at.y) < 1.0, "%s: pickup %s at %s is not on the ground" % [file, pk["kind"], at])
			if pk["kind"] == &"weapon":
				var def := real_weapons().get_def(pk["item"])
				check(def != null and def.is_slot_weapon(), "%s: pickup names an unknown weapon: %s" % [file, pk["item"]])
	check(count >= 1, "at least one map file")


func test_spawn_loadout_exists() -> void:
	var t := real_tuning()
	var db := real_weapons()
	check(not t.spawn_weapons.is_empty(), "players need a starting weapon")
	var has_unlimited := false
	for w: String in t.spawn_weapons:
		var def := db.get_def(StringName(w))
		check(def != null and def.is_slot_weapon(), "spawn weapon %s must be a gun in weapons.json" % w)
		if def != null and def.reserve_ammo < 0:
			has_unlimited = true
	check(has_unlimited, "one spawn weapon should have unlimited spare ammo so nobody is left unarmed")
	check(db.get_def(&"grenade") != null and db.get_def(&"melee") != null, "grenade and melee entries are required")
