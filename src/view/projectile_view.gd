class_name ProjectileView
extends Node2D
## Draws live projectiles, interpolated between ticks. Two instances are used:
## an additive one for the glowing parts (tracers, rocket flame) and a normal
## one for solid bodies (rockets and grenades).

const CORE := Color(1.0, 0.97, 0.8, 1.0)
const GLOW := Color(1.0, 0.62, 0.2, 0.32)
const TRAIL_LENGTH := 95.0
const OUTLINE := Color("1a1420")

var sim: GameSim
## True for the instance that draws solid bodies.
var solid: bool = false
var _time: float = 0.0


func _process(delta: float) -> void:
	_time += delta
	queue_redraw()


func _draw() -> void:
	if sim == null:
		return
	var f := Engine.get_physics_interpolation_fraction()
	var id := Transform2D.IDENTITY
	for pr in sim.projectiles:
		var head := pr.prev_pos.lerp(pr.pos, f)
		var dir := pr.vel.normalized()
		match pr.kind:
			&"grenade":
				if solid:
					Shapes.disc(self, head, 8.5, OUTLINE)
					Shapes.disc(self, head, 6.0, Color("4f6b3a"))
					Shapes.disc(self, head + Vector2(-2.0, -2.0), 1.8, Color("9db67f"))
				else:
					# The fuse light blinks faster as it runs down.
					var rate := lerpf(22.0, 6.0, clampf(pr.life / 1.7, 0.0, 1.0))
					if sin(_time * rate) > 0.0:
						Shapes.disc(self, head, 10.0, Color(1.0, 0.25, 0.15, 0.55))
			&"rocket":
				if solid:
					Shapes.capsule(self, id, head - dir * 16.0, head, 5.5, OUTLINE)
					Shapes.capsule(self, id, head - dir * 16.0, head, 3.2, Color("c9ccd6"))
					Shapes.disc(self, head, 3.4, Color("e85d4a"))
				else:
					Shapes.disc(self, head - dir * 22.0, 9.0, Color(1.0, 0.75, 0.3, 0.9))
					Shapes.line(self, id, head - dir * 52.0, head - dir * 18.0, 7.0, Color(1.0, 0.5, 0.15, 0.5))
			_:
				if solid:
					continue
				var def := sim.weapons.get_def(pr.weapon_id)
				var muzzle := def.muzzle_length if def != null else 40.0
				var travelled := head.distance_to(pr.spawn_pos)
				if travelled <= muzzle:
					continue  # still inside the barrel
				var heavy := clampf(pr.damage / 40.0, 0.0, 1.0)
				var length := TRAIL_LENGTH * (1.0 + heavy * 1.6)
				var tail := head - dir * minf(length, travelled - muzzle)
				Shapes.line(self, id, tail, head, 6.0 + heavy * 4.0, GLOW)
				Shapes.line(self, id, tail.lerp(head, 0.4), head, 2.6 + heavy * 1.6, CORE)
				Shapes.disc(self, head, 2.6 + heavy * 1.2, CORE)
