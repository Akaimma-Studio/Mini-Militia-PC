class_name MapLoader
extends RefCounted
## Builds a World from a map file in data/maps. Adding a map is adding a file.

const MAP_DIR := "res://data/maps/"


static func path_for(map_id: String) -> String:
	return MAP_DIR + map_id + ".json"


static func load_map(map_id: String) -> World:
	return load_file(path_for(map_id))


static func load_file(path: String) -> World:
	var data: Variant = JsonUtil.read(path)
	if not (data is Dictionary):
		return null
	return from_dict(data)


static func from_dict(data: Dictionary) -> World:
	var w := World.new()
	w.id = str(data.get("id", ""))
	w.name = str(data.get("name", w.id))
	var b: Array = data.get("bounds", [0, 0, 1000, 1000])
	w.bounds = Rect2(b[0], b[1], b[2], b[3])
	for s: Array in data.get("solids", []):
		w.solids.append(Rect2(s[0], s[1], s[2], s[3]))
	for p: Array in data.get("spawns", []):
		w.spawns.append(Vector2(p[0], p[1]))
	for k: Dictionary in data.get("pickups", []):
		var at: Array = k.get("pos", [0, 0])
		w.pickups.append({
			"kind": StringName(str(k.get("kind", "health"))),
			"item": StringName(str(k.get("item", ""))),
			"pos": Vector2(at[0], at[1]),
			"respawn": float(k.get("respawn", 20.0)),
		})
	w.theme = str(data.get("theme", "highlands"))
	w.seal_bounds()
	return w
