class_name MapView
extends Node2D
## Draws the solid geometry of a World as outdoor terrain: tall blocks become
## rock with a grassy top, thin ones become timber walkways. Everything stays
## within a few pixels of the collision rectangles, so what you see is what
## stops bullets. The whole map is built once into a single mesh.

const OUTLINE := Color("231a1c")
const ROCK_TOP := Color("8f725c")
const ROCK_LOW := Color("5e463d")
const ROCK_LINE := Color(0.16, 0.1, 0.1, 0.28)
const ROCK_LIGHT := Color(1.0, 0.93, 0.8, 0.10)
const GRASS := Color("5fb04c")
const GRASS_DARK := Color("3f8a3d")
const GRASS_LIGHT := Color("9ada5f")
const SHADE := Color(0.08, 0.05, 0.06, 0.42)
const WOOD_TOP := Color("dcb078")
const WOOD := Color("b98852")
const WOOD_LOW := Color("86603a")
const WOOD_SEAM := Color(0.2, 0.12, 0.08, 0.45)
const NAIL := Color("4a3626")
const VOID := Color("2a1f22")
const FLOWERS: Array[Color] = [Color("ffe066"), Color("ff8fab"), Color("ffffff")]

## Blocks up to this tall are timber walkways.
const THIN := 44.0
## How far the grass rises above the walkable edge, and hangs below it.
const CAP_UP := 6.0
const CAP_DOWN := 9.0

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

	for i in world.map_solid_count:
		var r := world.solids[i]
		mb.rect(Rect2(r.position.x - 3.0, r.position.y - 3.0, r.size.x + 6.0, r.size.y + 6.0), OUTLINE)
	# Rock first, so walkways and grass overlap it cleanly.
	for i in world.map_solid_count:
		if world.solids[i].size.y > THIN:
			_build_rock(mb, world.solids[i], i)
	for i in world.map_solid_count:
		if world.solids[i].size.y <= THIN:
			_build_timber(mb, world.solids[i], i)
	for i in world.map_solid_count:
		if world.solids[i].size.y > THIN and not _is_covered(world.solids[i], i):
			_build_grass(mb, world.solids[i], i)
	_mesh = mb.build()


func _draw() -> void:
	if _mesh != null:
		draw_mesh(_mesh, null)


func _build_rock(mb: MeshBuilder, r: Rect2, index: int) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 1000 + index * 77
	var x := r.position.x
	var y := r.position.y
	var w := r.size.x
	var h := r.size.y
	mb.rect_v(r, ROCK_TOP, ROCK_LOW)

	# Strata: slightly uneven horizontal cracks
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

	# A few lighter facets and darker pits
	var facets := int(w * h / 26000.0) + 1
	for i in facets:
		var c := Vector2(x + rng.randf_range(16.0, maxf(17.0, w - 16.0)), y + rng.randf_range(22.0, maxf(23.0, h - 12.0)))
		var s := rng.randf_range(8.0, 20.0)
		if c.x - s < x or c.x + s > x + w or c.y + s > y + h:
			continue
		var col := ROCK_LIGHT if rng.randf() < 0.6 else ROCK_LINE
		mb.quad(c + Vector2(-s, 0.0), c + Vector2(-s * 0.2, -s * 0.5), c + Vector2(s, -s * 0.1), c + Vector2(s * 0.3, s * 0.5), col, col, col, col)

	# Side shading so blocks read as volumes
	mb.quad(Vector2(x, y), Vector2(x + 10.0, y), Vector2(x + 10.0, y + h), Vector2(x, y + h),
			Color(1, 1, 1, 0.10), Color(1, 1, 1, 0.0), Color(1, 1, 1, 0.0), Color(1, 1, 1, 0.10))
	mb.quad(Vector2(x + w - 12.0, y), Vector2(x + w, y), Vector2(x + w, y + h), Vector2(x + w - 12.0, y + h),
			Color(0, 0, 0, 0.0), Color(0, 0, 0, 0.22), Color(0, 0, 0, 0.22), Color(0, 0, 0, 0.0))


func _build_grass(mb: MeshBuilder, r: Rect2, index: int) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 5000 + index * 31
	var x := r.position.x
	var y := r.position.y
	var w := r.size.x

	# Shadow under the overhang
	mb.rect_v(Rect2(x, y + CAP_DOWN, w, 14.0), SHADE, Color(SHADE, 0.0))
	# Scalloped fringe hanging over the rock face
	var fx := x + 5.0
	while fx < x + w - 2.0:
		var rad := rng.randf_range(5.0, 8.0)
		mb.circle(Vector2(minf(fx, x + w - rad), y + CAP_DOWN - 1.0), rad, GRASS_DARK, 10)
		fx += rad * 1.5
	# The turf itself
	mb.rect(Rect2(x - 2.0, y - CAP_UP, w + 4.0, CAP_UP + CAP_DOWN), GRASS)
	mb.rect(Rect2(x - 2.0, y - CAP_UP, w + 4.0, 3.0), GRASS_LIGHT)
	mb.line(Vector2(x - 2.0, y - CAP_UP - 1.0), Vector2(x + w + 2.0, y - CAP_UP - 1.0), 2.0, OUTLINE)
	# Blades and the odd flower
	var bx := x + rng.randf_range(4.0, 16.0)
	while bx < x + w - 6.0:
		var bh := rng.randf_range(5.0, 10.0)
		var tip := Vector2(bx + rng.randf_range(-3.0, 3.0), y - CAP_UP - bh)
		var col := GRASS_LIGHT if rng.randf() < 0.5 else GRASS
		mb.quad(Vector2(bx - 3.0, y - CAP_UP + 1.0), tip, tip, Vector2(bx + 3.0, y - CAP_UP + 1.0), col, col, col, col)
		if rng.randf() < 0.07:
			mb.circle(tip + Vector2(0.0, -1.0), 3.0, FLOWERS[rng.randi_range(0, FLOWERS.size() - 1)], 8)
		bx += rng.randf_range(9.0, 26.0)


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
	# Board ends and nails
	var px := x + rng.randf_range(50.0, 80.0)
	while px < x + w - 20.0:
		mb.line(Vector2(px, y), Vector2(px, y + h), 2.0, WOOD_SEAM)
		mb.circle(Vector2(px - 7.0, y + 12.0), 2.0, NAIL, 8)
		mb.circle(Vector2(px + 7.0, y + 12.0), 2.0, NAIL, 8)
		px += rng.randf_range(58.0, 86.0)
	# Grain
	for i in int(w / 70.0):
		var gx := x + rng.randf_range(8.0, w - 40.0)
		var gy := y + rng.randf_range(12.0, h - 8.0)
		mb.line(Vector2(gx, gy), Vector2(gx + rng.randf_range(14.0, 30.0), gy), 1.5, WOOD_SEAM)
	# End caps
	mb.rect(Rect2(x, y, 6.0, h), WOOD_LOW)
	mb.rect(Rect2(x + w - 6.0, y, 6.0, h), WOOD_LOW)
	mb.rect(Rect2(x, y, w, 2.0), Color(1, 1, 1, 0.25))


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
