class_name PlayerView
extends Node2D
## Draws one trooper from its PlayerState: helmet, scarf, jetpack and whatever
## weapon is in hand. Purely presentational: it keeps its own animation timers
## and never writes to the simulation.

const OUTLINE := Color("1a1420")
const OUTLINE_W := 2.5
const PACK := Color("69738a")
const PACK_DARK := Color("3b4254")
const GUN_DARK := Color("2b3044")
const GUN_MID := Color("5d6684")
const WOOD := Color("a06c3a")
const OLIVE := Color("66783f")
const PANTS := Color("46506a")
const BOOT := Color("2a2530")
const SCARF := Color("f7efdc")
const SKINS: Array[Color] = [Color("f3c9a0"), Color("d9a273"), Color("a8744d"), Color("f7d9bd")]

const PALETTE: Array[Color] = [
	Color("ff7f1f"), Color("2ed3c6"), Color("ff6b9d"), Color("a3e048"),
	Color("ffd93b"), Color("5aa9ff"), Color("ff5a4f"), Color("b388ff"),
]

var state: PlayerState
var tuning: Tuning
var weapons: WeaponDB
var world: World
var is_local: bool = false

## Simulation positions of the last two ticks; drawing interpolates between them.
var prev_pos: Vector2
var cur_pos: Vector2
## In a network game: how far the figure is drawn from where the simulation
## now says it is, after a correction moved it. Eases to zero.
var net_offset: Vector2 = Vector2.ZERO
var render_pos: Vector2

## Aim used for drawing. The local player gets the live mouse angle every frame.
var shown_aim: float = 0.0
var use_live_aim: bool = false
var live_aim: float = 0.0

var squash: float = 0.0
var flash: float = 0.0
var kick: float = 0.0
## 1 right after a melee swing, fading to 0.
var swing: float = 0.0
var _crouch: float = 0.0
## How far the drawing is lowered so the feet meet a slope. The collision box
## rests on its uphill corner, which leaves the middle of the body in the air.
var _sink: float = 0.0
var _run_phase: float = 0.0
var _time: float = 0.0
var _font: Font
var _xf := Transform2D.IDENTITY


static func color_for(index: int) -> Color:
	return PALETTE[index % PALETTE.size()]


func _ready() -> void:
	_font = ThemeDB.fallback_font


func snap() -> void:
	net_offset = Vector2.ZERO
	prev_pos = state.pos
	cur_pos = state.pos
	render_pos = state.pos
	position = state.pos


func on_tick() -> void:
	prev_pos = cur_pos
	net_offset = net_offset * 0.82 if net_offset.length_squared() > 0.04 else Vector2.ZERO
	cur_pos = state.pos + net_offset
	if prev_pos.distance_squared_to(cur_pos) > 250.0 * 250.0:
		prev_pos = cur_pos  # teleport (respawn): do not smear across the map


func facing() -> float:
	return 1.0 if cos(shown_aim) >= 0.0 else -1.0


func shoulder_y() -> float:
	return lerpf(-6.0, 4.0, _crouch)


## World position of the jetpack nozzles, for exhaust particles.
func nozzle_pos() -> Vector2:
	return render_pos + Vector2(-15.0 * facing(), 14.0)


func _process(delta: float) -> void:
	_time += delta
	render_pos = prev_pos.lerp(cur_pos, Engine.get_physics_interpolation_fraction())
	visible = state.alive
	var want_sink := 0.0
	if state.alive and state.on_ground and world != null:
		var feet := render_pos + Vector2(0.0, tuning.body_half_h)
		var g := world.ground_below(feet, 24.0)
		if g != INF:
			want_sink = clampf(g - feet.y, 0.0, 18.0)
	_sink = lerpf(_sink, want_sink, 1.0 - exp(-delta * 22.0))
	position = render_pos + Vector2(0.0, _sink)
	if not state.alive:
		return
	if use_live_aim:
		shown_aim = live_aim
	else:
		shown_aim = lerp_angle(shown_aim, state.aim_angle, 1.0 - exp(-delta * 30.0))
	if state.on_ground:
		_run_phase += state.vel.x * facing() * delta * 0.045
	_crouch = move_toward(_crouch, 1.0 if state.crouching else 0.0, delta * 9.0)
	squash = move_toward(squash, 0.0, delta * 5.0)
	flash = move_toward(flash, 0.0, delta * 9.0)
	kick = move_toward(kick, 0.0, delta * 60.0)
	swing = move_toward(swing, 0.0, delta * 5.0)
	modulate.a = (0.55 + 0.35 * sin(_time * 26.0)) if state.protect_left > 0.0 else 1.0
	queue_redraw()


