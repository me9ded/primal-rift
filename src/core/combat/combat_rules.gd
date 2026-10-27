extends RefCounted
## Deterministic exchange resolution. Given two combatants, their chosen actions
## and a seeded RNG, produces an ordered list of event dictionaries that the
## battle presentation plays back. All randomness flows through `rng`.
##
## Damage formula (one place only):
##   power * (ATK / DEF) * damage_scale * level_factor * element_mult
##         * mode_mult * crit_mult * variance
## clamped to [min_damage, max_hit_fraction * defender max HP].

const DataDB = preload("res://src/core/data_db.gd")
const Elements = preload("res://src/core/elements.gd")

const CATEGORY_NAMES := {"power": "Power", "speed": "Speed", "technique": "Technique", "guard": "Brace"}
const CATEGORY_REASONS := {
	"speed>power": "Speed beats Power: it struck before the heavy blow landed",
	"power>technique": "Power beats Technique: it smashed straight through the trick",
	"technique>speed": "Technique beats Speed: it turned the rush into an opening",
}


static func category(action_id: String) -> String:
	if action_id == "brace":
		return "guard"
	return DataDB.get_move(action_id).get("category", "power")


## True if category `a` beats category `b` in the Power/Speed/Technique triangle.
static func beats(a: String, b: String) -> bool:
	var tri: Dictionary = DataDB.combat("triangle", {})
	return tri.get(a, "") == b


static func category_reason(winner: String, loser: String) -> String:
	return CATEGORY_REASONS.get("%s>%s" % [winner, loser], "")


static func level_factor(att_level: int, def_level: int) -> float:
	var step := float(DataDB.combat("level_diff_step", 0.03))
	return clampf(1.0 + step * float(att_level - def_level),
		float(DataDB.combat("level_factor_min", 0.75)), float(DataDB.combat("level_factor_max", 1.3)))


static func mode_multiplier(mode: String) -> float:
	match mode:
		"clash":
			return float(DataDB.combat("clash_multiplier", 0.6))
		"braced":
			return float(DataDB.combat("brace_damage_multiplier", 0.4))
		"guard_broken":
			return float(DataDB.combat("guard_break_multiplier", 1.15))
	return 1.0


static func move_flag(move: Dictionary, flag: String, fallback = false):
	return move.get("flags", {}).get(flag, fallback)


## mode: "full", "clash", "braced" or "guard_broken". rng may be null for a
## deterministic expected value (no crit, no variance).
static func compute_damage(att, def, move_id: String, rng: RandomNumberGenerator, mode: String = "full") -> Dictionary:
	var move := DataDB.get_move(move_id)
	var power := float(move.get("power", 0))
	var el: String = att.move_element(move_id)
	var rel := Elements.relation(el, def.element)
	var em := Elements.multiplier(el, def.element)
	var lf := level_factor(att.level, def.level)
	var raw: float = power * (att.stat("atk") / max(1.0, def.stat("def"))) * float(DataDB.combat("damage_scale", 0.5)) * lf * em * mode_multiplier(mode)
	var crit := false
	if rng != null and mode != "braced" and power > 0.0:
		var chance: float = float(DataDB.combat("crit_chance", 0.06)) + att.crit_bonus() + float(move_flag(move, "crit_bonus", 0.0))
		crit = rng.randf() < chance
		if crit:
			raw *= float(DataDB.combat("crit_multiplier", 1.5))
		var v := float(DataDB.combat("variance", 0.08))
		raw *= rng.randf_range(1.0 - v, 1.0 + v)
	var cap := int(max(1.0, floor(float(def.max_hp) * float(DataDB.combat("max_hit_fraction", 0.6)))))
	var damage := 0
	if power > 0.0:
		damage = clampi(int(round(raw)), int(DataDB.combat("min_damage", 1)), cap)
	var notes: Array = []
	var er := Elements.reason(el, def.element)
	if er != "" and rel != "same":
		notes.append(er)
	if crit:
		notes.append("Critical hit!")
	if lf >= 1.09:
		notes.append("Level advantage")
	elif lf <= 0.91:
		notes.append("Level disadvantage")
	return {"damage": damage, "crit": crit, "relation": rel, "element_mult": em, "level_factor": lf, "capped": int(round(raw)) > cap, "notes": notes}


## Expected damage without randomness, used by the AI and the card previews.
static func estimate_damage(att, def, move_id: String, mode: String = "full") -> float:
	return float(compute_damage(att, def, move_id, null, mode).damage)


static func _pay(c, action_id: String) -> void:
	if action_id == "brace":
		return
	var move := DataDB.get_move(action_id)
	c.change_energy(-int(move.get("cost", 0)))
	var cd := int(move.get("cooldown", 0))
	if cd > 0:
		# +1 because cooldowns tick down at the end of this same round.
		c.cooldowns[action_id] = cd + 1


