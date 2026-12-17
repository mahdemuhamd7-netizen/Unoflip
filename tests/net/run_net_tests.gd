extends SceneTree
## Entry point for the online integration tests (see run_net_tests.sh).


func _initialize() -> void:
	var runner := Node.new()
	runner.set_script(load("res://tests/net/net_scenarios.gd"))
	root.add_child(runner)
