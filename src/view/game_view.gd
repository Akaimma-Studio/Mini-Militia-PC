class_name GameView
extends Node2D
## Everything you see in the world: backdrop, map, pickups, characters,
## projectiles and effects. It reads the simulation and its events and never
## changes them.

var sim: GameSim
var local_id: int = 0
var camera: CameraRig
var fx: Effects
var glow: Effects
var player_views: Dictionary = {}  # id -> PlayerView

## When active, this world point is used as the aim target instead of the mouse.
var aim_override_active: bool = false
var aim_override: Vector2 = Vector2.ZERO

## Short-lived feedback values the HUD reads.
var hit_marker: float = 0.0
var head_marker: float = 0.0
var kill_marker: float = 0.0
var hurt_flash: float = 0.0

var _backdrops: Array[BackdropLayer] = []
var _object_views: Array[ObjectView] = []
var _players_root: Node2D
var _exhaust_debt: Dictionary = {}
var _trail_debt: float = 0.0


func setup(p_sim: GameSim, p_local_id: int) -> void:
	sim = p_sim
	local_id = p_local_id
	var b := sim.world.bounds

	var sky_layer := CanvasLayer.new()
	sky_layer.layer = -100
	add_child(sky_layer)
	sky_layer.add_child(SkyView.new())

	# Backdrop layers sit on the horizon when the camera is at its lowest point.
	var ground := sim.world.horizon if sim.world.horizon > 0.0 else b.end.y - 130.0
	_add_backdrop(BackdropLayer.Kind.RIDGE, 0.08, Color("a9c4e2"), Color("eef5fc"), ground - 150.0, 470.0, 11)
	_add_backdrop(BackdropLayer.Kind.RIDGE, 0.18, Color("7ea6c9"), Color("cfe2f2"), ground - 60.0, 330.0, 23)
	_add_backdrop(BackdropLayer.Kind.PINES, 0.36, Color("4f8f7c"), Color("b9e3b0"), ground + 20.0, 250.0, 37)
	_add_backdrop(BackdropLayer.Kind.PINES, 0.60, Color("2f6a55"), Color("8fd08a"), ground + 60.0, 340.0, 53)

	var map_view := MapView.new()
	map_view.world = sim.world
	add_child(map_view)

	var pickups := PickupView.new()
	pickups.sim = sim
	add_child(pickups)

	var objects := ObjectView.new()
	objects.setup(sim)
	add_child(objects)
	_object_views.append(objects)

	var shadows := ShadowView.new()
	shadows.world = sim.world
	shadows.tuning = sim.tuning
	shadows.player_views = player_views
	add_child(shadows)

	_players_root = Node2D.new()
	add_child(_players_root)

	var additive := CanvasItemMaterial.new()
	additive.blend_mode = CanvasItemMaterial.BLEND_MODE_ADD

	# Grass and bushes that stand in front of the characters.
	var front := MapView.new()
	front.world = sim.world
	front.foreground = true
	add_child(front)

	var bodies := ProjectileView.new()
	bodies.sim = sim
	bodies.solid = true
	add_child(bodies)
	var tracers := ProjectileView.new()
	tracers.sim = sim
	tracers.material = additive
	add_child(tracers)

	var lights := ObjectView.new()
	lights.glow_pass = true
	lights.material = additive
	lights.setup(sim)
	add_child(lights)
	_object_views.append(lights)

	fx = Effects.new()
	add_child(fx)
	glow = Effects.new()
	glow.material = additive
	add_child(glow)

	camera = CameraRig.new()
	camera.bounds = b
	add_child(camera)

	_sync_players()
	var me: PlayerView = player_views.get(local_id)
	if me != null:
		camera.jump_to(me.cur_pos)


func _add_backdrop(kind: BackdropLayer.Kind, factor: float, color: Color, accent: Color, base_y: float, height: float, layer_seed: int) -> void:
	var layer := BackdropLayer.new()
	layer.kind = kind
	layer.factor = factor
	layer.color = color
	layer.accent = accent
	layer.base_y = base_y
	layer.height = height
	layer.layer_seed = layer_seed
	layer.x_from = sim.world.bounds.position.x - 200.0
	layer.x_to = sim.world.bounds.end.x + 200.0
	add_child(layer)
	_backdrops.append(layer)


