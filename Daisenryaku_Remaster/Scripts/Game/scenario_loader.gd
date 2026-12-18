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

const CHAR_TO_TERRAIN = {
	".": "Plain", "=": "Road", "C": "City", "K": "Capital", "F": "Factory",
	"A": "Airport", "P": "Port", "B": "Bridge", "f": "Forest", "g": "Grove",
	"h": "Hill", "M": "Mountain", "^": "Peaks", "~": "DeepSea",
	"s": "Shallows", "L": "Lake", "r": "River", "d": "Desert",
	"w": "Wasteland", "W": "Wetland", "*": "Snowfield", "G": "SnowyGrove",
	"H": "SnowyHill", "S": "SnowyPeaks",
}


static func list_scenarios() -> Array:
	var result = []
	var dir = DirAccess.open(SCENARIO_DIR)
	if dir == null:
		return result
	for file_name in dir.get_files():
		# Exported builds may list "x.json.remap"; strip that suffix.
		file_name = file_name.trim_suffix(".remap")
		if not file_name.ends_with(".json"):
			continue
		var id = file_name.get_basename()
		var data = load_scenario(id)
		if data.is_empty() or data.get("campaign_only", false):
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
	var path = SCENARIO_DIR + id + ".json"
	var file = FileAccess.open(path, FileAccess.READ)
	if file == null:
		push_error("Scenario not found: " + path)
		return {}
	var parsed = JSON.parse_string(file.get_as_text())
	if parsed == null:
		push_error("Scenario is not valid JSON: " + path)
		return {}
	return parsed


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
