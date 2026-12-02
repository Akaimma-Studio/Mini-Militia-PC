class_name MapObjects
extends RefCounted
## Shapes and motion of the interactive things a map can place. Pure functions
## of the map definition, so the server and a predicting client agree.

const BARREL_W := 28.0
const BARREL_H := 40.0


static func barrel_rect(def: Dictionary) -> Rect2:
	var at: Vector2 = def["pos"]
	return Rect2(at.x - BARREL_W * 0.5, at.y - BARREL_H, BARREL_W, BARREL_H)


## A teleporter door standing on the ground point `at`.
static func door_rect(at: Vector2, size: Vector2) -> Rect2:
	return Rect2(at.x - size.x * 0.5, at.y - size.y, size.x, size.y)


## Ticks a platform takes to cross its track, and ticks it waits at each end.
static func platform_travel(def: Dictionary, tick_rate: int) -> int:
	var from: Vector2 = def["from"]
	var to: Vector2 = def["to"]
	return maxi(1, int(round(from.distance_to(to) / maxf(1.0, def["speed"]) * tick_rate)))


static func platform_hold(def: Dictionary, tick_rate: int) -> int:
	return maxi(0, int(round(float(def["pause"]) * tick_rate)))


## Top-left corner of a platform at a given phase (in ticks). It runs out,
## waits, runs back, waits, easing in and out of each run.
static func platform_pos(def: Dictionary, phase: int, travel: int, hold: int) -> Vector2:
	var cycle := 2 * (travel + hold)
	var ph := posmod(phase, cycle)
	var t := 0.0
	if ph < travel:
		t = float(ph) / float(travel)
	elif ph < travel + hold:
		t = 1.0
	elif ph < 2 * travel + hold:
		t = 1.0 - float(ph - travel - hold) / float(travel)
	t = t * t * (3.0 - 2.0 * t)
	var from: Vector2 = def["from"]
	var to: Vector2 = def["to"]
	# Snapped to sixteenths of a pixel so the arithmetic is exact everywhere.
	return (from.lerp(to, t) * 16.0).round() / 16.0
