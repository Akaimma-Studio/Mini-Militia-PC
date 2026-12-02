class_name BackdropLayer
extends Node2D
## One parallax layer of scenery. `factor` is how much of the camera motion the
## layer follows: 0 is pinned to the screen, 1 moves with the map. Built once
## into a single mesh; the node is simply repositioned each frame.

enum Kind { RIDGE, PINES }

var kind: Kind = Kind.RIDGE
var factor: float = 0.3
var color: Color = Color.BLACK
## Lighter tone for mountain caps or tree highlights.
var accent: Color = Color.WHITE
var base_y: float = 0.0
var height: float = 300.0
var layer_seed: int = 1
## Horizontal span to fill. The map bounds plus a margin is always enough,
## because a layer never scrolls further than the camera does.
var x_from: float = -200.0
var x_to: float = 4200.0
var depth: float = 2600.0

var _mesh: ArrayMesh
var _p1: float
var _p2: float
var _p3: float


func _ready() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = layer_seed
	_p1 = rng.randf() * TAU
	_p2 = rng.randf() * TAU
	_p3 = rng.randf() * TAU
	var mb := MeshBuilder.new()
	match kind:
		Kind.RIDGE:
			_build_ridge(mb)
		Kind.PINES:
			_build_pines(mb, rng)
	_mesh = mb.build()


func _draw() -> void:
	if _mesh != null:
		draw_mesh(_mesh, null)


func _line_y(x: float, scale: float = 1.0) -> float:
	var n := 0.5 * sin(x * 0.0011 + _p1) + 0.32 * sin(x * 0.0027 + _p2) + 0.18 * sin(x * 0.0061 + _p3)
	return base_y - height * scale * (0.5 + 0.5 * n)


## A mountain range with pale caps on the high parts.
func _build_ridge(mb: MeshBuilder) -> void:
	var floor_y := base_y + depth
	var cap_line := base_y - height * 0.62
	var step := 70.0
	var x := x_from
	var prev := Vector2(x, _line_y(x))
	while x < x_to:
		x += step
		var cur := Vector2(x, _line_y(x))
		mb.quad(prev, cur, Vector2(cur.x, floor_y), Vector2(prev.x, floor_y), color, color, color, color)
		if prev.y < cap_line or cur.y < cap_line:
			# Pale cap: from the ridge line part of the way down to the cap line.
			var low_prev := prev.y + maxf(0.0, cap_line - prev.y) * 0.55
			var low_cur := cur.y + maxf(0.0, cap_line - cur.y) * 0.55
			mb.quad(prev, cur, Vector2(cur.x, low_cur), Vector2(prev.x, low_prev), accent, accent, accent, accent)
		prev = cur


## Rolling ground covered in pine trees.
func _build_pines(mb: MeshBuilder, rng: RandomNumberGenerator) -> void:
	var floor_y := base_y + depth
	var step := 60.0
	var x := x_from
	var prev := Vector2(x, _line_y(x, 0.25))
	while x < x_to:
		x += step
		var cur := Vector2(x, _line_y(x, 0.25))
		mb.quad(prev, cur, Vector2(cur.x, floor_y), Vector2(prev.x, floor_y), color, color, color, color)
		prev = cur
	x = x_from
	while x < x_to:
		var ground := _line_y(x, 0.25) + 6.0
		var tall := height * rng.randf_range(0.35, 1.0)
		var half := tall * rng.randf_range(0.16, 0.22)
		var shade := color.darkened(rng.randf() * 0.14)
		var lit := shade.lerp(accent, 0.35)
		mb.rect(Rect2(x - 4.0, ground - tall * 0.2, 8.0, tall * 0.2 + 4.0), shade.darkened(0.25))
		# Three tiers, each a triangle; the sunny side gets a lighter half.
		for tier in 3:
			var t0 := ground - tall * (0.14 + tier * 0.27)
			var t1 := ground - tall * (0.56 + tier * 0.22)
			var w := half * (1.0 - tier * 0.26)
			var tip := Vector2(x, t1)
			mb.quad(Vector2(x - w, t0), tip, tip, Vector2(x, t0), shade, shade, shade, shade)
			mb.quad(Vector2(x, t0), tip, tip, Vector2(x + w, t0), lit, lit, lit, lit)
		x += rng.randf_range(46.0, 130.0)
