class_name Shapes
extends RefCounted
## Fast primitives for things that are redrawn every frame.
##
## Godot's draw_circle / draw_line / draw_polygon each cost a draw call. These
## helpers draw discs, rectangles and thick lines as textured rectangles that
## all sample one tiny generated atlas, so the renderer batches hundreds of
## them into a handful of draw calls. Discs come out anti-aliased as a bonus.

const DISC := 64
const PAD := 4
const SOLID_W := 16
## The disc is drawn one pixel inside its cell so the soft edge is not clipped.
const DISC_SCALE := 32.0 / 31.0

static var _tex: ImageTexture
static var _disc_region: Rect2
static var _solid_region: Rect2


static func texture() -> Texture2D:
	if _tex == null:
		_build()
	return _tex


static func _build() -> void:
	var cell := DISC + PAD * 2
	var w := cell + SOLID_W
	var img := Image.create(w, cell, false, Image.FORMAT_RGBA8)
	img.fill(Color(1, 1, 1, 0))
	var centre := Vector2(PAD + DISC * 0.5, PAD + DISC * 0.5)
	var radius := DISC * 0.5 - 1.0
	for y in cell:
		for x in cell:
			var d := Vector2(x + 0.5, y + 0.5).distance_to(centre)
			img.set_pixel(x, y, Color(1, 1, 1, clampf(radius - d + 0.5, 0.0, 1.0)))
		for x in range(cell, w):
			img.set_pixel(x, y, Color.WHITE)
	_tex = ImageTexture.create_from_image(img)
	_disc_region = Rect2(PAD, PAD, DISC, DISC)
	_solid_region = Rect2(cell + 4, 4, SOLID_W - 8, cell - 8)


## Drops the shared texture. Call when the game shuts down.
static func release() -> void:
	_tex = null


static func disc(ci: CanvasItem, centre: Vector2, radius: float, color: Color) -> void:
	var h := radius * DISC_SCALE
	ci.draw_texture_rect_region(texture(), Rect2(centre.x - h, centre.y - h, h * 2.0, h * 2.0), _disc_region, color)


static func ellipse(ci: CanvasItem, centre: Vector2, rx: float, ry: float, color: Color) -> void:
	var hx := rx * DISC_SCALE
	var hy := ry * DISC_SCALE
	ci.draw_texture_rect_region(texture(), Rect2(centre.x - hx, centre.y - hy, hx * 2.0, hy * 2.0), _disc_region, color)


static func rect(ci: CanvasItem, r: Rect2, color: Color) -> void:
	ci.draw_texture_rect_region(texture(), r, _solid_region, color)


## A thick line. `base` is the transform the caller is currently drawing in;
## it is restored afterwards.
static func line(ci: CanvasItem, base: Transform2D, a: Vector2, b: Vector2, width: float, color: Color) -> void:
	var d := b - a
	var length := d.length()
	if length < 0.001:
		return
	ci.draw_set_transform_matrix(base * Transform2D(d.angle(), a))
	ci.draw_texture_rect_region(texture(), Rect2(0.0, -width * 0.5, length, width), _solid_region, color)
	ci.draw_set_transform_matrix(base)


## A line with round ends.
static func capsule(ci: CanvasItem, base: Transform2D, a: Vector2, b: Vector2, radius: float, color: Color) -> void:
	line(ci, base, a, b, radius * 2.0, color)
	disc(ci, a, radius, color)
	disc(ci, b, radius, color)
