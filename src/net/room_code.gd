class_name RoomCode
extends RefCounted
## A game code: six letters and digits that a host shows and a friend types.
## Unlike the longer address codes it says nothing about where the host is.
## It names a pair of notice boards on the meeting-point service (one the
## host writes on, one joiners write on) and is also the key that scrambles
## what is written there, so the service and anyone watching it see only
## noise unless they have the code.
##
## Six characters is a short key. It keeps addresses away from casual
## readers; it is not strong secrecy, and the game does not claim it is.

const LENGTH := 6


static func make() -> String:
	var bytes := Crypto.new().generate_random_bytes(LENGTH)
	var out := ""
	for byte in bytes:
		out += JoinCode.ALPHABET[byte & 31]
	return out


## The code as people read it: "K7M-2QX".
static func pretty(code: String) -> String:
	return code.substr(0, 3) + "-" + code.substr(3)


## "" unless the text is a game code; otherwise the code, cleaned up.
static func clean(text: String) -> String:
	var t := text.to_upper().replace("-", "").replace(" ", "")
	if t.length() != LENGTH:
		return ""
	for ch in t:
		if JoinCode.ALPHABET.find(ch) < 0:
			return ""
	return t


## The notice board for a role ("host" or "join"). Not the code itself, so the
## service never sees a code.
static func topic(code: String, role: String) -> String:
	return "jb" + ("jetbrawl-topic:%s:%s" % [role, code]).sha256_text().substr(0, 40)


## Scrambles a small dictionary with the code. Text-safe (base64).
static func seal(code: String, data: Dictionary) -> String:
	var plain := JSON.stringify(data).to_utf8_buffer()
	var pad := 16 - plain.size() % 16
	for i in pad:
		plain.append(pad)
	var iv := Crypto.new().generate_random_bytes(16)
	var aes := AESContext.new()
	aes.start(AESContext.MODE_CBC_ENCRYPT, _key(code), iv)
	var cipher := aes.update(plain)
	aes.finish()
	return Marshalls.raw_to_base64(iv + cipher)


## Undoes seal(). Returns {} for anything that was not sealed with this code.
static func open(code: String, text: String) -> Dictionary:
	var t := text.strip_edges()
	if t.length() < 44 or t.length() % 4 != 0:
		return {}
	for ch in t:
		var letter := (ch >= "A" and ch <= "Z") or (ch >= "a" and ch <= "z") or (ch >= "0" and ch <= "9")
		if not letter and ch != "+" and ch != "/" and ch != "=":
			return {}  # not base64, so not one of ours
	var raw := Marshalls.base64_to_raw(t)
	if raw.size() < 32 or raw.size() % 16 != 0:
		return {}
	var aes := AESContext.new()
	aes.start(AESContext.MODE_CBC_DECRYPT, _key(code), raw.slice(0, 16))
	var plain := aes.update(raw.slice(16))
	aes.finish()
	if plain.is_empty():
		return {}
	var pad := plain[plain.size() - 1]
	if pad < 1 or pad > 16 or pad > plain.size():
		return {}
	var json := JSON.new()
	if json.parse(plain.slice(0, plain.size() - pad).get_string_from_utf8()) != OK:
		return {}
	var data: Variant = json.data
	if data is Dictionary and data.get("jb", 0) == 1:
		return data
	return {}


static func _key(code: String) -> PackedByteArray:
	return ("jetbrawl-key:" + code).sha256_buffer()
