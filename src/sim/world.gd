class_name World
extends RefCounted
## Collision geometry for one map, plus every query the simulation needs.
##
## Terrain comes in three kinds:
##  - `solids`: axis-aligned rectangles (walkways, walls, forts), kept exact.
##  - `polys` minus `caves`: free-form rock with slopes and tunnels. These are
##    sliced into narrow vertical columns of solid spans, exact in height and
##    COL_W wide.
##  - `dyn`: a small table of rectangles that can move or switch off during a
##    match (crates, moving platforms). The simulation owns their state; this
##    class only answers queries against wherever they currently are.
## Everything is indexed by x, so a query only looks at what is near it. Nothing
## outside this class walks the lists, which keeps movement cheap to re-run
## (needed for client prediction and server reconciliation).

const COL_W := 4.0
const BUCKET_W := 64.0

var id: String = ""
var name: String = ""
var theme: String = "highlands"
var bounds: Rect2 = Rect2(0, 0, 1000, 1000)
## Height of the main ground, where the backdrop scenery sits. 0 picks a default.
var horizon: float = 0.0

var solids: Array[Rect2] = []
## Optional drawing style per solid ("" picks one from its shape).
var solid_styles: Array[String] = []
## Solids [0, map_solid_count) come from the map file; the rest are boundary walls.
var map_solid_count: int = 0
## Free-form solid rock, each a simple polygon.
var polys: Array[PackedVector2Array] = []
## Hollows cut out of the rock: tunnels and rooms.
var caves: Array[PackedVector2Array] = []
## Scenery only: darker rock drawn behind everything.
var backs: Array[PackedVector2Array] = []
## Scenery only: each is {pos: Vector2, color: Color}.
var flags: Array[Dictionary] = []
## Scenery only: each is {kind: String, pos: Vector2}.
var props: Array[Dictionary] = []

## Feet positions.
var spawns: Array[Vector2] = []
## How many practice bots suit this map when none is asked for.
var suggested_bots: int = 3
## Places bots can use to change level when they cannot see their target:
## each is {kind: "down" or "up", pos: Vector2}.
var hints: Array[Dictionary] = []
## Each is {kind: StringName, item: StringName, pos: Vector2 (ground point), respawn: float}.
var pickups: Array[Dictionary] = []

# Interactive objects. These are definitions; their live state is in GameSim.
## {rect: Rect2, vel: Vector2, delay: float}
var pads: Array[Dictionary] = []
## {pos: Vector2, radius: float, boost: float, max_speed: float, delay: float}
var rings: Array[Dictionary] = []
## {a: Vector2, b: Vector2 (ground points), size: Vector2, delay: float}
var teleporters: Array[Dictionary] = []
## {rect: Rect2, kill: bool, damage: float, interval: float, kind: String}
var hazards: Array[Dictionary] = []
## {pos: Vector2 (ground point), health: float, respawn: float}
var barrels: Array[Dictionary] = []
## {rect: Rect2, health: float, respawn: float, slot: int, style: String}
var crates: Array[Dictionary] = []
## {from: Vector2, to: Vector2 (top-left corners), size: Vector2, speed: float, pause: float, phase: int, slot: int}
var platforms: Array[Dictionary] = []

## Dynamic solids: where each slot is now, and whether it is solid at all.
var dyn: Array[Rect2] = []
var dyn_on := PackedByteArray()

## Surface normal of the last segment_cast hit.
var last_normal: Vector2 = Vector2.ZERO
## Dynamic slot hit by the last segment_cast, or -1 for static terrain.
var last_dyn: int = -1
## Whether the last resolve_x / resolve_y call touched anything.
var last_hit: bool = false

var _bx0: float = 0.0
var _buckets: Array[PackedInt32Array] = []
var _dyn_buckets: Array[PackedInt32Array] = []
var _cx0: float = 0.0
## Per column: solid spans as y0, y1, y0, y1 ... sorted from the top down.
var _cols: Array[PackedFloat32Array] = []
var _col_normal: Vector2 = Vector2.ZERO


