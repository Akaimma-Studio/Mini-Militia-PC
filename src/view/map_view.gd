class_name MapView
extends Node2D
## Draws a World as outdoor terrain, built once into a single mesh.
##
## Rock shapes get an ink outline, a lit rim, a soil band, strata and embedded
## stones, with turf on every edge you can walk on. Caves are drawn as dark
## hollows inside the rock with dirt floors, stalactites and timber frames.
## Tall rectangles are rock, thin ones timber walkways, "fort" ones log walls.
## Everything is drawn from the same shapes the collision uses, and an edge is
## only drawn if it is still a real surface after the caves were cut, so what
## you see is what stops bullets.
##
## A second instance with `foreground` set draws only the grass and bushes
## that stand in front of the characters.

const OUTLINE := Color("231a1c")
const ROCK_TOP := Color("9a7a60")
const ROCK_LOW := Color("5e463d")
const ROCK_LINE := Color(0.16, 0.1, 0.1, 0.24)
const ROCK_LIGHT := Color(1.0, 0.93, 0.8, 0.10)
const STONE := Color("b39a84")
const STONE_DARK := Color("6d5549")
const SOIL := Color("6b4a33")
const BACK_TOP := Color("4d3b37")
const BACK_LOW := Color("2c2222")
const CAVE_FLOOR := Color("7d6248")
const GRASS := Color("5fb04c")
const GRASS_DARK := Color("3f8a3d")
const GRASS_LIGHT := Color("9ada5f")
const SHADE := Color(0.08, 0.05, 0.06, 0.42)
const WOOD_TOP := Color("dcb078")
const WOOD := Color("b98852")
const WOOD_LOW := Color("86603a")
const WOOD_SEAM := Color(0.2, 0.12, 0.08, 0.45)
const LOG := Color("8a6642")
const LOG_LOW := Color("5f442b")
const IRON := Color("3b3a44")
const NAIL := Color("4a3626")
const VOID := Color("2a1f22")
const STONEWORK := Color("aaa59b")
const STONEWORK_LOW := Color("77726b")
const LEAF := Color("3f8f4f")
const LEAF_LIGHT := Color("6fc061")
const ROPE := Color("c9a66b")
const FLOWERS: Array[Color] = [Color("ffe066"), Color("ff8fab"), Color("ffffff")]

## Rectangles up to this tall are timber walkways.
const THIN := 44.0
## How far turf stands above a walkable edge, and how far it reaches into the rock.
const TURF_UP := 6.0
const TURF_IN := 9.0
const INK := 6.0

var world: World
## Draw only what stands in front of the characters.
var foreground: bool = false
var _mesh: ArrayMesh


