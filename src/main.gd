extends Node
## Entry point. Reads command-line options and starts a session.
## Options go after a bare "--":  godot --path . -- --bots=3 --map=ridgeback


func _ready() -> void:
	var game := Game.new()
	game.name = "Game"
	game.options = _parse_args(OS.get_cmdline_user_args())
	add_child(game)


func _parse_args(args: PackedStringArray) -> Dictionary:
	var out := {}
	for a in args:
		if not a.begins_with("--"):
			continue
		var body := a.substr(2)
		var eq := body.find("=")
		if eq < 0:
			out[body] = "true"
		else:
			out[body.substr(0, eq)] = body.substr(eq + 1)
	return out
