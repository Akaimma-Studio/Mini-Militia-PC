class_name NetServer
extends RefCounted
## The server's side of a network game. It owns nothing but the bookkeeping:
## who is connected, which of their inputs to apply next, and what to send.
## The simulation it drives is an ordinary GameSim, and the wire is whatever
## `send` and `drop` are bound to, so tests run it without any sockets.

## How many unapplied inputs a client may have waiting before the server
## skips ahead to keep that player's delay bounded.
const MAX_WAITING := 10

var sim: GameSim
var map_id: String = "burrow"
## func(peer: int, bytes: PackedByteArray, reliable: bool)
var send: Callable
## func(peer: int): hang up on this peer once what was sent has gone out.
var drop: Callable
## Bots the host is running: id -> BotBrain. One is retired to make room when
## a person joins a full game.
var bots: Dictionary = {}
var max_players: int = NetProto.MAX_PLAYERS
## peer -> {id, name, ready, frames: {seq: InputFrame}, applied, last}
var peers: Dictionary = {}
## PLAYING unless open_lobby() was called: then people gather first, say they
## are ready, and the host starts a countdown.
var phase: NetProto.Phase = NetProto.Phase.PLAYING
## Ticks left on the countdown.
var countdown_left: int = 0
## The player who lives on the server itself and presses Start.
var host_id: int = 1

var _carry: Array[Dictionary] = []
var _last_id: int = 0
var _lobby_changed: bool = true
var _lobby_ticks: int = 0
var _idle := InputFrame.new()
var _rules := NetProto.rules_hash()


func player_count() -> int:
	return peers.size()


func packet(peer: int, bytes: PackedByteArray) -> void:
	if bytes.is_empty():
		return
	var b := StreamPeerBuffer.new()
	b.data_array = bytes
	match b.get_u8():
		NetProto.Msg.HELLO:
			_hello(peer, b)
		NetProto.Msg.INPUT:
			_input(peer, b)
		NetProto.Msg.READY:
			if peers.has(peer) and phase != NetProto.Phase.PLAYING and b.get_size() >= 2:
				peers[peer]["ready"] = b.get_u8() != 0
				_lobby_changed = true


# --- The lobby ---------------------------------------------------------------

## Holds the match until the host starts it. Call before anyone connects.
func open_lobby() -> void:
	phase = NetProto.Phase.LOBBY
	_lobby_changed = true


## True when every person who has joined has said they are ready. The host
## and the bots always count as ready.
func everyone_ready() -> bool:
	for peer: int in peers:
		if not peers[peer]["ready"]:
			return false
	return true


## The host pressed Start. Begins the countdown if everyone is ready.
func start() -> bool:
	if phase != NetProto.Phase.LOBBY or not everyone_ready():
		return false
	phase = NetProto.Phase.COUNTDOWN
	countdown_left = NetProto.COUNTDOWN_SECONDS * sim.tuning.tick_rate
	_lobby_changed = true
	return true


## Stops a countdown and goes back to waiting.
func cancel() -> void:
	if phase == NetProto.Phase.COUNTDOWN:
		phase = NetProto.Phase.LOBBY
		countdown_left = 0
		_lobby_changed = true


## Everyone in the lobby, in the order they will appear on the scoreboard:
## [{id, name, ready, bot, host}].
func lobby_players() -> Array[Dictionary]:
	var ready_by_id := {}
	for peer: int in peers:
		ready_by_id[peers[peer]["id"]] = peers[peer]["ready"]
	var out: Array[Dictionary] = []
	for id in sim.order:
		var p: PlayerState = sim.players[id]
		out.append({"id": id, "name": p.name, "bot": p.is_bot, "host": id == host_id, "color": p.color_index,
				"ready": p.is_bot or id == host_id or ready_by_id.get(id, false)})
	return out


## One tick of waiting. Call instead of step() while the phase is not PLAYING.
func lobby_tick() -> void:
	if phase == NetProto.Phase.PLAYING:
		return
	if phase == NetProto.Phase.COUNTDOWN:
		if not everyone_ready():
			cancel()  # somebody changed their mind, or somebody new walked in
		else:
			countdown_left -= 1
			if countdown_left % sim.tuning.tick_rate == 0:
				_lobby_changed = true
			if countdown_left <= 0:
				_begin()
				return
	# Tell everyone when something changed, and a few times a second regardless
	# so a client can tell a quiet lobby from a dead connection.
	_lobby_ticks += 1
	if _lobby_changed or _lobby_ticks % 20 == 0:
		_lobby_changed = false
		_send_lobby()


func _begin() -> void:
	phase = NetProto.Phase.PLAYING
	_send_lobby()
	# Everyone starts the round fresh, spread around the map.
	sim.restart_match()
	_carry.append_array(sim.events)
	sim.events.clear()


func _send_lobby() -> void:
	if peers.is_empty():
		return
	var b := StreamPeerBuffer.new()
	b.put_u8(NetProto.Msg.LOBBY)
	b.put_u8(phase)
	b.put_u16(maxi(0, countdown_left))
	var rows := lobby_players()
	b.put_u8(rows.size())
	for row in rows:
		b.put_32(row["id"])
		b.put_u8((1 if row["ready"] else 0) | (2 if row["bot"] else 0) | (4 if row["host"] else 0))
		b.put_u8(row["color"])
		b.put_utf8_string(row["name"])
	for peer: int in peers:
		send.call(peer, b.data_array, true)


func peer_left(peer: int) -> void:
	if not peers.has(peer):
		return
	var info: Dictionary = peers[peer]
	peers.erase(peer)
	sim.remove_player(info["id"])
	_lobby_changed = true
	if phase == NetProto.Phase.PLAYING:
		_carry.append({"type": &"left", "id": info["id"], "name": info["name"]})