# --- Primitives (all batched through Shapes) ---------------------------------

func _use(xf: Transform2D) -> void:
	_xf = xf
	draw_set_transform_matrix(xf)


func _disc(c: Vector2, r: float, col: Color) -> void:
	Shapes.disc(self, c, r, col)


func _line(a: Vector2, b: Vector2, width: float, col: Color) -> void:
	Shapes.line(self, _xf, a, b, width, col)


func _cap(a: Vector2, b: Vector2, r: float, col: Color) -> void:
	Shapes.capsule(self, _xf, a, b, r, col)


func _ocap(a: Vector2, b: Vector2, r: float, col: Color) -> void:
	_cap(a, b, r + OUTLINE_W, OUTLINE)
	_cap(a, b, r, col)


func _odisc(c: Vector2, r: float, col: Color) -> void:
	_disc(c, r + OUTLINE_W, OUTLINE)
	_disc(c, r, col)


func _rect(r: Rect2, col: Color) -> void:
	Shapes.rect(self, r, col)


func _box(x: float, y: float, w: float, h: float, col: Color, k: Vector2 = Vector2.ZERO) -> void:
	var r := Rect2(k.x + x, k.y + y, w, h)
	_rect(r.grow(OUTLINE_W - 0.5), OUTLINE)
	_rect(r, col)


# --- The trooper -------------------------------------------------------------

