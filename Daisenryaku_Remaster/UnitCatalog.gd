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


static func get_role(type_name: String) -> String:
	return get_data(type_name)["icon"] if has_type(type_name) else ""
