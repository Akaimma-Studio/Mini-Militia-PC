class_name MeshBuilder
extends RefCounted
## Collects coloured triangles and turns them into one mesh. Used for scenery
## that never changes (sky, backdrop, map), so a whole layer is one draw call.

var _verts := PackedVector2Array()
var _colors := PackedColorArray()
var _indices := PackedInt32Array()


func is_empty() -> bool:
	return _indices.is_empty()


func quad(a: Vector2, b: Vector2, c: Vector2, d: Vector2, ca: Color, cb: Color, cc: Color, cd: Color) -> void:
	var i := _verts.size()
	_verts.append(a)
	_verts.append(b)
	_verts.append(c)
	_verts.append(d)
	_colors.append(ca)
	_colors.append(cb)
	_colors.append(cc)
	_colors.append(cd)
	_indices.append(i)
	_indices.append(i + 1)
	_indices.append(i + 2)
	_indices.append(i)
	_indices.append(i + 2)
	_indices.append(i + 3)


func rect(r: Rect2, color: Color) -> void:
	quad(r.position, Vector2(r.end.x, r.position.y), r.end, Vector2(r.position.x, r.end.y), color, color, color, color)


## A rectangle shaded from `top` to `bottom`.
func rect_v(r: Rect2, top: Color, bottom: Color) -> void:
	quad(r.position, Vector2(r.end.x, r.position.y), r.end, Vector2(r.position.x, r.end.y), top, top, bottom, bottom)


func line(a: Vector2, b: Vector2, width: float, color: Color) -> void:
	var d := b - a
	if d.length_squared() < 0.000001:
		return
	var n := Vector2(-d.y, d.x).normalized() * width * 0.5
	quad(a + n, b + n, b - n, a - n, color, color, color, color)


func circle(centre: Vector2, radius: float, color: Color, segments: int = 20) -> void:
	var i := _verts.size()
	_verts.append(centre)
	_colors.append(color)
	for s in segments:
		_verts.append(centre + Vector2.from_angle(TAU * float(s) / float(segments)) * radius)
		_colors.append(color)
	for s in segments:
		_indices.append(i)
		_indices.append(i + 1 + s)
		_indices.append(i + 1 + (s + 1) % segments)


## A disc whose colour fades from `inner` at the centre to `outer` at the rim.
func glow(centre: Vector2, radius: float, inner: Color, outer: Color, segments: int = 48) -> void:
	var i := _verts.size()
	_verts.append(centre)
	_colors.append(inner)
	for s in segments:
		_verts.append(centre + Vector2.from_angle(TAU * float(s) / float(segments)) * radius)
		_colors.append(outer)
	for s in segments:
		_indices.append(i)
		_indices.append(i + 1 + s)
		_indices.append(i + 1 + (s + 1) % segments)


## A filled simple polygon, shaded from `top` to `bottom` over its height.
## Returns false if the shape cannot be triangulated.
func polygon(points: PackedVector2Array, top: Color, bottom: Color) -> bool:
	var tris := Geometry2D.triangulate_polygon(points)
	if tris.is_empty():
		return false
	var y0 := INF
	var y1 := -INF
	for p in points:
		y0 = minf(y0, p.y)
		y1 = maxf(y1, p.y)
	var span := maxf(1.0, y1 - y0)
	var base := _verts.size()
	for p in points:
		_verts.append(p)
		_colors.append(top.lerp(bottom, (p.y - y0) / span))
	for i in tris:
		_indices.append(base + i)
	return true


func build() -> ArrayMesh:
	var mesh := ArrayMesh.new()
	if _indices.is_empty():
		return mesh
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = _verts
	arrays[Mesh.ARRAY_COLOR] = _colors
	arrays[Mesh.ARRAY_INDEX] = _indices
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return mesh