func _ready() -> void:
	if world == null:
		return
	var mb := MeshBuilder.new()
	if foreground:
		_build_foreground(mb)
		_mesh = mb.build()
		return

	var b := world.bounds
	var far := 4000.0
	# Everything outside the play area
	mb.rect(Rect2(b.position.x - far, b.position.y - far, far, b.size.y + far * 2.0), VOID)
	mb.rect(Rect2(b.end.x, b.position.y - far, far, b.size.y + far * 2.0), VOID)
	mb.rect(Rect2(b.position.x - far, b.end.y, b.size.x + far * 2.0, far), VOID)
	mb.rect(Rect2(b.position.x - far, b.position.y - far, b.size.x + far * 2.0, far), VOID)

	for back in world.backs:
		mb.polygon(back, BACK_TOP, BACK_LOW)

	# The part of each cave that actually lies inside rock.
	var hollows: Array[PackedVector2Array] = []
	for cave in world.caves:
		for poly in world.polys:
			for part in Geometry2D.intersect_polygons(cave, poly):
				if part.size() >= 3 and not Geometry2D.triangulate_polygon(part).is_empty():
					hollows.append(part)

	# Rock, then the hollows cut into it.
	for i in world.polys.size():
		_build_rock_shape(mb, world.polys[i], i)
	for i in hollows.size():
		mb.polygon(hollows[i], BACK_TOP, BACK_LOW)
	for i in hollows.size():
		_build_hollow_detail(mb, hollows[i], i)

	# Ink, light and soil along every edge that is still a real surface.
	for i in world.polys.size():
		_build_rock_edges(mb, world.polys[i])
	for part in hollows:
		_build_hollow_edges(mb, part)

	# Rectangles: rock blocks, timber and log walls.
	for i in world.map_solid_count:
		var r := world.solids[i]
		mb.rect(Rect2(r.position.x - 3.0, r.position.y - 3.0, r.size.x + 6.0, r.size.y + 6.0), OUTLINE)
	for i in world.map_solid_count:
		match _style(i):
			"rock":
				_build_rock(mb, world.solids[i], i)
			"timber":
				_build_timber(mb, world.solids[i], i)
			"fort":
				_build_fort(mb, world.solids[i], i)
			"stone":
				_build_stone(mb, world.solids[i], i)
	for p in world.props:
		match str(p["kind"]):
			"post":
				_build_post(mb, p["pos"], float(p.get("h", 120.0)))
			"tree":
				_build_tree(mb, p["pos"], float(p.get("h", 190.0)))
			"rope":
				_build_rope(mb, _pt(p["a"]), _pt(p["b"]), float(p.get("sag", 40.0)))
			"rail":
				_build_rail(mb, _pt(p["a"]), _pt(p["b"]))

	# Turf and the things growing in it go on last.
	for i in world.map_solid_count:
		if _style(i) == "rock" and not _is_covered(world.solids[i], i):
			var r := world.solids[i]
			var rng := RandomNumberGenerator.new()
			rng.seed = 5000 + i * 31
			var a := r.position
			var c := Vector2(r.end.x, r.position.y)
			_turf(mb, a, c, Vector2.UP, rng)
			_grow(mb, a, c, Vector2.UP, rng)
	for i in world.polys.size():
		_build_shape_turf(mb, world.polys[i], i)
	_mesh = mb.build()


func _draw() -> void:
	if _mesh != null:
		draw_mesh(_mesh, null)


func _style(i: int) -> String:
	var named := world.solid_styles[i] if i < world.solid_styles.size() else ""
	if named != "":
		return named
	return "timber" if world.solids[i].size.y <= THIN else "rock"


## True if the edge a->b of a rock shape is still a surface: rock just inside
## it, open space just outside. Caves and overlapping blocks can remove either.
func _is_surface(a: Vector2, b: Vector2, outward: Vector2) -> bool:
	var mid := (a + b) * 0.5
	return world.is_solid(mid - outward * 5.0) and not world.is_solid(mid + outward * 5.0)


# --- Rock --------------------------------------------------------------------

func _build_rock_shape(mb: MeshBuilder, poly: PackedVector2Array, index: int) -> void:
	if not mb.polygon(poly, ROCK_TOP, ROCK_LOW):
		push_error("Map shape %d could not be drawn; check that it does not cross itself." % index)
		return
	var rng := RandomNumberGenerator.new()
	rng.seed = 2000 + index * 91
	var box := _bounds_of(poly).intersection(world.bounds)

	# Strata: uneven cracks running across the rock, clipped to its outline.
	var y := box.position.y + rng.randf_range(30.0, 50.0)
	while y < box.end.y - 10.0:
		var xs := _scan(poly, y)
		var k := 0
		while k + 1 < xs.size():
			var x := xs[k] + 10.0
			var end := xs[k + 1] - 10.0
			var py := y
			while x < end:
				var nx := minf(end, x + rng.randf_range(50.0, 130.0))
				var ny := y + rng.randf_range(-3.0, 3.0)
				mb.line(Vector2(x, py), Vector2(nx, ny), 2.0, ROCK_LINE)
				x = nx
				py = ny
			k += 2
		y += rng.randf_range(40.0, 62.0)

	# Stones set into the rock, away from its edges.
	var count := int(box.get_area() / 20000.0)
	for i in count:
		var c := Vector2(rng.randf_range(box.position.x, box.end.x), rng.randf_range(box.position.y, box.end.y))
		var r := rng.randf_range(6.0, 15.0)
		var clear := r + 16.0
		if not (world.is_solid(c) and world.is_solid(c + Vector2(clear, 0.0)) and world.is_solid(c - Vector2(clear, 0.0))
				and world.is_solid(c + Vector2(0.0, clear)) and world.is_solid(c - Vector2(0.0, clear))):
			continue
		var squash := rng.randf_range(0.65, 0.95)
		var dark := rng.randf() < 0.4
		_stone(mb, c, r, squash, STONE_DARK if dark else STONE)