## World point the local player is aiming at.
func aim_point() -> Vector2:
	if aim_override_active:
		return aim_override
	return get_global_mouse_position()


## Call once after every simulation step.
func on_tick() -> void:
	_sync_players()
	for id: int in player_views:
		player_views[id].on_tick()
	for ov in _object_views:
		ov.on_tick()
	for e in sim.events:
		_handle_event(e)


func _sync_players() -> void:
	# A figure goes when its player has left, and also when the id now belongs
	# to somebody else (a bot that stepped aside for a person in the same tick).
	for id: int in player_views.keys():
		if not sim.players.has(id) or player_views[id].state != sim.players[id]:
			player_views[id].queue_free()
			player_views.erase(id)
	for id in sim.order:
		if not player_views.has(id):
			var pv := PlayerView.new()
			pv.state = sim.players[id]
			pv.tuning = sim.tuning
			pv.weapons = sim.weapons
			pv.world = sim.world
			pv.is_local = id == local_id
			pv.snap()
			_players_root.add_child(pv)
			player_views[id] = pv


func _process(delta: float) -> void:
	if sim == null:
		return
	hit_marker = maxf(0.0, hit_marker - delta * 5.0)
	head_marker = maxf(0.0, head_marker - delta * 3.0)
	kill_marker = maxf(0.0, kill_marker - delta * 1.6)
	hurt_flash = maxf(0.0, hurt_flash - delta * 2.2)

	var f := Engine.get_physics_interpolation_fraction()
	var vp := get_viewport_rect().size
	var me: PlayerView = player_views.get(local_id)
	var focus := sim.world.bounds.get_center()
	if me != null:
		focus = me.prev_pos.lerp(me.cur_pos, f)
		# Long-range weapons let the view lean further toward the cursor.
		var def := sim.weapons.get_def(me.state.weapon_id)
		var want := def.look_ahead if def != null else 0.18
		camera.look_ahead = lerpf(camera.look_ahead, want, 1.0 - exp(-delta * 6.0))

	var cursor_offset: Vector2
	if aim_override_active:
		cursor_offset = (aim_override - focus).limit_length(420.0)
	else:
		cursor_offset = (get_viewport().get_mouse_position() - vp * 0.5) / camera.zoom.x
	camera.update_rig(focus, cursor_offset, delta)

	# Parallax: layers line up with the map when the camera sits at its lowest point.
	var b := sim.world.bounds
	var ref := Vector2(b.get_center().x, b.end.y - vp.y * 0.5 / camera.zoom.y)
	var cam := camera.view_centre()
	for layer in _backdrops:
		layer.position = (cam - ref) * (1.0 - layer.factor)

	if me != null:
		me.use_live_aim = true
		me.live_aim = (aim_point() - (focus + Vector2(0.0, me.shoulder_y()))).angle()

	for id: int in player_views:
		var pv: PlayerView = player_views[id]
		if pv.state.alive and pv.state.jetting:
			_emit_exhaust(id, pv, delta)

	# Smoke behind rockets
	_trail_debt += delta * 70.0
	var puffs := int(_trail_debt)
	_trail_debt -= puffs
	if puffs > 0:
		for pr in sim.projectiles:
			if pr.kind != &"rocket":
				continue
			var at := pr.prev_pos.lerp(pr.pos, f) - pr.vel.normalized() * 24.0
			for i in puffs:
				fx.spawn(Effects.DOT, at + Vector2(randf_range(-3.0, 3.0), randf_range(-3.0, 3.0)), Vector2(randf_range(-20.0, 20.0), randf_range(-30.0, 10.0)),
						randf_range(0.4, 0.8), 5.0, 14.0, Color(0.92, 0.92, 0.95, 0.5), Color(0.8, 0.8, 0.85, 0.0), -20.0, 1.0)


