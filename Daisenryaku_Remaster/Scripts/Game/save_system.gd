class_name SaveSystem
extends RefCounted

# Saves and loads games as JSON files in user://saves/
# (on Windows: %APPDATA%/Godot/app_userdata/<project name>/saves).

const SAVE_DIR = "user://saves/"
const VERSION = 1


static func save_game(world, save_name := "") -> String:
	DirAccess.make_dir_recursive_absolute(SAVE_DIR)

	var stamp = Time.get_datetime_string_from_system().replace(":", "-")
	if save_name == "":
		save_name = world.scenario.get("name", "Game") + " - Turn " + str(world.turn_number)
	var path = SAVE_DIR + stamp + ".json"

	var units = []
	for unit in world.get_units():
		units.append(unit_state(unit))

	var props = []
	for prop in world.properties.values():
		props.append({
			"cell": [prop.hex_position.x, prop.hex_position.y],
			"nation": prop.nation,
			"capturing_nation": prop.capturing_nation,
			"capture_left": prop.capture_left,
		})

	var capitals = {}
	for nation in world.original_capitals.keys():
		capitals[nation] = world.original_capitals[nation].map(func(c): return [c.x, c.y])

	var data = {
		"version": VERSION,
		"name": save_name,
		"saved_at": Time.get_datetime_string_from_system(false, true),
		"scenario_id": GameSession.scenario_id,
		"scenario_name": world.scenario.get("name", ""),
		"players": GameSession.players,
		"fog_of_war": GameSession.fog_of_war,
		"campaign_chapter": GameSession.campaign_chapter,
		"era_year": GameSession.era_year,
		"weather_on": GameSession.weather,
		"weather": world.weather,
		"weather_since": world.weather_since,
		"fired_events": world.fired_events.keys(),
		"turn_number": world.turn_number,
		"current_side": world.current_side,
		"funds": world.funds,
		"eliminated": world.eliminated,
		"had_capital": world.had_capital,
		"original_capitals": capitals,
		"properties": props,
		"units": units,
		"battle_marks": marks_state(world),
		"battle_stats": world.battle_stats,
	}

	var file = FileAccess.open(path, FileAccess.WRITE)
	if file == null:
		push_error("Could not write save file " + path)
		return ""
	file.store_string(JSON.stringify(data, "  "))
	return path


# Newest first: [{ path, name, saved_at, scenario_name, turn_number }]
static func list_saves() -> Array:
	var result = []
	var dir = DirAccess.open(SAVE_DIR)
	if dir == null:
		return result
	for file_name in dir.get_files():
		if not file_name.ends_with(".json"):
			continue
		var data = read(SAVE_DIR + file_name)
		if data.is_empty():
			continue
		result.append({
			"path": SAVE_DIR + file_name,
			"name": data.get("name", file_name),
			"saved_at": data.get("saved_at", ""),
			"scenario_name": data.get("scenario_name", ""),
			"turn_number": data.get("turn_number", 0),
		})
	result.sort_custom(func(a, b): return a["path"] > b["path"])
	return result


static func read(path: String) -> Dictionary:
	var file = FileAccess.open(path, FileAccess.READ)
	if file == null:
		return {}
	var parsed = JSON.parse_string(file.get_as_text())
	return parsed if typeof(parsed) == TYPE_DICTIONARY else {}


static func delete_save(path: String):
	DirAccess.remove_absolute(path)


# Set up GameSession so the map scene loads this save when it starts.
static func prepare_load(path: String) -> bool:
	var data = read(path)
	if data.is_empty():
		return false
	GameSession.scenario_id = data["scenario_id"]
	GameSession.players = data["players"]
	GameSession.fog_of_war = data.get("fog_of_war", false)
	GameSession.campaign_chapter = int(data.get("campaign_chapter", -1))
	GameSession.campaign_result = ""
	GameSession.era_year = int(data.get("era_year", 0))
	GameSession.weather = bool(data.get("weather_on", true))
	GameSession.load_path = path
	return true


