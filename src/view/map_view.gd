class_name MapView
extends Node2D
## Draws a World as outdoor terrain. Free-form shapes are rock with turf on
## every walkable edge; tall rectangles are rock too, thin ones are timber
## walkways, and "fort" rectangles are log walls. Everything is drawn from the
## same shapes the collision uses, so what you see is what stops bullets.
## The whole map is built once into a single mesh.

const OUTLINE := Color("231a1c")
const ROCK_TOP := Color("8f725c")
const ROCK_LOW := Color("5e463d")
const ROCK_LINE := Color(0.16, 0.1, 0.1, 0.26)
const ROCK_LIGHT := Color(1.0, 0.93, 0.8, 0.10)
const BACK_TOP := Color("5a4741")
const BACK_LOW := Color("3a2d2c")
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
const FLOWERS: Array[Color] = [Color("ffe066"), Color("ff8fab"), Color("ffffff")]

## Rectangles up to this tall are timber walkways.
const THIN := 44.0
## How far turf stands above a walkable edge, and how far it reaches into the rock.
const TURF_UP := 6.0
const TURF_IN := 9.0

var world: World
var _mesh: ArrayMesh


func _ready() -> void:
	if world == null:
		return
	var mb := MeshBuilder.new()
	var b := world.bounds
	var far := 4000.0
	# Everything outside the play area
	mb.rect(Rect2(b.position.x - far, b.position.y - far, far, b.size.y + far * 2.0), VOID)
	mb.rect(Rect2(b.end.x, b.position.y - far, far, b.size.y + far * 2.0), VOID)
	mb.rect(Rect2(b.position.x - far, b.end.y, b.size.x + far * 2.0, far), VOID)
	mb.rect(Rect2(b.position.x - far, b.position.y - far, b.size.x + far * 2.0, far), VOID)

	# Scenery behind the terrain: cave interiors.
	for back in world.backs:
		mb.polygon(back, BACK_TOP, BACK_LOW)
		_props(mb, back)

	# Dark outlines first; the fills drawn over them leave a rim showing.
	for i in world.map_solid_count:
		var r := world.solids[i]
		mb.rect(Rect2(r.position.x - 3.0, r.position.y - 3.0, r.size.x + 6.0, r.size.y + 6.0), OUTLINE)
	for poly in world.polys:
		for i in poly.size():
			mb.line(poly[i], poly[(i + 1) % poly.size()], 7.0, OUTLINE)
			mb.circle(poly[i], 3.5, OUTLINE, 10)

	for i in world.polys.size():
		_build_rock_shape(mb, world.polys[i], i)
	for i in world.map_solid_count:
		if _style(i) == "rock":
			_build_rock(mb, world.solids[i], i)
	for i in world.map_solid_count:
		match _style(i):
			"timber":
				_build_timber(mb, world.solids[i], i)
			"fort":
				_build_fort(mb, world.solids[i], i)

	# Turf goes on last so it overlaps the rock below it.
	for i in world.map_solid_count:
		if _style(i) == "rock" and not _is_covered(world.solids[i], i):
			var r := world.solids[i]
			var rng := RandomNumberGenerator.new()
			rng.seed = 5000 + i * 31
			_turf(mb, r.position, Vector2(r.end.x, r.position.y), Vector2.UP, rng)
	for i in world.polys.size():
		_build_shape_turf(mb, world.polys[i], i)

	for f in world.flags:
		_build_flag(mb, f["pos"], f["color"])
	_mesh = mb.build()


func _draw() -> void:
	if _mesh != null:
		draw_mesh(_mesh, null)


func _style(i: int) -> String:
	var named := world.solid_styles[i] if i < world.solid_styles.size() else ""
	if named != "":
		return named
	return "timber" if world.solids[i].size.y <= THIN else "rock"


# --- Rock --------------------------------------------------------------------

