class_name NetProto
extends RefCounted
## What travels between a server and its clients, and how it is packed.
##
## Client to server: HELLO once, READY whenever the player changes their mind
## in the lobby, then INPUT every tick (the last few frames each time, so a
## lost packet costs nothing).
## Server to client: WELCOME or REFUSE once, LOBBY while the game has not
## started (who is here, who is ready, the countdown), SNAPSHOT a few times a
## second (the whole simulation state plus everyone's current input), and
## EVENTS whenever something happened (reliable, so no kill ever goes missing).

## 3: weapon names travel in alphabetical order (0.4.0); older copies are turned away.
const VERSION := 3
const DEFAULT_PORT := 27815
const MAX_PLAYERS := 8
## Frames of input sent in every packet.
const INPUT_REDUNDANCY := 8
## Ticks between snapshots: 3 at 60 Hz is 20 a second.
const SNAPSHOT_EVERY := 3
## Events of these types caused by the local player are shown from the
## client's own prediction the moment the key goes down. Everything else,
## and all of these for other players, is shown when the server reports it.
const PREDICTED: Array[StringName] = [
	&"shot", &"jumped", &"jet_start", &"jet_stop", &"landed", &"reload_start", &"reload_done",
	&"dry_fire", &"switch", &"throw", &"melee", &"pad", &"ring", &"teleport",
]

enum Msg { HELLO = 1, WELCOME = 2, REFUSE = 3, INPUT = 4, SNAPSHOT = 5, EVENTS = 6, LOBBY = 7, READY = 8 }
## Where a hosted game is: waiting in the lobby, counting down, or being played.
enum Phase { LOBBY = 0, COUNTDOWN = 1, PLAYING = 2 }
## Seconds between the host pressing Start and the round beginning.
const COUNTDOWN_SECONDS := 5


static func put_frame(b: StreamPeerBuffer, f: InputFrame) -> void:
	var flags := 0
	if f.jump:
		flags |= 1
	if f.jet:
		flags |= 2
	if f.crouch:
		flags |= 4
	if f.fire:
		flags |= 8
	if f.reload:
		flags |= 16
	if f.grenade:
		flags |= 32
	if f.melee:
		flags |= 64
	b.put_u8(flags)
	b.put_8(clampi(roundi(f.move_x * 100.0), -100, 100))
	b.put_8(clampi(f.slot, -1, 100))
	b.put_float(f.aim_angle)


static func get_frame(b: StreamPeerBuffer) -> InputFrame:
	var f := InputFrame.new()
	var flags := b.get_u8()
	f.jump = flags & 1 != 0
	f.jet = flags & 2 != 0
	f.crouch = flags & 4 != 0
	f.fire = flags & 8 != 0
	f.reload = flags & 16 != 0
	f.grenade = flags & 32 != 0
	f.melee = flags & 64 != 0
	f.move_x = b.get_8() / 100.0
	f.slot = b.get_8()
	f.aim_angle = b.get_float()
	return f


## The frame exactly as the far end will read it. A client predicts with this
## rather than with the raw frame, so both sides compute from the same numbers.
static func quantize(f: InputFrame) -> InputFrame:
	var b := StreamPeerBuffer.new()
	put_frame(b, f)
	b.seek(0)
	return get_frame(b)


static func put_packed(b: StreamPeerBuffer, raw: PackedByteArray) -> void:
	b.put_u32(raw.size())
	var z := raw.compress(FileAccess.COMPRESSION_ZSTD)
	b.put_u32(z.size())
	b.put_data(z)


static func get_packed(b: StreamPeerBuffer) -> PackedByteArray:
	var raw_size := b.get_u32()
	var z_size := b.get_u32()
	if raw_size > 4_000_000 or z_size > b.get_size() - b.get_position() or z_size == 0:
		return PackedByteArray()
	return (b.get_data(z_size)[1] as PackedByteArray).decompress(raw_size, FileAccess.COMPRESSION_ZSTD)


static func pack_events(events: Array[Dictionary]) -> PackedByteArray:
	return var_to_bytes(events)


## Events from the wire. Anything that is not a list of dictionaries with a
## type is thrown away.
static func unpack_events(raw: PackedByteArray) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	if raw.is_empty():
		return out
	var v: Variant = bytes_to_var(raw)
	if v is Array:
		for e: Variant in v:
			if e is Dictionary and e.has("type") and e["type"] is StringName:
				out.append(e)
	return out


## A number that differs when the rules differ: both ends must have the same
## tuning and weapon files, or prediction would disagree with the server.
static func rules_hash() -> int:
	return (FileAccess.get_file_as_string("res://data/tuning.json") + FileAccess.get_file_as_string("res://data/weapons.json")).hash()


static func map_hash(map_id: String) -> int:
	return FileAccess.get_file_as_string("res://data/maps/%s.json" % map_id).hash()


static func is_mine_predicted(e: Dictionary, my_id: int) -> bool:
	return e.get("id", -1) == my_id and PREDICTED.has(e["type"])
