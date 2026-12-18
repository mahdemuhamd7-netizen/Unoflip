extends SceneTree
## Headless test runner:
##   godot --headless --path . -s res://tests/run_tests.gd
## Exits with code 1 if any test fails (usable in CI before building the APK).

const SUITES := [
	"res://tests/test_deck.gd",
	"res://tests/test_rules.gd",
	"res://tests/test_simulation.gd",
	"res://tests/test_ai.gd",
]


func _init() -> void:
	var total := 0
	var failed := 0
	for path in SUITES:
		var suite: TestCase = load(path).new()
		for m in suite.get_method_list():
			var name: String = m["name"]
			if not name.begins_with("test_"):
				continue
			total += 1
			var before := suite.failures.size()
			suite.set_test_name(name)
			suite.call(name)
			if suite.failures.size() > before:
				failed += 1
				print("  FAIL  %s::%s" % [path.get_file(), name])
			else:
				print("  ok    %s::%s" % [path.get_file(), name])
		for f in suite.failures:
			print("        - " + f)
	print("\n%d tests, %d failed" % [total, failed])
	quit(1 if failed > 0 else 0)
