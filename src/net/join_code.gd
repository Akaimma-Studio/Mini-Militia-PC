class_name JoinCode
extends RefCounted
## Short codes that stand for "this address, this port".
##
## These are the fallback codes, for when the meeting point cannot be used
## (no internet, or a router that needs UPnP or a tunnel): the host's address
## itself, written in letters that are easy to read out and with a check built
## in so a typo is caught. Eight characters when the game is on the usual
## port, twelve otherwise. The six-character game codes are RoomCode's.

## No 0, 1, I or O: nothing that can be mistaken for something else.
const ALPHABET := "23456789ABCDEFGHJKLMNPQRSTUVWXYZ"


static func encode(ip: String, port: int = NetProto.DEFAULT_PORT) -> String:
	var parts := ip.split(".")
	if parts.size() != 4:
		return ""
	var bytes := PackedByteArray()
	for part in parts:
		if not part.is_valid_int() or int(part) < 0 or int(part) > 255:
			return ""
		bytes.append(int(part))
	if port != NetProto.DEFAULT_PORT:
		bytes.append(port >> 8)
		bytes.append(port & 0xff)
	bytes.append(_check(bytes))
	# Five bits at a time, most significant first.
	var out := ""
	var acc := 0
	var bits := 0
	for byte in bytes:
		acc = (acc << 8) | byte
		bits += 8
		while bits >= 5:
			bits -= 5
			out += ALPHABET[(acc >> bits) & 31]
	if bits > 0:
		out += ALPHABET[(acc << (5 - bits)) & 31]
	var grouped := ""
	for i in out.length():
		if i > 0 and i % 4 == 0:
			grouped += "-"
		grouped += out[i]
	return grouped


## {ok: true, host, port} or {ok: false, error}.
static func decode(code: String) -> Dictionary:
	var clean := code.to_upper().replace("-", "").replace(" ", "")
	if clean.length() != 8 and clean.length() != 12:
		return {"ok": false, "error": "A code is 6 letters and digits, like K7M-2QX."}
	var bytes := PackedByteArray()
	var acc := 0
	var bits := 0
	for ch in clean:
		var v := ALPHABET.find(ch)
		if v < 0:
			return {"ok": false, "error": "Codes never contain 0, 1, I or O. Check it and try again."}
		acc = ((acc << 5) | v) & 0xffffff
		bits += 5
		if bits >= 8:
			bits -= 8
			bytes.append((acc >> bits) & 0xff)
	var want := 5 if clean.length() == 8 else 7
	bytes.resize(want)
	var check := bytes[want - 1]
	bytes.resize(want - 1)
	if _check(bytes) != check:
		return {"ok": false, "error": "That code does not add up. Check it for a typo."}
	var port := NetProto.DEFAULT_PORT
	if want == 7:
		port = (bytes[4] << 8) | bytes[5]
	return {"ok": true, "host": "%d.%d.%d.%d" % [bytes[0], bytes[1], bytes[2], bytes[3]], "port": port}


## Whatever someone typed into the join box: a code, or a plain address like
## 203.0.113.9, example.tunnel.host:31234 or localhost.
static func parse_target(text: String) -> Dictionary:
	var t := text.strip_edges()
	if t == "":
		return {"ok": false, "error": "Type the code the host gave you."}
	var looks_like_address := t.contains(".") or t.contains(":") or t.to_lower() == "localhost"
	if not looks_like_address:
		# Six characters is a game code (looked up at the meeting point); the
		# longer ones are an address written out.
		var room := RoomCode.clean(t)
		if room != "":
			return {"ok": true, "room": room}
		return decode(t)
	var host := t
	var port := NetProto.DEFAULT_PORT
	var colon := t.rfind(":")
	if colon >= 0:
		host = t.substr(0, colon)
		var port_text := t.substr(colon + 1)
		if not port_text.is_valid_int() or int(port_text) < 1 or int(port_text) > 65535:
			return {"ok": false, "error": "The part after the colon should be a port number."}
		port = int(port_text)
	if host == "":
		return {"ok": false, "error": "That address has no host name."}
	return {"ok": true, "host": host, "port": port}


## This PC's addresses on the local network, most likely first.
static func local_addresses() -> Array[String]:
	var home: Array[String] = []
	var other: Array[String] = []
	for a in IP.get_local_addresses():
		if a.contains(":") or a.begins_with("127.") or a.begins_with("169.254."):
			continue
		if a.begins_with("192.168.") or a.begins_with("10."):
			home.append(a)
		else:
			other.append(a)
	return home + other


static func _check(bytes: PackedByteArray) -> int:
	var crc := 0x5a
	for byte in bytes:
		crc ^= byte
		for i in 8:
			crc = ((crc << 1) ^ 0x07) & 0xff if crc & 0x80 != 0 else (crc << 1) & 0xff
	return crc
