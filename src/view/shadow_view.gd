class_name ShadowView
extends Node2D
## Soft blob shadows on whatever surface is under each character. They fade
## with height, which makes altitude readable during jetpack flight.

const MAX_HEIGHT := 520.0

var world: World
var tuning: Tuning
var player_views: Dictionary = {}


func _process(_delta: float) -> void:
	queue_redraw()


func _draw() -> void:
	if world == null:
		return
	for id: int in player_views:
		var pv: PlayerView = player_views[id]
		if not pv.state.alive:
			continue
		var feet := pv.render_pos + Vector2(0.0, tuning.body_half_h)
		var ground := world.ground_below(feet, MAX_HEIGHT)
		if ground == INF:
			continue
		var k := 1.0 - clampf((ground - feet.y) / MAX_HEIGHT, 0.0, 1.0)
		var radius := lerpf(10.0, 22.0, k)
		Shapes.ellipse(self, Vector2(feet.x, ground + 1.0), radius, radius * 0.28, Color(0.03, 0.04, 0.1, 0.4 * k))
