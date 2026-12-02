class_name World
extends RefCounted
## Static collision geometry for one map, plus the queries the simulation needs.
## Solids are axis-aligned rectangles, which keeps movement cheap to re-simulate
## (needed for client prediction and server reconciliation).

var id: String = ""
var name: String = ""
var theme: String = "highlands"
var bounds: Rect2 = Rect2(0, 0, 1000, 1000)
var solids: Array[Rect2] = []
## Solids [0, map_solid_count) come from the map file; the rest are boundary walls.
var map_solid_count: int = 0
## Feet positions.
var spawns: Array[Vector2] = []
## Each is {kind: StringName, item: StringName, pos: Vector2 (ground point), respawn: float}.
## kind is weapon, health, armor, boost or grenades; item is the weapon id for weapons.
var pickups: Array[Dictionary] = []

var last_normal: Vector2 = Vector2.ZERO


func seal_bounds(thickness: float = 600.0) -> void:
	map_solid_count = solids.size()
	var b := bounds
	solids.append(Rect2(b.position.x - thickness, b.position.y - thickness, thickness, b.size.y + thickness * 2.0))
	solids.append(Rect2(b.end.x, b.position.y - thickness, thickness, b.size.y + thickness * 2.0))
	solids.append(Rect2(b.position.x - thickness, b.position.y - thickness, b.size.x + thickness * 2.0, thickness))
	solids.append(Rect2(b.position.x - thickness, b.end.y, b.size.x + thickness * 2.0, thickness))


func box_blocked(box: Rect2) -> bool:
	for s in solids:
		if box.intersects(s):
			return true
	return false


## Earliest hit of the segment a->b against any solid, as a fraction 0..1,
## or -1 when nothing is hit. The surface normal is left in last_normal.
func segment_cast(a: Vector2, b: Vector2) -> float:
	var best := -1.0
	var best_rect := Rect2()
	for s in solids:
		var t := segment_rect_t(a, b, s)
		if t >= 0.0 and (best < 0.0 or t < best):
			best = t
			best_rect = s
	if best >= 0.0:
		last_normal = rect_normal_at(best_rect, a.lerp(b, best))
	return best


func line_clear(a: Vector2, b: Vector2) -> bool:
	for s in solids:
		if segment_rect_t(a, b, s) >= 0.0:
			return false
	return true


## Y of the first solid top found straight below a point, or INF.
func ground_below(p: Vector2, max_dist: float = 2000.0) -> float:
	var best := INF
	for s in solids:
		if p.x >= s.position.x and p.x <= s.end.x and s.position.y >= p.y - 1.0:
			if s.position.y < best and s.position.y - p.y <= max_dist:
				best = s.position.y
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
