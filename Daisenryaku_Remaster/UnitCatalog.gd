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
		for extra in data.get("weapons", []):
			var extra_attack = extra["attack"]
			for target in extra_attack.keys():
				if extra_attack[target] > 0:
					extra_attack[target] = int(round(extra_attack[target] * attack_mult))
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


# Picture for the unit card. Looks for a real image first:
#   res://Assets/Portraits/<unit name>.png (.jpg / .jpeg / .webp / .svg)
# then a render of the unit's 3D model (Assets/Portraits/Rendered), and
# falls back to a generic silhouette for the unit's class or role.
const GENERIC_BY_CLASS = {
	"older tank": "armor_old", "light tank": "armor_light", "wheeled tank destroyer": "armor_light",
	"armored personnel carrier": "apc", "rocket artillery": "mlrs", "long-range SAM": "sam",
	"corvette": "naval_corvette", "cruiser": "naval_cruiser",
}
static var _portrait_cache = {}


static func portrait_file_name(type_name: String) -> String:
	return type_name.replace("/", "-").replace(":", "").replace("\\", "-")


static func get_portrait(type_name: String) -> Texture2D:
	if _portrait_cache.has(type_name):
		return _portrait_cache[type_name]
	var texture: Texture2D = null
	var stem = "res://Assets/Portraits/" + portrait_file_name(type_name)
	for ext in [".png", ".jpg", ".jpeg", ".webp", ".svg"]:
		if ResourceLoader.exists(stem + ext):
			texture = load(stem + ext)
			break
	# A render of the unit's own 3D model (Assets/Portraits/Rendered).
	if texture == null:
		var rendered = "res://Assets/Portraits/Rendered/" + portrait_file_name(type_name) + ".png"
		if ResourceLoader.exists(rendered):
			texture = load(rendered)
	if texture == null and has_type(type_name):
		var data = get_data(type_name)
		var generic = GENERIC_BY_CLASS.get(data.get("class", ""), data["icon"])
		var path = "res://Assets/Portraits/Generic/" + generic + ".png"
		if not ResourceLoader.exists(path):
			path = "res://Assets/Portraits/Generic/" + data["icon"] + ".png"
		if ResourceLoader.exists(path):
			texture = load(path)
	_portrait_cache[type_name] = texture
	return texture


# Unit names a nation can build at a property that produces `category`,
# cheapest first.
static func get_buildable(nation: String, category: String) -> Array:
	var result = []
	for type_name in get_units().keys():
		var data = get_units()[type_name]
		if data["nation"] == nation and data["category"] == category and in_era(type_name):
			result.append(type_name)
	result.sort_custom(func(a, b): return get_units()[a]["cost"] < get_units()[b]["cost"])
	return result


# Era filter (Skirmish): with GameSession.era_year set, only units that
# entered service by that year can be built or placed.
static func in_era(type_name: String) -> bool:
	var era = int(GameSession.era_year)
	return era <= 0 or int(get_data(type_name).get("year", 0)) <= era


static func get_cost(type_name: String) -> int:
	return int(get_data(type_name)["cost"])


# The unit a nation fields for a role (an "icon" kind such as "armor").
# Returns "" if the nation has no unit for that role. With an era filter it
# picks the newest unit of that era, or the oldest one if none fits.
static func get_unit_for_role(nation: String, role: String) -> String:
	var first = ""
	var best = ""
	var oldest = ""
	for type_name in get_units().keys():
		var data = get_units()[type_name]
		if data["nation"] == nation and data["icon"] == role:
			if first == "":
				first = type_name
			if oldest == "" or int(data.get("year", 0)) < int(get_units()[oldest].get("year", 0)):
				oldest = type_name
			if in_era(type_name) and (best == "" or int(data.get("year", 0)) > int(get_units()[best].get("year", 0))):
				best = type_name
	if int(GameSession.era_year) <= 0:
		return first
	return best if best != "" else oldest


# Every unit a nation fields for a role, cheapest first (only the era's
# units when an era filter is on and the era has any).
static func get_units_for_role(nation: String, role: String) -> Array:
	var result = []
	for type_name in get_units().keys():
		var data = get_units()[type_name]
		if data["nation"] == nation and data["icon"] == role:
			result.append(type_name)
	var in_time = result.filter(func(t): return in_era(t))
	if not in_time.is_empty():
		result = in_time
	result.sort_custom(func(a, b): return get_units()[a]["cost"] < get_units()[b]["cost"])
	return result


# IFVs and APCs can capture too, but it takes them one extra turn.
const MECH_CAPTURE_CLASSES = ["infantry fighting vehicle", "armored personnel carrier"]


static func is_mech_capture(data: Dictionary) -> bool:
	return not data.get("can_capture", false) and str(data.get("class", "")) in MECH_CAPTURE_CLASSES


static func get_role(type_name: String) -> String:
	return get_data(type_name)["icon"] if has_type(type_name) else ""
