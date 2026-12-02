class_name CameraRig
extends Camera2D
## Follows a focus point, leans toward the cursor and shakes on impact.

## Higher is snappier.
var follow_rate: float = 16.0
## Fraction of the cursor offset from screen centre that the view leans by.
var look_ahead: float = 0.18
var max_shake: float = 14.0
## Scales every shake request; lower is steadier.
var shake_scale: float = 0.6
## Below 1 shows more of the map.
var base_zoom: float = 0.85

var bounds: Rect2
var _shake: float = 0.0
var _centre: Vector2
var _has_centre: bool = false


func _ready() -> void:
	position_smoothing_enabled = false
	zoom = Vector2(base_zoom, base_zoom)
	make_current()


func add_shake(amount: float) -> void:
	_shake = minf(_shake + amount * shake_scale, max_shake)


func jump_to(point: Vector2) -> void:
	_centre = _clamped(point)
	_has_centre = true
	global_position = _centre


func update_rig(focus: Vector2, cursor_offset: Vector2, delta: float) -> void:
	var desired := _clamped(focus + cursor_offset * look_ahead)
	if not _has_centre:
		_centre = desired
		_has_centre = true
	_centre = _centre.lerp(desired, 1.0 - exp(-delta * follow_rate))
	var jitter := Vector2.ZERO
	if _shake > 0.05:
		jitter = Vector2(randf_range(-1.0, 1.0), randf_range(-1.0, 1.0)) * _shake
		_shake *= exp(-delta * 11.0)
	else:
		_shake = 0.0
	global_position = _centre + jitter
	force_update_scroll()


func view_centre() -> Vector2:
	return _centre


func _clamped(p: Vector2) -> Vector2:
	if bounds.size == Vector2.ZERO:
		return p
	var half := get_viewport_rect().size * 0.5 / zoom
	var out := p
	if bounds.size.x <= half.x * 2.0:
		out.x = bounds.get_center().x
	else:
		out.x = clampf(p.x, bounds.position.x + half.x, bounds.end.x - half.x)
	if bounds.size.y <= half.y * 2.0:
		out.y = bounds.get_center().y
	else:
		out.y = clampf(p.y, bounds.position.y + half.y, bounds.end.y - half.y)
	return out
