class_name MapLoader
extends RefCounted
## Builds a World from a map file in data/maps. Adding a map is adding a file.
##
## File format (all positions in pixels, y grows downward):
##   bounds   [x, y, width, height]
##   solids   [[x, y, w, h] or [x, y, w, h, "style"], ...]   exact rectangles
##   polys    [[x0, y0, x1, y1, ...], ...]                    free-form solid rock
##   backs    [[x0, y0, x1, y1, ...], ...]                    scenery behind, not solid
##   flags    [[x, y, "#rrggbb"], ...]                        scenery
##   spawns   [[x, y], ...]      y is a hint; the point is dropped onto the ground
##   pickups  [{kind, item, pos, respawn}, ...]                same for pos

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
	w.theme = str(data.get("theme", "highlands"))
	var b: Array = data.get("bounds", [0, 0, 1000, 1000])
	w.bounds = Rect2(b[0], b[1], b[2], b[3])
	w.horizon = float(data.get("horizon", w.bounds.end.y - 130.0))
	for s: Array in data.get("solids", []):
		w.solids.append(Rect2(s[0], s[1], s[2], s[3]))
		w.solid_styles.append(str(s[4]) if s.size() > 4 else "")
	for flat: Array in data.get("polys", []):
		w.polys.append(_points(flat))
	for flat: Array in data.get("backs", []):
		w.backs.append(_points(flat))
	for f: Array in data.get("flags", []):
		w.flags.append({"pos": Vector2(f[0], f[1]), "color": Color(str(f[2])) if f.size() > 2 else Color.WHITE})
	w.seal_bounds()

	# Spawns and pickups are dropped onto whatever ground is under them, so a
	# map author only has to get them roughly right on a slope.
	for p: Array in data.get("spawns", []):
		w.spawns.append(_on_ground(w, Vector2(p[0], p[1]), 16.0))
	for k: Dictionary in data.get("pickups", []):
		var at: Array = k.get("pos", [0, 0])
		w.pickups.append({
			"kind": StringName(str(k.get("kind", "health"))),
			"item": StringName(str(k.get("item", ""))),
			"pos": _on_ground(w, Vector2(at[0], at[1]), 0.0),
			"respawn": float(k.get("respawn", 20.0)),
		})
	return w


static func _points(flat: Array) -> PackedVector2Array:
	var out := PackedVector2Array()
	var i := 0
	while i + 1 < flat.size():
		out.append(Vector2(flat[i], flat[i + 1]))
		i += 2
	return out


## With a width, the point is where a body that wide comes to rest, which on
## a slope is higher than the ground under its middle.
static func _on_ground(w: World, hint: Vector2, half_w: float) -> Vector2:
	var g := INF
	if half_w > 0.0:
		g = w.first_top_between(hint.x, half_w, hint.y - 70.0, hint.y + 400.0)
	else:
		g = w.ground_below(Vector2(hint.x, hint.y - 70.0), 400.0)
	return Vector2(hint.x, g) if g != INF else hint
