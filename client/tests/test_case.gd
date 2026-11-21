class_name TestCase
extends RefCounted
## Base class for client unit tests.
##
## Subclass it in res://tests/unit/test_*.gd and add methods prefixed "test_". The runner
## creates one instance per file, calls each test method, and reads `failures` afterwards.

## Failure messages collected while the current test method runs.
var failures: Array[String] = []


## Records a failure unless `actual` equals `expected` (same type and value).
func assert_eq(actual: Variant, expected: Variant, label: String = "") -> void:
	if typeof(actual) != typeof(expected) or actual != expected:
		_fail("%s expected %s but got %s" % [_prefix(label), var_to_str(expected), var_to_str(actual)])


## Records a failure unless `condition` is true.
func assert_true(condition: bool, label: String = "") -> void:
	if not condition:
		_fail("%s expected true but got false" % _prefix(label))


## Records a failure unless `condition` is false.
func assert_false(condition: bool, label: String = "") -> void:
	if condition:
		_fail("%s expected false but got true" % _prefix(label))


## Records an unconditional failure.
func fail(message: String) -> void:
	_fail(message)


func _fail(message: String) -> void:
	failures.append(message.strip_edges())


func _prefix(label: String) -> String:
	return label if label != "" else "assertion:"
