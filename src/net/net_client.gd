class_name NetClient
extends RefCounted
## A client's side of a network game.
##
## The client keeps its own complete GameSim and plays ahead of the server in
## it, so its own keys act at once. Several times a second a snapshot arrives:
## the whole true state as of some tick, and the number of the last input of
## ours the server had applied by then. The client overwrites its simulation
## with that state and replays the inputs the server has not seen yet, which
## lands it back in its own present with any disagreement corrected. Other
## players are carried forward on the input they were last seen holding.
##
## After tick(), `sim.events` holds what the screen and speakers should show:
## the local player's own actions from the prediction, everything else as the
## server reported it.

enum State { CONNECTING, LOADING, PLAYING, REFUSED }

## Unacknowledged inputs kept for replay. More than this and the link is as
## good as dead; the oldest are let go.
const MAX_PENDING := 180

var state: State = State.CONNECTING
var refusal: String = ""
var player_name: String = "Player"
var sim: GameSim
var my_id: int = 0
var map_id: String = ""
## func(bytes: PackedByteArray, reliable: bool)
var send: Callable
## How far each player's position was moved by the latest correction
## (id -> Vector2, old minus new). Views ease this out instead of snapping.
var corrections: Dictionary = {}
## Ticks since anything arrived from the server.
var silent_ticks: int = 0
var snapshots_seen: int = 0
## Roughly how long an input takes to come back as part of the server's
## state, in milliseconds: the round trip plus up to one snapshot interval.
var echo_ms: float = 0.0
## Largest correction of the local player seen so far, in pixels.
var worst_self_correction: float = 0.0
## What the server last said about its lobby, or empty if it has none (the
## game was already being played when we joined):
## {phase, countdown (ticks), players: [{id, name, ready, bot, host, color}]}.
var lobby: Dictionary = {}

var _tuning: Tuning
var _weapons: WeaponDB
var _seq: int = 0
var _pending: Array = []  # [seq, InputFrame], oldest first
var _remote: Dictionary = {}  # id -> InputFrame last seen from the server
var _snap: PackedByteArray = PackedByteArray()
var _snap_tick: int = -1
var _snap_ack: int = 0
var _snap_inputs: Dictionary = {}
var _applied_tick: int = -1
var _server_events: Array[Dictionary] = []
var _starved: int = 0
var _glutted: int = 0
var _idle := InputFrame.new()


func _init(tuning: Tuning, weapons: WeaponDB) -> void:
	_tuning = tuning
	_weapons = weapons


## Call when the connection opens.
func connected() -> void:
	var b := StreamPeerBuffer.new()
	b.put_u8(NetProto.Msg.HELLO)
	b.put_u16(NetProto.VERSION)
	b.put_u32(NetProto.rules_hash() & 0xffffffff)
	b.put_utf8_string(player_name)
	send.call(b.data_array, true)


func packet(bytes: PackedByteArray) -> void:
	if bytes.is_empty():
		return
	silent_ticks = 0
	var b := StreamPeerBuffer.new()
	b.data_array = bytes
	match b.get_u8():
		NetProto.Msg.WELCOME:
			_welcome(b)
		NetProto.Msg.REFUSE:
			refusal = b.get_utf8_string()
			state = State.REFUSED
		NetProto.Msg.SNAPSHOT:
			_snapshot(b)
		NetProto.Msg.LOBBY:
			_lobby(b)
		NetProto.Msg.EVENTS:
			if sim != null:
				_server_events.append_array(NetProto.unpack_events(NetProto.get_packed(b)))


## How many ticks to run this frame: normally one. Two when the server has
## been running out of our inputs, none when it has too many waiting, which
## keeps the delay between a key and its effect small and steady.
func ticks_to_run() -> int:
	if _starved >= 2:
		_starved = 0
		return 2
	if _glutted >= 4:
		_glutted = 0
		return 0
	return 1


## Tells the server whether the local player is ready for the game to start.
func set_ready(ready: bool) -> void:
	var b := StreamPeerBuffer.new()
	b.put_u8(NetProto.Msg.READY)
	b.put_u8(1 if ready else 0)
	send.call(b.data_array, true)


## Whether the server has us down as ready.
func is_ready() -> bool:
	for row: Dictionary in lobby.get("players", []):
		if row["id"] == my_id:
			return row["ready"]
	return false


