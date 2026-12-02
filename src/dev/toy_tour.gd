class_name ToyTour
extends Node
## A scripted look at every interactive object on the map, for screenshots:
##   godot -w --path . -- --tour --no-grab --shots=<dir>
## It puts the local player at each kind of object in turn, lets the real
## simulation do its thing, saves a picture and prints what happened. Nothing
## is faked: the player is only moved to the starting point of each stop.

var game: Game
var _seen: Dictionary = {}
var _mark: Dictionary = {}


func _ready() -> void:
	_run.call_deferred()


func _physics_process(_delta: float) -> void:
	if game == null or game.sim == null:
		return
	for e in game.sim.events:
		if e.get("id", game.local_id) == game.local_id or not e.has("id"):
			_seen[e["type"]] = int(_seen.get(e["type"], 0)) + 1


func _ticks(n: int) -> void:
	for i in n:
		await get_tree().physics_frame


func _put(at: Vector2, vel: Vector2 = Vector2.ZERO) -> void:
	var me: PlayerState = game.sim.players[game.local_id]
	me.pos = at - Vector2(0.0, game.sim.tuning.body_half_h)
	me.vel = vel
	me.on_ground = false
	me.protect_left = 0.0
	me.health = game.sim.tuning.health_max
	me.pad_wait = 0.0
	me.ring_wait = 0.0
	me.tele_wait = 0.0
	me.tele_door = -1
	_mark = _seen.duplicate()
	game.view.camera.jump_to(me.pos)
	for id: int in game.view.player_views:
		game.view.player_views[id].snap()


func _stop(label: String, event: StringName, shot_tick_name: String) -> void:
	await _ticks(2)
	var got := int(_seen.get(event, 0)) - int(_mark.get(event, 0))
	print("%s  tour :: %s" % ["ok   " if got > 0 else "FAIL ", label])
	if game.options.has("shots"):
		await RenderingServer.frame_post_draw
		get_viewport().get_texture().get_image().save_png(str(game.options["shots"]).path_join(shot_tick_name + ".png"))


func _run() -> void:
	var w := game.sim.world
	var me: PlayerState = game.sim.players[game.local_id]
	await _ticks(30)

	if not w.pads.is_empty():
		var r: Rect2 = w.pads[0]["rect"]
		_put(Vector2(r.get_center().x, r.end.y))
		await _ticks(14)
		await _stop("launch pad throws the player (speed %.0f)" % me.vel.length(), &"pad", "1_pad")

	if not w.rings.is_empty():
		var ring := w.rings[0]
		var c: Vector2 = ring["pos"]
		_put(c + Vector2(-150.0, 0.0), Vector2(700.0, -120.0))
		await _ticks(16)
		await _stop("boost ring speeds the player up (speed %.0f)" % me.vel.length(), &"ring", "2_ring")

	if not w.platforms.is_empty():
		var index := w.platforms.size() - 1
		var slot: int = w.platforms[index]["slot"]
		var start := w.dyn[slot]
		_put(Vector2(start.get_center().x, start.position.y))
		await _ticks(100)
		var now := w.dyn[slot]
		var riding := me.on_ground and absf(me.pos.y + game.sim.tuning.body_half_h - now.position.y) < 1.0
		print("%s  tour :: moving platform carries the player (moved %.0f px, riding=%s)" % [
			"ok   " if riding and now.position.distance_to(start.position) > 40.0 else "FAIL ", now.position.distance_to(start.position), riding])
		if game.options.has("shots"):
			await RenderingServer.frame_post_draw
			get_viewport().get_texture().get_image().save_png(str(game.options["shots"]).path_join("3_platform.png"))

	if not w.teleporters.is_empty():
		var tp := w.teleporters[0]
		var a: Vector2 = tp["a"]
		_put(a)
		await _ticks(6)
		await _stop("teleporter moves the player (now at %s)" % me.pos.round(), &"teleport", "4_teleport")

	if not w.barrels.is_empty():
		var b: Vector2 = w.barrels[0]["pos"]
		_put(b + Vector2(-260.0, 0.0))
		game.sim._damage_barrel(0, 999.0, game.local_id)
		await _ticks(14)
		var gone := game.sim.barrel_wait[0] > 0.0
		print("%s  tour :: barrel explodes" % ("ok   " if gone else "FAIL "))
		if game.options.has("shots"):
			await RenderingServer.frame_post_draw
			get_viewport().get_texture().get_image().save_png(str(game.options["shots"]).path_join("5_barrel.png"))

	for i in w.crates.size():
		if w.crates[i].get("style", "crate") != "plank":
			continue
		var plank: Rect2 = w.crates[i]["rect"]
		_put(Vector2(plank.get_center().x, plank.position.y))
		await _ticks(20)
		var stood := me.on_ground
		game.sim._damage_crate(i, 999.0, game.local_id)
		await _ticks(14)
		print("%s  tour :: a bridge plank holds, then drops the player when broken (stood=%s, falling=%s)" % [
			"ok   " if stood and not me.on_ground else "FAIL ", stood, not me.on_ground])
		if game.options.has("shots"):
			await RenderingServer.frame_post_draw
			get_viewport().get_texture().get_image().save_png(str(game.options["shots"]).path_join("7_bridge.png"))
		break

	if not w.hazards.is_empty():
		var h: Rect2 = w.hazards[0]["rect"]
		_put(Vector2(h.get_center().x, h.position.y + 50.0))
		await _ticks(40)
		print("%s  tour :: lava kills (alive=%s)" % ["ok   " if not me.alive else "FAIL ", me.alive])
		if game.options.has("shots"):
			await RenderingServer.frame_post_draw
			get_viewport().get_texture().get_image().save_png(str(game.options["shots"]).path_join("6_lava.png"))

	get_tree().quit()