func _stone(mb: MeshBuilder, c: Vector2, r: float, squash: float, col: Color) -> void:
	_blob(mb, c, r + 2.0, squash, Color(OUTLINE, 0.55))
	_blob(mb, c, r, squash, col)
	_blob(mb, c + Vector2(-r * 0.25, -r * 0.25 * squash), r * 0.5, squash, col.lightened(0.22))


## An ellipse as a fan of triangles.
func _blob(mb: MeshBuilder, c: Vector2, r: float, squash: float, col: Color) -> void:
	var pts := PackedVector2Array()
	for s in 10:
		var a := TAU * float(s) / 10.0
		pts.append(c + Vector2(cos(a) * r, sin(a) * r * squash))
	for s in range(1, 9):
		mb.quad(pts[0], pts[s], pts[s + 1], pts[s + 1], col, col, col, col)


func _build_rock_edges(mb: MeshBuilder, poly: PackedVector2Array) -> void:
	var cut := _in_pieces(poly)
	var n_pts := cut.size()
	for i in n_pts:
		var a := cut[i]
		var c := cut[(i + 1) % n_pts]
		if a.distance_to(c) < 0.5:
			continue
		var n := _outward(poly, a, c)
		if not _is_surface(a, c, n):
			continue
		if n.y > 0.35:
			# Undersides fall into shadow.
			var dark := Color(0.0, 0.0, 0.0, 0.34)
			var none := Color(0.0, 0.0, 0.0, 0.0)
			mb.quad(a, c, c - n * 20.0, a - n * 20.0, dark, dark, none, none)
		else:
			# A lit rim just inside the outline gives the rock some body.
			var lit := Color(1.0, 0.95, 0.85, 0.20)
			var none := Color(1.0, 0.95, 0.85, 0.0)
			mb.quad(a, c, c - n * 22.0, a - n * 22.0, lit, lit, none, none)
		mb.line(a, c, INK, OUTLINE)
		mb.circle(a, INK * 0.5, OUTLINE, 8)
		mb.circle(c, INK * 0.5, OUTLINE, 8)


func _build_rock(mb: MeshBuilder, r: Rect2, index: int) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 1000 + index * 77
	var x := r.position.x
	var y := r.position.y
	var w := r.size.x
	var h := minf(r.size.y, world.bounds.end.y - r.position.y + 40.0)
	mb.rect_v(Rect2(x, y, w, h), ROCK_TOP, ROCK_LOW)
	var sy := y + rng.randf_range(34.0, 52.0)
	while sy < y + h - 14.0:
		var cx := x
		var cy := sy
		while cx < x + w:
			var nx := minf(x + w, cx + rng.randf_range(50.0, 130.0))
			var ny := sy + rng.randf_range(-3.0, 3.0)
			mb.line(Vector2(cx, cy), Vector2(nx, ny), 2.0, ROCK_LINE)
			cx = nx
			cy = ny
		sy += rng.randf_range(40.0, 62.0)
	for i in int(w * h / 14000.0) + 1:
		var c := Vector2(x + rng.randf_range(24.0, maxf(25.0, w - 24.0)), y + rng.randf_range(30.0, maxf(31.0, h - 24.0)))
		_stone(mb, c, rng.randf_range(6.0, 13.0), rng.randf_range(0.65, 0.95), STONE_DARK if rng.randf() < 0.4 else STONE)
	mb.quad(Vector2(x, y), Vector2(x + 14.0, y), Vector2(x + 14.0, y + h), Vector2(x, y + h),
			Color(1, 1, 1, 0.12), Color(1, 1, 1, 0.0), Color(1, 1, 1, 0.0), Color(1, 1, 1, 0.12))
	mb.quad(Vector2(x + w - 16.0, y), Vector2(x + w, y), Vector2(x + w, y + h), Vector2(x + w - 16.0, y + h),
			Color(0, 0, 0, 0.0), Color(0, 0, 0, 0.24), Color(0, 0, 0, 0.24), Color(0, 0, 0, 0.0))


# --- Caves -------------------------------------------------------------------

