class_name EnetLink
extends RefCounted
## The real wire: ENet over UDP. One of these is either a host that others
## connect to, or a connection to a host. It knows nothing about the game; it
## moves byte packets and reports who came and went.
##
## Channel 0 carries what may be lost (inputs, snapshots), channel 1 what may
## not (hello, welcome, events), so a resend never holds up fresh state.
##
## A client may be given several addresses for the same host (its public one
## and its local ones). They are tried side by side, each from its own
## socket because ENet allows one outgoing connection per socket; the first
## to answer becomes the connection and the others are abandoned.

enum { OPENED, CLOSED, PACKET }

## What a punch packet carries: a few bytes that say what they are, so the
## far end can tell one from stray traffic if it happens to be listening.
const PUNCH: PackedByteArray = [0x4a, 0x42, 0x70, 0x75, 0x6e, 0x63, 0x68]

var is_host: bool = false

var _conn: ENetConnection
var _peers: Dictionary = {}  # id -> ENetPacketPeer
var _ids: Dictionary = {}  # ENetPacketPeer -> id
var _next_id: int = 1
## A client's extra attempts, each its own socket. `_conn` is the first one.
var _others: Array[ENetConnection] = []
var _trying: bool = false
var _bind_ip: String = "*"


## Starts listening. `bind_ip` "*" accepts connections from anywhere;
## "127.0.0.1" only from this PC (used by automated runs, which must not
## raise a firewall prompt).
func host(port: int, bind_ip: String = "*", max_peers: int = 16) -> Error:
	close()
	_conn = ENetConnection.new()
	var err := _conn.create_host_bound(bind_ip, port, max_peers, 2)
	if err != OK:
		_conn = null
		return err
	is_host = true
	return OK


## Starts connecting to a host. OPENED is reported by poll() once it answers.
func join(address: String, port: int) -> Error:
	var err := open_client()
	if err != OK:
		return err
	return connect_many([[address, port]])


## Opens the socket a client will connect from, without connecting yet.
## A chosen `port` matters when the outside world has been told to expect us
## from it; 0 lets the system pick.
func open_client(bind_ip: String = "*", port: int = 0) -> Error:
	close()
	_bind_ip = bind_ip
	_conn = _client_socket(port)
	if _conn == null:
		return ERR_CANT_CREATE
	is_host = false
	return OK


## Tries several addresses for the same host at once ([[address, port], ...]).
## The first in the list goes out from the socket made by open_client() (the
## one the outside world was told about); the rest get sockets of their own.
func connect_many(targets: Array) -> Error:
	if _conn == null:
		return ERR_UNCONFIGURED
	var started := 0
	for target: Array in targets:
		var ip: String = target[0]
		if not ip.is_valid_ip_address():
			ip = IP.resolve_hostname(ip, IP.TYPE_IPV4)
			if ip == "":
				continue
		var conn := _conn if started == 0 else _client_socket(0)
		if conn == null:
			continue
		if conn.connect_to_host(ip, int(target[1]), 2) == null:
			if conn != _conn:
				conn.destroy()
			continue
		if conn != _conn:
			_others.append(conn)
		started += 1
	if started == 0:
		close()
		return ERR_CANT_RESOLVE
	_trying = true
	return OK


## Fires one small packet at an address from the game's own socket. It is not
## meant to be read: it makes this side's router expect traffic from there.
func punch(ip: String, port: int) -> void:
	if _conn != null:
		_conn.socket_send(ip, port, PUNCH)


## Sends raw bytes from the game's socket (used to keep the router's mapping alive).
func send_raw(ip: String, port: int, bytes: PackedByteArray) -> void:
	if _conn != null:
		_conn.socket_send(ip, port, bytes)


func is_open() -> bool:
	return _conn != null