static func resolve_exchange(a, act_a: String, b, act_b: String, rng: RandomNumberGenerator) -> Array:
	var events: Array = []
	var cat_a := category(act_a)
	var cat_b := category(act_b)
	_pay(a, act_a)
	_pay(b, act_b)
	events.append({"type": "reveal", "a_action": act_a, "b_action": act_b, "a_category": cat_a, "b_category": cat_b})
	var brace_energy := int(DataDB.combat("brace_energy", 2))

	if cat_a == "guard" and cat_b == "guard":
		events.append({"type": "outcome", "result": "both_brace", "text": "Both dinosaurs hold their ground."})
		for pair in [["a", a], ["b", b]]:
			var gained: int = pair[1].change_energy(brace_energy)
			events.append({"type": "energy", "side": pair[0], "amount": gained, "text": "%s gains %d Energy." % [pair[1].display_name, gained]})
		return events

	if cat_a == "guard" or cat_b == "guard":
		var bracer_side := "a" if cat_a == "guard" else "b"
		var att_side := "b" if bracer_side == "a" else "a"
		var bracer = a if bracer_side == "a" else b
		var attacker = b if bracer_side == "a" else a
		var att_action := act_b if bracer_side == "a" else act_a
		var gb: bool = move_flag(DataDB.get_move(att_action), "guard_break", false)
		if gb:
			events.append({"type": "outcome", "result": bracer_side + "_braces", "guard_broken": true,
				"text": "Guard Break! %s's Technique smashes through the Brace." % attacker.display_name})
		else:
			events.append({"type": "outcome", "result": bracer_side + "_braces", "guard_broken": false,
				"text": "%s braces and absorbs the blow." % bracer.display_name})
			var gained: int = bracer.change_energy(brace_energy)
			events.append({"type": "energy", "side": bracer_side, "amount": gained, "text": "%s gains %d Energy." % [bracer.display_name, gained]})
		_strike(attacker, bracer, att_action, "guard_broken" if gb else "braced", att_side, bracer_side, rng, events)
		return events

	if cat_a == cat_b:
		var first := _clash_first(a, act_a, b, act_b, rng)
		events.append({"type": "outcome", "result": "clash", "first": first,
			"text": "Clash! Both chose %s. Both attacks land at reduced force." % CATEGORY_NAMES.get(cat_a, cat_a)})
		var order := [["a", a, act_a, "b", b], ["b", b, act_b, "a", a]]
		if first == "b":
			order.reverse()
		for o in order:
			if o[1].is_fainted() or o[4].is_fainted():
				continue
			_strike(o[1], o[4], o[2], "clash", o[0], o[3], rng, events)
		return events

	var a_wins := beats(cat_a, cat_b)
	var w_side := "a" if a_wins else "b"
	var l_side := "b" if a_wins else "a"
	var winner = a if a_wins else b
	var loser = b if a_wins else a
	var w_act := act_a if a_wins else act_b
	var l_act := act_b if a_wins else act_a
	var w_cat := cat_a if a_wins else cat_b
	var l_cat := cat_b if a_wins else cat_a
	events.append({"type": "outcome", "result": w_side + "_wins", "winner": w_side,
		"text": "%s! %s wins the exchange." % [category_reason(w_cat, l_cat), winner.display_name]})
	events.append({"type": "interrupted", "side": l_side, "move_id": l_act,
		"text": "%s's %s was interrupted." % [loser.display_name, DataDB.get_move(l_act).get("name", l_act)]})
	_strike(winner, loser, w_act, "full", w_side, l_side, rng, events)
	return events


static func _clash_first(a, act_a: String, b, act_b: String, rng: RandomNumberGenerator) -> String:
	var fa: bool = move_flag(DataDB.get_move(act_a), "first_strike", false)
	var fb: bool = move_flag(DataDB.get_move(act_b), "first_strike", false)
	if fa != fb:
		return "a" if fa else "b"
	var sa: float = a.stat("spd")
	var sb: float = b.stat("spd")
	if is_equal_approx(sa, sb):
		return "a" if (rng == null or rng.randf() < 0.5) else "b"
	return "a" if sa > sb else "b"


static func _strike(att, def, move_id: String, mode: String, side: String, other: String, rng: RandomNumberGenerator, events: Array) -> void:
	var move := DataDB.get_move(move_id)
	var power := int(move.get("power", 0))
	var dealt := 0
	var base := {"side": side, "target": other, "move_id": move_id, "mode": mode,
		"element": att.move_element(move_id), "anim": move.get("anim", "bite"), "vfx": move.get("vfx", att.element),
		"tier": move.get("tier", "standard"), "category": move.get("category", "power")}
	if power > 0:
		var r := compute_damage(att, def, move_id, rng, mode)
		dealt = def.take_damage(int(r.damage))
		var ev := base.duplicate()
		ev.merge({"type": "attack", "damage": dealt, "crit": r.crit, "relation": r.relation,
			"hits": int(move_flag(move, "hits", 1)), "notes": r.notes, "target_hp": def.hp,
			"text": "%s used %s! %d damage." % [att.display_name, move.get("name", move_id), dealt]})
		events.append(ev)
	else:
		var ev2 := base.duplicate()
		ev2.merge({"type": "support", "text": "%s used %s!" % [att.display_name, move.get("name", move_id)]})
		events.append(ev2)
	_apply_effects(att, def, move, dealt, mode, side, other, rng, events)
	if def.is_fainted():
		events.append({"type": "faint", "side": other, "text": "%s is knocked out!" % def.display_name})


