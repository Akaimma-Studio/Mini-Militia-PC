class_name Game
extends Node
## One running session: owns the simulation, steps it at a fixed rate and
## wires it to input, the world view, the HUD and sound.
##
## Everything runs in-process against practice bots for now. The step is
## already written the way a server will run it: collect one InputFrame per
## player, advance the simulation, hand the resulting events to presentation.

const BOT_NAMES: Array[String] = ["Rivet", "Gasket", "Sprocket", "Dynamo", "Piston", "Ratchet", "Flange"]

## Command-line options (see README): bots, skill, map, kills, seed, name, volume, zoom, spawn,
## and for automated runs: autopilot, selftest, no-grab, sound, shots, shot-every,
## quit-after, perf.
var options: Dictionary = {}

var sim: GameSim
var view: GameView
var hud: Hud
var audio: AudioDirector
var local_id: int = 1
var paused: bool = false

var _local_input := LocalInput.new()
var _bots: Dictionary = {}  # id -> BotBrain
var _autopilot: BotBrain = null
var _inputs: Dictionary = {}
var _shots_dir: String = ""
var _shot_every: int = 90
var _quit_after: int = 0
var _grab_mouse: bool = true
var _auto_pause: bool = true
var _perf: bool = false
var _frames: int = 0
var _frame_usec_total: int = 0
var _frame_usec_worst: int = 0
var _last_frame_usec: int = 0
var _render_cpu_total: float = 0.0
var _render_gpu_total: float = 0.0
var _tick_usec_total: int = 0
var _tick_count: int = 0


func _ready() -> void:
	Controls.register_defaults()
	var tuning := Tuning.load_file("res://data/tuning.json")
	var weapons := WeaponDB.load_file("res://data/weapons.json")
	var world := MapLoader.load_map(str(options.get("map", "burrow")))
	if world == null:
		push_error("Could not load the map; quitting.")
		get_tree().quit(1)
		return
	Engine.physics_ticks_per_second = tuning.tick_rate

	var match_seed := int(options.get("seed", Time.get_ticks_usec()))
	sim = GameSim.new(tuning, weapons, world, match_seed)
	if options.has("kills"):
		sim.kill_limit = maxi(0, int(options["kills"]))
	var me := sim.add_player(local_id, str(options.get("name", "You")))
	if options.has("spawn"):
		# A fixed starting point, for automated runs that need a known place.
		var index := clampi(int(options["spawn"]), 0, world.spawns.size() - 1)
		me.pos = world.spawns[index] - Vector2(0.0, tuning.body_half_h)
	var bot_count := clampi(int(options.get("bots", world.suggested_bots)), 0, BOT_NAMES.size())
	for i in bot_count:
		var id := local_id + 1 + i
		sim.add_player(id, BOT_NAMES[i], true)
		_bots[id] = BotBrain.new(id, float(options.get("skill", 0.45)))

	view = GameView.new()
	view.name = "World"
	add_child(view)
	view.setup(sim, local_id)
	if options.has("zoom"):
		var z := clampf(float(options["zoom"]), 0.15, 1.5)
		view.camera.zoom = Vector2(z, z)

	var hud_layer := CanvasLayer.new()
	hud_layer.layer = 10
	add_child(hud_layer)
	hud = Hud.new()
	hud.sim = sim
	hud.view = view
	hud.local_id = local_id
	hud_layer.add_child(hud)

	if options.has("autopilot"):
		_autopilot = BotBrain.new(local_id, 0.9)
		view.aim_override_active = true
	if options.has("tour"):
		var tour := ToyTour.new()
		tour.game = self
		add_child(tour)
	if options.has("selftest"):
		var test := SelfTest.new()
		test.game = self
		add_child(test)
	# Automated runs must never take the mouse away from whoever is at the PC,
	# and must not play sound at them either (pass --sound to hear one anyway).
	var automated := _autopilot != null or options.has("selftest") or options.has("tour") or options.has("no-grab") or options.has("shots")
	_grab_mouse = not automated
	_auto_pause = not automated
	AudioServer.set_bus_mute(0, automated and not options.has("sound"))
	AudioServer.set_bus_volume_db(0, linear_to_db(clampf(float(options.get("volume", 0.5)), 0.0, 1.0)))

	audio = AudioDirector.new()
	audio.sim = sim
	audio.view = view
	audio.local_id = local_id
	add_child(audio)

	_perf = options.has("perf")
	if _perf:
		RenderingServer.viewport_set_measure_render_time(get_viewport().get_viewport_rid(), true)
	_shots_dir = str(options.get("shots", ""))
	_shot_every = int(options.get("shot-every", 90))
	_quit_after = int(options.get("quit-after", 0))
	if _shots_dir != "":
		DirAccess.make_dir_recursive_absolute(_shots_dir)
	_apply_mouse_mode()
	view.on_tick()


