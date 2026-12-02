class_name Effects
extends Node2D
## A small pooled particle system drawn with canvas primitives.
## Two instances are used: one normal-blended (dust, smoke, debris, text)
## and one additive (flames, sparks, flashes).

const DOT := 0
const STREAK := 1
const RING := 2
const TEXT := 3

class Particle:
	var kind: int
	var pos: Vector2
	var vel: Vector2
	var age: float
	var life: float
	var size0: float
	var size1: float
	var color0: Color
	var color1: Color
	var gravity: float
	var drag: float
	var text: String

var max_particles: int = 1500
var _live: Array[Particle] = []
var _pool: Array[Particle] = []
var _font: Font


func _ready() -> void:
	_font = ThemeDB.fallback_font


func count() -> int:
	return _live.size()


func spawn(kind: int, pos: Vector2, vel: Vector2, life: float, size0: float, size1: float,
		color0: Color, color1: Color, gravity: float = 0.0, drag: float = 0.0) -> Particle:
	var p: Particle
	if _live.size() >= max_particles:
		p = _live[0]  # recycle the oldest slot rather than grow without bound
	else:
		p = _pool.pop_back() if not _pool.is_empty() else Particle.new()
		_live.append(p)
	p.kind = kind
	p.pos = pos
	p.vel = vel
	p.age = 0.0
	p.life = maxf(life, 0.001)
	p.size0 = size0
	p.size1 = size1
	p.color0 = color0
	p.color1 = color1
	p.gravity = gravity
	p.drag = drag
	p.text = ""
	return p


func spawn_text(pos: Vector2, text: String, color: Color, size: float = 22.0) -> void:
	var fade := color
	fade.a = 0.0
	var p := spawn(TEXT, pos, Vector2(randf_range(-30.0, 30.0), -120.0), 0.7, size, size * 0.9, color, fade, 160.0, 0.0)
	p.text = text


func _process(delta: float) -> void:
	var i := 0
	while i < _live.size():
		var p := _live[i]
		p.age += delta
		if p.age >= p.life:
			_pool.append(p)
			_live[i] = _live[_live.size() - 1]
			_live.pop_back()
			continue
		p.vel.y += p.gravity * delta
		if p.drag > 0.0:
			p.vel *= maxf(0.0, 1.0 - p.drag * delta)
		p.pos += p.vel * delta
		i += 1
	queue_redraw()


func _draw() -> void:
	for p in _live:
		var k := p.age / p.life
		var c := p.color0.lerp(p.color1, k)
		var s := lerpf(p.size0, p.size1, k)
		match p.kind:
			DOT:
				Shapes.disc(self, p.pos, s, c)
			STREAK:
				var tail := p.vel * 0.035
				if tail.length_squared() < 16.0:
					tail = Vector2(4.0, 0.0)
				Shapes.line(self, Transform2D.IDENTITY, p.pos, p.pos - tail, s, c)
			RING:
				draw_arc(p.pos, s, 0.0, TAU, 40, c, maxf(1.0, 6.0 * (1.0 - k)))
			TEXT:
				var fs := int(s)
				var w := _font.get_string_size(p.text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
				var at := p.pos - Vector2(w * 0.5, 0.0)
				draw_string_outline(_font, at, p.text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, 6, Color(0.08, 0.09, 0.15, c.a))
				draw_string(_font, at, p.text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, c)
