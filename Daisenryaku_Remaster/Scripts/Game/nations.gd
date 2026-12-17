class_name Nations
extends RefCounted

# Reads Data/nations.json: names, colors and symbol sets of playable nations.

const DATA_PATH = "res://Data/nations.json"
const NEUTRAL = "Neutral"
const NEUTRAL_COLOR = Color(0.75, 0.75, 0.75)

static var _nations = {}


static func get_all() -> Dictionary:
	if _nations.is_empty():
		var file = FileAccess.open(DATA_PATH, FileAccess.READ)
		if file == null:
			push_error("Could not open " + DATA_PATH)
			return {}
		var parsed = JSON.parse_string(file.get_as_text())
		if parsed == null or not parsed.has("nations"):
			push_error(DATA_PATH + " is not valid JSON or has no \"nations\" section")
			return {}
		_nations = parsed["nations"]
	return _nations


static func get_ids() -> Array:
	return get_all().keys()


static func has(nation: String) -> bool:
	return get_all().has(nation)


static func get_color(nation: String) -> Color:
	if nation == NEUTRAL or not has(nation):
		return NEUTRAL_COLOR
	return Color.html(get_all()[nation]["color"])


static func get_display_name(nation: String) -> String:
	if not has(nation):
		return nation
	return get_all()[nation]["name"]


static func get_icon_suffix(nation: String) -> String:
	if not has(nation):
		return "friendly"
	return get_all()[nation]["icon_suffix"]


# Doctrines: each nation has 2-3 playstyles (Data/nations.json "doctrines").
# `chosen` holds the doctrine index each nation uses in the current game.
static var chosen = {}


static func get_doctrines(nation: String) -> Array:
	if not has(nation):
		return []
	return get_all()[nation].get("doctrines", [])


# The doctrine this nation plays with in the current game.
static func get_doctrine(nation: String) -> Dictionary:
	var doctrines = get_doctrines(nation)
	if doctrines.is_empty():
		return {}
	var index = clamp(int(chosen.get(nation, 0)), 0, doctrines.size() - 1)
	return doctrines[index]


static func get_doctrine_name(nation: String) -> String:
	return get_doctrine(nation).get("name", "")


static func get_doctrine_summary(nation: String) -> String:
	return get_doctrine(nation).get("summary", "")


# Use the doctrines picked in the menu ({ "nation", "doctrine" } per player)
# and rebuild unit stats to match.
static func apply_choices(players: Array):
	chosen.clear()
	for p in players:
		chosen[p["nation"]] = int(p.get("doctrine", 0))
	UnitCatalog.reload()


# A nation-wide doctrine number such as income_mult or repair_add.
static func get_modifier(nation: String, key: String, default_value: float) -> float:
	return float(get_doctrine(nation).get(key, default_value))


# Flag picture (Assets/Flags/<nation id>.png), or the neutral flag.
static var _flags = {}

static func get_flag(nation: String) -> Texture2D:
	if _flags.has(nation):
		return _flags[nation]
	var path = "res://Assets/Flags/" + nation + ".png"
	if not ResourceLoader.exists(path):
		path = "res://Assets/Flags/Neutral.png"
	var texture = load(path) if ResourceLoader.exists(path) else null
	_flags[nation] = texture
	return texture
