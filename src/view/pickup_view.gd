class_name PickupView
extends Node2D
## Draws the pickups lying on the map: weapons, health, armor, jet boost and
## grenades. Each bobs above its spot; a taken pickup leaves a faint marker
## until it returns.

const OUTLINE := Color("1a1420")
const HEALTH := Color("58c96a")
const ARMOR := Color("5aa9ff")
const BOOST := Color("ffb347")
const GRENADE := Color("4f6b3a")
const WEAPON_GLOW := Color("ffe9a8")

var sim: GameSim
var _time: float = 0.0


func _process(delta: float) -> void:
	_time += delta
	queue_redraw()


static func color_of(kind: StringName) -> Color:
	match kind:
		&"health":
			return HEALTH
		&"armor":
			return ARMOR
		&"boost":
			return BOOST
		&"grenades":
			return GRENADE.lightened(0.3)
	return WEAPON_GLOW


func _draw() -> void:
	if sim == null:
		return
	var world := sim.world
	for i in world.pickups.size():
		var pk: Dictionary = world.pickups[i]
		var ground: Vector2 = pk["pos"]
		var kind: StringName = pk["kind"]
		var col := color_of(kind)
		if sim.pickup_wait[i] > 0.0:
			Shapes.ellipse(self, ground + Vector2(0.0, -2.0), 16.0, 4.0, Color(col, 0.22))
			continue
		var bob := sin(_time * 2.6 + i * 1.7) * 3.5
		var c := ground + Vector2(0.0, -30.0 + bob)
		Shapes.ellipse(self, ground + Vector2(0.0, -1.0), 15.0 - bob, 4.0, Color(0.05, 0.03, 0.06, 0.3))
		Shapes.disc(self, c, 27.0, Color(col, 0.16 + 0.05 * sin(_time * 4.0 + i)))
		match kind:
			&"health":
				_plate(c, HEALTH)
				Shapes.rect(self, Rect2(c.x - 9.0, c.y - 3.0, 18.0, 6.0), Color.WHITE)
				Shapes.rect(self, Rect2(c.x - 3.0, c.y - 9.0, 6.0, 18.0), Color.WHITE)
			&"armor":
				Shapes.rect(self, Rect2(c.x - 14.0, c.y - 15.0, 28.0, 17.0), OUTLINE)
				Shapes.disc(self, c + Vector2(0.0, 2.0), 14.0, OUTLINE)
				Shapes.rect(self, Rect2(c.x - 11.5, c.y - 12.5, 23.0, 14.0), ARMOR)
				Shapes.disc(self, c + Vector2(0.0, 2.0), 11.5, ARMOR)
				Shapes.rect(self, Rect2(c.x - 2.5, c.y - 12.5, 5.0, 25.0), ARMOR.lightened(0.45))
			&"boost":
				Shapes.capsule(self, Transform2D.IDENTITY, c + Vector2(0.0, -8.0), c + Vector2(0.0, 8.0), 11.5, OUTLINE)
				Shapes.capsule(self, Transform2D.IDENTITY, c + Vector2(0.0, -8.0), c + Vector2(0.0, 8.0), 9.0, BOOST)
				Shapes.line(self, Transform2D.IDENTITY, c + Vector2(3.0, -11.0), c + Vector2(-4.0, 1.0), 3.5, Color.WHITE)
				Shapes.line(self, Transform2D.IDENTITY, c + Vector2(-4.0, 0.0), c + Vector2(4.0, 0.0), 3.5, Color.WHITE)
				Shapes.line(self, Transform2D.IDENTITY, c + Vector2(4.0, -1.0), c + Vector2(-3.0, 11.0), 3.5, Color.WHITE)
			&"grenades":
				for dx: float in [-8.0, 8.0]:
					var g := c + Vector2(dx, 2.0)
					Shapes.rect(self, Rect2(g.x - 4.5, g.y - 15.0, 9.0, 8.0), OUTLINE)
					Shapes.disc(self, g, 11.0, OUTLINE)
					Shapes.rect(self, Rect2(g.x - 2.5, g.y - 13.0, 5.0, 6.0), Color("c9ccd6"))
					Shapes.disc(self, g, 8.5, GRENADE)
					Shapes.disc(self, g + Vector2(-3.0, -3.0), 2.4, GRENADE.lightened(0.4))
			_:
				var def := sim.weapons.get_def(pk["item"])
				var style := def.view_style if def != null else "rifle"
				var tilt := -0.35 + sin(_time * 1.3 + i) * 0.08
				draw_set_transform_matrix(Transform2D(tilt, c) * Transform2D(0.0, Vector2(1.25, 1.25), 0.0, Vector2(-GunArt.length(style) * 0.5, 0.0)))
				GunArt.draw(self, style, Vector2.ZERO, WEAPON_GLOW)
				draw_set_transform_matrix(Transform2D.IDENTITY)


func _plate(c: Vector2, col: Color) -> void:
	Shapes.rect(self, Rect2(c.x - 16.0, c.y - 14.0, 32.0, 28.0), OUTLINE)
	Shapes.rect(self, Rect2(c.x - 13.5, c.y - 11.5, 27.0, 23.0), col)
	Shapes.rect(self, Rect2(c.x - 13.5, c.y - 11.5, 27.0, 5.0), col.lightened(0.3))