## Walls off the play area and builds the lookup tables. Call once after
## filling in bounds, solids, polys and caves.
func seal_bounds(thickness: float = 600.0) -> void:
	map_solid_count = solids.size()
	var b := bounds
	solids.append(Rect2(b.position.x - thickness, b.position.y - thickness, thickness, b.size.y + thickness * 2.0))
	solids.append(Rect2(b.end.x, b.position.y - thickness, thickness, b.size.y + thickness * 2.0))
	solids.append(Rect2(b.position.x - thickness, b.position.y - thickness, b.size.x + thickness * 2.0, thickness))
	solids.append(Rect2(b.position.x - thickness, b.end.y, b.size.x + thickness * 2.0, thickness))
	_build_index(thickness)


func _build_index(margin: float) -> void:
	_bx0 = bounds.position.x - margin - BUCKET_W
	var count := int(ceil((bounds.size.x + (margin + BUCKET_W) * 2.0) / BUCKET_W))
	_buckets.clear()
	_dyn_buckets.clear()
	for i in count:
		_buckets.append(PackedInt32Array())
		_dyn_buckets.append(PackedInt32Array())
	for i in solids.size():
		var r := solids[i]
		for b in range(_bucket(r.position.x), _bucket(r.end.x) + 1):
			_buckets[b].append(i)

	_cols.clear()
	if polys.is_empty():
		return
	_cx0 = bounds.position.x
	var ncols := int(ceil(bounds.size.x / COL_W))
	var raw: Array = []
	var cut: Array = []
	for c in ncols:
		raw.append([])
		cut.append([])
	for poly in polys:
		_slice_polygon(poly, raw)
	for cave in caves:
		_slice_polygon(cave, cut)
	for c in ncols:
		_cols.append(_subtract_spans(_merge_spans(raw[c]), _merge_spans(cut[c])))


## Adds a dynamic solid and returns its slot. `sweep` is every place it can
## ever be, so it only has to be indexed once. Call after seal_bounds.
func add_dynamic(rect: Rect2, sweep: Rect2) -> int:
	var slot := dyn.size()
	dyn.append(rect)
	dyn_on.append(1)
	for b in range(_bucket(sweep.position.x), _bucket(sweep.end.x) + 1):
		_dyn_buckets[b].append(slot)
	return slot


## Cuts a polygon into per-column spans by sampling the middle of each column.
func _slice_polygon(poly: PackedVector2Array, raw: Array) -> void:
	var n := poly.size()
	if n < 3:
		return
	var min_x := INF
	var max_x := -INF
	for p in poly:
		min_x = minf(min_x, p.x)
		max_x = maxf(max_x, p.x)
	var c0 := maxi(0, int(floor((min_x - _cx0) / COL_W)))
	var c1 := mini(raw.size() - 1, int(floor((max_x - _cx0) / COL_W)))
	for c in range(c0, c1 + 1):
		var x := _cx0 + (c + 0.5) * COL_W
		var ys: Array[float] = []
		for i in n:
			var a := poly[i]
			var b := poly[(i + 1) % n]
			if (a.x <= x) != (b.x <= x):
				ys.append(a.y + (x - a.x) / (b.x - a.x) * (b.y - a.y))
		ys.sort()
		var k := 0
		while k + 1 < ys.size():
			if ys[k + 1] - ys[k] > 0.01:
				raw[c].append(Vector2(ys[k], ys[k + 1]))
			k += 2


func _merge_spans(spans: Array) -> PackedFloat32Array:
	var out := PackedFloat32Array()
	if spans.is_empty():
		return out
	spans.sort_custom(func(a: Vector2, b: Vector2) -> bool: return a.x < b.x)
	var cur: Vector2 = spans[0]
	for i in range(1, spans.size()):
		var s: Vector2 = spans[i]
		if s.x <= cur.y:
			cur.y = maxf(cur.y, s.y)
		else:
			out.append(cur.x)
			out.append(cur.y)
			cur = s
	out.append(cur.x)
	out.append(cur.y)
	return out


## Removes the `cut` spans (both lists sorted and merged) from the solid ones.
func _subtract_spans(solid: PackedFloat32Array, cut: PackedFloat32Array) -> PackedFloat32Array:
	if cut.is_empty() or solid.is_empty():
		return solid
	var out := PackedFloat32Array()
	var k := 0
	while k < solid.size():
		var a := solid[k]
		var b := solid[k + 1]
		var j := 0
		while j < cut.size() and a < b:
			var c := cut[j]
			var d := cut[j + 1]
			j += 2
			if d <= a or c >= b:
				continue
			if c - a > 0.01:
				out.append(a)
				out.append(c)
			a = maxf(a, d)
		if b - a > 0.01:
			out.append(a)
			out.append(b)
		k += 2
	return out