func _physics_process(_delta: float) -> void:
	if paused or sim == null:
		return
	var tick_started := Time.get_ticks_usec()
	var me: PlayerState = sim.players[local_id]
	_inputs.clear()
	if _autopilot != null:
		var frame := _autopilot.think(sim, me)
		view.aim_override = me.shoulder() + Vector2.from_angle(frame.aim_angle) * 380.0
		_inputs[local_id] = frame
	else:
		_inputs[local_id] = _local_input.sample(me, view.aim_point())
	for id: int in _bots:
		_inputs[id] = _bots[id].think(sim, sim.players[id])

	sim.step(_inputs)
	view.on_tick()
	hud.on_tick()
	audio.on_tick()
	_tick_usec_total += Time.get_ticks_usec() - tick_started
	_tick_count += 1

	if _shots_dir != "" and sim.tick % _shot_every == 0:
		_save_shot(sim.tick)
	if _quit_after > 0 and sim.tick >= _quit_after:
		if _perf:
			_print_perf()
		get_tree().quit()


func _process(_delta: float) -> void:
	if hud == null:
		return
	if _perf:
		var now := Time.get_ticks_usec()
		if _last_frame_usec > 0 and sim.tick > 60:
			var d := now - _last_frame_usec
			_frames += 1
			_frame_usec_total += d
			_frame_usec_worst = maxi(_frame_usec_worst, d)
			var vp := get_viewport().get_viewport_rid()
			_render_cpu_total += RenderingServer.viewport_get_measured_render_time_cpu(vp) + RenderingServer.get_frame_setup_time_cpu()
			_render_gpu_total += RenderingServer.viewport_get_measured_render_time_gpu(vp)
		_last_frame_usec = now
	hud.paused = paused
	hud.show_scores = Input.is_action_pressed(&"scoreboard")
	if view.aim_override_active:
		hud.crosshair = get_viewport().get_canvas_transform() * view.aim_override
	else:
		hud.crosshair = get_viewport().get_mouse_position()


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed(&"pause"):
		paused = not paused
		_apply_mouse_mode()
	elif event.is_action_pressed(&"fullscreen"):
		var full := DisplayServer.window_get_mode() == DisplayServer.WINDOW_MODE_FULLSCREEN
		DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_WINDOWED if full else DisplayServer.WINDOW_MODE_FULLSCREEN)
	elif event.is_action_pressed(&"debug_overlay"):
		hud.show_debug = not hud.show_debug
	elif paused and event is InputEventKey and event.pressed and event.physical_keycode == KEY_Q:
		get_tree().quit()
	elif not paused and sim != null and _autopilot == null:
		# Weapon selection arrives as events (a wheel notch lasts less than a tick).
		_local_input.handle_event(event, sim.players.get(local_id))


func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_FOCUS_OUT and sim != null and _auto_pause and not paused:
		paused = true
		_apply_mouse_mode()


func _exit_tree() -> void:
	Shapes.release()


func _apply_mouse_mode() -> void:
	if not _grab_mouse or paused:
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	else:
		Input.mouse_mode = Input.MOUSE_MODE_CONFINED_HIDDEN


func _print_perf() -> void:
	if _frames == 0:
		return
	var avg_ms := float(_frame_usec_total) / float(_frames) / 1000.0
	print("perf: %d frames, average %.2f ms (%.0f fps), worst %.2f ms, particles now %d" % [
		_frames, avg_ms, 1000.0 / avg_ms, float(_frame_usec_worst) / 1000.0, view.fx.count() + view.glow.count()])
	print("perf: render cpu %.3f ms, render gpu %.3f ms per frame; game tick (bots + sim + events) %.3f ms; display %.0f Hz" % [
		_render_cpu_total / _frames, _render_gpu_total / _frames,
		float(_tick_usec_total) / maxf(1.0, float(_tick_count)) / 1000.0, DisplayServer.screen_get_refresh_rate()])


func _save_shot(tick: int) -> void:
	await RenderingServer.frame_post_draw
	var image := get_viewport().get_texture().get_image()
	var path := _shots_dir.path_join("tick_%05d.png" % tick)
	var err := image.save_png(path)
	if err != OK:
		push_error("Could not save screenshot to %s (error %d)" % [path, err])