## Everything that happened since the last call, in order:
## [OPENED, peer], [CLOSED, peer] or [PACKET, peer, bytes].
func poll() -> Array:
	var out: Array = []
	if _conn == null:
		return out
	if _trying:
		_poll_attempts(out)
		if _trying or _conn == null:
			return out
	while true:
		var ev: Array = _conn.service(0)
		var type: int = ev[0]
		if type == ENetConnection.EVENT_NONE or type == ENetConnection.EVENT_ERROR:
			break
		var peer: ENetPacketPeer = ev[1]
		match type:
			ENetConnection.EVENT_CONNECT:
				_register(peer, out)
			ENetConnection.EVENT_DISCONNECT:
				if _ids.has(peer):
					var id: int = _ids[peer]
					_ids.erase(peer)
					_peers.erase(id)
					out.append([CLOSED, id])
			ENetConnection.EVENT_RECEIVE:
				if _ids.has(peer):
					out.append([PACKET, _ids[peer], peer.get_packet()])
				else:
					peer.get_packet()
	return out


func send(peer_id: int, bytes: PackedByteArray, reliable: bool) -> void:
	var peer: ENetPacketPeer = _peers.get(peer_id)
	if peer == null or peer.get_state() != ENetPacketPeer.STATE_CONNECTED:
		return
	if reliable:
		peer.send(1, bytes, ENetPacketPeer.FLAG_RELIABLE)
	else:
		peer.send(0, bytes, ENetPacketPeer.FLAG_UNSEQUENCED | ENetPacketPeer.FLAG_UNRELIABLE_FRAGMENT)


## Hangs up on one peer after anything already sent to it has gone out.
func drop(peer_id: int) -> void:
	var peer: ENetPacketPeer = _peers.get(peer_id)
	if peer != null:
		peer.peer_disconnect_later()


## Round trip to a peer in milliseconds, as ENet measures it.
func ping_ms(peer_id: int) -> float:
	var peer: ENetPacketPeer = _peers.get(peer_id)
	if peer == null:
		return 0.0
	return peer.get_statistic(ENetPacketPeer.PEER_ROUND_TRIP_TIME)


## The address the connected peer is at, as "ip:port" ("" if none).
func peer_address(peer_id: int) -> String:
	var peer: ENetPacketPeer = _peers.get(peer_id)
	if peer == null:
		return ""
	return "%s:%d" % [peer.get_remote_address(), peer.get_remote_port()]


func first_peer() -> int:
	return _peers.keys()[0] if not _peers.is_empty() else 0


func close() -> void:
	for conn in _others:
		conn.destroy()
	_others.clear()
	_trying = false
	if _conn == null:
		return
	for id: int in _peers:
		(_peers[id] as ENetPacketPeer).peer_disconnect_now()
	_conn.flush()
	_conn.destroy()
	_conn = null
	_peers.clear()
	_ids.clear()


func _client_socket(port: int) -> ENetConnection:
	var conn := ENetConnection.new()
	var err := conn.create_host_bound(_bind_ip, port, 1, 2) if (port > 0 or _bind_ip != "*") else conn.create_host(1, 2)
	return conn if err == OK else null


func _register(peer: ENetPacketPeer, out: Array) -> void:
	var id := _next_id
	_next_id += 1
	_peers[id] = peer
	_ids[peer] = id
	# Give up on a silent peer after about five seconds, not thirty.
	peer.set_timeout(32, 3000, 6000)
	out.append([OPENED, id])


## While several addresses are being tried: the first socket to connect is
## kept and becomes the link; the others are closed. If every one fails,
## that is reported as a single CLOSED.
func _poll_attempts(out: Array) -> void:
	var all: Array[ENetConnection] = [_conn]
	all.append_array(_others)
	var alive: Array[ENetConnection] = []
	for conn in all:
		var failed := false
		var winner: ENetPacketPeer = null
		while true:
			var ev: Array = conn.service(0)
			var type: int = ev[0]
			if type == ENetConnection.EVENT_CONNECT:
				winner = ev[1]
				break
			if type == ENetConnection.EVENT_DISCONNECT:
				failed = true
				break
			if type == ENetConnection.EVENT_NONE or type == ENetConnection.EVENT_ERROR:
				break
		if winner != null:
			for other in all:
				if other != conn:
					other.destroy()
			_others.clear()
			_conn = conn
			_trying = false
			_register(winner, out)
			return
		if failed:
			conn.destroy()
		else:
			alive.append(conn)
	if alive.is_empty():
		_conn = null
		_others.clear()
		_trying = false
		out.append([CLOSED, 0])  # none of the addresses got through
		return
	_conn = alive[0]
	_others = alive.slice(1)