## Timber frames holding the roof up, wherever a hollow is tunnel-sized.
func _build_hollow_detail(mb: MeshBuilder, part: PackedVector2Array, index: int) -> void:
	var box := _bounds_of(part)
	var rng := RandomNumberGenerator.new()
	rng.seed = 3000 + index * 17
	var x := box.position.x + rng.randf_range(90.0, 150.0)
	while x < box.end.x - 70.0:
		var ys := _scan_v(part, x)
		if ys.size() >= 2:
			var top := ys[0]
			var bottom := ys[ys.size() - 1]
			if bottom - top > 90.0 and bottom - top < 320.0:
				var post := Color("4a3626")
				var lit := Color("6b4f36")
				mb.rect(Rect2(x - 44.0, top + 6.0, 12.0, bottom - top - 6.0), post)
				mb.rect(Rect2(x + 32.0, top + 6.0, 12.0, bottom - top - 6.0), post)
				mb.rect(Rect2(x - 44.0, top + 6.0, 4.0, bottom - top - 6.0), lit)
				mb.rect(Rect2(x + 32.0, top + 6.0, 4.0, bottom - top - 6.0), lit)
				mb.rect(Rect2(x - 54.0, top + 4.0, 108.0, 12.0), post)
				mb.rect(Rect2(x - 54.0, top + 4.0, 108.0, 4.0), lit)
		x += rng.randf_range(230.0, 320.0)


func _build_hollow_edges(mb: MeshBuilder, part: PackedVector2Array) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 4000 + part.size() * 13
	var cut := _in_pieces(part)
	var n_pts := cut.size()
	for i in n_pts:
		var a := cut[i]
		var c := cut[(i + 1) % n_pts]
		if a.distance_to(c) < 1.0:
			continue
		# `n` points out of the hollow, into the rock around it.
		var n := _outward(part, a, c)
		var mid := (a + c) * 0.5
		if not world.is_solid(mid + n * 5.0) or world.is_solid(mid - n * 5.0):
			continue  # a cave mouth, or where two hollows meet: no wall here
		# Darkness gathers along the walls.
		var dark := Color(0.0, 0.0, 0.0, 0.4)
		var none := Color(0.0, 0.0, 0.0, 0.0)
		mb.quad(a, c, c - n * 26.0, a - n * 26.0, dark, dark, none, none)
		if n.y > 0.6:
			# Floor: a strip of trodden dirt with a few pebbles.
			mb.quad(a, c, c + n * 7.0, a + n * 7.0, CAVE_FLOOR, CAVE_FLOOR, SOIL, SOIL)
			if rng.randf() < 0.35:
				_blob(mb, mid - n * 3.0, rng.randf_range(2.5, 4.5), 0.7, STONE)
		elif n.y < -0.6 and rng.randf() < 0.3:
			# Ceiling: the odd stalactite.
			var drop := rng.randf_range(10.0, 26.0)
			var half := rng.randf_range(4.0, 7.0)
			var t := (c - a).normalized()
			var tip := mid - n * drop
			mb.quad(mid - t * (half + 2.0), tip - n * 2.0, tip - n * 2.0, mid + t * (half + 2.0), OUTLINE, OUTLINE, OUTLINE, OUTLINE)
			mb.quad(mid - t * half, tip, tip, mid + t * half, ROCK_LOW, ROCK_LOW, ROCK_LOW, ROCK_LOW)
		mb.line(a, c, INK, OUTLINE)
		mb.circle(a, INK * 0.5, OUTLINE, 8)
		mb.circle(c, INK * 0.5, OUTLINE, 8)


# --- Turf and growth ---------------------------------------------------------