# Called by WorldMap after the scenario map and properties exist.
static func apply_to_world(world, path: String) -> bool:
	var data = read(path)
	if data.is_empty():
		return false

	world.turn_number = int(data["turn_number"])
	world.current_side = data["current_side"]
	world.eliminated = data.get("eliminated", [])
	world.had_capital = data.get("had_capital", {})
	world.weather = str(data.get("weather", "clear"))
	world.weather_since = int(data.get("weather_since", data.get("turn_number", 0)))
	world.fired_events = {}
	for i in data.get("fired_events", []):
		world.fired_events[int(i)] = true

	world.funds = {}
	for nation in data["funds"].keys():
		world.funds[nation] = int(data["funds"][nation])

	world.original_capitals = {}
	var capitals = data.get("original_capitals", {})
	for nation in capitals.keys():
		world.original_capitals[nation] = capitals[nation].map(func(c): return Vector2i(int(c[0]), int(c[1])))

	for entry in data["properties"]:
		var cell = Vector2i(int(entry["cell"][0]), int(entry["cell"][1]))
		if world.properties.has(cell):
			var prop = world.properties[cell]
			prop.nation = entry["nation"]
			prop.capturing_nation = entry.get("capturing_nation", "")
			prop.capture_left = int(entry.get("capture_left", prop.capture_max))
			prop.queue_redraw()

	world.battle_marks = {}
	for entry in data.get("battle_marks", []):
		world.battle_marks[Vector2i(int(entry["cell"][0]), int(entry["cell"][1]))] = {
			"wrecks": entry.get("wrecks", []),
			"craters": int(entry.get("craters", 0)),
			"smoke": int(entry.get("smoke", 0)),
		}
	world.battle_stats = {}
	var stats = data.get("battle_stats", {})
	for nation in stats.keys():
		world.battle_stats[nation] = clean_numbers(stats[nation])
	for nation in world.nations:
		world.stats_for(nation)
	world.battle_marks_changed.emit(world.BATTLE_MARKS_ALL)

	for unit in world.get_units():
		unit.remove_from_group("units")
		unit.queue_free()

	for entry in data["units"]:
		if not UnitCatalog.has_type(entry["type"]):
			push_warning("Unknown unit type in save: " + entry["type"])
			continue
		var unit = world.spawn_unit(entry["type"], Vector2i(int(entry["cell"][0]), int(entry["cell"][1])))
		apply_state(unit, entry)
		world.update_over_water(unit)
		unit.refresh_look()
	return true


static func marks_state(world) -> Array:
	var result = []
	for cell in world.battle_marks.keys():
		var m = world.battle_marks[cell]
		result.append({ "cell": [cell.x, cell.y], "wrecks": m["wrecks"], "craters": m["craters"], "smoke": m["smoke"] })
	return result


# JSON reads every number back as a float; the stats are whole numbers.
static func clean_numbers(value):
	match typeof(value):
		TYPE_FLOAT:
			return int(round(value))
		TYPE_DICTIONARY:
			var d = {}
			for k in value.keys():
				d[k] = clean_numbers(value[k])
			return d
		TYPE_ARRAY:
			return value.map(func(v): return clean_numbers(v))
	return value


# One unit's state as plain data (also used for troops riding in a
# transport helicopter).
static func unit_state(unit) -> Dictionary:
	return {
		"type": unit.unit_name, "nation": unit.nation,
		"cell": [unit.hex_position.x, unit.hex_position.y],
		"hp": unit.hp, "fuel": unit.fuel, "ammo": unit.ammo, "weapon_ammo": unit.extra_ammo.duplicate(),
		"action_points": unit.action_points,
		"has_moved": unit.has_moved, "has_attacked": unit.has_attacked,
		"has_captured": unit.has_captured, "has_supplied": unit.has_supplied,
		"fortified": unit.fortified,
		"altitude": unit.altitude, "altitude_steps": unit.altitude_steps_left, "xp": unit.xp,
		"cargo": unit.cargo.duplicate(true),
		"submerged": unit.submerged,
		"facing": unit.get_meta("facing") if unit.has_meta("facing") else null,
	}


static func apply_state(unit, entry: Dictionary):
	unit.hp = int(entry["hp"])
	unit.fuel = int(entry["fuel"])
	unit.ammo = int(entry["ammo"])
	var saved_ammo = entry.get("weapon_ammo", [])
	for i in min(saved_ammo.size(), unit.extra_ammo.size()):
		unit.extra_ammo[i] = int(saved_ammo[i])
	unit.action_points = int(entry["action_points"])
	unit.has_moved = entry["has_moved"]
	unit.has_attacked = entry["has_attacked"]
	unit.has_captured = entry.get("has_captured", false)
	unit.has_supplied = entry.get("has_supplied", false)
	unit.set_fortified(entry.get("fortified", false))
	unit.altitude = clampi(int(entry.get("altitude", unit.altitude)), 0, unit.max_altitude)
	unit.altitude_steps_left = int(entry.get("altitude_steps", unit.ALTITUDE_STEPS))
	unit.xp = int(entry.get("xp", 0))
	unit.cargo = entry.get("cargo", []).duplicate(true)
	unit.submerged = bool(entry.get("submerged", unit.submerged)) and unit.is_submarine
	# Facing chosen with the FACE order (radians); the 3D view watches
	# "facing_serial" to know it changed.
	if entry.get("facing") != null:
		unit.set_meta("facing", float(entry["facing"]))
		unit.set_meta("facing_serial", int(unit.get_meta("facing_serial", 0)) + 1)
	unit.refresh_look()
