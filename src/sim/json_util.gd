class_name JsonUtil
extends RefCounted
## Small helpers for reading data files.


static func read(path: String) -> Variant:
	if not FileAccess.file_exists(path):
		push_error("Data file not found: %s" % path)
		return null
	var text := FileAccess.get_file_as_string(path)
	var json := JSON.new()
	var err := json.parse(text)
	if err != OK:
		push_error("%s: line %d: %s" % [path, json.get_error_line(), json.get_error_message()])
		return null
	return json.data


## Copies matching keys from a dictionary onto the fields of an object.
## Keys starting with "_" are treated as comments. Returns the unknown keys.
static func apply(target: Object, data: Dictionary) -> Array[String]:
	var unknown: Array[String] = []
	for key: String in data:
		if key.begins_with("_"):
			continue
		if key in target:
			target.set(key, data[key])
		else:
			unknown.append(key)
	return unknown
