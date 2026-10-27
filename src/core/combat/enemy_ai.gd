extends RefCounted
## Utility-based enemy decision making.
##
## The AI only uses information the player can also see: both dinosaurs' HP,
## energy, statuses and stats, plus the history of categories the player has
## already revealed. It is called before the player's pending choice is stored,
## so it can never read the current pick.

const DataDB = preload("res://src/core/data_db.gd")
const Rules = preload("res://src/core/combat/combat_rules.gd")

const CATS := ["power", "speed", "technique", "guard"]

## Weights per personality.
## dealt/taken: value of damage dealt vs damage received.
## predict: how strongly the player's history shapes the prediction (0..1).
## temp: softmax temperature; lower = more decisive.
const PROFILES := {
	"wild":       {"dealt": 1.0, "taken": 0.8, "predict": 0.25, "temp": 1.3, "cost": 0.6, "heal": 0.8},
	"aggressive": {"dealt": 1.35, "taken": 0.55, "predict": 0.45, "temp": 0.8, "cost": 0.3, "heal": 0.5},
	"tactical":   {"dealt": 1.0, "taken": 1.0, "predict": 0.9, "temp": 0.55, "cost": 0.6, "heal": 1.0},
	"defensive":  {"dealt": 0.8, "taken": 1.4, "predict": 0.6, "temp": 0.7, "cost": 0.5, "heal": 1.6},
	"boss":       {"dealt": 1.1, "taken": 1.0, "predict": 0.95, "temp": 0.45, "cost": 0.4, "heal": 1.0},
}

var personality := "wild"
var last_scores: Dictionary = {}


func _init(p_personality: String = "wild") -> void:
	personality = p_personality if PROFILES.has(p_personality) else "wild"


## Boss AI switches to a more aggressive second phase when its final dinosaur
## drops below half HP, and leans on signature and ultimate moves.
func profile_for(me, is_last: bool) -> Dictionary:
	var p: Dictionary = PROFILES[personality].duplicate()
	if personality == "boss" and is_last and me.hp_fraction() < 0.5:
		p.dealt = 1.45
		p.taken = 0.7
		p.temp = 0.35
		p["phase2"] = true
	return p


## Probability of each category for the player's next pick, from history only.
func predict_player(history: Array, strength: float) -> Dictionary:
	var counts := {"power": 1.0, "speed": 1.0, "technique": 1.0, "guard": 0.6}
	var w := 1.0
	for i in range(history.size() - 1, -1, -1):
		var c: String = history[i]
		if counts.has(c):
			counts[c] += w
		w *= 0.75
	if history.size() > 0 and counts.has(history[-1]):
		counts[history[-1]] += 0.4  # players often repeat their last choice
	var total := 0.0
	for c in CATS:
		total += counts[c]
	var uniform := 1.0 / CATS.size()
	var out := {}
	for c in CATS:
		out[c] = lerp(uniform, counts[c] / total, clampf(strength, 0.0, 1.0))
	return out


func choose(me, foe, history: Array, rng: RandomNumberGenerator, is_last: bool = true) -> String:
	var prof := profile_for(me, is_last)
	var pred := predict_player(history, float(prof.predict))
	var options: Array = me.usable_actions()
	var foe_best := _foe_best_by_category(foe, me)
	var scores := {}
	for opt in options:
		scores[opt] = _score(opt, me, foe, pred, foe_best, prof)
	last_scores = scores
	return _softmax_pick(scores, float(prof.temp) * max(4.0, foe.max_hp * 0.06), rng)


## Highest expected damage the foe can deal with each category it can afford.
func _foe_best_by_category(foe, me) -> Dictionary:
	var best := {"power": 0.0, "speed": 0.0, "technique": 0.0}
	for id in foe.usable_actions():
		if id == "brace":
			continue
		var cat := Rules.category(id)
		best[cat] = max(best.get(cat, 0.0), Rules.estimate_damage(foe, me, id))
	return best


func _score(opt: String, me, foe, pred: Dictionary, foe_best: Dictionary, prof: Dictionary) -> float:
	var cat := Rules.category(opt)
	var move := DataDB.get_move(opt)
	var gb: bool = Rules.move_flag(move, "guard_break", false)
	var est_full := 0.0 if opt == "brace" else Rules.estimate_damage(me, foe, opt)
	var value := 0.0
	for pc in CATS:
		var p: float = pred[pc]
		var dealt := 0.0
		var taken := 0.0
		var foe_dmg: float = foe_best.get(pc, 0.0)
		if cat == "guard":
			if pc == "guard":
				pass
			elif pc == "technique":
				taken = foe_dmg * 1.15  # techniques usually break a Brace
			else:
				taken = foe_dmg * 0.4
		elif pc == "guard":
			dealt = est_full * (1.15 if gb else 0.4)
		elif cat == pc:
			dealt = est_full * 0.6
			taken = foe_dmg * 0.6
		elif Rules.beats(cat, pc):
			dealt = est_full
		else:
			taken = foe_dmg
		value += p * (dealt * float(prof.dealt) - taken * float(prof.taken))
	# Finishing blows are worth a lot.
	if est_full >= foe.hp:
		value += foe.max_hp * 0.25
	# Utility from effects.
	value += _effect_value(move, me, foe, prof)
	if cat == "guard":
		var missing_energy: float = 1.0 - float(me.energy) / float(DataDB.combat("energy_max", 10))
		value += 6.0 * missing_energy
	# Spending energy has an opportunity cost.
	value -= float(move.get("cost", 0)) * float(prof.cost)
	if prof.get("phase2", false) and move.get("tier", "") in ["signature", "ultimate"]:
		value += foe.max_hp * 0.15
	return value


func _effect_value(move: Dictionary, me, foe, prof: Dictionary) -> float:
	var v := 0.0
	var missing: float = 1.0 - me.hp_fraction()
	for eff in move.get("effects", []):
		var chance := float(eff.get("chance", 1.0))
		match eff.get("type", ""):
			"status":
				var sid: String = eff.get("status", "")
				var target_self: bool = eff.get("target", "foe") == "self"
				var already: bool = me.has_status(sid) if target_self else foe.has_status(sid)
				if not already:
					v += 7.0 * chance
			"heal":
				v += me.max_hp * float(eff.get("pct", 0.0)) * missing * 1.5 * float(prof.heal)
			"drain":
				v += 3.0 * missing * float(prof.heal)
			"recoil":
				v -= 3.0
			"energy":
				v += 2.0 * absf(float(eff.get("amount", 0)))
	return v


func _softmax_pick(scores: Dictionary, temp: float, rng: RandomNumberGenerator) -> String:
	var keys := scores.keys()
	keys.sort()  # deterministic order for seeded tests
	var best := -INF
	var best_key: String = keys[0]
	for k in keys:
		if float(scores[k]) > best:
			best = float(scores[k])
			best_key = k
	if rng == null:
		return best_key
	var weights: Array = []
	var total := 0.0
	for k in keys:
		var w := exp((float(scores[k]) - best) / max(0.01, temp))
		weights.append(w)
		total += w
	var r := (rng.randf() if rng != null else 0.999) * total
	for i in keys.size():
		r -= weights[i]
		if r <= 0.0:
			return keys[i]
	return keys[-1]