func _emit_exhaust(id: int, pv: PlayerView, delta: float) -> void:
	var boosted := pv.state.boost_left > 0.0
	var debt: float = _exhaust_debt.get(id, 0.0) + delta * (170.0 if boosted else 110.0)
	var nozzle := pv.nozzle_pos()
	var carry := pv.state.vel * 0.35
	var hot := Color(0.6, 0.9, 1.0, 0.9) if boosted else Color(1.0, 0.85, 0.4, 0.9)
	var cool := Color(0.1, 0.3, 1.0, 0.0) if boosted else Color(1.0, 0.25, 0.05, 0.0)
	while debt >= 1.0:
		debt -= 1.0
		var v := Vector2(randf_range(-55.0, 55.0), randf_range(280.0, 460.0)) + carry
		glow.spawn(Effects.DOT, nozzle + Vector2(randf_range(-3.0, 3.0), 0.0), v, randf_range(0.14, 0.28),
				randf_range(5.0, 8.0), 1.0, hot, cool)
		if randf() < 0.22:
			fx.spawn(Effects.DOT, nozzle + Vector2(0.0, 14.0), v * 0.35, randf_range(0.5, 0.9),
					4.0, 13.0, Color(0.95, 0.95, 0.98, 0.34), Color(0.9, 0.9, 0.95, 0.0), -60.0, 1.5)
	_exhaust_debt[id] = debt


# --- Events -----------------------------------------------------------------

func _handle_event(e: Dictionary) -> void:
	var type: StringName = e["type"]
	match type:
		&"shot":
			_on_shot(e)
		&"impact":
			_on_impact(e)
		&"damaged":
			_on_damaged(e)
		&"died":
			_on_died(e)
		&"spawned":
			_on_spawned(e)
		&"explosion":
			_on_explosion(e)
		&"melee":
			_on_melee(e)
		&"pickup":
			_on_pickup(e)
		&"pickup_ready":
			var at: Vector2 = e["pos"]
			glow.spawn(Effects.RING, at + Vector2(0.0, -28.0), Vector2.ZERO, 0.45, 46.0, 10.0, Color(1, 1, 1, 0.0), Color(1, 1, 1, 0.7))
		&"pad":
			_on_pad(e)
		&"ring":
			_on_ring(e)
		&"teleport":
			_on_teleport(e)
		&"barrel_lit":
			var lit_at: Vector2 = e["pos"]
			for i in 10:
				glow.spawn(Effects.STREAK, lit_at + Vector2(0.0, -18.0), Vector2(randf_range(-160.0, 160.0), randf_range(-420.0, -120.0)),
						randf_range(0.1, 0.25), 2.5, 0.5, Color(1.0, 0.9, 0.5, 1.0), Color(1.0, 0.4, 0.1, 0.0), 500.0)
		&"object_destroyed":
			if e["kind"] == &"crate":
				_on_crate_broken(e["pos"])
		&"object_respawned":
			var back_at: Vector2 = e["pos"]
			glow.spawn(Effects.RING, back_at + Vector2(0.0, -20.0), Vector2.ZERO, 0.4, 50.0, 8.0, Color(1, 1, 1, 0.0), Color(1, 1, 1, 0.6))
		&"platform_stop":
			var stop_at: Vector2 = e["pos"]
			_dust(stop_at + Vector2(-40.0, 12.0), 2, 50.0)
			_dust(stop_at + Vector2(40.0, 12.0), 2, 50.0)
		&"bounce":
			_dust(e["pos"], 2, 40.0)
		&"jumped":
			_dust(e["pos"], 5, 70.0)
		&"landed":
			var speed: float = e["speed"]
			_dust(e["pos"], int(clampf(speed / 90.0, 3.0, 12.0)), 60.0 + speed * 0.12)
			var pv: PlayerView = player_views.get(e["id"])
			if pv != null:
				pv.squash = clampf(speed / 900.0, 0.25, 1.0)
			if e["id"] == local_id:
				camera.add_shake(clampf(speed / 260.0, 0.0, 5.0))
		&"match_start":
			for id: int in player_views:
				player_views[id].snap()