static func _apply_effects(att, def, move: Dictionary, dealt: int, mode: String, side: String, other: String, rng: RandomNumberGenerator, events: Array) -> void:
	for eff in move.get("effects", []):
		var t: String = eff.get("type", "")
		var target_self: bool = eff.get("target", "foe") == "self"
		var who = att if target_self else def
		var who_side := side if target_self else other
		match t:
			"status":
				if not target_self and (mode == "braced" or def.is_fainted()):
					continue
				var chance := float(eff.get("chance", 1.0))
				if chance < 1.0 and (rng == null or rng.randf() >= chance):
					continue
				var sid: String = eff.get("status", "")
				who.add_status(sid, int(eff.get("turns", -1)))
				var sdef := DataDB.status_def(sid)
				events.append({"type": "status", "side": who_side, "status": sid, "kind": sdef.get("kind", "debuff"),
					"text": "%s is %s." % [who.display_name, _status_phrase(sid, sdef)]})
			"heal":
				var healed: int = att.heal(int(round(att.max_hp * float(eff.get("pct", 0.0)))))
				if healed > 0:
					events.append({"type": "heal", "side": side, "amount": healed, "hp": att.hp, "text": "%s recovers %d HP." % [att.display_name, healed]})
			"drain":
				var drained: int = att.heal(int(round(dealt * float(eff.get("pct", 0.0)))))
				if drained > 0:
					events.append({"type": "heal", "side": side, "amount": drained, "hp": att.hp, "text": "%s drains %d HP." % [att.display_name, drained]})
			"recoil":
				var recoil := int(round(dealt * float(eff.get("pct", 0.0))))
				recoil = min(recoil, att.hp - 1)  # recoil never knocks out the user
				if recoil > 0:
					att.take_damage(recoil)
					events.append({"type": "recoil", "side": side, "amount": recoil, "hp": att.hp, "text": "%s takes %d recoil." % [att.display_name, recoil]})
			"energy":
				if not target_self and (mode == "braced" or def.is_fainted()):
					continue
				var amount: int = who.change_energy(int(eff.get("amount", 0)))
				if amount != 0:
					events.append({"type": "energy", "side": who_side, "amount": amount,
						"text": "%s %s %d Energy." % [who.display_name, "gains" if amount > 0 else "loses", abs(amount)]})


static func _status_phrase(sid: String, sdef: Dictionary) -> String:
	match sid:
		"burn": return "burned"
		"soak": return "soaked (DEF and SPD down)"
		"shock": return "shocked (SPD down, less Energy)"
		"chill": return "chilled (ATK down)"
		"regrowth": return "regrowing"
		"focus": return "focused (critical chance up)"
	return "affected by %s" % sdef.get("name", sid)


## Status ticks, cooldowns and energy regen at the end of a round.
static func end_of_round(a, b) -> Array:
	var events: Array = []
	for pair in [["a", a], ["b", b]]:
		var side: String = pair[0]
		var c = pair[1]
		if c.is_fainted():
			continue
		var expired: Array = []
		for s in c.statuses:
			var def := DataDB.status_def(s.id)
			if def.has("dot_pct"):
				var dealt: int = c.take_damage(max(1, int(round(c.max_hp * float(def.dot_pct)))))
				events.append({"type": "tick", "side": side, "status": s.id, "amount": -dealt, "hp": c.hp,
					"text": "%s takes %d %s damage." % [c.display_name, dealt, def.get("name", s.id)]})
			if def.has("hot_pct") and not c.is_fainted():
				var healed: int = c.heal(max(1, int(round(c.max_hp * float(def.hot_pct)))))
				if healed > 0:
					events.append({"type": "tick", "side": side, "status": s.id, "amount": healed, "hp": c.hp,
						"text": "%s regrows %d HP." % [c.display_name, healed]})
			s.turns = int(s.turns) - 1
			if int(s.turns) <= 0:
				expired.append(s)
		for s in expired:
			c.statuses.erase(s)
			events.append({"type": "status_end", "side": side, "status": s.id,
				"text": "%s's %s wore off." % [c.display_name, DataDB.status_def(s.id).get("name", s.id)]})
		if c.is_fainted():
			events.append({"type": "faint", "side": side, "text": "%s is knocked out!" % c.display_name})
			continue
		for k in c.cooldowns.keys():
			c.cooldowns[k] = max(0, int(c.cooldowns[k]) - 1)
		var gained: int = c.change_energy(c.energy_regen())
		events.append({"type": "energy", "side": side, "amount": gained, "silent": true, "text": ""})
	return events