func _build_shape_turf(mb: MeshBuilder, poly: PackedVector2Array, index: int) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 7000 + index * 43
	var n_pts := poly.size()
	var walkable: Array[bool] = []
	var normals: Array[Vector2] = []
	for i in n_pts:
		var a := poly[i]
		var c := poly[(i + 1) % n_pts]
		var n := _outward(poly, a, c)
		normals.append(n)
		walkable.append(n.y < -0.6 and _is_surface(a, c, n))
	# Soil under the turf, so the ground has layers.
	for i in n_pts:
		if walkable[i]:
			var a := poly[i]
			var c := poly[(i + 1) % n_pts]
			var n := normals[i]
			mb.quad(a - n * TURF_IN, c - n * TURF_IN, c - n * 34.0, a - n * 34.0, SOIL, SOIL, Color(SOIL, 0.0), Color(SOIL, 0.0))
	# Round off the corners between neighbouring turf edges.
	for i in n_pts:
		if walkable[i] and walkable[(i + n_pts - 1) % n_pts]:
			mb.circle(poly[i], TURF_UP + 1.0, GRASS, 12)
	for i in n_pts:
		if walkable[i]:
			_turf(mb, poly[i], poly[(i + 1) % n_pts], normals[i], rng)
	for i in n_pts:
		if walkable[i]:
			_grow(mb, poly[i], poly[(i + 1) % n_pts], normals[i], rng)


## A strip of grass along an edge from a to b, standing out along `n`.
func _turf(mb: MeshBuilder, a: Vector2, b: Vector2, n: Vector2, rng: RandomNumberGenerator) -> void:
	var along := (b - a)
	var length := along.length()
	if length < 1.0:
		return
	var t := along / length
	var d := 5.0
	while d < length - 2.0:
		var rad := rng.randf_range(5.0, 8.0)
		mb.circle(a + t * d - n * (TURF_IN - 1.0), rad, GRASS_DARK, 10)
		d += rad * 1.5
	mb.quad(a + n * TURF_UP, b + n * TURF_UP, b - n * TURF_IN, a - n * TURF_IN, GRASS, GRASS, GRASS, GRASS)
	mb.quad(a + n * TURF_UP, b + n * TURF_UP, b + n * (TURF_UP - 3.0), a + n * (TURF_UP - 3.0),
			GRASS_LIGHT, GRASS_LIGHT, GRASS_LIGHT, GRASS_LIGHT)
	mb.line(a + n * (TURF_UP + 1.0), b + n * (TURF_UP + 1.0), 2.0, OUTLINE)
	d = rng.randf_range(4.0, 16.0)
	while d < length - 6.0:
		var root := a + t * d + n * (TURF_UP - 1.0)
		var tip := root + n * rng.randf_range(5.0, 10.0) + t * rng.randf_range(-3.0, 3.0)
		var col := GRASS_LIGHT if rng.randf() < 0.5 else GRASS
		mb.quad(root - t * 3.0, tip, tip, root + t * 3.0, col, col, col, col)
		if rng.randf() < 0.07:
			mb.circle(tip + n, 3.0, FLOWERS[rng.randi_range(0, FLOWERS.size() - 1)], 8)
		d += rng.randf_range(9.0, 26.0)


## Bushes, boulders, stumps and mushrooms scattered along a walkable edge.
func _grow(mb: MeshBuilder, a: Vector2, b: Vector2, n: Vector2, rng: RandomNumberGenerator) -> void:
	var length := a.distance_to(b)
	if length < 24.0:
		return
	var t := (b - a) / length
	var d := rng.randf_range(0.0, 60.0)
	while d < length - 10.0:
		var at := a + t * d + n * (TURF_UP - 2.0)
		var roll := rng.randf()
		if roll < 0.10:
			_bush(mb, at, n, rng, 1.0)
		elif roll < 0.15:
			_stone(mb, at + n * 5.0, rng.randf_range(7.0, 12.0), 0.75, STONE)
		elif roll < 0.18:
			# Stump
			mb.rect(Rect2(at.x - 9.0, at.y - 16.0, 18.0, 18.0), OUTLINE)
			mb.rect(Rect2(at.x - 7.0, at.y - 14.0, 14.0, 16.0), WOOD_LOW)
			_blob(mb, at + Vector2(0.0, -14.0), 8.0, 0.4, WOOD_TOP)
		elif roll < 0.23:
			# Mushroom
			mb.rect(Rect2(at.x - 2.0, at.y - 8.0, 4.0, 9.0), Color("f3ead7"))
			_blob(mb, at + Vector2(0.0, -9.0), 7.0, 0.6, OUTLINE)
			_blob(mb, at + Vector2(0.0, -9.5), 5.5, 0.6, Color("e85d4a"))
			mb.circle(at + Vector2(-2.0, -10.5), 1.3, Color.WHITE, 6)
		d += rng.randf_range(40.0, 110.0)


