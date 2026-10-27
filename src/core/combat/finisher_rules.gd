extends RefCounted
## Finisher rules, gameplay side. A finisher is the blow that ends a battle:
## the first attack in the deciding round that knocks out the losing side's
## last dinosaur. The combat rules have already applied that blow's damage
## and decided the result, so a finisher deals no extra damage, can't be
## interrupted or countered, and changes no rewards. Draws have none (both
## sides fall), and neither do knockouts from status ticks (no blow to show).
##
## The battle model marks the deciding attack event with "finisher_id" and
## emits finisher_triggered; presentation (src/battle/finisher.gd) decides
## how, or whether, to show it.

const DataDB = preload("res://src/core/data_db.gd")

## Finisher per body plan. A species can name its own with a top-level
## "finisher" field in species.json.
const BY_PLAN := {
	"theropod": "maul",
	"raptor": "sickle_leap",
	"spinosaur": "sail_crash",
	"stego": "spike_sweep",
	"ankylo": "club_spin",
	"ceratops": "horn_toss",
	"hadrosaur": "crest_call",
	"pachy": "dome_charge",
	"ptero": "sky_dive",
	"sauropod": "titan_stomp",
}
const DEFAULT_ID := "maul"


static func ids() -> Array:
	var out: Array = BY_PLAN.values()
	if not DEFAULT_ID in out:
		out.append(DEFAULT_ID)
	return out


static func id_for_plan(plan: String) -> String:
	return BY_PLAN.get(plan, DEFAULT_ID)


static func id_for(species_id: String) -> String:
	var sp := DataDB.get_species(species_id)
	var own := String(sp.get("finisher", ""))
	if own != "":
		return own
	return id_for_plan(String(sp.get("model", {}).get("plan", "")))


## Index of the finishing attack in one round's `events`, or -1.
static func find(events: Array) -> int:
	var loser := ""
	for e in events:
		if e.get("type", "") == "result":
			match String(e.get("result", "")):
				"victory": loser = "b"
				"defeat": loser = "a"
	if loser == "":
		return -1
	for i in events.size():
		var e: Dictionary = events[i]
		if e.get("type", "") == "attack" and e.get("target", "") == loser and int(e.get("target_hp", 1)) <= 0:
			return i
	return -1


## Index of the event already marked as the finisher, or -1.
static func marked(events: Array) -> int:
	for i in events.size():
		if events[i].has("finisher_id"):
			return i
	return -1


## Marks the finishing attack in `events` (adds "finisher_id") and returns
## {id, attacker, target, move_id, species, index}, or {} when the round has
## no finisher. `species` maps side ("a"/"b") to the species fighting there.
static func mark(events: Array, species: Dictionary) -> Dictionary:
	var i := find(events)
	if i < 0:
		return {}
	var ev: Dictionary = events[i]
	var att_species := String(species.get(ev.side, ""))
	var id := id_for(att_species)
	ev["finisher_id"] = id
	return {"id": id, "attacker": String(ev.side), "target": String(ev.target), "move_id": String(ev.get("move_id", "")),
		"species": att_species, "index": i}
