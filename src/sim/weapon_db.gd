class_name WeaponDB
extends RefCounted
## All weapon definitions, keyed by id.

var defs: Dictionary = {}


static func load_file(path: String) -> WeaponDB:
	var db := WeaponDB.new()
	var data: Variant = JsonUtil.read(path)
	if data is Dictionary:
		for key: String in data:
			if key.begins_with("_"):
				continue
			var def := WeaponDef.new()
			def.id = StringName(key)
			for unknown in JsonUtil.apply(def, data[key]):
				push_warning("%s: weapon '%s' has unknown key '%s'" % [path, key, unknown])
			db.defs[def.id] = def
	return db


func get_def(id: StringName) -> WeaponDef:
	return defs.get(id)


func has(id: StringName) -> bool:
	return defs.has(id)
