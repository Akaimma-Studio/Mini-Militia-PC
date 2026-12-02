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
## peer -> {id, name, frames: {seq: InputFrame}, applied, last}
var peers: Dictionary = {}

var _carry: Array[Dictionary] = []
var _last_id: int = 0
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


func peer_left(peer: int) -> void:
	if not peers.has(peer):
		return
	var info: Dictionary = peers[peer]
	peers.erase(peer)
	sim.remove_player(info["id"])
	_carry.append({"type": &"left", "id": info["id"], "name": info["name"]})


## Advances the match one tick. `local_inputs` holds the frames for players
## that live on the server itself: the host and the bots.
func step(local_inputs: Dictionary) -> void:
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
	_carry.append({"type": &"joined", "id": id, "name": player_name})
	peers[peer] = {"id": id, "name": player_name, "frames": {}, "applied": 0, "last": InputFrame.new()}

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
