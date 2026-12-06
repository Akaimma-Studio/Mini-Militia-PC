class_name SimCodec
extends RefCounted
## Packs the whole live state of a GameSim into bytes, and puts it back.
##
## This is what a server sends to its clients, and what a client rewinds to
## before replaying its own recent inputs. The rule it must keep: a simulation
## restored from these bytes and stepped with the same inputs stays identical
## to the one the bytes came from. So nothing is rounded (floats travel as
## doubles) and nothing is left out: players and projectiles are written by
## walking their script variables, so a field added later is carried without
## anyone remembering to list it here.

const VERSION := 3

static var _fields: Dictionary = {}  # Script -> Array of [name, type]


## The script variables of an object, in declaration order.
static func fields_of(obj: Object) -> Array:
	var script: Script = obj.get_script()
	if _fields.has(script):
		return _fields[script]
	var out := []
	for prop: Dictionary in script.get_script_property_list():
		if int(prop["usage"]) & PROPERTY_USAGE_SCRIPT_VARIABLE != 0:
			out.append([StringName(prop["name"]), int(prop["type"])])
	_fields[script] = out
	return out


## Names of fields this codec cannot carry. Empty unless someone adds a field
## of a new type; a test keeps it that way.
static func unsupported(obj: Object) -> Array[String]:
	var bad: Array[String] = []
	for f: Array in fields_of(obj):
		if not f[1] in [TYPE_BOOL, TYPE_INT, TYPE_FLOAT, TYPE_VECTOR2, TYPE_STRING, TYPE_STRING_NAME, TYPE_ARRAY]:
			bad.append(String(f[0]))
		elif f[1] == TYPE_ARRAY:
			var arr: Array = obj.get(f[0])
			if not arr.get_typed_builtin() in [TYPE_INT, TYPE_STRING_NAME]:
				bad.append(String(f[0]))
	return bad


## Every StringName the state can hold, so each travels as one byte. Both ends
## build the same table from the same weapon file.
static func name_table(weapons: WeaponDB) -> Array[StringName]:
	var names: Array[StringName] = [&"", &"bullet", &"rocket", &"grenade"]
	# Sorted as text. Sorting the names themselves orders them by where they
	# happen to sit in memory, which differs between a PC and a phone: a phone
	# then read the PC's "smg" as "barrel".
	var ids: Array[String] = []
	for id: StringName in weapons.defs.keys():
		ids.append(String(id))
	ids.sort()
	for id in ids:
		if not names.has(StringName(id)):
			names.append(StringName(id))
	return names


static func encode(sim: GameSim) -> PackedByteArray:
	var names := name_table(sim.weapons)
	var b := StreamPeerBuffer.new()
	b.put_u8(VERSION)
	b.put_32(sim.tick)
	b.put_64(sim.rng.seed)
	b.put_64(sim.rng.state)
	b.put_32(sim.kill_limit)
	b.put_double(sim.match_over_left)
	b.put_32(sim.winner_id)
	b.put_u8(sim.order.size())
	for id in sim.order:
		b.put_32(id)
		_put_obj(b, sim.players[id], names)
	b.put_u16(sim.projectiles.size())
	for pr in sim.projectiles:
		_put_obj(b, pr, names)
	_put_bytes(b, sim.pickup_wait.to_byte_array())
	_put_bytes(b, sim.barrel_hp.to_byte_array())
	_put_bytes(b, sim.barrel_wait.to_byte_array())
	_put_bytes(b, sim.barrel_fuse.to_byte_array())
	_put_bytes(b, sim.barrel_lit_by.to_byte_array())
	_put_bytes(b, sim.crate_hp.to_byte_array())
	_put_bytes(b, sim.crate_wait.to_byte_array())
	_put_bytes(b, sim.platform_phase.to_byte_array())
	return b.data_array


