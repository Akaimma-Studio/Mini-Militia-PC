class_name EnetLink
extends RefCounted
## The real wire: ENet over UDP. One of these is either a host that others
## connect to, or a connection to a host. It knows nothing about the game; it
## moves byte packets and reports who came and went.
##
## Channel 0 carries what may be lost (inputs, snapshots), channel 1 what may
## not (hello, welcome, events), so a resend never holds up fresh state.

enum { OPENED, CLOSED, PACKET }

var is_host: bool = false

var _conn: ENetConnection
var _peers: Dictionary = {}  # id -> ENetPacketPeer
var _ids: Dictionary = {}  # ENetPacketPeer -> id
var _next_id: int = 1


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
	close()
	var ip := address
	if not address.is_valid_ip_address():
		ip = IP.resolve_hostname(address, IP.TYPE_IPV4)
		if ip == "":
			return ERR_CANT_RESOLVE
	_conn = ENetConnection.new()
	var err := _conn.create_host(1, 2)
	if err != OK:
		_conn = null
		return err
	var peer := _conn.connect_to_host(ip, port, 2)
	if peer == null:
		close()
		return ERR_CANT_CONNECT
	is_host = false
	return OK


func is_open() -> bool:
	return _conn != null


## Everything that happened since the last call, in order:
## [OPENED, peer], [CLOSED, peer] or [PACKET, peer, bytes].
func poll() -> Array:
	var out: Array = []
	if _conn == null:
		return out
	while true:
		var ev: Array = _conn.service(0)
		var type: int = ev[0]
		if type == ENetConnection.EVENT_NONE or type == ENetConnection.EVENT_ERROR:
			break
		var peer: ENetPacketPeer = ev[1]
		match type:
			ENetConnection.EVENT_CONNECT:
				var id := _next_id
				_next_id += 1
				_peers[id] = peer
				_ids[peer] = id
				# Give up on a silent peer after about five seconds, not thirty.
				peer.set_timeout(32, 3000, 6000)
				out.append([OPENED, id])
			ENetConnection.EVENT_DISCONNECT:
				if _ids.has(peer):
					var id: int = _ids[peer]
					_ids.erase(peer)
					_peers.erase(id)
					out.append([CLOSED, id])
				elif not is_host:
					out.append([CLOSED, 0])  # never got through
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


func first_peer() -> int:
	return _peers.keys()[0] if not _peers.is_empty() else 0


func close() -> void:
	if _conn == null:
		return
	for id: int in _peers:
		(_peers[id] as ENetPacketPeer).peer_disconnect_now()
	_conn.flush()
	_conn.destroy()
	_conn = null
	_peers.clear()
	_ids.clear()
