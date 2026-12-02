class_name ObjectView
extends Node2D
## Draws everything on the map that moves, glows or can be used: lava, launch
## pads, boost rings, teleporter doors, barrels, crates, moving platforms,
## flags and lanterns. Redrawn every frame through Shapes, so it batches.
##
## Two instances are used, like the projectile layer: a normal one for the
## solid parts and an additive one (`glow_pass`) for light.

const OUTLINE := Color("1a1420")
const LAVA_DEEP := Color("b3360b")
const LAVA := Color("f2711c")
const LAVA_HOT := Color("ffc56b")
const PAD := Color("22d3ee")
const RING := Color("ffd23f")
const DOOR_FRAME := Color("596275")
const DOOR_COLORS: Array[Color] = [Color("a78bfa"), Color("34d399"), Color("f472b6"), Color("60a5fa")]
const BARREL := Color("c8372c")
const CRATE := Color("b98852")
const CRATE_LIGHT := Color("dcb078")
const DECK := Color("6b7a90")
const LAMP := Color("ffcf70")

var sim: GameSim
var glow_pass: bool = false

var _time: float = 0.0
var _prev_plat: Array[Vector2] = []
var _cur_plat: Array[Vector2] = []
var _pad_flash := PackedFloat32Array()
var _ring_flash := PackedFloat32Array()
var _door_flash := PackedFloat32Array()


func setup(p_sim: GameSim) -> void:
	sim = p_sim
	var w := sim.world
	_pad_flash.resize(w.pads.size())
	_ring_flash.resize(w.rings.size())
	_door_flash.resize(w.teleporters.size())
	for def in w.platforms:
		var at := w.dyn[def["slot"]].position
		_prev_plat.append(at)
		_cur_plat.append(at)


## Call once after every simulation step.
func on_tick() -> void:
	var w := sim.world
	for i in w.platforms.size():
		_prev_plat[i] = _cur_plat[i]
		_cur_plat[i] = w.dyn[w.platforms[i]["slot"]].position
	for e in sim.events:
		var type: StringName = e["type"]
		if type == &"pad":
			_pad_flash[e["index"]] = 1.0
		elif type == &"ring":
			_ring_flash[e["index"]] = 1.0
		elif type == &"teleport":
			_door_flash[e["index"]] = 1.0
		elif type == &"match_start":
			for i in w.platforms.size():
				_prev_plat[i] = _cur_plat[i]


func _process(delta: float) -> void:
	_time += delta
	for i in _pad_flash.size():
		_pad_flash[i] = maxf(0.0, _pad_flash[i] - delta * 3.0)
	for i in _ring_flash.size():
		_ring_flash[i] = maxf(0.0, _ring_flash[i] - delta * 2.5)
	for i in _door_flash.size():
		_door_flash[i] = maxf(0.0, _door_flash[i] - delta * 2.0)
	queue_redraw()


func _draw() -> void:
	if sim == null:
		return
	if glow_pass:
		_draw_glow()
	else:
		_draw_solid()


func _box(r: Rect2, col: Color) -> void:
	Shapes.rect(self, r.grow(2.5), OUTLINE)
	Shapes.rect(self, r, col)


func _line(a: Vector2, b: Vector2, width: float, col: Color) -> void:
	Shapes.line(self, Transform2D.IDENTITY, a, b, width, col)


func _platform_rect(i: int) -> Rect2:
	var at := _prev_plat[i].lerp(_cur_plat[i], Engine.get_physics_interpolation_fraction())
	return Rect2(at, sim.world.platforms[i]["size"])


# --- Solid parts ---------------------------------------------------------------