## Overwrites the simulation with a state made by encode(). Player and
## projectile objects that already exist are reused, because views hold on to
## them. Returns false (and changes nothing that matters) on bytes from a
## different version or a different map.
static func decode(sim: GameSim, bytes: PackedByteArray) -> bool:
	var names := name_table(sim.weapons)
	var b := StreamPeerBuffer.new()
	b.data_array = bytes
	if bytes.size() < 40 or b.get_u8() != VERSION:
		return false
	var tick := b.get_32()
	var rng_seed := b.get_64()
	var rng_state := b.get_64()
	var kill_limit := b.get_32()
	var over_left := b.get_double()
	var winner := b.get_32()

	var players := {}
	var order: Array[int] = []
	for i in b.get_u8():
		var id := b.get_32()
		var p: PlayerState = sim.players.get(id)
		if p == null:
			p = PlayerState.new()
		_get_obj(b, p, names)
		players[id] = p
		order.append(id)
	var count := b.get_u16()
	var shots: Array[Projectile] = []
	for i in count:
		var pr: Projectile = sim.projectiles[i] if i < sim.projectiles.size() else Projectile.new()
		_get_obj(b, pr, names)
		shots.append(pr)
	var pickup_wait := _get_bytes(b).to_float32_array()
	var barrel_hp := _get_bytes(b).to_float32_array()
	var barrel_wait := _get_bytes(b).to_float32_array()
	var barrel_fuse := _get_bytes(b).to_float32_array()
	var barrel_lit_by := _get_bytes(b).to_int32_array()
	var crate_hp := _get_bytes(b).to_float32_array()
	var crate_wait := _get_bytes(b).to_float32_array()
	var platform_phase := _get_bytes(b).to_int32_array()
	if pickup_wait.size() != sim.pickup_wait.size() or barrel_hp.size() != sim.barrel_hp.size() \
			or crate_hp.size() != sim.crate_hp.size() or platform_phase.size() != sim.platform_phase.size():
		return false  # not this map

	sim.tick = tick
	sim.rng.seed = rng_seed
	sim.rng.state = rng_state
	sim.kill_limit = kill_limit
	sim.match_over_left = over_left
	sim.winner_id = winner
	sim.players = players
	sim.order = order
	sim.projectiles = shots
	sim.pickup_wait = pickup_wait
	sim.barrel_hp = barrel_hp
	sim.barrel_wait = barrel_wait
	sim.barrel_fuse = barrel_fuse
	sim.barrel_lit_by = barrel_lit_by
	sim.crate_hp = crate_hp
	sim.crate_wait = crate_wait
	sim.platform_phase = platform_phase
	sim.sync_world()
	return true


static func _put_bytes(b: StreamPeerBuffer, data: PackedByteArray) -> void:
	b.put_u16(data.size())
	b.put_data(data)


static func _get_bytes(b: StreamPeerBuffer) -> PackedByteArray:
	var n := b.get_u16()
	if n == 0:
		return PackedByteArray()
	return b.get_data(n)[1]


static func _put_obj(b: StreamPeerBuffer, obj: Object, names: Array[StringName]) -> void:
	for f: Array in fields_of(obj):
		var v: Variant = obj.get(f[0])
		match f[1]:
			TYPE_BOOL:
				b.put_u8(1 if v else 0)
			TYPE_INT:
				b.put_32(v)
			TYPE_FLOAT:
				b.put_double(v)
			TYPE_VECTOR2:
				b.put_float(v.x)
				b.put_float(v.y)
			TYPE_STRING:
				b.put_utf8_string(v)
			TYPE_STRING_NAME:
				b.put_u8(maxi(0, names.find(v)))
			TYPE_ARRAY:
				var arr: Array = v
				b.put_u8(arr.size())
				if arr.get_typed_builtin() == TYPE_STRING_NAME:
					for item: StringName in arr:
						b.put_u8(maxi(0, names.find(item)))
				else:
					for item: int in arr:
						b.put_32(item)


static func _get_obj(b: StreamPeerBuffer, obj: Object, names: Array[StringName]) -> void:
	for f: Array in fields_of(obj):
		match f[1]:
			TYPE_BOOL:
				obj.set(f[0], b.get_u8() != 0)
			TYPE_INT:
				obj.set(f[0], b.get_32())
			TYPE_FLOAT:
				obj.set(f[0], b.get_double())
			TYPE_VECTOR2:
				var x := b.get_float()
				obj.set(f[0], Vector2(x, b.get_float()))
			TYPE_STRING:
				obj.set(f[0], b.get_utf8_string())
			TYPE_STRING_NAME:
				obj.set(f[0], names[mini(b.get_u8(), names.size() - 1)])
			TYPE_ARRAY:
				var arr: Array = obj.get(f[0])
				arr.clear()
				var n := b.get_u8()
				if arr.get_typed_builtin() == TYPE_STRING_NAME:
					for i in n:
						arr.append(names[mini(b.get_u8(), names.size() - 1)])
				else:
					for i in n:
						arr.append(b.get_32())
