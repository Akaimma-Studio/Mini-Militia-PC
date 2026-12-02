class_name RelayLink
extends RefCounted
## A connection through the relay: for the pairs of internet connections that
## cannot be linked directly. Both the host and the joiners connect OUT to the
## relay over a WebSocket, which every network allows, and the relay passes
## the game's packets between them (see relay/src/index.js for its side).
##
## It reports events in the same shape as EnetLink, so the rest of the game
## does not care which one carried a packet. Everything sent this way arrives,
## in order; there is no "may be lost" here. The price is the detour: a tenth
## of a second or so on top of what a direct link would take.

enum { OPENED, CLOSED, PACKET }

## Players who came through the relay are numbered from here up, so a host
## that also has directly connected players can tell the two apart.
const PEER_BASE := 100000

var is_host: bool = false
## Why the connection ended or could not be made, in words for the player.
var problem: String = ""

var _ws: WebSocketPeer
var _url: String = ""
var _was_open: bool = false
var _going: bool = false  # joiner: the relay has said the host is there
var _joiners: Dictionary = {}  # host: relay id -> true
var _retry_in: float = 0.0
var _retry_step: float = 2.0
var _closed_by_us: bool = false


## Connects as the host of `room`. Keeps the connection up, reopening it if it drops.
func host(base_url: String, room: String) -> void:
	is_host = true
	_url = "%s/room/%s?role=host" % [base_url.trim_suffix("/"), room]
	_open()


## Connects as a player joining `room`. OPENED is reported once the relay says the host is there.
func join(base_url: String, room: String) -> void:
	is_host = false
	_url = "%s/room/%s?role=join" % [base_url.trim_suffix("/"), room]
	_open()


func is_open() -> bool:
	return _ws != null and _ws.get_ready_state() == WebSocketPeer.STATE_OPEN


## True for a host whose connection to the relay is up, so joiners can be sent there.
func is_ready() -> bool:
	return is_open() and (is_host or _going)


## Call every tick with the seconds since the last call. Returns what happened:
## [OPENED, peer], [CLOSED, peer] or [PACKET, peer, bytes].
func poll(delta: float = 0.0) -> Array:
	var out: Array = []
	if _ws == null:
		if is_host and not _closed_by_us and _url != "":
			_retry_in -= delta
			if _retry_in <= 0.0:
				_open()
		return out
	_ws.poll()
	var state := _ws.get_ready_state()
	if state == WebSocketPeer.STATE_OPEN:
		if not _was_open:
			_was_open = true
			_retry_step = 2.0
			_ws.set_no_delay(true)
			if is_host:
				print("host: connected to the relay")
		while _ws.get_available_packet_count() > 0:
			var bytes := _ws.get_packet()
			if _ws.was_string_packet() or bytes.is_empty():
				continue
			if is_host:
				_from_relay_as_host(bytes, out)
			elif not _going:
				if bytes.size() == 1 and bytes[0] == 4:
					_going = true
					out.append([OPENED, PEER_BASE])
			else:
				out.append([PACKET, PEER_BASE, bytes])
	elif state == WebSocketPeer.STATE_CLOSED:
		var code := _ws.get_close_code()
		var reason := _ws.get_close_reason()
		_ws = null
		problem = _why(code, reason, _was_open)
		_was_open = false
		if is_host:
			print("host: the relay connection closed (%s); will reopen it" % problem)
			for id: int in _joiners:
				out.append([CLOSED, PEER_BASE + id])
			_joiners.clear()
			_retry_in = _retry_step
			_retry_step = minf(_retry_step * 2.0, 30.0)
		else:
			_going = false
			out.append([CLOSED, PEER_BASE])
	return out


func send(peer_id: int, bytes: PackedByteArray, _reliable: bool = true) -> void:
	if not is_open():
		return
	if is_host:
		var id := peer_id - PEER_BASE
		if not _joiners.has(id):
			return
		var framed := PackedByteArray([(id >> 8) & 255, id & 255])
		framed.append_array(bytes)
		_ws.send(framed)
	elif _going:
		_ws.send(bytes)


## Host: hangs up on one joiner.
func drop(peer_id: int) -> void:
	var id := peer_id - PEER_BASE
	if is_host and is_open() and _joiners.has(id):
		_ws.send(PackedByteArray([(id >> 8) & 255, id & 255]))


func close() -> void:
	_closed_by_us = true
	if _ws != null:
		_ws.close(1000, "bye")
		_ws = null
	_joiners.clear()
	_going = false


func _open() -> void:
	_ws = WebSocketPeer.new()
	_ws.inbound_buffer_size = 1 << 20
	_ws.outbound_buffer_size = 1 << 20
	_ws.max_queued_packets = 8192
	_ws.handshake_headers = PackedStringArray(["User-Agent: Jetbrawl"])
	# A quiet connection is kept alive with protocol pings, which the relay's
	# service answers by itself and does not count against the allowance.
	if "heartbeat_interval" in _ws:
		_ws.set("heartbeat_interval", 20.0)
	_was_open = false
	_going = false
	if _ws.connect_to_url(_url) != OK:
		_ws = null
		problem = "Could not start a connection to the relay."
		_retry_in = _retry_step


func _from_relay_as_host(bytes: PackedByteArray, out: Array) -> void:
	if bytes.size() < 3:
		return
	var id := (bytes[1] << 8) | bytes[2]
	match bytes[0]:
		1:
			if _joiners.has(id):
				out.append([PACKET, PEER_BASE + id, bytes.slice(3)])
		2:
			_joiners[id] = true
			out.append([OPENED, PEER_BASE + id])
		3:
			if _joiners.erase(id):
				out.append([CLOSED, PEER_BASE + id])


static func _why(code: int, reason: String, was_open: bool) -> String:
	match code:
		4404:
			return "The relay has no game with that code. The host may have closed it."
		4429:
			return "That game is full."
		4410:
			return "The host ended the game."
		4403:
			return "The host removed you from the game."
		4000:
			return "Another copy of this game took over as host."
	if not was_open:
		return "Could not reach the relay. Check your internet connection; it is also possible that the relay's daily allowance is used up, which clears at midnight UTC."
	return "The connection to the relay was lost%s." % ("" if reason == "" else " (" + reason + ")")
