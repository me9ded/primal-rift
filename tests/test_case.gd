extends RefCounted
## Minimal assertion helpers shared by every test script.

var failures: Array = []
var current := ""
var asserts := 0


func fail(msg: String) -> void:
	failures.append("%s: %s" % [current, msg])


func assert_true(cond: bool, msg: String = "expected true") -> void:
	asserts += 1
	if not cond:
		fail(msg)


func assert_false(cond: bool, msg: String = "expected false") -> void:
	assert_true(not cond, msg)


func assert_eq(actual, expected, msg: String = "") -> void:
	asserts += 1
	if typeof(actual) != typeof(expected) and not (typeof(actual) in [TYPE_INT, TYPE_FLOAT] and typeof(expected) in [TYPE_INT, TYPE_FLOAT]):
		fail("%s expected %s (%s) got %s (%s)" % [msg, str(expected), type_string(typeof(expected)), str(actual), type_string(typeof(actual))])
	elif actual != expected:
		fail("%s expected %s got %s" % [msg, str(expected), str(actual)])


func assert_near(actual: float, expected: float, tol: float = 0.001, msg: String = "") -> void:
	asserts += 1
	if absf(actual - expected) > tol:
		fail("%s expected ~%f got %f" % [msg, expected, actual])


func make_rng(seed_value: int) -> RandomNumberGenerator:
	var r := RandomNumberGenerator.new()
	r.seed = seed_value
	return r
