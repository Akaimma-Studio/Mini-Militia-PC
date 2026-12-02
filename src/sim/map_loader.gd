class_name MapLoader
extends RefCounted
## Builds a World from a map file in data/maps. Adding a map is adding a file.
##
## File format (all positions in pixels, y grows downward):
##   bounds       [x, y, width, height]
##   polys        [[x0, y0, x1, y1, ...], ...]                 free-form solid rock
##   caves        [[x0, y0, ...], ...]                         hollows cut out of the rock
##   solids       [[x, y, w, h] or [x, y, w, h, "style"], ...] exact rectangles
##   backs        [[x0, y0, ...], ...]                         scenery behind, not solid
##   flags        [[x, y, "#rrggbb"], ...]                     scenery
##   props        [{kind, pos}, ...]                           scenery
##   spawns       [[x, y], ...]
##   pickups      [{kind, item, pos, respawn}, ...]
##   pads         [{pos, vel, size?, delay?}, ...]             launch pads
##   rings        [{pos, radius?, boost?, max_speed?, delay?}, ...]
##   teleporters  [{a, b, size?, delay?}, ...]                 paired doors
##   hazards      [{rect, kill?, damage?, interval?, kind?}, ...]
##   barrels      [{pos, health?, respawn?}, ...]
##   crates       [{pos, size?, health?, respawn?, style?} or {rect, ...}, ...]   style: crate, plank
##   platforms    [{from, to, size?, speed?, pause?, phase?, style?}, ...]  from/to are top-left corners;
##                style: deck, cart, airship
##   hints        [{kind: "down" or "up", pos}, ...]              where bots can change level
##   bots         how many practice bots suit the map
##
## Rock shapes are rounded and roughened on load (add "raw" as the first
## element of a shape to keep it exactly as written). Anything that stands on
## the ground (spawns, pickups, pads, barrels, crates, teleporter doors) only
## needs a rough height: it is dropped onto whatever is under it.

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
	w.suggested_bots = int(data.get("bots", 3))
	for k: Dictionary in data.get("hints", []):
		w.hints.append({"kind": str(k.get("kind", "down")), "pos": _vec(k["pos"])})
	var base_seed := hash(w.id) & 0x7fffffff

	for s: Array in data.get("solids", []):
		w.solids.append(Rect2(s[0], s[1], s[2], s[3]))
		w.solid_styles.append(str(s[4]) if s.size() > 4 else "")
	var index := 0
	for flat: Array in data.get("polys", []):
		index += 1
		w.polys.append(_shape(flat, base_seed + index * 7919))
	for flat: Array in data.get("caves", []):
		index += 1
		w.caves.append(_shape(flat, base_seed + index * 7919))
	for flat: Array in data.get("backs", []):
		w.backs.append(_points(flat))
	for f: Array in data.get("flags", []):
		w.flags.append({"pos": Vector2(f[0], f[1]), "color": Color(str(f[2])) if f.size() > 2 else Color.WHITE})
	w.seal_bounds()

	for p: Array in data.get("spawns", []):
		w.spawns.append(_on_ground(w, Vector2(p[0], p[1]), 16.0))
	for k: Dictionary in data.get("pickups", []):
		w.pickups.append({
			"kind": StringName(str(k.get("kind", "health"))),
			"item": StringName(str(k.get("item", ""))),
			"pos": _on_ground(w, _vec(k.get("pos", [0, 0])), 0.0),
			"respawn": float(k.get("respawn", 20.0)),
		})
	for k: Dictionary in data.get("props", []):
		var prop := k.duplicate()
		var at := _vec(k.get("pos", [0, 0]))
		prop["kind"] = str(k.get("kind", "bush"))
		prop["pos"] = _on_ground(w, at, 0.0) if bool(k.get("ground", true)) else at
		w.props.append(prop)
	_load_objects(w, data)
	return w


