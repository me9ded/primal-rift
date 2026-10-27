extends "res://tests/test_case.gd"

const Elements = preload("res://src/core/elements.gd")
const DataDB = preload("res://src/core/data_db.gd")


func test_six_elements() -> void:
	assert_eq(Elements.all().size(), 6)
	for e in ["flame", "tide", "thunder", "stone", "nature", "frost"]:
		assert_true(e in Elements.all(), "%s present" % e)


func test_each_element_has_two_strengths_two_weaknesses_one_neutral() -> void:
	for a in Elements.all():
		var strong := 0
		var weak := 0
		var neutral := 0
		for d in Elements.all():
			match Elements.relation(a, d):
				"strong": strong += 1
				"weak": weak += 1
				"neutral": neutral += 1
		assert_eq(strong, 2, "%s strong count" % a)
		assert_eq(weak, 2, "%s weak count" % a)
		assert_eq(neutral, 1, "%s neutral count" % a)


func test_matchups_are_antisymmetric() -> void:
	for a in Elements.all():
		for d in Elements.all():
			if Elements.relation(a, d) == "strong":
				assert_eq(Elements.relation(d, a), "weak", "%s>%s implies %s<%s" % [a, d, d, a])


func test_multipliers() -> void:
	assert_near(Elements.multiplier("tide", "flame"), 1.4)
	assert_near(Elements.multiplier("flame", "tide"), 0.7)
	assert_near(Elements.multiplier("tide", "nature"), 1.0)
	assert_near(Elements.multiplier("frost", "frost"), 0.9)
	assert_near(Elements.multiplier("none", "frost"), 1.0)


func test_every_strong_pair_has_a_reason() -> void:
	for a in Elements.all():
		for d in Elements.strong_against(a):
			assert_true(DataDB.elements.reasons.has("%s>%s" % [a, d]), "reason for %s>%s" % [a, d])
			assert_true(Elements.reason(a, d) != "", "reason text %s>%s" % [a, d])


func test_weak_to_inverse_of_strong_against() -> void:
	for e in Elements.all():
		for w in Elements.weak_to(e):
			assert_true(e in Elements.strong_against(w))
