class_name ScenarioLoader
extends RefCounted

# Scenarios live in Data/scenarios/<id>.json:
#   name, description, starting_funds
#   map:        "scene" (use the map painted in world_map.tscn) or a list
#               of text rows, one character per hex (see CHAR_TO_TERRAIN).
#               Odd rows are shifted half a hex to the right.
#   slots:      one entry per player: default_nation, default_controller
#   properties: starting owners, by slot index (others start Neutral)
#   units:      "scene" (keep units placed in the editor) or a list of
#               { role, cell, slot }. role is a unit "icon" kind from
#               units.json (infantry, ifv, armor, artillery, air_defense,
#               rotary, fixed_wing, naval) so any nation can fill a slot.

const SCENARIO_DIR = "res://Data/scenarios/"
# Maps made in the map editor in an exported game are saved here; when the
# editor runs inside the Godot editor they go straight into SCENARIO_DIR.
const USER_DIR = "user://scenarios/"

const CHAR_TO_TERRAIN = {
	".": "Plain", "=": "Road", "C": "City", "K": "Capital", "F": "Factory",
	"A": "Airport", "P": "Port", "B": "Bridge", "f": "Forest", "g": "Grove",
	"h": "Hill", "M": "Mountain", "^": "Peaks", "~": "DeepSea",
	"s": "Shallows", "L": "Lake", "r": "River", "d": "Desert",
	"w": "Wasteland", "W": "Wetland", "*": "Snowfield", "G": "SnowyGrove",
	"H": "SnowyHill", "S": "SnowyPeaks",
}


static func list_scenarios(include_campaign := false) -> Array:
	var result = []
	var ids = {}
	for dir_path in [SCENARIO_DIR, USER_DIR]:
		var dir = DirAccess.open(dir_path)
		if dir == null:
			continue
		for file_name in dir.get_files():
			# Exported builds may list "x.json.remap"; strip that suffix.
			file_name = file_name.trim_suffix(".remap")
			if file_name.ends_with(".json"):
				ids[file_name.get_basename()] = true
	for id in ids.keys():
		var data = load_scenario(id)
		if data.is_empty() or (data.get("campaign_only", false) and not include_campaign):
			continue
		data["id"] = id
		result.append(data)
	# Sandbox last; others alphabetically.
	result.sort_custom(func(a, b):
		if a["id"] == "sandbox" or b["id"] == "sandbox":
			return b["id"] == "sandbox"
		return a["name"] < b["name"])
	return result


static func load_scenario(id: String) -> Dictionary:
	var path = USER_DIR + id + ".json"
	if not FileAccess.file_exists(path):
		path = SCENARIO_DIR + id + ".json"
	var file = FileAccess.open(path, FileAccess.READ)
	if file == null:
		push_error("Scenario not found: " + path)
		return {}
	var parsed = JSON.parse_string(file.get_as_text())
	if parsed == null:
		push_error("Scenario is not valid JSON: " + path)
		return {}
	return parsed


# A file-name-safe id from a map name ("Hill 112!" -> "hill_112").
static func make_id(name: String) -> String:
	var out = ""
	for ch in name.to_lower():
		if (ch >= "a" and ch <= "z") or (ch >= "0" and ch <= "9"):
			out += ch
		elif not out.ends_with("_"):
			out += "_"
	out = out.strip_edges().trim_prefix("_").trim_suffix("_")
	return out if out != "" else "custom_map"


# Writes a scenario made in the map editor; returns the path or "".
static func save_scenario(id: String, data: Dictionary) -> String:
	var dir_path = SCENARIO_DIR if OS.has_feature("editor") else USER_DIR
	DirAccess.make_dir_recursive_absolute(dir_path)
	var path = dir_path + id + ".json"
	var file = FileAccess.open(path, FileAccess.WRITE)
	if file == null:
		return ""
	file.store_string(JSON.stringify(data, " "))
	file.close()
	return path


# Paint the scenario's text map onto the TileMapLayer.
static func apply_map(scenario: Dictionary, tilemap: TileMapLayer):
	if typeof(scenario.get("map")) != TYPE_ARRAY:
		return   # "scene": keep the painted map

	var terrain_to_source = {}
	for source_id in TerrainDatabase.TERRAIN_TYPES.keys():
		terrain_to_source[TerrainDatabase.TERRAIN_TYPES[source_id]] = source_id

	tilemap.clear()
	var rows = scenario["map"]
	for y in rows.size():
		var row: String = rows[y]
		for x in row.length():
			var ch = row[x]
			if not CHAR_TO_TERRAIN.has(ch):
				continue
			var terrain = CHAR_TO_TERRAIN[ch]
			if terrain_to_source.has(terrain):
				tilemap.set_cell(Vector2i(x, y), terrain_to_source[terrain], Vector2i(0, 0))


static func cell_from(value) -> Vector2i:
	return Vector2i(int(value[0]), int(value[1]))