func _draw_solid() -> void:
	var w := sim.world
	var bottom := w.bounds.end.y

	for h in w.hazards:
		var r: Rect2 = h["rect"]
		var depth := minf(r.size.y, bottom - r.position.y)
		Shapes.rect(self, Rect2(r.position.x, r.position.y, r.size.x, depth), LAVA_DEEP)
		Shapes.rect(self, Rect2(r.position.x, r.position.y, r.size.x, minf(depth, 34.0)), LAVA)
		# A slow swell along the surface, and bubbles rising through it.
		var x := r.position.x + 12.0
		var k := 0
		while x < r.end.x - 4.0:
			var bob := sin(_time * 2.2 + x * 0.035) * 4.0
			Shapes.ellipse(self, Vector2(x, r.position.y + bob), 20.0, 9.0, LAVA)
			if k % 3 == 0:
				Shapes.ellipse(self, Vector2(x + 6.0, r.position.y + bob - 1.0), 9.0, 3.5, LAVA_HOT)
			x += 24.0
			k += 1
		for b in 7:
			var bx := r.position.x + fposmod(b * 53.7 + 20.0, maxf(1.0, r.size.x - 30.0)) + 15.0
			var rise := fposmod(_time * (22.0 + b * 3.0) + b * 31.0, 70.0)
			Shapes.disc(self, Vector2(bx, r.position.y + 62.0 - rise), 2.5 + (b % 3) * 1.4, Color(LAVA_HOT, 1.0 - rise / 70.0))

	for i in w.platforms.size():
		var r := _platform_rect(i)
		var style: String = w.platforms[i].get("style", "deck")
		if style == "airship":
			_draw_airship(r, i)
		elif style == "cart":
			# A mine cart: a wooden bed on iron wheels.
			for wx: float in [r.position.x + 22.0, r.end.x - 22.0]:
				Shapes.disc(self, Vector2(wx, r.end.y + 6.0), 11.0, OUTLINE)
				Shapes.disc(self, Vector2(wx, r.end.y + 6.0), 8.0, Color("4b5563"))
				Shapes.disc(self, Vector2(wx, r.end.y + 6.0), 3.0, Color("9ca3af"))
			_box(r, CRATE.darkened(0.2))
			Shapes.rect(self, Rect2(r.position.x, r.position.y, r.size.x, 5.0), CRATE_LIGHT)
			Shapes.rect(self, Rect2(r.position.x, r.position.y + 9.0, 6.0, r.size.y - 9.0), Color("4b5563"))
			Shapes.rect(self, Rect2(r.end.x - 6.0, r.position.y + 9.0, 6.0, r.size.y - 9.0), Color("4b5563"))
		else:
			_box(r, DECK)
			Shapes.rect(self, Rect2(r.position.x, r.position.y, r.size.x, 5.0), DECK.lightened(0.35))
			Shapes.rect(self, Rect2(r.position.x, r.end.y - 5.0, r.size.x, 5.0), DECK.darkened(0.3))
			var sx := r.position.x + 8.0
			while sx < r.end.x - 14.0:
				Shapes.rect(self, Rect2(sx, r.position.y + 8.0, 10.0, 5.0), Color("f2c14e"))
				sx += 22.0

	for i in w.pads.size():
		var pad := w.pads[i]
		var r: Rect2 = pad["rect"]
		var pulse := 0.5 + 0.5 * sin(_time * 5.0 + i)
		_box(Rect2(r.position.x, r.end.y - 9.0, r.size.x, 9.0), Color("2b3044"))
		_box(Rect2(r.position.x + 8.0, r.end.y - 15.0, r.size.x - 16.0, 7.0), PAD.lerp(Color.WHITE, pulse * 0.35 + _pad_flash[i] * 0.6))
		# Chevrons drifting the way the pad throws you.
		var vel: Vector2 = pad["vel"]
		var dir := vel.normalized()
		var side := dir.orthogonal()
		var centre := Vector2(r.get_center().x, r.end.y - 18.0)
		for c in 3:
			var d := fposmod(_time * 70.0 + c * 18.0, 54.0)
			var at := centre + dir * (8.0 + d)
			var col := Color(PAD.lightened(0.3), 1.0 - d / 54.0)
			_line(at - dir * 7.0 + side * 9.0, at, 3.5, col)
			_line(at - dir * 7.0 - side * 9.0, at, 3.5, col)

	for i in w.rings.size():
		var ring := w.rings[i]
		var c: Vector2 = ring["pos"]
		var radius: float = ring["radius"] * (1.0 + _ring_flash[i] * 0.25)
		for s in 16:
			var a := TAU * float(s) / 16.0 + _time * 1.4
			var at := c + Vector2.from_angle(a) * radius
			Shapes.disc(self, at, 7.5, OUTLINE)
			Shapes.disc(self, at, 5.0, RING.lerp(Color.WHITE, _ring_flash[i]))

	for i in w.teleporters.size():
		var tp := w.teleporters[i]
		var col := DOOR_COLORS[i % DOOR_COLORS.size()]
		for at: Vector2 in [tp["a"], tp["b"]]:
			var d := MapObjects.door_rect(at, tp["size"])
			_box(Rect2(d.position.x - 7.0, d.position.y - 8.0, 7.0, d.size.y + 8.0), DOOR_FRAME)
			_box(Rect2(d.end.x, d.position.y - 8.0, 7.0, d.size.y + 8.0), DOOR_FRAME)
			_box(Rect2(d.position.x - 9.0, d.position.y - 16.0, d.size.x + 18.0, 9.0), DOOR_FRAME)
			Shapes.rect(self, d, Color(col.darkened(0.6), 0.85))
			var mid := d.get_center()
			for s in 9:
				var a := _time * 2.6 + s * 0.7
				var rr := 4.0 + s * 3.2
				Shapes.disc(self, mid + Vector2(cos(a) * minf(rr, d.size.x * 0.42), sin(a) * rr * 1.05), 3.2,
						Color(col.lerp(Color.WHITE, _door_flash[i]), 0.9 - s * 0.07))

	for i in w.crates.size():
		if sim.crate_wait[i] > 0.0:
			continue
		var r: Rect2 = w.crates[i]["rect"]
		var hurt := 1.0 - clampf(sim.crate_hp[i] / float(w.crates[i]["health"]), 0.0, 1.0)
		if w.crates[i].get("style", "crate") == "plank":
			# A bridge plank: a board with a nail at each end.
			_box(r, CRATE.darkened(0.1 + hurt * 0.25))
			Shapes.rect(self, Rect2(r.position.x, r.position.y, r.size.x, 4.0), CRATE_LIGHT)
			Shapes.disc(self, Vector2(r.position.x + 7.0, r.get_center().y + 1.0), 2.2, OUTLINE)
			Shapes.disc(self, Vector2(r.end.x - 7.0, r.get_center().y + 1.0), 2.2, OUTLINE)
			if hurt > 0.4:
				_line(Vector2(r.get_center().x - 6.0, r.position.y), Vector2(r.get_center().x + 4.0, r.end.y), 2.5, OUTLINE)
			continue
		_box(r, CRATE)
		Shapes.rect(self, r.grow(-6.0), CRATE_LIGHT)
		_line(r.position + Vector2(6, 6), r.end - Vector2(6, 6), 6.0, CRATE.darkened(0.15))
		_line(Vector2(r.end.x - 6.0, r.position.y + 6.0), Vector2(r.position.x + 6.0, r.end.y - 6.0), 6.0, CRATE.darkened(0.15))
		Shapes.rect(self, Rect2(r.position.x, r.position.y, r.size.x, 6.0), CRATE.darkened(0.1))
		Shapes.rect(self, Rect2(r.position.x, r.end.y - 6.0, r.size.x, 6.0), CRATE.darkened(0.3))
		if hurt > 0.3:
			var mid := r.get_center()
			_line(mid + Vector2(-14, -18), mid + Vector2(-4, 2), 2.5, OUTLINE)
			_line(mid + Vector2(-4, 2), mid + Vector2(-12, 16), 2.5, OUTLINE)
		if hurt > 0.65:
			var mid2 := r.get_center()
			_line(mid2 + Vector2(16, -14), mid2 + Vector2(6, 4), 2.5, OUTLINE)
			_line(mid2 + Vector2(6, 4), mid2 + Vector2(14, 18), 2.5, OUTLINE)

	for i in w.barrels.size():
		if sim.barrel_wait[i] > 0.0:
			continue
		var r := MapObjects.barrel_rect(w.barrels[i])
		var lit := sim.barrel_fuse[i] > 0.0
		var body := Color.WHITE if (lit and sin(_time * 60.0) > 0.0) else BARREL
		Shapes.rect(self, Rect2(r.position.x - 2.5, r.position.y + 3.0, r.size.x + 5.0, r.size.y - 0.5), OUTLINE)
		Shapes.ellipse(self, Vector2(r.get_center().x, r.position.y + 5.0), r.size.x * 0.5 + 2.5, 7.5, OUTLINE)
		Shapes.rect(self, Rect2(r.position.x, r.position.y + 5.0, r.size.x, r.size.y - 5.0), body)
		Shapes.rect(self, Rect2(r.position.x, r.position.y + 5.0, 6.0, r.size.y - 5.0), body.lightened(0.25))
		Shapes.rect(self, Rect2(r.position.x, r.position.y + 13.0, r.size.x, 4.0), body.darkened(0.4))
		Shapes.rect(self, Rect2(r.position.x, r.end.y - 9.0, r.size.x, 4.0), body.darkened(0.4))
		Shapes.ellipse(self, Vector2(r.get_center().x, r.position.y + 5.0), r.size.x * 0.5, 5.0, body.lightened(0.15))
		Shapes.disc(self, Vector2(r.get_center().x, r.position.y + 24.0), 5.5, Color("ffd23f"))
		Shapes.disc(self, Vector2(r.get_center().x, r.position.y + 24.0), 2.2, OUTLINE)

	for f in w.flags:
		_draw_flag(f["pos"], f["color"])
	for p in w.props:
		if p["kind"] == "lantern":
			var at: Vector2 = p["pos"]
			_line(at, at + Vector2(0.0, 16.0), 2.0, OUTLINE)
			_box(Rect2(at.x - 6.0, at.y + 16.0, 12.0, 15.0), LAMP)
			Shapes.rect(self, Rect2(at.x - 8.0, at.y + 14.0, 16.0, 4.0), OUTLINE)


