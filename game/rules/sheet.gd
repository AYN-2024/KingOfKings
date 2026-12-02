extends RefCounted
## The unit sheet and rulebook numbers, read from data/ (single source of truth).
## Traits, never names, decide which rules reach a kind (rulebook R1).

var kinds: Dictionary = {}
var not_troops: Dictionary = {}
var rules: Dictionary = {}


func _init() -> void:
	var u: Dictionary = _read("res://data/units.json")
	kinds = u["kinds"]
	not_troops = u["not_troops"]
	rules = _read("res://data/rules.json")


func _read(path: String) -> Dictionary:
	var f := FileAccess.open(path, FileAccess.READ)
	return JSON.parse_string(f.get_as_text())


func troop_kinds() -> Array:
	return kinds.keys()


func stat(kind: String) -> Dictionary:
	if kinds.has(kind):
		return kinds[kind]
	return not_troops[kind]


func has_trait(kind: String, t: String) -> bool:
	return (stat(kind)["traits"] as Array).has(t)


func flies(kind: String) -> bool:
	return has_trait(kind, "flies")


func radius(kind: String) -> float:
	if kind == "base":
		return 26.0
	return float(kinds[kind]["size_pt"]["value"]) * 0.5


## Share of damage a kind lands on an armor class (R22). 0 = can't (E3).
func mult(kind: String, armor: String) -> float:
	return float(stat(kind)["vs"].get(armor, 0.0))


func num(key: String) -> float:
	return float(rules[key]["value"])


func mine_num(key: String) -> float:
	return float(rules["mines"][key]["value"])