func _bucket(x: float) -> int:
	return clampi(int(floor((x - _bx0) / BUCKET_W)), 0, _buckets.size() - 1)


# --- Area queries -------------------------------------------------------------

func box_blocked(box: Rect2) -> bool:
	var b0 := _bucket(box.position.x)
	var b1 := _bucket(box.end.x)
	for b in range(b0, b1 + 1):
		for i in _buckets[b]:
			if box.intersects(solids[i]):
				return true
	if not _cols.is_empty():
		var c0 := maxi(0, int(floor((box.position.x - _cx0) / COL_W)))
		var c1 := mini(_cols.size() - 1, int(ceil((box.end.x - _cx0) / COL_W)) - 1)
		var top := box.position.y
		var bot := box.end.y
		for c in range(c0, c1 + 1):
			var iv := _cols[c]
			var k := 0
			while k < iv.size():
				if iv[k] < bot and iv[k + 1] > top:
					return true
				k += 2
	if not dyn.is_empty():
		for b in range(b0, b1 + 1):
			for s in _dyn_buckets[b]:
				if dyn_on[s] != 0 and box.intersects(dyn[s]):
					return true
	return false


func is_solid(p: Vector2) -> bool:
	return box_blocked(Rect2(p.x - 0.01, p.y - 0.01, 0.02, 0.02))


## The highest surface among everything the box touches, or INF if it touches
## nothing. Used to decide whether an obstacle is low enough to step onto.
func step_top(box: Rect2) -> float:
	var best := INF
	var b0 := _bucket(box.position.x)
	var b1 := _bucket(box.end.x)
	for b in range(b0, b1 + 1):
		for i in _buckets[b]:
			var s := solids[i]
			if box.intersects(s) and s.position.y < best:
				best = s.position.y
	if not _cols.is_empty():
		var c0 := maxi(0, int(floor((box.position.x - _cx0) / COL_W)))
		var c1 := mini(_cols.size() - 1, int(ceil((box.end.x - _cx0) / COL_W)) - 1)
		var top := box.position.y
		var bot := box.end.y
		for c in range(c0, c1 + 1):
			var iv := _cols[c]
			var k := 0
			while k < iv.size():
				if iv[k] < bot and iv[k + 1] > top and iv[k] < best:
					best = iv[k]
				k += 2
	if not dyn.is_empty():
		for b in range(b0, b1 + 1):
			for s in _dyn_buckets[b]:
				if dyn_on[s] != 0 and box.intersects(dyn[s]) and dyn[s].position.y < best:
					best = dyn[s].position.y
	return best


## The lowest underside among everything the box touches, or -INF if it
## touches nothing. Used to slip under a small bump in a ceiling.
func step_bottom(box: Rect2) -> float:
	var best := -INF
	var b0 := _bucket(box.position.x)
	var b1 := _bucket(box.end.x)
	for b in range(b0, b1 + 1):
		for i in _buckets[b]:
			var s := solids[i]
			if box.intersects(s) and s.end.y > best:
				best = s.end.y
	if not _cols.is_empty():
		var c0 := maxi(0, int(floor((box.position.x - _cx0) / COL_W)))
		var c1 := mini(_cols.size() - 1, int(ceil((box.end.x - _cx0) / COL_W)) - 1)
		var top := box.position.y
		var bot := box.end.y
		for c in range(c0, c1 + 1):
			var iv := _cols[c]
			var k := 0
			while k < iv.size():
				if iv[k] < bot and iv[k + 1] > top and iv[k + 1] > best:
					best = iv[k + 1]
				k += 2
	if not dyn.is_empty():
		for b in range(b0, b1 + 1):
			for si in _dyn_buckets[b]:
				if dyn_on[si] != 0 and box.intersects(dyn[si]) and dyn[si].end.y > best:
					best = dyn[si].end.y
	return best


