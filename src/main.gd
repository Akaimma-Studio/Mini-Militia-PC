extends Node
## Entry point. Shows the menu, or goes straight into a session when the
## command line asks for one.
## Options go after a bare "--":  godot --path . -- --bots=3 --map=burrow

## Options that only adjust things and still leave the menu in charge.
const MENU_FRIENDLY: Array[String] = ["name", "volume", "menu", "menu-shot", "menu-auto"]

var _base: Dictionary = {}
var _game: Game
var _menu: Menu
var _auto_steps: PackedStringArray = []


func _ready() -> void:
	_base = _parse_args(OS.get_cmdline_user_args())
	Controls.register_defaults()
	var straight_in := false
	for key: String in _base:
		if not MENU_FRIENDLY.has(key):
			straight_in = true
	if _base.has("menu-auto"):
		# An unattended walk through the menu, e.g. --menu-auto=solo,host. The other
		# options are handed to each session it starts.
		_auto_steps = str(_base["menu-auto"]).split(",", false)
		_base.erase("menu-auto")
		straight_in = false
	if straight_in:
		_start(_base, false)
	else:
		AudioServer.set_bus_volume_db(0, linear_to_db(clampf(float(_base.get("volume", 0.5)), 0.0, 1.0)))
		_show_menu("")


func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_GO_BACK_REQUEST:
		# The phone's Back: menu in a game, back to the first screen in the menu.
		if _game != null:
			_game.go_back()
		elif _menu != null:
			_menu.go_back()


func _show_menu(message: String) -> void:
	_menu = Menu.new()
	_menu.message = message
	_menu.start_panel = str(_base.get("menu", ""))
	_menu.chosen.connect(_on_chosen)
	add_child(_menu)
	if not _auto_steps.is_empty():
		var step := _auto_steps[0]
		_auto_steps.remove_at(0)
		await get_tree().create_timer(0.3).timeout
		_menu.auto(step)
	elif _base.has("menu-shot"):
		_shoot_menu(str(_base["menu-shot"]))


func _on_chosen(options: Dictionary) -> void:
	_menu.queue_free()
	_menu = null
	var o := _base.duplicate()
	o.erase("menu")
	o.erase("menu-shot")
	o.merge(options, true)
	_start(o, true)


func _start(options: Dictionary, from_menu: bool) -> void:
	_game = Game.new()
	_game.name = "Game"
	_game.options = options
	if from_menu:
		_game.ended.connect(_on_ended)
	add_child(_game)


func _on_ended(message: String) -> void:
	_game.queue_free()
	_game = null
	_show_menu(message)


## For checking the menu without a person: save a picture of it and exit.
func _shoot_menu(path: String) -> void:
	for i in 12:
		await get_tree().process_frame
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(path)
	get_tree().quit()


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