func _on_shot(e: Dictionary) -> void:
	var id: int = e["id"]
	var dir: Vector2 = e["dir"]
	var pos: Vector2 = e["pos"]
	var def := sim.weapons.get_def(e["weapon"])
	var pv: PlayerView = player_views.get(id)
	if pv != null:
		pos -= pv.cur_pos - pv.prev_pos  # match where the shooter is drawn this frame
		pv.kick = def.view_kick
	var big := clampf(def.shake / 6.0, 0.3, 1.2)
	glow.spawn(Effects.DOT, pos, dir * 60.0, 0.06, 15.0 + 14.0 * big, 5.0, Color(1.0, 0.92, 0.6, 0.95), Color(1.0, 0.6, 0.2, 0.0))
	for i in 3 + int(big * 5.0):
		var v := dir.rotated(randf_range(-0.5, 0.5)) * randf_range(250.0, 620.0)
		glow.spawn(Effects.STREAK, pos, v, randf_range(0.05, 0.11), 2.5, 0.5, Color(1.0, 0.85, 0.5, 0.9), Color(1.0, 0.5, 0.1, 0.0))
	if def.kind == "rocket":
		# Back-blast
		for i in 8:
			fx.spawn(Effects.DOT, pos - dir * 50.0, -dir.rotated(randf_range(-0.5, 0.5)) * randf_range(80.0, 260.0), randf_range(0.3, 0.6),
					6.0, 16.0, Color(0.95, 0.95, 0.98, 0.45), Color(0.9, 0.9, 0.95, 0.0), -30.0, 2.0)
	else:
		# Spent casing
		var side := Vector2(-dir.y, dir.x) * (-1.0 if dir.x >= 0.0 else 1.0)
		var eject := pos - dir * (def.muzzle_length * 0.55)
		fx.spawn(Effects.DOT, eject, side * randf_range(120.0, 200.0) - dir * randf_range(40.0, 110.0) + Vector2(0.0, -80.0),
				0.55, 2.4, 2.0, Color("e8c15a"), Color(0.9, 0.75, 0.35, 0.0), 1500.0)
	if id == local_id:
		camera.add_shake(def.shake)


func _on_impact(e: Dictionary) -> void:
	var pos: Vector2 = e["pos"]
	var dir: Vector2 = e["dir"]
	if e["surface"] == &"wall":
		var n: Vector2 = e["normal"]
		var bounce := dir.bounce(n) if n != Vector2.ZERO else -dir
		glow.spawn(Effects.DOT, pos, Vector2.ZERO, 0.07, 10.0, 2.0, Color(1.0, 0.9, 0.6, 0.8), Color(1.0, 0.6, 0.2, 0.0))
		for i in 3:
			var v := bounce.rotated(randf_range(-0.8, 0.8)) * randf_range(120.0, 420.0)
			glow.spawn(Effects.STREAK, pos, v, randf_range(0.1, 0.22), 2.2, 0.4, Color(1.0, 0.8, 0.45, 0.9), Color(1.0, 0.4, 0.1, 0.0), 900.0)
		# Chips of whatever was hit
		for i in 3:
			var cv := bounce.rotated(randf_range(-1.0, 1.0)) * randf_range(60.0, 240.0)
			fx.spawn(Effects.DOT, pos, cv, randf_range(0.3, 0.6), 2.6, 1.0, Color("a98a6d"), Color(0.6, 0.5, 0.4, 0.0), 1100.0)
		fx.spawn(Effects.DOT, pos + n * 4.0, n * 40.0, 0.35, 4.0, 11.0, Color(0.9, 0.86, 0.78, 0.35), Color(0.9, 0.86, 0.78, 0.0))
	else:
		var pv: PlayerView = player_views.get(e["id"])
		var col := PlayerView.color_for(pv.state.color_index) if pv != null else Color.WHITE
		var head: bool = e.get("head", false)
		for i in (10 if head else 6):
			var v := (-dir).rotated(randf_range(-1.0, 1.0)) * randf_range(90.0, 330.0)
			fx.spawn(Effects.DOT, pos, v, randf_range(0.2, 0.4), 3.2, 0.6, col.lightened(0.4), Color(col, 0.0), 700.0)
		glow.spawn(Effects.DOT, pos, Vector2.ZERO, 0.08, 18.0 if head else 12.0, 3.0, Color(1.0, 1.0, 1.0, 0.7), Color(1.0, 1.0, 1.0, 0.0))


