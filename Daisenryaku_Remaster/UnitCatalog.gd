class_name UnitCatalog
extends RefCounted

# Reads every unit type from Data/units.json.
# To add or rebalance units, edit that file; no code changes needed.

const DATA_PATH = "res://Data/units.json"

static var _units = {}


# All unit types: { unit_name: { stats... } }
static func get_units() -> Dictionary:
	if _units.is_empty():
		load_data()
	return _units


static func has_type(type_name: String) -> bool:
	return get_units().has(type_name)


static func get_data(type_name: String) -> Dictionary:
	return get_units()[type_name]


# Forget the cached stats (after doctrines change); they reload on next use.
static func reload():
	_units = {}


static func load_data():
	var file = FileAccess.open(DATA_PATH, FileAccess.READ)
	if file == null:
		push_error("Could not open " + DATA_PATH)
		return

	var parsed = JSON.parse_string(file.get_as_text())
	if parsed == null or not parsed.has("units"):
		push_error(DATA_PATH + " is not valid JSON or has no \"units\" section")
		return

	_units = parsed["units"]
	for type_name in _units.keys():
		apply_doctrine(_units[type_name])


# Bakes the nation's doctrine (Data/nations.json "unit_mods") into a unit's
# stats, so everything else (combat, costs, the AI) sees the final numbers.
static func apply_doctrine(data: Dictionary):
	var mods = Nations.get_doctrine(data["nation"]).get("unit_mods", [])
	for mod in mods:
		if mod.has("roles") and not data["icon"] in mod["roles"]:
			continue
		if mod.has("move_types") and not data["move_type"] in mod["move_types"]:
			continue
		var attack_mult = float(mod.get("attack_mult", 1.0))
		for target in data["attack"].keys():
			if data["attack"][target] > 0:
				data["attack"][target] = int(round(data["attack"][target] * attack_mult))
		for target in mod.get("attack_add", {}).keys():
			data["attack"][target] = int(data["attack"].get(target, 0)) + int(mod["attack_add"][target])
		data["defense"] = int(round(data["defense"] * float(mod.get("defense_mult", 1.0))))
		data["fuel"] = int(round(data["fuel"] * float(mod.get("fuel_mult", 1.0))))
		data["cost"] = int(round(data["cost"] * float(mod.get("cost_mult", 1.0)) / 10.0)) * 10
		data["movement"] = int(data["movement"]) + int(mod.get("movement_add", 0))
		data["max_range"] = int(data["max_range"]) + int(mod.get("max_range_add", 0))
		data["vision_add"] = int(data.get("vision_add", 0)) + int(mod.get("vision_add", 0))
		data["actions"] = int(data.get("actions", 2)) + int(mod.get("actions_add", 0))


# Texture for a unit: an explicit "texture" path, otherwise
# Assets/Units/<icon>_<nation icon_suffix>.png (see Data/nations.json).
static func get_texture_path(type_name: String) -> String:
	var data = get_data(type_name)
	if data.has("texture"):
		return data["texture"]
	return "res://Assets/Units/" + data["icon"] + "_" + Nations.get_icon_suffix(data["nation"]) + ".png"


# Unit names a nation can build at a property that produces `category`,
# cheapest first.
static func get_buildable(nation: String, category: String) -> Array:
	var result = []
	for type_name in get_units().keys():
		var data = get_units()[type_name]
		if data["nation"] == nation and data["category"] == category:
			result.append(type_name)
	result.sort_custom(func(a, b): return get_units()[a]["cost"] < get_units()[b]["cost"])
	return result


static func get_cost(type_name: String) -> int:
	return int(get_data(type_name)["cost"])


# The unit a nation fields for a role (an "icon" kind such as "armor").
# Returns "" if the nation has no unit for that role.
static func get_unit_for_role(nation: String, role: String) -> String:
	for type_name in get_units().keys():
		var data = get_units()[type_name]
		if data["nation"] == nation and data["icon"] == role:
			return type_name
	return ""


# Every unit a nation fields for a role, cheapest first.
static func get_units_for_role(nation: String, role: String) -> Array:
	var result = []
	for type_name in get_units().keys():
		var data = get_units()[type_name]
		if data["nation"] == nation and data["icon"] == role:
			result.append(type_name)
	result.sort_custom(func(a, b): return get_units()[a]["cost"] < get_units()[b]["cost"])
	return result


static func get_role(type_name: String) -> String:
	return get_data(type_name)["icon"] if has_type(type_name) else ""