static func _load_objects(w: World, data: Dictionary) -> void:
	for k: Dictionary in data.get("pads", []):
		var size := _vec(k.get("size", [76, 18]))
		var at := _on_ground(w, _vec(k["pos"]), size.x * 0.5)
		w.pads.append({
			"rect": Rect2(at.x - size.x * 0.5, at.y - size.y, size.x, size.y),
			"vel": _vec(k.get("vel", [0, -1100])),
			"delay": float(k.get("delay", 0.5)),
		})
	for k: Dictionary in data.get("rings", []):
		w.rings.append({
			"pos": _vec(k["pos"]),
			"radius": float(k.get("radius", 52.0)),
			"boost": float(k.get("boost", 520.0)),
			"max_speed": float(k.get("max_speed", 1150.0)),
			"delay": float(k.get("delay", 0.6)),
		})
	for k: Dictionary in data.get("teleporters", []):
		var size := _vec(k.get("size", [46, 74]))
		w.teleporters.append({
			"a": _on_ground(w, _vec(k["a"]), size.x * 0.5),
			"b": _on_ground(w, _vec(k["b"]), size.x * 0.5),
			"size": size,
			"delay": float(k.get("delay", 1.2)),
		})
	for k: Dictionary in data.get("hazards", []):
		var r: Array = k["rect"]
		w.hazards.append({
			"rect": Rect2(r[0], r[1], r[2], r[3]),
			"kill": bool(k.get("kill", true)),
			"damage": float(k.get("damage", 20.0)),
			"interval": float(k.get("interval", 0.4)),
			"kind": str(k.get("kind", "lava")),
		})
	for k: Dictionary in data.get("barrels", []):
		w.barrels.append({
			"pos": _on_ground(w, _vec(k["pos"]), 12.0),
			"health": float(k.get("health", 30.0)),
			"respawn": float(k.get("respawn", 22.0)),
		})
	for k: Dictionary in data.get("crates", []):
		var rect: Rect2
		if k.has("rect"):
			# Placed exactly, not dropped to the ground: bridge planks and the like.
			var r: Array = k["rect"]
			rect = Rect2(r[0], r[1], r[2], r[3])
		else:
			var size := _vec(k.get("size", [52, 52]))
			var at := _on_ground(w, _vec(k["pos"]), size.x * 0.5)
			rect = Rect2(at.x - size.x * 0.5, at.y - size.y, size.x, size.y)
		w.crates.append({
			"rect": rect,
			"health": float(k.get("health", 70.0)),
			"respawn": float(k.get("respawn", 25.0)),
			"style": str(k.get("style", "crate")),
			"slot": w.add_dynamic(rect, rect),
		})
	for k: Dictionary in data.get("platforms", []):
		var size := _vec(k.get("size", [128, 22]))
		var from := _vec(k["from"])
		var to := _vec(k["to"])
		var sweep := Rect2(from, size).merge(Rect2(to, size))
		w.platforms.append({
			"from": from, "to": to, "size": size,
			"speed": float(k.get("speed", 150.0)),
			"pause": float(k.get("pause", 1.0)),
			"phase": int(k.get("phase", 0)),
			"style": str(k.get("style", "deck")),
			"slot": w.add_dynamic(Rect2(from, size), sweep),
		})


static func _vec(a: Variant) -> Vector2:
	var arr: Array = a
	return Vector2(arr[0], arr[1])


static func _points(flat: Array) -> PackedVector2Array:
	var out := PackedVector2Array()
	var i := 1 if (not flat.is_empty() and flat[0] is String) else 0
	while i + 1 < flat.size():
		out.append(Vector2(flat[i], flat[i + 1]))
		i += 2
	return out


static func _shape(flat: Array, shape_seed: int) -> PackedVector2Array:
	var pts := _points(flat)
	if not flat.is_empty() and flat[0] is String and str(flat[0]) == "raw":
		return pts
	return TerrainShaper.shape(pts, shape_seed)


## With a width, the point is where a body that wide comes to rest, which on
## a slope is higher than the ground under its middle.
static func _on_ground(w: World, hint: Vector2, half_w: float) -> Vector2:
	var g := INF
	if half_w > 0.0:
		g = w.first_top_between(hint.x, half_w, hint.y - 70.0, hint.y + 400.0)
	else:
		g = w.ground_below(Vector2(hint.x, hint.y - 70.0), 400.0)
	return Vector2(hint.x, g) if g != INF else hint