func _on_damaged(e: Dictionary) -> void:
	var id: int = e["id"]
	var pv: PlayerView = player_views.get(id)
	if pv != null:
		pv.flash = 1.0
	var amount: float = e["amount"] + e.get("armor", 0.0)
	var head: bool = e.get("head", false)
	if e["by"] == local_id and id != local_id:
		hit_marker = 1.0
		if head:
			head_marker = 1.0
		var at: Vector2 = e["pos"]
		var col := Color("ffd23f") if head else Color("fff1b8")
		fx.spawn_text(at + Vector2(randf_range(-10.0, 10.0), -26.0), str(int(round(amount))), col, 28.0 if head else 22.0)
	if id == local_id:
		hurt_flash = minf(1.0, hurt_flash + 0.25 + amount / 60.0)
		camera.add_shake(3.0 + amount * 0.25)


func _on_died(e: Dictionary) -> void:
	var pos: Vector2 = e["pos"]
	var id: int = e["id"]
	var pv: PlayerView = player_views.get(id)
	var col := PlayerView.color_for(pv.state.color_index) if pv != null else Color.WHITE
	var vel: Vector2 = e["vel"]
	glow.spawn(Effects.DOT, pos, Vector2.ZERO, 0.16, 60.0, 14.0, Color(1.0, 0.9, 0.6, 0.85), Color(1.0, 0.4, 0.1, 0.0))
	glow.spawn(Effects.RING, pos, Vector2.ZERO, 0.4, 14.0, 120.0, Color(1.0, 0.9, 0.7, 0.9), Color(1.0, 0.6, 0.3, 0.0))
	for i in 26:
		var v := Vector2.from_angle(randf() * TAU) * randf_range(140.0, 620.0) + vel * 0.4 + Vector2(0.0, -160.0)
		var c := col if i % 3 != 0 else PlayerView.SCARF
		fx.spawn(Effects.DOT, pos + Vector2(randf_range(-10.0, 10.0), randf_range(-20.0, 20.0)), v,
				randf_range(0.5, 1.1), randf_range(3.0, 6.5), 1.5, c, Color(c, 0.0), 1500.0, 0.4)
	for i in 8:
		var sv := Vector2.from_angle(randf() * TAU) * randf_range(20.0, 110.0)
		fx.spawn(Effects.DOT, pos, sv, randf_range(0.6, 1.2), 10.0, 30.0, Color(0.95, 0.95, 0.98, 0.45), Color(0.9, 0.9, 0.95, 0.0), -40.0, 1.0)
	if e["by"] == local_id and id != local_id:
		kill_marker = 1.0
	var dist := pos.distance_to(camera.view_centre())
	camera.add_shake(12.0 * clampf(1.0 - dist / 1400.0, 0.0, 1.0))


func _on_spawned(e: Dictionary) -> void:
	var id: int = e["id"]
	var pos: Vector2 = e["pos"]
	var pv: PlayerView = player_views.get(id)
	if pv != null:
		pv.snap()
	var col := PlayerView.color_for(pv.state.color_index) if pv != null else Color.WHITE
	glow.spawn(Effects.RING, pos, Vector2.ZERO, 0.5, 70.0, 16.0, Color(col, 0.0), Color(col, 0.9))
	for i in 10:
		var a := randf() * TAU
		glow.spawn(Effects.STREAK, pos + Vector2.from_angle(a) * 60.0, -Vector2.from_angle(a) * 160.0, 0.35, 2.5, 0.5, Color(col, 0.9), Color(col, 0.0))
	if id == local_id:
		camera.jump_to(pos)


