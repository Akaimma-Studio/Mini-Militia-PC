class_name StunProbe
extends RefCounted
## Finds out how this PC looks from the internet: which public address and
## port a given local UDP port comes out of. It asks two public STUN servers
## (a standard service for exactly this). If both report the same port, the
## router maps consistently and another player's game can be told where to
## aim; if they differ, direct connections to this PC cannot be arranged.
##
## The probe must use the very port the game will then use, so it runs before
## the game opens that port, on its own thread so nothing waits on it.

const SERVERS: Array = [["stun.l.google.com", 19302], ["stun.cloudflare.com", 3478]]
const MAGIC := 0x2112A442

var done: bool = false
var ok: bool = false
var public_ip: String = ""
var public_port: int = 0
## True when the two servers saw different ports: no direct connections in.
var changes_port: bool = false
## A server that answered, as [ip, port]: a packet sent there now and then keeps the router's mapping alive.
var keepalive_to: Array = []

var _thread: Thread
var _local_port: int = 0


func start(local_port: int) -> void:
	_local_port = local_port
	_thread = Thread.new()
	_thread.start(_work)


## Call once `done` is true (or to abandon the probe); joins the thread.
func finish() -> void:
	if _thread != null:
		_thread.wait_to_finish()
		_thread = null


## A STUN binding request and the 12-byte id that the answer will carry.
static func request() -> Array:
	var txn := Crypto.new().generate_random_bytes(12)
	var b := StreamPeerBuffer.new()
	b.big_endian = true
	b.put_u16(0x0001)
	b.put_u16(0)
	b.put_u32(MAGIC)
	b.put_data(txn)
	return [b.data_array, txn]


## The address in a STUN answer, as {ip, port}, or {} if this is not the answer to `txn`.
static func parse(data: PackedByteArray, txn: PackedByteArray) -> Dictionary:
	if data.size() < 20 or data.slice(8, 20) != txn:
		return {}
	var b := StreamPeerBuffer.new()
	b.big_endian = true
	b.data_array = data
	var pos := 20
	while pos + 4 <= data.size():
		b.seek(pos)
		var kind := b.get_u16()
		var size := b.get_u16()
		if pos + 4 + size > data.size():
			break
		if (kind == 0x0020 or kind == 0x0001) and size >= 8:
			b.seek(pos + 6)
			var port := b.get_u16()
			var ip := b.get_u32()
			if kind == 0x0020:  # XOR-MAPPED-ADDRESS
				port ^= MAGIC >> 16
				ip ^= MAGIC
			return {"ip": "%d.%d.%d.%d" % [(ip >> 24) & 255, (ip >> 16) & 255, (ip >> 8) & 255, ip & 255], "port": port}
		pos += 4 + size + ((4 - size % 4) % 4)
	return {}


func _work() -> void:
	var seen: Array = []
	var udp := PacketPeerUDP.new()
	if udp.bind(_local_port) == OK:
		for server: Array in SERVERS:
			var ip := IP.resolve_hostname(server[0], IP.TYPE_IPV4)
			if ip == "":
				continue
			var req := request()
			udp.set_dest_address(ip, server[1])
			udp.put_packet(req[0])
			var waited := 0
			var answer := {}
			while waited < 1200 and answer.is_empty():
				OS.delay_msec(20)
				waited += 20
				while udp.get_available_packet_count() > 0:
					var got := parse(udp.get_packet(), req[1])
					if not got.is_empty():
						answer = got
			if not answer.is_empty():
				seen.append(answer)
				if keepalive_to.is_empty():
					keepalive_to = [ip, server[1]]
		udp.close()
	if not seen.is_empty():
		ok = true
		public_ip = seen[0]["ip"]
		public_port = seen[0]["port"]
		changes_port = seen.size() > 1 and (seen[1]["port"] != public_port or seen[1]["ip"] != public_ip)
	done = true
