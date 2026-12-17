class_name TestCase
extends RefCounted
## Minimal assertion base for the headless test runner.

var failures: Array[String] = []
var _current_test := ""


func fail(msg: String) -> void:
	failures.append("%s: %s" % [_current_test, msg])


func assert_true(cond: bool, msg: String = "expected true") -> void:
	if not cond:
		fail(msg)


func assert_false(cond: bool, msg: String = "expected false") -> void:
	if cond:
		fail(msg)


func assert_eq(actual: Variant, expected: Variant, msg: String = "") -> void:
	if typeof(actual) != typeof(expected) or actual != expected:
		fail("%s expected <%s> got <%s>" % [msg, str(expected), str(actual)])


func set_test_name(n: String) -> void:
	_current_test = n