func _build_rock_shape(mb: MeshBuilder, poly: PackedVector2Array, index: int) -> void:
	if not mb.polygon(poly, ROCK_TOP, ROCK_LOW):
		push_error("Map shape %d could not be drawn; check that it does not cross itself." % index)
		return
	var rng := RandomNumberGenerator.new()
	rng.seed = 2000 + index * 91
	var box := _bounds_of(poly)

	# Strata: uneven cracks running across the rock, clipped to its outline.
	var y := box.position.y + rng.randf_range(30.0, 50.0)
	while y < box.end.y - 10.0:
		var xs := _scan(poly, y)
		var k := 0
		while k + 1 < xs.size():
			var x := xs[k] + 8.0
			var end := xs[k + 1] - 8.0
			var py := y
			while x < end:
				var nx := minf(end, x + rng.randf_range(50.0, 130.0))
				var ny := y + rng.randf_range(-3.0, 3.0)
				mb.line(Vector2(x, py), Vector2(nx, ny), 2.0, ROCK_LINE)
				x = nx
				py = ny
			k += 2
		y += rng.randf_range(40.0, 62.0)

	# Undersides fall into shadow.
	for i in poly.size():
		var a := poly[i]
		var c := poly[(i + 1) % poly.size()]
		var n := _outward(poly, a, c)
		if n.y > 0.35:
			var dark := Color(0.0, 0.0, 0.0, 0.3)
			var none := Color(0.0, 0.0, 0.0, 0.0)
			mb.quad(a, c, c - n * 16.0, a - n * 16.0, dark, dark, none, none)


func _build_rock(mb: MeshBuilder, r: Rect2, index: int) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 1000 + index * 77
	var x := r.position.x
	var y := r.position.y
	var w := r.size.x
	var h := r.size.y
	mb.rect_v(r, ROCK_TOP, ROCK_LOW)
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
	var facets := int(w * h / 26000.0) + 1
	for i in facets:
		var c := Vector2(x + rng.randf_range(16.0, maxf(17.0, w - 16.0)), y + rng.randf_range(22.0, maxf(23.0, h - 12.0)))
		var s := rng.randf_range(8.0, 20.0)
		if c.x - s < x or c.x + s > x + w or c.y + s > y + h:
			continue
		var col := ROCK_LIGHT if rng.randf() < 0.6 else ROCK_LINE
		mb.quad(c + Vector2(-s, 0.0), c + Vector2(-s * 0.2, -s * 0.5), c + Vector2(s, -s * 0.1), c + Vector2(s * 0.3, s * 0.5), col, col, col, col)
	mb.quad(Vector2(x, y), Vector2(x + 10.0, y), Vector2(x + 10.0, y + h), Vector2(x, y + h),
			Color(1, 1, 1, 0.10), Color(1, 1, 1, 0.0), Color(1, 1, 1, 0.0), Color(1, 1, 1, 0.10))
	mb.quad(Vector2(x + w - 12.0, y), Vector2(x + w, y), Vector2(x + w, y + h), Vector2(x + w - 12.0, y + h),
			Color(0, 0, 0, 0.0), Color(0, 0, 0, 0.22), Color(0, 0, 0, 0.22), Color(0, 0, 0, 0.0))


# --- Turf --------------------------------------------------------------------

func _build_shape_turf(mb: MeshBuilder, poly: PackedVector2Array, index: int) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 7000 + index * 43
	var n_pts := poly.size()
	var walkable: Array[bool] = []
	var normals: Array[Vector2] = []
	for i in n_pts:
		var n := _outward(poly, poly[i], poly[(i + 1) % n_pts])
		normals.append(n)
		walkable.append(n.y < -0.6)
	# Round off the corners between neighbouring turf edges.
	for i in n_pts:
		if walkable[i] and walkable[(i + n_pts - 1) % n_pts]:
			mb.circle(poly[i], TURF_UP + 1.0, GRASS, 12)
	for i in n_pts:
		if walkable[i]:
			_turf(mb, poly[i], poly[(i + 1) % n_pts], normals[i], rng)