func _on_explosion(e: Dictionary) -> void:
	var pos: Vector2 = e["pos"]
	var radius: float = e["radius"]
	glow.spawn(Effects.DOT, pos, Vector2.ZERO, 0.22, radius * 0.75, radius * 0.25, Color(1.0, 0.95, 0.75, 0.95), Color(1.0, 0.45, 0.1, 0.0))
	glow.spawn(Effects.DOT, pos, Vector2.ZERO, 0.09, radius * 0.4, radius * 1.0, Color(1.0, 1.0, 1.0, 0.6), Color(1.0, 0.8, 0.5, 0.0))
	glow.spawn(Effects.RING, pos, Vector2.ZERO, 0.35, radius * 0.3, radius * 1.05, Color(1.0, 0.9, 0.7, 0.9), Color(1.0, 0.6, 0.3, 0.0))
	for i in 30:
		var v := Vector2.from_angle(randf() * TAU) * randf_range(250.0, 900.0)
		glow.spawn(Effects.STREAK, pos, v, randf_range(0.2, 0.5), 3.5, 0.5, Color(1.0, 0.85, 0.5, 1.0), Color(1.0, 0.35, 0.05, 0.0), 600.0, 1.2)
	for i in 16:
		var sv := Vector2.from_angle(randf() * TAU) * randf_range(30.0, 190.0) + Vector2(0.0, -40.0)
		var g := randf_range(0.25, 0.5)
		fx.spawn(Effects.DOT, pos + sv * 0.15, sv, randf_range(0.8, 1.6), randf_range(14.0, 22.0), randf_range(38.0, 56.0),
				Color(g, g, g + 0.03, 0.6), Color(g + 0.2, g + 0.2, g + 0.22, 0.0), -70.0, 1.6)
	for i in 18:
		var dv := Vector2.from_angle(randf_range(-PI, 0.0)) * randf_range(200.0, 700.0)
		fx.spawn(Effects.DOT, pos, dv, randf_range(0.6, 1.2), randf_range(2.5, 5.0), 1.5, Color("7a5c48"), Color(0.4, 0.3, 0.25, 0.0), 1500.0, 0.3)
	var dist := pos.distance_to(camera.view_centre())
	camera.add_shake(22.0 * clampf(1.0 - dist / 1500.0, 0.0, 1.0))


func _on_melee(e: Dictionary) -> void:
	var pv: PlayerView = player_views.get(e["id"])
	if pv != null:
		pv.swing = 1.0
	var pos: Vector2 = e["pos"]
	var dir: Vector2 = e["dir"]
	for i in 7:
		var a := dir.rotated(lerpf(-0.9, 0.9, float(i) / 6.0))
		glow.spawn(Effects.STREAK, pos + a * 46.0, a.rotated(1.2) * 420.0, 0.12, 4.0, 0.5, Color(1, 1, 1, 0.8), Color(1, 1, 1, 0.0))
	if e["hit"]:
		glow.spawn(Effects.DOT, pos + dir * 50.0, Vector2.ZERO, 0.1, 26.0, 8.0, Color(1, 1, 1, 0.9), Color(1, 0.9, 0.5, 0.0))
		if e["id"] == local_id:
			camera.add_shake(7.0)


func _on_pickup(e: Dictionary) -> void:
	var at: Vector2 = e["pos"] + Vector2(0.0, -28.0)
	var kind: StringName = e["kind"]
	var col := PickupView.color_of(kind)
	glow.spawn(Effects.RING, at, Vector2.ZERO, 0.35, 12.0, 60.0, Color(col, 0.9), Color(col, 0.0))
	for i in 8:
		var a := randf() * TAU
		glow.spawn(Effects.STREAK, at, Vector2.from_angle(a) * randf_range(120.0, 260.0), 0.3, 2.5, 0.5, Color(col, 0.9), Color(col, 0.0))
	if e["id"] != local_id:
		return
	var label := ""
	match kind:
		&"health":
			label = "+%d HP" % int(sim.tuning.health_pack)
		&"armor":
			label = "ARMOR"
		&"boost":
			label = "JET BOOST"
		&"grenades":
			label = "+2 GRENADES"
		_:
			var def := sim.weapons.get_def(e["item"])
			label = def.display_name if def != null else ""
	fx.spawn_text(at + Vector2(0.0, -24.0), label, col.lightened(0.35), 24.0)


