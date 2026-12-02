class_name TerrainShaper
extends RefCounted
## Turns the straight-edged shapes a map author writes into lumpy, natural
## looking rock: corners are rounded off, then every edge is broken into short
## pieces that are nudged in and out a little.
##
## The result depends only on the input points and the seed, so a server and
## its clients build identical terrain. Collision and drawing both use the
## shaped points.

const SPACING := 40.0
const AMPLITUDE := 7.0


static func shape(points: PackedVector2Array, shape_seed: int, amplitude: float = AMPLITUDE) -> PackedVector2Array:
	if points.size() < 3:
		return points
	var rounded := _round_corners(points)
	var rng := RandomNumberGenerator.new()
	rng.seed = shape_seed
	var out := PackedVector2Array()
	var n := rounded.size()
	var prev := rng.randf_range(-1.0, 1.0)
	for i in n:
		var a := rounded[i]
		var b := rounded[(i + 1) % n]
		var length := a.distance_to(b)
		if length < 0.5:
			continue
		var normal := (b - a).orthogonal().normalized()
		var pieces := maxi(1, int(round(length / SPACING)))
		for s in pieces:
			# Averaging neighbouring values keeps the bumps gentle enough to walk on.
			var r := rng.randf_range(-1.0, 1.0)
			var offset := (r + prev) * 0.5 * amplitude
			prev = r
			out.append(a.lerp(b, float(s) / float(pieces)) + normal * offset)
	return out


## One pass of corner cutting: every corner becomes two points a short way
## along its edges (at most 46 px, so long edges keep their line).
static func _round_corners(points: PackedVector2Array) -> PackedVector2Array:
	var out := PackedVector2Array()
	var n := points.size()
	for i in n:
		var a := points[i]
		var b := points[(i + 1) % n]
		# Short edges are left alone so small details do not melt away.
		if a.distance_to(b) < 60.0:
			out.append(a)
			continue
		var cut := minf(0.18, 46.0 / a.distance_to(b))
		out.append(a.lerp(b, cut))
		out.append(a.lerp(b, 1.0 - cut))
	return out