func _bush(mb: MeshBuilder, at: Vector2, n: Vector2, rng: RandomNumberGenerator, scale: float) -> void:
	var lumps: Array[Vector3] = []
	var x := -14.0 * scale
	for i in rng.randi_range(3, 4):
		var r := rng.randf_range(10.0, 16.0) * scale
		lumps.append(Vector3(x, r * 0.75, r))
		x += r * 0.9
	for l in lumps:
		mb.circle(at + Vector2(l.x, 0.0) + n * l.y, l.z + 3.0, OUTLINE, 14)
	for l in lumps:
		mb.circle(at + Vector2(l.x, 0.0) + n * l.y, l.z, GRASS_DARK, 14)
	for l in lumps:
		mb.circle(at + Vector2(l.x - l.z * 0.25, 0.0) + n * (l.y + l.z * 0.25), l.z * 0.55, GRASS, 12)
	if rng.randf() < 0.5:
		for i in 3:
			var l: Vector3 = lumps[rng.randi_range(0, lumps.size() - 1)]
			mb.circle(at + Vector2(l.x + rng.randf_range(-6.0, 6.0), 0.0) + n * (l.y + rng.randf_range(-4.0, 6.0)), 2.6, Color("e85d4a"), 6)


## Tall grass and the odd bush standing in front of the characters.
func _build_foreground(mb: MeshBuilder) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 8800
	for i in world.polys.size():
		var poly := world.polys[i]
		var n_pts := poly.size()
		for k in n_pts:
			var a := poly[k]
			var c := poly[(k + 1) % n_pts]
			var n := _outward(poly, a, c)
			if n.y < -0.6 and _is_surface(a, c, n):
				_front_growth(mb, a, c, n, rng)
	for i in world.map_solid_count:
		if _style(i) == "rock" and not _is_covered(world.solids[i], i):
			var r := world.solids[i]
			_front_growth(mb, r.position, Vector2(r.end.x, r.position.y), Vector2.UP, rng)


func _front_growth(mb: MeshBuilder, a: Vector2, b: Vector2, n: Vector2, rng: RandomNumberGenerator) -> void:
	var length := a.distance_to(b)
	var t := (b - a) / maxf(length, 0.001)
	var d := rng.randf_range(0.0, 200.0)
	while d < length:
		var at := a + t * d + n * 1.0
		if rng.randf() < 0.75:
			for blade in rng.randi_range(4, 7):
				var root := at + t * rng.randf_range(-12.0, 12.0)
				var tip := root + n * rng.randf_range(12.0, 22.0) + t * rng.randf_range(-6.0, 6.0)
				var col := GRASS_DARK if blade % 2 == 0 else GRASS
				mb.quad(root - t * 3.5, tip, tip, root + t * 3.5, col, col, col, col)
		else:
			_bush(mb, at, n, rng, 0.75)
		d += rng.randf_range(150.0, 320.0)


# --- Built things --------------------------------------------------------------

func _build_timber(mb: MeshBuilder, r: Rect2, index: int) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 9000 + index * 53
	var x := r.position.x
	var y := r.position.y
	var w := r.size.x
	var h := r.size.y
	mb.rect_v(r, WOOD, WOOD_LOW)
	mb.rect(Rect2(x, y, w, 6.0), WOOD_TOP)
	mb.rect(Rect2(x, y + h - 6.0, w, 6.0), Color(0, 0, 0, 0.18))
	var px := x + rng.randf_range(50.0, 80.0)
	while px < x + w - 20.0:
		mb.line(Vector2(px, y), Vector2(px, y + h), 2.0, WOOD_SEAM)
		mb.circle(Vector2(px - 7.0, y + 12.0), 2.0, NAIL, 8)
		mb.circle(Vector2(px + 7.0, y + 12.0), 2.0, NAIL, 8)
		px += rng.randf_range(58.0, 86.0)
	for i in int(w / 70.0):
		var gx := x + rng.randf_range(8.0, w - 40.0)
		var gy := y + rng.randf_range(12.0, h - 8.0)
		mb.line(Vector2(gx, gy), Vector2(gx + rng.randf_range(14.0, 30.0), gy), 1.5, WOOD_SEAM)
	mb.rect(Rect2(x, y, 6.0, h), WOOD_LOW)
	mb.rect(Rect2(x + w - 6.0, y, 6.0, h), WOOD_LOW)
	mb.rect(Rect2(x, y, w, 2.0), Color(1, 1, 1, 0.25))