## A wooden deck slung under a striped balloon. Only the deck is solid.
func _draw_airship(r: Rect2, index: int) -> void:
	var bob := sin(_time * 1.3 + index * 2.0) * 5.0
	var top := Vector2(r.get_center().x, r.position.y - 170.0 + bob)
	# Rigging
	for dx: float in [-0.42, -0.15, 0.15, 0.42]:
		_line(Vector2(r.get_center().x + r.size.x * dx, r.position.y), top + Vector2(r.size.x * dx * 0.8, 52.0), 2.5, OUTLINE)
	# Envelope
	Shapes.ellipse(self, top, r.size.x * 0.56 + 4.0, 74.0, OUTLINE)
	Shapes.ellipse(self, top, r.size.x * 0.56, 70.0, Color("f4ead2"))
	Shapes.ellipse(self, top, r.size.x * 0.36, 70.0, Color("e2574c"))
	Shapes.ellipse(self, top, r.size.x * 0.16, 70.0, Color("f4ead2"))
	Shapes.ellipse(self, top + Vector2(-r.size.x * 0.2, -26.0), r.size.x * 0.18, 16.0, Color(1, 1, 1, 0.35))
	# Deck with a rail post at each end
	_box(r, CRATE.darkened(0.15))
	Shapes.rect(self, Rect2(r.position.x, r.position.y, r.size.x, 5.0), CRATE_LIGHT)
	var px := r.position.x + 30.0
	while px < r.end.x - 20.0:
		_line(Vector2(px, r.position.y), Vector2(px, r.end.y), 2.0, Color(OUTLINE, 0.5))
		px += 46.0
	Shapes.ellipse(self, Vector2(r.get_center().x, r.end.y + 9.0), r.size.x * 0.38, 9.0, OUTLINE)
	Shapes.ellipse(self, Vector2(r.get_center().x, r.end.y + 7.0), r.size.x * 0.36, 7.0, CRATE.darkened(0.35))