## Moves a body (centre y, half extents) to x = nx and pushes it back out of
## anything it ran into. Returns the corrected x; last_hit says if it was stopped.
func resolve_x(y: float, hw: float, hh: float, nx: float, going_right: bool) -> float:
	last_hit = false
	var top := y - hh
	var bot := y + hh
	var b0 := _bucket(nx - hw)
	var b1 := _bucket(nx + hw)
	for b in range(b0, b1 + 1):
		for i in _buckets[b]:
			var s := solids[i]
			if nx + hw > s.position.x and nx - hw < s.end.x and bot > s.position.y and top < s.end.y:
				nx = (s.position.x - hw) if going_right else (s.end.x + hw)
				last_hit = true
	if not _cols.is_empty():
		var c0 := maxi(0, int(floor((nx - hw - _cx0) / COL_W)))
		var c1 := mini(_cols.size() - 1, int(ceil((nx + hw - _cx0) / COL_W)) - 1)
		if going_right:
			for c in range(c0, c1 + 1):
				if _col_overlaps(c, top, bot):
					nx = minf(nx, _cx0 + c * COL_W - hw)
					last_hit = true
					break
		else:
			for c in range(c1, c0 - 1, -1):
				if _col_overlaps(c, top, bot):
					nx = maxf(nx, _cx0 + (c + 1) * COL_W + hw)
					last_hit = true
					break
	if not dyn.is_empty():
		for b in range(b0, b1 + 1):
			for si in _dyn_buckets[b]:
				if dyn_on[si] == 0:
					continue
				var d := dyn[si]
				if nx + hw > d.position.x and nx - hw < d.end.x and bot > d.position.y and top < d.end.y:
					nx = (d.position.x - hw) if going_right else (d.end.x + hw)
					last_hit = true
	return nx


## Moves a body (centre x, half extents) to y = ny and rests it on, or under,
## anything it ran into. Returns the corrected y; last_hit says if it was stopped.
func resolve_y(x: float, hw: float, hh: float, ny: float, going_down: bool) -> float:
	last_hit = false
	var left := x - hw
	var right := x + hw
	var b0 := _bucket(left)
	var b1 := _bucket(right)
	for b in range(b0, b1 + 1):
		for i in _buckets[b]:
			var s := solids[i]
			if right > s.position.x and left < s.end.x and ny + hh > s.position.y and ny - hh < s.end.y:
				ny = (s.position.y - hh) if going_down else (s.end.y + hh)
				last_hit = true
	if not _cols.is_empty():
		var c0 := maxi(0, int(floor((left - _cx0) / COL_W)))
		var c1 := mini(_cols.size() - 1, int(ceil((right - _cx0) / COL_W)) - 1)
		for c in range(c0, c1 + 1):
			var iv := _cols[c]
			var k := 0
			while k < iv.size():
				if iv[k] < ny + hh and iv[k + 1] > ny - hh:
					ny = (iv[k] - hh) if going_down else (iv[k + 1] + hh)
					last_hit = true
				k += 2
	if not dyn.is_empty():
		for b in range(b0, b1 + 1):
			for si in _dyn_buckets[b]:
				if dyn_on[si] == 0:
					continue
				var d := dyn[si]
				if right > d.position.x and left < d.end.x and ny + hh > d.position.y and ny - hh < d.end.y:
					ny = (d.position.y - hh) if going_down else (d.end.y + hh)
					last_hit = true
	return ny


## The highest surface under a body's width whose top lies between two
## heights, or INF. Used to keep feet on the ground when walking downhill.
func first_top_between(x: float, hw: float, y_from: float, y_to: float) -> float:
	var best := INF
	var left := x - hw
	var right := x + hw
	var b0 := _bucket(left)
	var b1 := _bucket(right)
	for b in range(b0, b1 + 1):
		for i in _buckets[b]:
			var s := solids[i]
			if right > s.position.x and left < s.end.x and s.position.y >= y_from and s.position.y <= y_to and s.position.y < best:
				best = s.position.y
	if not _cols.is_empty():
		var c0 := maxi(0, int(floor((left - _cx0) / COL_W)))
		var c1 := mini(_cols.size() - 1, int(ceil((right - _cx0) / COL_W)) - 1)
		for c in range(c0, c1 + 1):
			var iv := _cols[c]
			var k := 0
			while k < iv.size():
				if iv[k] >= y_from and iv[k] <= y_to and iv[k] < best:
					best = iv[k]
				k += 2
	if not dyn.is_empty():
		for b in range(b0, b1 + 1):
			for si in _dyn_buckets[b]:
				if dyn_on[si] == 0:
					continue
				var d := dyn[si]
				if right > d.position.x and left < d.end.x and d.position.y >= y_from and d.position.y <= y_to and d.position.y < best:
					best = d.position.y
	return best


