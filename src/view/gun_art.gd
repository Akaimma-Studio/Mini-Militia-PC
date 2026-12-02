class_name GunArt
extends RefCounted
## Draws each weapon style from a few outlined boxes. Shared by the characters,
## the pickups lying on the map and the HUD, so a weapon looks the same everywhere.
## Shapes are in "gun space": +x points along the barrel, the grip is near x = 14.

const OUTLINE := Color("1a1420")
const DARK := Color("2b3044")
const MID := Color("5d6684")
const WOOD := Color("a06c3a")
const OLIVE := Color("66783f")
const LENS := Color("7ff3ff")


static func _box(ci: CanvasItem, x: float, y: float, w: float, h: float, col: Color, k: Vector2) -> void:
	var r := Rect2(k.x + x, k.y + y, w, h)
	Shapes.rect(ci, r.grow(2.0), OUTLINE)
	Shapes.rect(ci, r, col)


## Draws the weapon at offset `k` and returns where the front hand goes.
static func draw(ci: CanvasItem, style: String, k: Vector2, accent: Color, reloading: bool = false) -> Vector2:
	match style:
		"pistol":
			_box(ci, 13.0, 0.0, 5.0, 8.0, MID, k)
			_box(ci, 12.0, -5.0, 18.0, 5.0, DARK, k)
			return Vector2(15.0, 5.0)
		"smg":
			_box(ci, 4.0, -3.0, 8.0, 5.0, MID, k)
			_box(ci, 30.0, -3.0, 8.0, 3.0, MID, k)
			if not reloading:
				_box(ci, 18.0, 3.0, 5.0, 12.0, MID, k)
			_box(ci, 11.0, -5.0, 19.0, 8.0, DARK, k)
			Shapes.rect(ci, Rect2(k + Vector2(13.0, -5.0), Vector2(10.0, 2.0)), accent)
			return Vector2(26.0, 4.0)
		"shotgun":
			_box(ci, 2.0, -3.0, 11.0, 6.0, WOOD, k)
			_box(ci, 27.0, -4.0, 21.0, 5.0, MID, k)
			_box(ci, 12.0, -5.0, 16.0, 8.0, DARK, k)
			_box(ci, 31.0, 1.0, 11.0, 4.0, WOOD, k)
			return Vector2(36.0, 5.0)
		"sniper":
			_box(ci, 1.0, -3.0, 12.0, 6.0, WOOD, k)
			_box(ci, 30.0, -3.0, 26.0, 3.0, MID, k)
			_box(ci, 55.0, -4.5, 5.0, 6.0, DARK, k)
			_box(ci, 12.0, -5.0, 18.0, 8.0, DARK, k)
			_box(ci, 15.0, -11.0, 15.0, 4.0, DARK, k)
			Shapes.disc(ci, k + Vector2(30.0, -9.0), 2.2, LENS)
			if not reloading:
				_box(ci, 19.0, 3.0, 5.0, 6.0, MID, k)
			return Vector2(32.0, 4.0)
		"rocket":
			_box(ci, -9.0, -9.0, 50.0, 10.0, OLIVE, k)
			_box(ci, -13.0, -10.0, 5.0, 12.0, DARK, k)
			_box(ci, 40.0, -10.0, 6.0, 12.0, DARK, k)
			_box(ci, 12.0, 1.0, 5.0, 8.0, DARK, k)
			Shapes.rect(ci, Rect2(k + Vector2(4.0, -9.0), Vector2(4.0, 10.0)), accent)
			return Vector2(22.0, 6.0)
	# rifle (default)
	_box(ci, 3.0, -4.0, 9.0, 6.0, DARK, k)
	_box(ci, 30.0, -3.0, 14.0, 4.0, MID, k)
	_box(ci, 10.0, -5.0, 21.0, 8.0, DARK, k)
	if not reloading:
		_box(ci, 18.0, 3.0, 6.0, 8.0, MID, k)
	Shapes.rect(ci, Rect2(k + Vector2(12.0, -5.0), Vector2(15.0, 2.0)), accent)
	_box(ci, 42.0, -4.0, 4.0, 6.0, DARK, k)
	return Vector2(25.0, 4.0)


## Rough width of a style, for centring icons.
static func length(style: String) -> float:
	match style:
		"pistol":
			return 30.0
		"smg":
			return 38.0
		"shotgun":
			return 48.0
		"sniper":
			return 60.0
		"rocket":
			return 46.0
	return 46.0