func _draw() -> void:
	if state == null or not state.alive:
		return
	var f := facing()
	var base := color_for(state.color_index)
	var body := base.lerp(Color.WHITE, flash)
	var dark := base.darkened(0.4).lerp(Color.WHITE, flash)
	var light := base.lightened(0.25).lerp(Color.WHITE, flash)
	var pants := PANTS.lerp(Color.WHITE, flash)
	var skin := SKINS[state.color_index % SKINS.size()].lerp(Color.WHITE, flash)
	var hh := tuning.body_half_h

	# Squash and stretch about the feet, a lean into motion, and the crouch.
	var sy := (1.0 - squash * 0.22) * lerpf(1.0, 0.72, _crouch)
	var sx := (1.0 + squash * 0.18) * lerpf(1.0, 1.1, _crouch)
	var lean := clampf(state.vel.x / 520.0, -1.0, 1.0) * 0.13
	_use(Transform2D(lean, Vector2(sx * f, sy), 0.0, Vector2(0.0, hh * (1.0 - sy))))

	# Scarf, streaming behind
	var lvx := state.vel.x * f
	var neck := Vector2(-5.0, -12.0)
	var s1 := neck + Vector2(-9.0 - clampf(lvx * 0.012, -4.0, 7.0), 3.0 - clampf(state.vel.y * 0.008, -6.0, 6.0) + sin(_time * 9.0) * 1.5)
	var s2 := s1 + Vector2(-8.0 - clampf(lvx * 0.012, -3.0, 6.0), 4.0 - clampf(state.vel.y * 0.01, -7.0, 6.0) + sin(_time * 9.0 + 1.3) * 2.2)
	_ocap(neck, s1, 2.8, SCARF)
	_ocap(s1, s2, 2.1, SCARF)

	# Legs
	var l_foot: Vector2
	var r_foot: Vector2
	var spread := lerpf(6.0, 10.0, _crouch)
	if state.on_ground and absf(state.vel.x) > 25.0:
		var s := sin(_run_phase)
		var c := cos(_run_phase)
		l_foot = Vector2(-4.0 + s * 9.0, 26.5 - maxf(0.0, c) * 6.0)
		r_foot = Vector2(4.0 - s * 9.0, 26.5 - maxf(0.0, -c) * 6.0)
	elif state.on_ground:
		l_foot = Vector2(-spread, 26.5)
		r_foot = Vector2(spread, 26.5)
	else:
		var trail := clampf(state.vel.y / 900.0, -1.0, 1.0)
		l_foot = Vector2(-8.0, 23.0 - trail * 3.0)
		r_foot = Vector2(2.0, 25.5 - trail * 4.0)
	_ocap(Vector2(-4.0, 12.0), l_foot, 4.5, pants.darkened(0.25))
	_ocap(l_foot, l_foot + Vector2(4.5, 0.0), 4.0, BOOT)
	_ocap(Vector2(4.0, 12.0), r_foot, 4.5, pants)
	_ocap(r_foot, r_foot + Vector2(4.5, 0.0), 4.0, BOOT)

	# Jetpack
	_ocap(Vector2(-15.0, -9.0), Vector2(-15.0, 5.0), 6.5, PACK)
	_line(Vector2(-18.0, -7.0), Vector2(-18.0, 2.0), 2.0, PACK.lightened(0.3))
	_line(Vector2(-20.0, -1.0), Vector2(-10.0, -1.0), 3.0, base)
	_ocap(Vector2(-17.5, 10.0), Vector2(-17.5, 12.0), 2.6, PACK_DARK)
	_ocap(Vector2(-12.5, 10.0), Vector2(-12.5, 12.0), 2.6, PACK_DARK)

	# Torso: vest, strap, belt
	_ocap(Vector2(0.0, -6.0), Vector2(0.0, 8.0), 11.0, body)
	_line(Vector2(-7.5, -13.0), Vector2(6.0, 4.0), 3.0, dark)
	_line(Vector2(-10.5, 9.0), Vector2(10.5, 9.0), 3.6, GUN_DARK)
	_disc(Vector2(2.5, 9.0), 1.9, Color("e9c46a"))

	# Head: face under a helmet with a brim
	var local_angle := atan2(sin(shown_aim), cos(shown_aim) * f)
	var look := clampf(sin(local_angle), -1.0, 1.0)
	var head := Vector2(1.0, -21.0)
	var dome := Vector2(0.0, -23.5)
	_disc(head, 10.5 + OUTLINE_W, OUTLINE)
	_disc(dome, 11.6 + OUTLINE_W, OUTLINE)
	_disc(head, 10.5, skin)
	_disc(dome, 11.6, body.darkened(0.08))
	_cap(dome + Vector2(-6.5, -5.0), dome + Vector2(-3.0, -7.5), 1.6, Color(1, 1, 1, 0.35))
	_disc(Vector2(3.5, -17.5 + look * 1.5), 7.6, skin)
	_cap(Vector2(-10.5, -21.5), Vector2(12.0, -21.5 + look), 2.0 + 1.6, OUTLINE)
	_cap(Vector2(-10.5, -21.5), Vector2(12.0, -21.5 + look), 2.0, dark)
	_disc(Vector2(7.2, -17.0 + look * 2.0), 1.8, OUTLINE)
	_line(Vector2(5.5, -12.6 + look * 1.5), Vector2(8.5, -12.9 + look * 1.5), 1.3, OUTLINE)

	# Arm and weapon, rotated to the true aim direction
	var def := weapons.get_def(state.weapon_id) if weapons != null else null
	var reload_tilt := 0.0
	if state.reload_left > 0.0:
		reload_tilt = 0.55 * sin(clampf(state.reload_left, 0.0, 1.0) * PI)
	var swing_tilt := -1.1 * swing * swing
	_use(Transform2D(0.0, Vector2(f, 1.0), 0.0, Vector2.ZERO)
			* Transform2D(local_angle + reload_tilt + swing_tilt, Vector2(0.0, shoulder_y())))
	_draw_gun(def.view_style if def != null else "rifle", Vector2(-kick, 0.0), base, body, dark, state.reload_left > 0.0)

	# Name and health bar for everyone but yourself
	_use(Transform2D.IDENTITY)
	if not is_local:
		var fs := 15
		var w := _font.get_string_size(state.name, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
		var at := Vector2(-w * 0.5, -60.0)
		draw_string_outline(_font, at, state.name, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, 5, OUTLINE)
		draw_string(_font, at, state.name, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, base.lightened(0.35))
		var frac := clampf(state.health / tuning.health_max, 0.0, 1.0)
		var bar := Rect2(-20.0, -54.0, 40.0, 5.0)
		_rect(bar.grow(2.0), OUTLINE)
		_rect(bar, Color("3a2030"))
		_rect(Rect2(bar.position, Vector2(bar.size.x * frac, bar.size.y)), Color("7ee06a").lerp(Color("ff5a4f"), 1.0 - frac))
		if state.armor > 0.0:
			var af := clampf(state.armor / tuning.armor_max, 0.0, 1.0)
			_rect(Rect2(bar.position + Vector2(0.0, -4.0), Vector2(bar.size.x * af, 2.5)), Color("7fc8ff"))


## The supporting arm, the weapon (shared art) and the front hand.
func _draw_gun(style: String, k: Vector2, base: Color, body: Color, dark: Color, reloading: bool) -> void:
	_ocap(k, k + Vector2(12.0, 3.0), 4.0, dark)
	var hand := GunArt.draw(self, style, k, base, reloading)
	_odisc(k + hand, 4.0, body)