func _on_pad(e: Dictionary) -> void:
	var at: Vector2 = e["pos"] + Vector2(0.0, 28.0)
	var pad: Dictionary = sim.world.pads[e["index"]]
	var dir: Vector2 = (pad["vel"] as Vector2).normalized()
	glow.spawn(Effects.RING, at, Vector2.ZERO, 0.3, 14.0, 80.0, Color(0.3, 0.9, 1.0, 0.9), Color(0.3, 0.9, 1.0, 0.0))
	for i in 14:
		var v := dir.rotated(randf_range(-0.35, 0.35)) * randf_range(300.0, 900.0)
		glow.spawn(Effects.STREAK, at + Vector2(randf_range(-24.0, 24.0), 0.0), v, randf_range(0.15, 0.35), 3.0, 0.5,
				Color(0.5, 0.95, 1.0, 0.9), Color(0.2, 0.6, 1.0, 0.0))
	_dust(at, 6, 120.0)
	if e["id"] == local_id:
		camera.add_shake(5.0)


func _on_ring(e: Dictionary) -> void:
	var at: Vector2 = e["pos"]
	var dir: Vector2 = e["dir"]
	glow.spawn(Effects.RING, at, Vector2.ZERO, 0.35, 40.0, 110.0, Color(1.0, 0.85, 0.3, 0.9), Color(1.0, 0.85, 0.3, 0.0))
	for i in 12:
		var v := -dir.rotated(randf_range(-0.6, 0.6)) * randf_range(120.0, 420.0)
		glow.spawn(Effects.STREAK, at + Vector2.from_angle(randf() * TAU) * 40.0, v, randf_range(0.2, 0.4), 3.0, 0.5,
				Color(1.0, 0.9, 0.5, 0.9), Color(1.0, 0.7, 0.2, 0.0))
	if e["id"] == local_id:
		camera.add_shake(3.0)


func _on_teleport(e: Dictionary) -> void:
	var col := ObjectView.DOOR_COLORS[int(e["index"]) % ObjectView.DOOR_COLORS.size()]
	for at: Vector2 in [e["from"], e["to"]]:
		glow.spawn(Effects.RING, at, Vector2.ZERO, 0.4, 70.0, 10.0, Color(col, 0.0), Color(col, 0.9))
		for i in 12:
			var a := randf() * TAU
			glow.spawn(Effects.STREAK, at + Vector2.from_angle(a) * 50.0, Vector2.from_angle(a + 1.6) * 260.0, 0.35, 3.0, 0.5,
					Color(col, 0.9), Color(col, 0.0))
	var pv: PlayerView = player_views.get(e["id"])
	if pv != null:
		pv.snap()
	if e["id"] == local_id:
		camera.jump_to(e["to"])


func _on_crate_broken(at: Vector2) -> void:
	for i in 16:
		var v := Vector2.from_angle(randf() * TAU) * randf_range(120.0, 460.0) + Vector2(0.0, -160.0)
		var c := Color("b98852") if i % 2 == 0 else Color("dcb078")
		fx.spawn(Effects.STREAK, at + Vector2(randf_range(-18.0, 18.0), randf_range(-18.0, 18.0)), v,
				randf_range(0.5, 1.0), 5.0, 2.0, c, Color(c, 0.0), 1500.0, 0.5)
	for i in 6:
		fx.spawn(Effects.DOT, at, Vector2.from_angle(randf() * TAU) * randf_range(20.0, 90.0), randf_range(0.4, 0.8),
				8.0, 22.0, Color(0.9, 0.85, 0.75, 0.45), Color(0.9, 0.85, 0.75, 0.0), -30.0, 1.5)
	camera.add_shake(4.0 * clampf(1.0 - at.distance_to(camera.view_centre()) / 1200.0, 0.0, 1.0))


func _dust(feet: Vector2, n: int, speed: float) -> void:
	for i in n:
		var dir := -1.0 if i % 2 == 0 else 1.0
		var v := Vector2(dir * randf_range(0.3, 1.0) * speed, -randf_range(10.0, 50.0))
		fx.spawn(Effects.DOT, feet + Vector2(randf_range(-8.0, 8.0), -2.0), v, randf_range(0.25, 0.5),
				3.0, 9.0, Color(0.95, 0.92, 0.84, 0.45), Color(0.95, 0.92, 0.84, 0.0), -30.0, 3.0)