## Log walls: stacked logs along the long side, bound with iron.
func _build_fort(mb: MeshBuilder, r: Rect2, _index: int) -> void:
	var x := r.position.x
	var y := r.position.y
	var w := r.size.x
	var h := r.size.y
	mb.rect_v(r, LOG, LOG_LOW)
	if w >= h:
		var ly := y + 12.0
		while ly < y + h - 2.0:
			mb.line(Vector2(x, ly), Vector2(x + w, ly), 2.0, WOOD_SEAM)
			ly += 12.0
		var bx := x + 30.0
		while bx < x + w - 10.0:
			mb.rect(Rect2(bx, y, 6.0, h), IRON)
			bx += 100.0
		mb.rect(Rect2(x, y, w, 3.0), Color(1, 1, 1, 0.2))
	else:
		var lx := x + 12.0
		while lx < x + w - 2.0:
			mb.line(Vector2(lx, y), Vector2(lx, y + h), 2.0, WOOD_SEAM)
			lx += 12.0
		var by := y + 26.0
		while by < y + h - 10.0:
			mb.rect(Rect2(x, by, w, 6.0), IRON)
			by += 84.0


## Old masonry: courses of blocks with staggered joints.
func _build_stone(mb: MeshBuilder, r: Rect2, index: int) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 6000 + index * 29
	mb.rect_v(r, STONEWORK, STONEWORK_LOW)
	var row := 0
	var y := r.position.y + 22.0
	while y < r.end.y - 4.0:
		mb.line(Vector2(r.position.x, y), Vector2(r.end.x, y), 2.0, Color(0, 0, 0, 0.3))
		y += 22.0
		row += 1
	y = r.position.y
	row = 0
	while y < r.end.y - 4.0:
		var x := r.position.x + (17.0 if row % 2 == 0 else 34.0)
		while x < r.end.x - 4.0:
			mb.line(Vector2(x, y), Vector2(x, minf(y + 22.0, r.end.y)), 2.0, Color(0, 0, 0, 0.3))
			x += 34.0
		y += 22.0
		row += 1
	mb.rect(Rect2(r.position.x, r.position.y, r.size.x, 4.0), Color(1, 1, 1, 0.25))
	# Moss creeping over the top course
	var mx := r.position.x + rng.randf_range(0.0, 14.0)
	while mx < r.end.x - 6.0:
		if rng.randf() < 0.55:
			mb.circle(Vector2(mx, r.position.y + 2.0), rng.randf_range(4.0, 7.0), GRASS_DARK, 8)
		mx += 14.0


## A leafy tree rooted at the ground point `at`. Scenery only.
func _build_tree(mb: MeshBuilder, at: Vector2, height: float) -> void:
	var trunk := height * 0.5
	mb.rect(Rect2(at.x - 11.0, at.y - trunk, 22.0, trunk + 4.0), OUTLINE)
	mb.rect_v(Rect2(at.x - 8.0, at.y - trunk, 16.0, trunk + 4.0), LOG, LOG_LOW)
	var top := at + Vector2(0.0, -trunk)
	var lumps: Array[Vector3] = [
		Vector3(-height * 0.26, -height * 0.12, height * 0.24), Vector3(height * 0.26, -height * 0.14, height * 0.24),
		Vector3(0.0, -height * 0.34, height * 0.28), Vector3(-height * 0.1, -height * 0.02, height * 0.2),
		Vector3(height * 0.12, -height * 0.04, height * 0.2),
	]
	for l in lumps:
		mb.circle(top + Vector2(l.x, l.y), l.z + 4.0, OUTLINE, 18)
	for l in lumps:
		mb.circle(top + Vector2(l.x, l.y), l.z, LEAF, 18)
	for l in lumps:
		mb.circle(top + Vector2(l.x - l.z * 0.22, l.y - l.z * 0.22), l.z * 0.55, LEAF_LIGHT, 14)


