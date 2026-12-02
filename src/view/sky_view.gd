class_name SkyView
extends Node2D
## Fixed backdrop: a clear highland sky with a sun and drifting-looking clouds.
## Lives on its own CanvasLayer behind the world, so it never scrolls. Built
## once into a mesh and rebuilt only when the window changes size.

const TOP := Color("3277c2")
const UPPER := Color("62a8e4")
const MID := Color("a4d6f3")
const HORIZON := Color("f3edcf")
const LOW := Color("f8e2ad")
const CLOUD := Color(1.0, 1.0, 1.0, 0.94)
const CLOUD_SHADE := Color(0.78, 0.87, 0.96, 0.94)

var _mesh: ArrayMesh


func _ready() -> void:
	get_viewport().size_changed.connect(_rebuild)
	_rebuild()


func _rebuild() -> void:
	var size := get_viewport_rect().size
	var w := size.x
	var h := size.y
	var mb := MeshBuilder.new()
	mb.rect_v(Rect2(0.0, 0.0, w, h * 0.30), TOP, UPPER)
	mb.rect_v(Rect2(0.0, h * 0.30, w, h * 0.30), UPPER, MID)
	mb.rect_v(Rect2(0.0, h * 0.60, w, h * 0.22), MID, HORIZON)
	mb.rect_v(Rect2(0.0, h * 0.82, w, h * 0.18), HORIZON, LOW)

	var sun := Vector2(w * 0.78, h * 0.20)
	mb.glow(sun, 380.0, Color(1.0, 0.97, 0.8, 0.55), Color(1.0, 0.97, 0.8, 0.0))
	mb.circle(sun, 70.0, Color("fff7d6"), 64)

	var rng := RandomNumberGenerator.new()
	rng.seed = 2718
	for i in 9:
		var c := Vector2(rng.randf() * w, h * rng.randf_range(0.06, 0.52))
		var scale := rng.randf_range(0.6, 1.4)
		_cloud(mb, c, scale, rng)
	_mesh = mb.build()
	queue_redraw()


func _cloud(mb: MeshBuilder, c: Vector2, scale: float, rng: RandomNumberGenerator) -> void:
	var puffs := rng.randi_range(4, 6)
	var x := -60.0 * scale
	var parts: Array[Vector3] = []
	for i in puffs:
		var r := rng.randf_range(26.0, 46.0) * scale
		parts.append(Vector3(c.x + x, c.y - r * 0.35 + rng.randf_range(-6.0, 6.0) * scale, r))
		x += r * rng.randf_range(0.8, 1.15)
	# Shaded undersides first, then the bright tops, then a flat base.
	for p in parts:
		mb.circle(Vector2(p.x, p.y + 7.0 * scale), p.z, CLOUD_SHADE, 24)
	for p in parts:
		mb.circle(Vector2(p.x, p.y), p.z, CLOUD, 24)


func _draw() -> void:
	if _mesh != null:
		draw_mesh(_mesh, null)