## A strip of grass along an edge from a to b, standing out along `n`.
func _turf(mb: MeshBuilder, a: Vector2, b: Vector2, n: Vector2, rng: RandomNumberGenerator) -> void:
	var along := (b - a)
	var length := along.length()
	if length < 1.0:
		return
	var t := along / length
	# Soft shadow and a ragged fringe on the rock side
	mb.quad(a - n * TURF_IN, b - n * TURF_IN, b - n * (TURF_IN + 14.0), a - n * (TURF_IN + 14.0),
			SHADE, SHADE, Color(SHADE, 0.0), Color(SHADE, 0.0))
	var d := 5.0
	while d < length - 2.0:
		var rad := rng.randf_range(5.0, 8.0)
		mb.circle(a + t * d - n * (TURF_IN - 1.0), rad, GRASS_DARK, 10)
		d += rad * 1.5
	# The turf itself, with a sunlit top
	mb.quad(a + n * TURF_UP, b + n * TURF_UP, b - n * TURF_IN, a - n * TURF_IN, GRASS, GRASS, GRASS, GRASS)
	mb.quad(a + n * TURF_UP, b + n * TURF_UP, b + n * (TURF_UP - 3.0), a + n * (TURF_UP - 3.0),
			GRASS_LIGHT, GRASS_LIGHT, GRASS_LIGHT, GRASS_LIGHT)
	mb.line(a + n * (TURF_UP + 1.0), b + n * (TURF_UP + 1.0), 2.0, OUTLINE)
	# Blades and the odd flower
	d = rng.randf_range(4.0, 16.0)
	while d < length - 6.0:
		var root := a + t * d + n * (TURF_UP - 1.0)
		var tip := root + n * rng.randf_range(5.0, 10.0) + t * rng.randf_range(-3.0, 3.0)
		var col := GRASS_LIGHT if rng.randf() < 0.5 else GRASS
		mb.quad(root - t * 3.0, tip, tip, root + t * 3.0, col, col, col, col)
		if rng.randf() < 0.07:
			mb.circle(tip + n, 3.0, FLOWERS[rng.randi_range(0, FLOWERS.size() - 1)], 8)
		d += rng.randf_range(9.0, 26.0)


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


func _build_flag(mb: MeshBuilder, at: Vector2, color: Color) -> void:
	var top := at + Vector2(0.0, -86.0)
	mb.line(at, top, 7.0, OUTLINE)
	mb.line(at, top, 3.0, Color("c9ccd6"))
	var a := top + Vector2(2.0, 2.0)
	var tip := a + Vector2(54.0, 15.0)
	var c := a + Vector2(0.0, 30.0)
	mb.quad(a + Vector2(-2.0, -3.0), tip + Vector2(6.0, 0.0), tip + Vector2(6.0, 0.0), c + Vector2(-2.0, 3.0), OUTLINE, OUTLINE, OUTLINE, OUTLINE)
	mb.quad(a, tip, tip, c, color, color, color.darkened(0.2), color.darkened(0.2))
	mb.circle(top, 4.5, OUTLINE, 10)
	mb.circle(top, 2.5, Color("e9c46a"), 10)


## Mine props inside a cave: a few upright timbers from floor to roof.
func _props(mb: MeshBuilder, back: PackedVector2Array) -> void:
	var box := _bounds_of(back)
	var x := box.position.x + 110.0
	while x < box.end.x - 60.0:
		var ys := _scan_v(back, x)
		if ys.size() >= 2:
			var col := Color(0.0, 0.0, 0.0, 0.22)
			mb.rect(Rect2(x - 7.0, ys[0], 14.0, ys[ys.size() - 1] - ys[0]), col)
			mb.rect(Rect2(x - 22.0, ys[0], 44.0, 10.0), col)
		x += 230.0


# --- Geometry helpers ----------------------------------------------------------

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
