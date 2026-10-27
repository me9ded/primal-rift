extends RefCounted
## Elemental matchup rules, read from data/elements.json.
## Each element is strong against two elements, weak to two, and neutral to one.

const DataDB = preload("res://src/core/data_db.gd")


static func all() -> Array:
	DataDB.ensure_loaded()
	return DataDB.elements.get("order", [])


static func strong_against(element: String) -> Array:
	DataDB.ensure_loaded()
	return DataDB.elements.get("strong_against", {}).get(element, [])


## Elements that deal boosted damage to `element`.
static func weak_to(element: String) -> Array:
	var out: Array = []
	for other in all():
		if element in strong_against(other):
			out.append(other)
	return out


## "strong", "weak", "same", "neutral" or "none" (for elementless moves).
static func relation(attacker: String, defender: String) -> String:
	if attacker == "none" or attacker == "" or defender == "":
		return "none"
	if attacker == defender:
		return "same"
	if defender in strong_against(attacker):
		return "strong"
	if attacker in strong_against(defender):
		return "weak"
	return "neutral"


static func multiplier(attacker: String, defender: String) -> float:
	DataDB.ensure_loaded()
	match relation(attacker, defender):
		"strong":
			return float(DataDB.elements.get("strong_multiplier", 1.4))
		"weak":
			return float(DataDB.elements.get("weak_multiplier", 0.7))
		"same":
			return float(DataDB.elements.get("same_multiplier", 0.9))
	return 1.0


## Human-readable explanation of an elemental matchup, or "" when neutral.
static func reason(attacker: String, defender: String) -> String:
	DataDB.ensure_loaded()
	var reasons: Dictionary = DataDB.elements.get("reasons", {})
	match relation(attacker, defender):
		"strong":
			return "%s (x%.1f)" % [reasons.get("%s>%s" % [attacker, defender], "Super effective"), multiplier(attacker, defender)]
		"weak":
			return "Resisted: %s (x%.1f)" % [reasons.get("%s>%s" % [defender, attacker], "Not effective"), multiplier(attacker, defender)]
		"same":
			return "Same element resists (x%.1f)" % multiplier(attacker, defender)
	return ""