## Y of the first surface found straight below a point, or INF.
func ground_below(p: Vector2, max_dist: float = 2000.0) -> float:
	var best := INF
	var bk := _bucket(p.x)
	for i in _buckets[bk]:
		var s := solids[i]
		if p.x >= s.position.x and p.x <= s.end.x and s.position.y >= p.y - 1.0:
			if s.position.y < best and s.position.y - p.y <= max_dist:
				best = s.position.y
	if not _cols.is_empty():
		var c := int(floor((p.x - _cx0) / COL_W))
		if c >= 0 and c < _cols.size():
			var iv := _cols[c]
			var k := 0
			while k < iv.size():
				if iv[k] >= p.y - 1.0 and iv[k] < best and iv[k] - p.y <= max_dist:
					best = iv[k]
				k += 2
	if not dyn.is_empty():
		for si in _dyn_buckets[bk]:
			if dyn_on[si] == 0:
				continue
			var d := dyn[si]
			if p.x >= d.position.x and p.x <= d.end.x and d.position.y >= p.y - 1.0:
				if d.position.y < best and d.position.y - p.y <= max_dist:
					best = d.position.y
	return best


func _col_overlaps(c: int, top: float, bot: float) -> bool:
	var iv := _cols[c]
	var k := 0
	while k < iv.size():
		if iv[k] < bot and iv[k + 1] > top:
			return true
		k += 2
	return false


# --- Rays ---------------------------------------------------------------------

## Earliest hit of the segment a->b against the terrain, as a fraction 0..1,
## or -1 when nothing is hit. Leaves the surface normal in last_normal and the
## dynamic slot that was hit (or -1) in last_dyn.
func segment_cast(a: Vector2, b: Vector2) -> float:
	var best := -1.0
	var best_rect := Rect2()
	last_dyn = -1
	var b0 := _bucket(minf(a.x, b.x))
	var b1 := _bucket(maxf(a.x, b.x))
	for bk in range(b0, b1 + 1):
		for i in _buckets[bk]:
			var t := segment_rect_t(a, b, solids[i])
			if t >= 0.0 and (best < 0.0 or t < best):
				best = t
				best_rect = solids[i]
	if best >= 0.0:
		last_normal = rect_normal_at(best_rect, a.lerp(b, best))
	if not _cols.is_empty():
		var tc := _cast_columns(a, b)
		if tc >= 0.0 and (best < 0.0 or tc < best):
			best = tc
			last_normal = _col_normal
	if not dyn.is_empty():
		for bk in range(b0, b1 + 1):
			for si in _dyn_buckets[bk]:
				if dyn_on[si] == 0:
					continue
				var td := segment_rect_t(a, b, dyn[si])
				if td >= 0.0 and (best < 0.0 or td < best):
					best = td
					last_dyn = si
					last_normal = rect_normal_at(dyn[si], a.lerp(b, td))
	return best


func line_clear(a: Vector2, b: Vector2) -> bool:
	return segment_cast(a, b) < 0.0


