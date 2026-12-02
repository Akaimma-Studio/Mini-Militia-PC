class_name AudioDirector
extends Node
## Turns simulation events into sound. World sounds are positional (they pan
## and fade with distance from the middle of the screen); feedback meant for
## the local player alone plays flat.

## Loudness per sound, in decibels relative to full.
const LEVELS := {
	"shot_pistol": -7.0, "shot_smg": -9.0, "shot_rifle": -7.0, "shot_shotgun": -3.0,
	"shot_sniper": -2.0, "shot_rocket": -4.0, "explosion": 0.0,
	"reload": -12.0, "dry": -12.0, "jump": -18.0, "land": -12.0, "hit": -14.0,
	"headshot": -8.0, "hurt": -6.0, "death": -8.0, "pickup": -10.0, "switch": -14.0,
	"melee": -10.0, "melee_hit": -5.0, "bounce": -14.0, "throw": -12.0, "spawn": -14.0,
	"streak": -7.0, "win": -6.0, "jet": -17.0,
	"pad": -6.0, "ring": -8.0, "teleport": -7.0, "crate_break": -5.0, "barrel_hiss": -8.0, "lift_stop": -14.0,
}
const WORLD_VOICES := 20
const FLAT_VOICES := 5

var sim: GameSim
var view: GameView
var local_id: int = 0

var _streams: Dictionary = {}
var _world: Array[AudioStreamPlayer2D] = []
var _flat: Array[AudioStreamPlayer] = []
var _next_world: int = 0
var _next_flat: int = 0
var _jets: Dictionary = {}  # id -> AudioStreamPlayer2D
var _impacts_this_tick: int = 0


func _ready() -> void:
	var samples := SoundBank.render_all()
	for sound: String in samples:
		_streams[sound] = SoundBank.to_stream(samples[sound], sound == "jet")
	for i in WORLD_VOICES:
		var p := _make_world_voice()
		_world.append(p)
	for i in FLAT_VOICES:
		var f := AudioStreamPlayer.new()
		add_child(f)
		_flat.append(f)


## Stop everything on the way out so no playback outlives the scene.
func _exit_tree() -> void:
	for p in _world:
		p.stop()
		p.stream = null
	for f in _flat:
		f.stop()
		f.stream = null
	for id: int in _jets:
		_jets[id].stop()
		_jets[id].stream = null
	_streams.clear()


func _make_world_voice() -> AudioStreamPlayer2D:
	var p := AudioStreamPlayer2D.new()
	p.max_distance = 2600.0
	p.attenuation = 1.3
	add_child(p)
	return p


func play_at(sound: String, at: Vector2, pitch_spread: float = 0.06, extra_db: float = 0.0) -> void:
	if not _streams.has(sound):
		return
	var p := _world[_next_world]
	_next_world = (_next_world + 1) % _world.size()
	p.stream = _streams[sound]
	p.global_position = at
	p.volume_db = float(LEVELS.get(sound, -8.0)) + extra_db
	p.pitch_scale = 1.0 + randf_range(-pitch_spread, pitch_spread)
	p.play()


func play_flat(sound: String, extra_db: float = 0.0) -> void:
	if not _streams.has(sound):
		return
	var p := _flat[_next_flat]
	_next_flat = (_next_flat + 1) % _flat.size()
	p.stream = _streams[sound]
	p.volume_db = float(LEVELS.get(sound, -8.0)) + extra_db
	p.pitch_scale = 1.0
	p.play()


## Call once after every simulation step.
func on_tick() -> void:
	_impacts_this_tick = 0
	for e in sim.events:
		_handle(e)


func _where(id: int) -> Vector2:
	var p: PlayerState = sim.players.get(id)
	return p.pos if p != null else Vector2.ZERO


func _handle(e: Dictionary) -> void:
	var type: StringName = e["type"]
	match type:
		&"shot":
			var def := sim.weapons.get_def(e["weapon"])
			if def != null and def.sound != "":
				play_at(def.sound, e["pos"], 0.07)
		&"reload_start":
			play_at("reload", _where(e["id"]), 0.03)
		&"dry_fire":
			play_at("dry", _where(e["id"]), 0.03)
		&"jumped":
			play_at("jump", e["pos"])
		&"landed":
			play_at("land", e["pos"], 0.1, clampf((float(e["speed"]) - 700.0) / 120.0, -6.0, 4.0))
		&"impact":
			# A shotgun blast lands eight pellets in one tick; two sounds are plenty.
			if _impacts_this_tick < 2 and e["surface"] == &"wall":
				_impacts_this_tick += 1
				play_at("hit", e["pos"], 0.2, -4.0)
		&"damaged":
			if e["id"] == local_id:
				play_flat("hurt")
			elif e["by"] == local_id:
				play_flat("headshot" if e.get("head", false) else "hit", 0.0 if e.get("head", false) else 4.0)
		&"died":
			play_at("death", e["pos"], 0.12)
		&"explosion":
			play_at("explosion", e["pos"], 0.08)
		&"melee":
			play_at("melee_hit" if e["hit"] else "melee", e["pos"], 0.08)
		&"throw":
			play_at("throw", e["pos"])
		&"bounce":
			play_at("bounce", e["pos"], 0.1)
		&"pickup":
			if e["id"] == local_id:
				play_flat("pickup")
			else:
				play_at("pickup", e["pos"])
		&"switch":
			if e["id"] == local_id:
				play_flat("switch")
		&"spawned":
			play_at("spawn", e["pos"])
		&"streak":
			if e["id"] == local_id:
				play_flat("streak")
		&"match_over":
			play_flat("win")
		&"pad":
			play_at("pad", e["pos"], 0.05)
		&"ring":
			play_at("ring", e["pos"], 0.08)
		&"teleport":
			play_at("teleport", e["from"], 0.04)
			play_at("teleport", e["to"], 0.04)
		&"barrel_lit":
			play_at("barrel_hiss", e["pos"], 0.1)
		&"object_destroyed":
			if e["kind"] == &"crate":
				play_at("crate_break", e["pos"], 0.1)
		&"platform_stop":
			play_at("lift_stop", e["pos"], 0.1)


func _process(_delta: float) -> void:
	if view == null:
		return
	# One looping jet voice per flying player.
	for id: int in view.player_views:
		var pv: PlayerView = view.player_views[id]
		var flying := pv.state.alive and pv.state.jetting and sim.match_over_left <= 0.0
		var voice: AudioStreamPlayer2D = _jets.get(id)
		if flying:
			if voice == null:
				voice = _make_world_voice()
				voice.stream = _streams["jet"]
				voice.volume_db = LEVELS["jet"]
				_jets[id] = voice
			voice.global_position = pv.render_pos
			voice.pitch_scale = 1.25 if pv.state.boost_left > 0.0 else 1.0
			if not voice.playing:
				voice.play()
		elif voice != null and voice.playing:
			voice.stop()