## Advances the match one tick. `local_inputs` holds the frames for players
## that live on the server itself: the host and the bots.
func step(local_inputs: Dictionary) -> void:
	if phase != NetProto.Phase.PLAYING:
		lobby_tick()  # the match is held until the host starts it
		return
	var inputs := local_inputs.duplicate()
	for peer: int in peers:
		var info: Dictionary = peers[peer]
		inputs[info["id"]] = _take(info)
	sim.step(inputs)
	if not _carry.is_empty():
		sim.events.append_array(_carry)
		_carry.clear()
	if peers.is_empty():
		return

	if not sim.events.is_empty():
		var b := StreamPeerBuffer.new()
		b.put_u8(NetProto.Msg.EVENTS)
		NetProto.put_packed(b, NetProto.pack_events(sim.events))
		for peer: int in peers:
			send.call(peer, b.data_array, true)

	if sim.tick % NetProto.SNAPSHOT_EVERY == 0:
		var body := StreamPeerBuffer.new()
		body.put_u32(sim.tick)
		body.put_u8(sim.order.size())
		for id in sim.order:
			body.put_32(id)
			NetProto.put_frame(body, inputs.get(id, _idle))
		NetProto.put_packed(body, SimCodec.encode(sim))
		for peer: int in peers:
			var info: Dictionary = peers[peer]
			var b := StreamPeerBuffer.new()
			b.put_u8(NetProto.Msg.SNAPSHOT)
			b.put_u32(info["applied"])
			b.put_u8(mini(255, (info["frames"] as Dictionary).size()))
			b.put_data(body.data_array)
			send.call(peer, b.data_array, false)


func _hello(peer: int, b: StreamPeerBuffer) -> void:
	if peers.has(peer):
		return
	var version := b.get_u16()
	var rules := b.get_u32()
	var player_name := b.get_utf8_string().strip_edges().substr(0, 16)
	if version != NetProto.VERSION or rules != (_rules & 0xffffffff):
		_refuse(peer, "That game is running a different version.")
		return
	for existing: int in sim.order:
		_last_id = maxi(_last_id, existing)
	if sim.order.size() >= max_players:
		if bots.is_empty():
			_refuse(peer, "That game is full.")
			return
		var retire: int = bots.keys().max()
		bots.erase(retire)
		var gone: PlayerState = sim.players[retire]
		sim.remove_player(retire)
		_carry.append({"type": &"left", "id": retire, "name": gone.name})
	if player_name == "":
		player_name = "Player"
	# An id is never handed out twice in one game, so nothing that remembers
	# an id (a kill feed line, a figure on screen) can mistake the newcomer
	# for whoever had it before.
	_last_id += 1
	var id := _last_id
	sim.add_player(id, player_name)
	# add_player reports the spawn into the event list, which the next step
	# clears; carry it over so everyone still hears about it.
	_carry.append_array(sim.events)
	sim.events.clear()
	if phase == NetProto.Phase.PLAYING:
		_carry.append({"type": &"joined", "id": id, "name": player_name})
	else:
		_carry.clear()  # nothing has happened yet that anyone needs to hear about
	# Someone who walks into a lobby has not said they are ready, which also
	# stops a countdown that was running.
	peers[peer] = {"id": id, "name": player_name, "ready": phase == NetProto.Phase.PLAYING,
			"frames": {}, "applied": 0, "last": InputFrame.new()}
	_lobby_changed = true

	var out := StreamPeerBuffer.new()
	out.put_u8(NetProto.Msg.WELCOME)
	out.put_u16(NetProto.VERSION)
	out.put_32(id)
	out.put_u32(NetProto.map_hash(map_id) & 0xffffffff)
	out.put_utf8_string(map_id)
	send.call(peer, out.data_array, true)


func _refuse(peer: int, why: String) -> void:
	var out := StreamPeerBuffer.new()
	out.put_u8(NetProto.Msg.REFUSE)
	out.put_utf8_string(why)
	send.call(peer, out.data_array, true)
	if drop.is_valid():
		drop.call(peer)


func _input(peer: int, b: StreamPeerBuffer) -> void:
	if not peers.has(peer):
		return
	var info: Dictionary = peers[peer]
	var frames: Dictionary = info["frames"]
	var newest := b.get_u32()
	var count := b.get_u8()
	for i in count:
		if b.get_size() - b.get_position() < 7:
			break
		var f := NetProto.get_frame(b)
		var s := newest - i
		if s > info["applied"] and s <= info["applied"] + 600 and not frames.has(s):
			frames[s] = f


## The input to apply for this client this tick: the next one in line if it
## has arrived, otherwise the last one again.
func _take(info: Dictionary) -> InputFrame:
	var frames: Dictionary = info["frames"]
	if frames.is_empty():
		return info["last"]
	var take: int = info["applied"] + 1
	if frames.size() > MAX_WAITING:
		# Too far behind (a burst after a stall): skip to nearly the newest.
		take = maxi(take, int(frames.keys().max()) - 2)
	if not frames.has(take):
		# A gap that redundancy did not cover: carry on from the next one that did arrive.
		var lowest := -1
		for s: int in frames:
			if s > take and (lowest < 0 or s < lowest):
				lowest = s
		if lowest < 0:
			return info["last"]
		take = lowest
	var f: InputFrame = frames[take]
	for s: int in frames.keys():
		if s <= take:
			frames.erase(s)
	info["applied"] = take
	info["last"] = f
	return f