## Walks the columns the segment crosses, in order, and stops at the first hit.
func _cast_columns(a: Vector2, b: Vector2) -> float:
	var last := _cols.size() - 1
	var dx := b.x - a.x
	var dy := b.y - a.y
	var ca := clampi(int(floor((a.x - _cx0) / COL_W)), 0, last)
	var cb := clampi(int(floor((b.x - _cx0) / COL_W)), 0, last)
	var dir := 1 if cb >= ca else -1
	var flat := absf(dx) < 0.0001
	var c := ca
	while true:
		var iv := _cols[c]
		if not iv.is_empty():
			var xs := _cx0 + c * COL_W
			# Height range the segment covers while inside this column.
			var y_lo: float
			var y_hi: float
			if flat:
				y_lo = minf(a.y, b.y)
				y_hi = maxf(a.y, b.y)
			else:
				var ya := a.y + dy * clampf((xs - a.x) / dx, 0.0, 1.0)
				var yb := a.y + dy * clampf((xs + COL_W - a.x) / dx, 0.0, 1.0)
				y_lo = minf(ya, yb)
				y_hi = maxf(ya, yb)
			var hit_t := -1.0
			var hit_k := -1
			var k := 0
			while k < iv.size():
				if iv[k] <= y_hi and iv[k + 1] >= y_lo:
					var t := segment_rect_t(a, b, Rect2(xs, iv[k], COL_W, iv[k + 1] - iv[k]))
					if t >= 0.0 and (hit_t < 0.0 or t < hit_t):
						hit_t = t
						hit_k = k
				k += 2
			if hit_t >= 0.0:
				_col_normal = _slope_normal(c, iv[hit_k], iv[hit_k + 1], a.lerp(b, hit_t))
				return hit_t
		if c == cb:
			break
		c += dir
	return -1.0


## Columns are stair-stepped; this recovers the real slope of the surface from
## the neighbouring columns so bounces and sparks leave at the right angle.
func _slope_normal(c: int, y0: float, y1: float, p: Vector2) -> Vector2:
	var base := rect_normal_at(Rect2(_cx0 + c * COL_W, y0, COL_W, y1 - y0), p)
	var on_top := base == Vector2.UP or (base.y == 0.0 and p.y - y0 < 14.0)
	var on_bottom := not on_top and (base == Vector2.DOWN or (base.y == 0.0 and y1 - p.y < 14.0))
	if not on_top and not on_bottom:
		return base
	var edge := y0 if on_top else y1
	var yl := _edge_near(c - 3, edge, on_top)
	var yr := _edge_near(c + 3, edge, on_top)
	if yl == INF or yr == INF:
		return Vector2.UP if on_top else Vector2.DOWN
	var tangent := Vector2(6.0 * COL_W, yr - yl).normalized()
	var n := Vector2(tangent.y, -tangent.x)
	return n if on_top else -n


func _edge_near(c: int, y: float, top: bool) -> float:
	if c < 0 or c >= _cols.size():
		return INF
	var iv := _cols[c]
	var best := INF
	var best_d := 40.0
	var k := 0
	while k < iv.size():
		var e := iv[k] if top else iv[k + 1]
		var d := absf(e - y)
		if d < best_d:
			best_d = d
			best = e
		k += 2
	return best


## Slab test. Returns the entry fraction 0..1, or -1 for a miss.
static func segment_rect_t(a: Vector2, b: Vector2, r: Rect2) -> float:
	var tmin := 0.0
	var tmax := 1.0
	var dx := b.x - a.x
	if absf(dx) < 0.000001:
		if a.x < r.position.x or a.x > r.end.x:
			return -1.0
	else:
		var t1 := (r.position.x - a.x) / dx
		var t2 := (r.end.x - a.x) / dx
		if t1 > t2:
			var tmp := t1
			t1 = t2
			t2 = tmp
		tmin = maxf(tmin, t1)
		tmax = minf(tmax, t2)
		if tmin > tmax:
			return -1.0
	var dy := b.y - a.y
	if absf(dy) < 0.000001:
		if a.y < r.position.y or a.y > r.end.y:
			return -1.0
	else:
		var t3 := (r.position.y - a.y) / dy
		var t4 := (r.end.y - a.y) / dy
		if t3 > t4:
			var tmp2 := t3
			t3 = t4
			t4 = tmp2
		tmin = maxf(tmin, t3)
		tmax = minf(tmax, t4)
		if tmin > tmax:
			return -1.0
	return tmin


static func rect_normal_at(r: Rect2, p: Vector2) -> Vector2:
	var d_left := absf(p.x - r.position.x)
	var d_right := absf(p.x - r.end.x)
	var d_top := absf(p.y - r.position.y)
	var d_bottom := absf(p.y - r.end.y)
	var m := minf(minf(d_left, d_right), minf(d_top, d_bottom))
	if m == d_top:
		return Vector2.UP
	if m == d_bottom:
		return Vector2.DOWN
	if m == d_left:
		return Vector2.LEFT
	return Vector2.RIGHT
