extends SceneTree
## A stand-in for the relay that runs on this PC, for testing the game's side
## of it without any outside service. It speaks the same frames as
## relay/src/index.js. Listens on this PC only.
##   tools/godot.sh --headless -s res://tools/local_relay.gd -- --port=27930 --seconds=120
## The game is then pointed at it with  --relay=ws://127.0.0.1:27930

var _server := TCPServer.new()
var _pending: Array = []  # WebSocketPeer still shaking hands
var _rooms: Dictionary = {}  # key -> {host: WebSocketPeer or null, joiners: {id: WebSocketPeer}}
var _where: Dictionary = {}  # WebSocketPeer -> [room key, role, id]
var _left: float = 120.0
var _forwarded: int = 0


func _init() -> void:
	var port := 27930
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--port="):
			port = int(a.substr(7))
		elif a.begins_with("--seconds="):
			_left = float(a.substr(10))
	if _server.listen(port, "127.0.0.1") != OK:
		print("local relay: could not listen on port %d" % port)
		quit(1)
		return
	print("local relay: listening on 127.0.0.1:%d" % port)


func _process(delta: float) -> bool:
	_left -= delta
	if _left <= 0.0:
		print("local relay: done, %d packets forwarded" % _forwarded)
		return true
	while _server.is_connection_available():
		var ws := WebSocketPeer.new()
		ws.inbound_buffer_size = 1 << 20
		ws.outbound_buffer_size = 1 << 20
		ws.max_queued_packets = 8192
		if ws.accept_stream(_server.take_connection()) == OK:
			_pending.append(ws)
	for ws: WebSocketPeer in _pending.duplicate():
		ws.poll()
		if ws.get_ready_state() == WebSocketPeer.STATE_OPEN:
			_pending.erase(ws)
			_arrived(ws)
		elif ws.get_ready_state() == WebSocketPeer.STATE_CLOSED:
			_pending.erase(ws)
	for ws: WebSocketPeer in _where.keys():
		ws.poll()
		if ws.get_ready_state() == WebSocketPeer.STATE_CLOSED:
			_gone(ws)
			continue
		while ws.get_available_packet_count() > 0:
			_message(ws, ws.get_packet())
	return false


func _arrived(ws: WebSocketPeer) -> void:
	# The engine reports the address asked for in full; the part that matters starts at /room/.
	var url := ws.get_requested_url()
	var at := url.find("/room/")
	var key := url.substr(at + 6).get_slice("?", 0) if at >= 0 else ""
	var role := "host" if url.contains("role=host") else ("join" if url.contains("role=join") else "")
	if key.length() < 8 or role == "":
		print("local relay: turned away a connection asking for ", url)
		ws.close(4400, "bad address")
		return
	if not _rooms.has(key):
		_rooms[key] = {"host": null, "joiners": {}}
	var room: Dictionary = _rooms[key]
	if role == "host":
		if room["host"] != null:
			(room["host"] as WebSocketPeer).close(4000, "replaced by a newer connection")
			_where.erase(room["host"])
		room["host"] = ws
		_where[ws] = [key, "host", 0]
		for id: int in room["joiners"]:
			ws.send(PackedByteArray([2, (id >> 8) & 255, id & 255]))
		print("local relay: a host opened room ", key.substr(0, 8))
		return
	if room["host"] == null:
		ws.close(4404, "no game is being hosted with that code")
		return
	if (room["joiners"] as Dictionary).size() >= 8:
		ws.close(4429, "that game is full")
		return
	var id := 1
	while room["joiners"].has(id):
		id += 1
	room["joiners"][id] = ws
	_where[ws] = [key, "join", id]
	(room["host"] as WebSocketPeer).send(PackedByteArray([2, (id >> 8) & 255, id & 255]))
	ws.send(PackedByteArray([4]))
	print("local relay: joiner %d entered room %s" % [id, key.substr(0, 8)])


func _message(ws: WebSocketPeer, bytes: PackedByteArray) -> void:
	var at: Array = _where[ws]
	var room: Dictionary = _rooms[at[0]]
	if at[1] == "host":
		if bytes.size() < 2:
			return
		var id := (bytes[0] << 8) | bytes[1]
		var joiner: WebSocketPeer = room["joiners"].get(id)
		if joiner == null:
			return
		if bytes.size() == 2:
			joiner.close(4403, "the host removed you")
		else:
			joiner.send(bytes.slice(2))
			_forwarded += 1
	elif room["host"] != null:
		var framed := PackedByteArray([1, (at[2] >> 8) & 255, at[2] & 255])
		framed.append_array(bytes)
		(room["host"] as WebSocketPeer).send(framed)
		_forwarded += 1


func _gone(ws: WebSocketPeer) -> void:
	var at: Array = _where[ws]
	_where.erase(ws)
	var room: Dictionary = _rooms[at[0]]
	if at[1] == "host":
		if room["host"] == ws:
			room["host"] = null
			for id: int in room["joiners"]:
				(room["joiners"][id] as WebSocketPeer).close(4410, "the host left")
		print("local relay: the host left room ", str(at[0]).substr(0, 8))
	else:
		room["joiners"].erase(at[2])
		if room["host"] != null:
			(room["host"] as WebSocketPeer).send(PackedByteArray([3, (at[2] >> 8) & 255, at[2] & 255]))
		print("local relay: joiner %d left" % at[2])