## A rope hanging between two points.
func _build_rope(mb: MeshBuilder, a: Vector2, b: Vector2, sag: float) -> void:
	var prev := a
	for s in range(1, 25):
		var u := float(s) / 24.0
		var cur := a.lerp(b, u) + Vector2(0.0, sin(u * PI) * sag)
		mb.line(prev, cur, 6.0, OUTLINE)
		prev = cur
	prev = a
	for s in range(1, 25):
		var u := float(s) / 24.0
		var cur := a.lerp(b, u) + Vector2(0.0, sin(u * PI) * sag)
		mb.line(prev, cur, 2.5, ROPE)
		prev = cur
	for end: Vector2 in [a, b]:
		mb.rect(Rect2(end.x - 7.0, end.y - 6.0, 14.0, 64.0), OUTLINE)
		mb.rect_v(Rect2(end.x - 4.5, end.y - 4.0, 9.0, 60.0), LOG, LOG_LOW)


## Cart track: two rails on sleepers.
func _build_rail(mb: MeshBuilder, a: Vector2, b: Vector2) -> void:
	var x := minf(a.x, b.x)
	var end := maxf(a.x, b.x)
	var sx := x + 10.0
	while sx < end:
		mb.rect(Rect2(sx, a.y + 20.0, 10.0, 7.0), WOOD_LOW)
		sx += 34.0
	mb.rect(Rect2(x, a.y + 17.0, end - x, 4.0), IRON)


func _pt(v: Variant) -> Vector2:
	if v is Vector2:
		return v
	var arr: Array = v
	return Vector2(arr[0], arr[1])


## A timber upright from the ground point `at`, drawn behind the characters.
func _build_post(mb: MeshBuilder, at: Vector2, height: float) -> void:
	mb.rect(Rect2(at.x - 8.0, at.y - height, 16.0, height), OUTLINE)
	mb.rect_v(Rect2(at.x - 5.5, at.y - height, 11.0, height), LOG, LOG_LOW)
	mb.rect(Rect2(at.x - 5.5, at.y - height, 3.0, height), Color(1, 1, 1, 0.15))


# --- Geometry helpers ----------------------------------------------------------

## The same outline with every edge broken into pieces of about 40 px.
func _in_pieces(poly: PackedVector2Array) -> PackedVector2Array:
	var out := PackedVector2Array()
	var n := poly.size()
	for i in n:
		var a := poly[i]
		var b := poly[(i + 1) % n]
		var steps := maxi(1, int(ceil(a.distance_to(b) / 40.0)))
		for s in steps:
			out.append(a.lerp(b, float(s) / float(steps)))
	return out


func _bounds_of(poly: PackedVector2Array) -> Rect2:
	var box := Rect2(poly[0], Vector2.ZERO)
	for p in poly:
		box = box.expand(p)
	return box


## Unit normal of the edge a->b that points out of the shape.
func _outward(poly: PackedVector2Array, a: Vector2, b: Vector2) -> Vector2:
	var n := (b - a).orthogonal().normalized()
	if Geometry2D.is_point_in_polygon((a + b) * 0.5 + n * 2.0, poly):
		n = -n
	return n


## X positions where a horizontal line crosses the shape, left to right.
func _scan(poly: PackedVector2Array, y: float) -> Array[float]:
	var xs: Array[float] = []
	for i in poly.size():
		var a := poly[i]
		var b := poly[(i + 1) % poly.size()]
		if (a.y <= y) != (b.y <= y):
			xs.append(a.x + (y - a.y) / (b.y - a.y) * (b.x - a.x))
	xs.sort()
	return xs


## Y positions where a vertical line crosses the shape, top to bottom.
func _scan_v(poly: PackedVector2Array, x: float) -> Array[float]:
	var ys: Array[float] = []
	for i in poly.size():
		var a := poly[i]
		var b := poly[(i + 1) % poly.size()]
		if (a.x <= x) != (b.x <= x):
			ys.append(a.y + (x - a.x) / (b.x - a.x) * (b.y - a.y))
	ys.sort()
	return ys


## True when another block rests on the whole top of this one (a wall hanging
## from a platform, for instance), so it should not grow grass.
func _is_covered(r: Rect2, index: int) -> bool:
	for j in world.map_solid_count:
		if j == index:
			continue
		var o := world.solids[j]
		if absf(o.end.y - r.position.y) < 1.0 and o.position.x <= r.position.x and o.end.x >= r.end.x:
			return true
	return false