## A pole with a pennant that ripples.
func _draw_flag(at: Vector2, color: Color) -> void:
	var top := at + Vector2(0.0, -88.0)
	_line(at, top, 7.0, OUTLINE)
	_line(at, top, 3.0, Color("c9ccd6"))
	Shapes.disc(self, top, 4.5, OUTLINE)
	Shapes.disc(self, top, 2.6, Color("e9c46a"))
	for row in 6:
		var length := 56.0 * (1.0 - absf(row - 2.5) * 0.14)
		var prev := top + Vector2(2.0, 5.0 + row * 5.0)
		var seg := 6
		for s in range(1, seg + 1):
			var u := float(s) / float(seg)
			var cur := top + Vector2(2.0 + length * u, 5.0 + row * 5.0 + sin(_time * 6.0 - u * 5.0) * 5.0 * u)
			_line(prev, cur, 6.0, color.darkened(0.12 if row % 2 == 0 else 0.0))
			prev = cur


# --- Light ---------------------------------------------------------------------

func _draw_glow() -> void:
	var w := sim.world
	for h in w.hazards:
		var r: Rect2 = h["rect"]
		var x := r.position.x + 30.0
		while x < r.end.x:
			var flick := 0.8 + 0.2 * sin(_time * 3.0 + x * 0.05)
			Shapes.disc(self, Vector2(x, r.position.y + 6.0), 78.0, Color(1.0, 0.45, 0.1, 0.10 * flick))
			x += 60.0
	for i in w.pads.size():
		var r: Rect2 = w.pads[i]["rect"]
		Shapes.ellipse(self, Vector2(r.get_center().x, r.end.y - 12.0), r.size.x * 0.6, 16.0 + _pad_flash[i] * 30.0,
				Color(PAD, 0.22 + _pad_flash[i] * 0.5))
	for i in w.rings.size():
		var ring := w.rings[i]
		Shapes.disc(self, ring["pos"], float(ring["radius"]) * (0.85 + _ring_flash[i] * 0.6), Color(RING, 0.07 + _ring_flash[i] * 0.3))
	for i in w.teleporters.size():
		var tp := w.teleporters[i]
		var col := DOOR_COLORS[i % DOOR_COLORS.size()]
		for at: Vector2 in [tp["a"], tp["b"]]:
			var mid := MapObjects.door_rect(at, tp["size"]).get_center()
			Shapes.disc(self, mid, 44.0 + _door_flash[i] * 40.0, Color(col, 0.16 + _door_flash[i] * 0.4))
	for i in w.barrels.size():
		if sim.barrel_fuse[i] > 0.0:
			Shapes.disc(self, MapObjects.barrel_rect(w.barrels[i]).get_center(), 46.0, Color(1.0, 0.6, 0.2, 0.5))
	for i in w.platforms.size():
		var r := _platform_rect(i)
		Shapes.ellipse(self, Vector2(r.get_center().x, r.end.y + 6.0), r.size.x * 0.4, 9.0, Color(0.4, 0.8, 1.0, 0.25))
	var n := 0
	for p in w.props:
		if p["kind"] != "lantern":
			continue
		n += 1
		var at: Vector2 = p["pos"] + Vector2(0.0, 24.0)
		var flick := 0.85 + 0.15 * sin(_time * 9.0 + n * 2.1) * sin(_time * 5.3 + n)
		Shapes.disc(self, at, 120.0, Color(1.0, 0.72, 0.35, 0.09 * flick))
		Shapes.disc(self, at, 54.0, Color(1.0, 0.78, 0.4, 0.16 * flick))
		Shapes.disc(self, at, 16.0, Color(1.0, 0.9, 0.6, 0.55 * flick))