## One tick of play with this input from the local player.
func tick(raw: InputFrame) -> void:
	silent_ticks += 1
	if not lobby.is_empty() and lobby["phase"] == NetProto.Phase.COUNTDOWN and lobby["countdown"] > 0:
		lobby["countdown"] -= 1  # keeps the number moving between the server's updates
	if state == State.LOADING and _snap_tick >= 0:
		_rewind()
		if sim.players.has(my_id):
			state = State.PLAYING
		# Nothing is shown this tick: whoever owns the screen builds it first,
		# so the opening events (the round starting) are not lost.
		return
	if state != State.PLAYING:
		return
	if _snap_tick > _applied_tick:
		_rewind()

	_seq += 1
	var frame := NetProto.quantize(raw)
	_pending.append([_seq, frame, Time.get_ticks_msec()])
	if _pending.size() > MAX_PENDING:
		_pending.pop_front()
	var b := StreamPeerBuffer.new()
	b.put_u8(NetProto.Msg.INPUT)
	b.put_u32(_seq)
	var n := mini(NetProto.INPUT_REDUNDANCY, _pending.size())
	b.put_u8(n)
	for i in n:
		NetProto.put_frame(b, _pending[_pending.size() - 1 - i][1])
	send.call(b.data_array, false)

	sim.step(_inputs(frame))
	var shown: Array[Dictionary] = []
	for e in sim.events:
		if NetProto.is_mine_predicted(e, my_id):
			shown.append(e)
	for e in _server_events:
		if not NetProto.is_mine_predicted(e, my_id):
			shown.append(e)
	_server_events.clear()
	sim.events = shown


func _welcome(b: StreamPeerBuffer) -> void:
	if state != State.CONNECTING:
		return
	var version := b.get_u16()
	my_id = b.get_32()
	var their_map := b.get_u32()
	map_id = b.get_utf8_string()
	if version != NetProto.VERSION:
		_fail("That game is running a different version.")
		return
	if not map_id.is_valid_filename() or not FileAccess.file_exists("res://data/maps/%s.json" % map_id):
		_fail("That game is on a map this copy does not have.")
		return
	if their_map != (NetProto.map_hash(map_id) & 0xffffffff):
		_fail("That game has a different version of the map.")
		return
	var world := MapLoader.load_map(map_id)
	if world == null:
		_fail("The map could not be loaded.")
		return
	sim = GameSim.new(_tuning, _weapons, world, 1)
	state = State.LOADING


func _lobby(b: StreamPeerBuffer) -> void:
	if state != State.LOADING:
		return
	var info := {"phase": b.get_u8(), "countdown": b.get_u16(), "players": []}
	for i in b.get_u8():
		var id := b.get_32()
		var flags := b.get_u8()
		info["players"].append({"id": id, "ready": flags & 1 != 0, "bot": flags & 2 != 0, "host": flags & 4 != 0,
				"color": b.get_u8(), "name": b.get_utf8_string()})
	lobby = info


func _fail(why: String) -> void:
	refusal = why
	state = State.REFUSED


func _snapshot(b: StreamPeerBuffer) -> void:
	if sim == null:
		return
	var ack := b.get_u32()
	var waiting := b.get_u8()
	var tick := b.get_u32()
	if tick <= _snap_tick:
		return  # older than one already in hand
	var inputs := {}
	for i in b.get_u8():
		var id := b.get_32()
		inputs[id] = NetProto.get_frame(b)
	var raw := NetProto.get_packed(b)
	if raw.is_empty():
		return
	_snap = raw
	_snap_tick = tick
	_snap_ack = ack
	_snap_inputs = inputs
	snapshots_seen += 1
	_starved = _starved + 1 if waiting == 0 else 0
	_glutted = _glutted + 1 if waiting >= 4 else 0


## Back to the server's truth, then forward again through our own inputs it
## has not applied yet.
func _rewind() -> void:
	var before := {}
	for id in sim.order:
		before[id] = (sim.players[id] as PlayerState).pos
	if not SimCodec.decode(sim, _snap):
		_snap_tick = _applied_tick
		return
	_applied_tick = _snap_tick
	_remote = _snap_inputs
	var sent_at := -1
	while not _pending.is_empty() and _pending[0][0] <= _snap_ack:
		sent_at = _pending[0][2]
		_pending.pop_front()
	if sent_at >= 0:
		var sample := float(Time.get_ticks_msec() - sent_at)
		echo_ms = sample if echo_ms == 0.0 else lerpf(echo_ms, sample, 0.1)
	for entry: Array in _pending:
		sim.step(_inputs(entry[1]))
	sim.events.clear()
	corrections.clear()
	for id in sim.order:
		if not before.has(id):
			continue
		var moved: Vector2 = before[id] - (sim.players[id] as PlayerState).pos
		var far := moved.length()
		if far > 0.05 and far < 300.0:
			corrections[id] = moved
			if id == my_id:
				worst_self_correction = maxf(worst_self_correction, far)


func _inputs(mine: InputFrame) -> Dictionary:
	var inputs := {}
	for id in sim.order:
		inputs[id] = mine if id == my_id else _remote.get(id, _idle)
	return inputs
