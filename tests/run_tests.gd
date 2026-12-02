extends SceneTree
## Headless test runner.
##   godot --headless --path . -s res://tests/run_tests.gd
## Exits with code 1 if any check fails.

const SUITES := [
	"res://tests/test_movement.gd",
	"res://tests/test_jetpack.gd",
	"res://tests/test_combat.gd",
	"res://tests/test_arsenal.gd",
	"res://tests/test_terrain.gd",
	"res://tests/test_objects.gd",
	"res://tests/test_audio.gd",
	"res://tests/test_data.gd",
	"res://tests/test_net.gd",
]


func _init() -> void:
	var total := 0
	var failed := 0
	for path: String in SUITES:
		var script: GDScript = load(path)
		if script == null:
			print("FAIL  could not load %s" % path)
			failed += 1
			continue
		var suite: TestSuite = script.new()
		for m in script.get_script_method_list():
			var method: String = m["name"]
			if not method.begins_with("test_"):
				continue
			suite.current_failures.clear()
			suite.call(method)
			total += 1
			if suite.current_failures.is_empty():
				print("ok    %s :: %s" % [path.get_file(), method])
			else:
				failed += 1
				print("FAIL  %s :: %s" % [path.get_file(), method])
				for f in suite.current_failures:
					print("        " + f)
	print("\n%d tests, %d failed" % [total, failed])
	quit(1 if failed > 0 else 0)
